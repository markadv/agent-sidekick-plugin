#!/bin/sh
set -eu

repo_root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
launcher_source=$repo_root/plugin/bin/agent-sidekick

system=$(uname -s)
machine=$(uname -m)
case $system/$machine in
  Darwin/arm64) target=aarch64-apple-darwin ;;
  Darwin/x86_64) target=x86_64-apple-darwin ;;
  Linux/aarch64) target=aarch64-unknown-linux-musl ;;
  Linux/x86_64) target=x86_64-unknown-linux-musl ;;
  *)
    printf 'unsupported test system %s %s\n' "$system" "$machine" >&2
    exit 1
    ;;
esac

tmp_root=$(mktemp -d)
trap 'rm -rf "$tmp_root"' 0
passed=0

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

hash_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    hash_output=$(sha256sum "$1")
  else
    hash_output=$(shasum -a 256 "$1")
  fi
  printf '%s' "${hash_output%% *}"
}

prepare_case() {
  mkdir -p "$1/plugin/bin" "$1/release" "$1/bin" "$1/shim"
  cp "$launcher_source" "$1/plugin/bin/agent-sidekick"
  chmod 755 "$1/plugin/bin/agent-sidekick"
  cat > "$1/shim/curl" <<EOF
#!/bin/sh
release_dir='$1/release'
log='$1/curl-args'
printf '%s\n' "\$@" > "\$log"
output=
url=
while [ "\$#" -gt 0 ]; do
  case "\$1" in
    -o)
      output=\$2
      shift 2
      ;;
    --proto|--proto-redir)
      shift 2
      ;;
    -*)
      shift
      ;;
    *)
      url=\$1
      shift
      ;;
  esac
done
[ -n "\$output" ] && [ -n "\$url" ] || exit 42
cp "\$release_dir/\${url##*/}" "\$output"
EOF
  chmod 755 "$1/shim/curl"
}

make_fixture() {
  fixture_bundle="$1/agent-sidekick-v9.9.9-$target"
  mkdir -p "$fixture_bundle"
  cat > "$fixture_bundle/agent-sidekick" <<'EOF'
#!/bin/sh
echo "ran $*"
EOF
  chmod 755 "$fixture_bundle/agent-sidekick"
  tar -czf "$1/release/agent-sidekick-v9.9.9-$target.tar.gz" -C "$1" "agent-sidekick-v9.9.9-$target"
}

write_pin() {
  cat > "$1/plugin/sidekick-pin.json" <<EOF
{
  "version": "v9.9.9",
  "release_url": "https://releases.invalid",
  "$target": "$2"
}
EOF
}

run_launcher() {
  set +e
  env AGENT_SIDEKICK_BIN_DIR="$1/bin" PATH="$2" "$1/plugin/bin/agent-sidekick" connect >"$1/stdout" 2>"$1/stderr"
  run_status=$?
  set -e
}

curl_args_include() {
  previous_argument=
  while IFS= read -r argument; do
    if [ "$previous_argument" = "$1" ] && [ "$argument" = "$2" ]; then
      return 0
    fi
    previous_argument=$argument
  done < "$3"
  return 1
}

case1=$tmp_root/case1
prepare_case "$case1"
make_fixture "$case1"
correct_hash=$(hash_file "$case1/release/agent-sidekick-v9.9.9-$target.tar.gz")
write_pin "$case1" "$correct_hash"
run_launcher "$case1" "$case1/shim:$PATH"
[ "$run_status" -eq 0 ] || fail "good hash exited $run_status"
[ "$(cat "$case1/stdout")" = "ran connect" ] || fail "good hash stdout"
[ ! -s "$case1/stderr" ] || fail "good hash stderr"
[ -f "$case1/bin/v9.9.9/agent-sidekick" ] || fail "good hash installed binary missing"
passed=$((passed + 1))

case2=$tmp_root/case2
prepare_case "$case2"
make_fixture "$case2"
write_pin "$case2" "1111111111111111111111111111111111111111111111111111111111111111"
run_launcher "$case2" "$case2/shim:$PATH"
[ "$run_status" -eq 1 ] || fail "bad hash exited $run_status"
[ ! -s "$case2/stdout" ] || fail "bad hash stdout"
case $(cat "$case2/stderr") in
  "agent-sidekick: SHA-256 mismatch"*) ;;
  *) fail "bad hash stderr" ;;
esac
[ "$(wc -l < "$case2/stderr" | tr -d '[:space:]')" = "1" ] || fail "bad hash stderr line count"
[ -z "$(find "$case2/bin" -type f -print)" ] || fail "bad hash left a file"
passed=$((passed + 1))

case3=$tmp_root/case3
prepare_case "$case3"
make_fixture "$case3"
correct_hash=$(hash_file "$case3/release/agent-sidekick-v9.9.9-$target.tar.gz")
write_pin "$case3" "$correct_hash"
mkdir -p "$case3/shim"
cat > "$case3/shim/uname" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "-m" ]; then
  echo amd64
else
  echo FreeBSD
fi
EOF
chmod 755 "$case3/shim/uname"
run_launcher "$case3" "$case3/shim:$PATH"
[ "$run_status" -eq 1 ] || fail "unsupported exited $run_status"
[ ! -s "$case3/stdout" ] || fail "unsupported stdout"
[ "$(cat "$case3/stderr")" = "agent-sidekick: unsupported system FreeBSD amd64; supported: macOS arm64/x86_64, Linux arm64/x86_64, Windows x86_64" ] || fail "unsupported stderr"
passed=$((passed + 1))

case4=$tmp_root/case4
prepare_case "$case4"
make_fixture "$case4"
correct_hash=$(hash_file "$case4/release/agent-sidekick-v9.9.9-$target.tar.gz")
write_pin "$case4" "$correct_hash"
run_launcher "$case4" "$case4/shim:$PATH"
[ "$run_status" -eq 0 ] || fail "second start first run exited $run_status"
[ "$(cat "$case4/stdout")" = "ran connect" ] || fail "second start first stdout"
[ ! -e "$case4/bin/.download.tar.gz" ] || fail "second start kept the download"
rm "$case4/release/agent-sidekick-v9.9.9-$target.tar.gz"
run_launcher "$case4" "$case4/shim:$PATH"
[ "$run_status" -eq 0 ] || fail "second start second run exited $run_status"
[ "$(cat "$case4/stdout")" = "ran connect" ] || fail "second start second stdout"
passed=$((passed + 1))

case5=$tmp_root/case5
prepare_case "$case5"
make_fixture "$case5"
write_pin "$case5" "0000000000000000000000000000000000000000000000000000000000000000"
mkdir -p "$case5/shim"
cat > "$case5/shim/curl" <<'EOF'
#!/bin/sh
echo "curl must not run" >&2
exit 42
EOF
chmod 755 "$case5/shim/curl"
run_launcher "$case5" "$case5/shim:$PATH"
[ "$run_status" -eq 1 ] || fail "zero pin exited $run_status"
[ ! -s "$case5/stdout" ] || fail "zero pin stdout"
case $(cat "$case5/stderr") in
  "agent-sidekick: no valid pin for $target"*) ;;
  *) fail "zero pin stderr" ;;
esac
[ "$(wc -l < "$case5/stderr" | tr -d '[:space:]')" = "1" ] || fail "zero pin stderr line count"
[ -z "$(find "$case5/bin" -type f -print)" ] || fail "zero pin left a file"
passed=$((passed + 1))

case6=$tmp_root/case6
prepare_case "$case6"
make_fixture "$case6"
correct_hash=$(hash_file "$case6/release/agent-sidekick-v9.9.9-$target.tar.gz")
write_pin "$case6" "$correct_hash"
real_tar=$(command -v tar)
cat > "$case6/shim/tar" <<EOF
#!/bin/sh
if mkdir '$case6/tar-first' 2>/dev/null; then
  '$real_tar' "\$@"
  tries=0
  while [ ! -f '$case6/tar-second-started' ] && [ "\$tries" -lt 5 ]; do
    sleep 1
    tries=\$((tries + 1))
  done
  [ -f '$case6/tar-second-started' ] || exit 1
else
  touch '$case6/tar-second-started'
  '$real_tar' "\$@"
fi
EOF
chmod 755 "$case6/shim/tar"
env AGENT_SIDEKICK_BIN_DIR="$case6/bin" PATH="$case6/shim:$PATH" "$case6/plugin/bin/agent-sidekick" connect >"$case6/stdout.one" 2>"$case6/stderr.one" &
first_pid=$!
env AGENT_SIDEKICK_BIN_DIR="$case6/bin" PATH="$case6/shim:$PATH" "$case6/plugin/bin/agent-sidekick" connect >"$case6/stdout.two" 2>"$case6/stderr.two" &
second_pid=$!
set +e
wait "$first_pid"
first_status=$?
wait "$second_pid"
second_status=$?
set -e
[ "$first_status" -eq 0 ] || fail "concurrent first exited $first_status"
[ "$second_status" -eq 0 ] || fail "concurrent second exited $second_status"
[ "$(cat "$case6/stdout.one")" = "ran connect" ] || fail "concurrent first stdout"
[ "$(cat "$case6/stdout.two")" = "ran connect" ] || fail "concurrent second stdout"
[ -f "$case6/bin/v9.9.9/agent-sidekick" ] || fail "concurrent installed binary missing"
passed=$((passed + 1))

case7=$tmp_root/case7
prepare_case "$case7"
make_fixture "$case7"
correct_hash=$(hash_file "$case7/release/agent-sidekick-v9.9.9-$target.tar.gz")
write_pin "$case7" "$correct_hash"
run_launcher "$case7" "$case7/shim:$PATH"
[ "$run_status" -eq 0 ] || fail "curl restrictions exited $run_status"
[ "$(cat "$case7/stdout")" = "ran connect" ] || fail "curl restrictions stdout"
[ -f "$case7/curl-args" ] || fail "curl restrictions missing arguments"
curl_args_include --proto '=https' "$case7/curl-args" || fail "curl restrictions proto"
curl_args_include --proto-redir '=https' "$case7/curl-args" || fail "curl restrictions proto-redir"
passed=$((passed + 1))

case8=$tmp_root/case8
prepare_case "$case8"
make_fixture "$case8"
correct_hash=$(hash_file "$case8/release/agent-sidekick-v9.9.9-$target.tar.gz")
cat > "$case8/plugin/sidekick-pin.json" <<EOF
{
  "version": "v9.9.9",
  "$target": "$correct_hash"
}
EOF
run_launcher "$case8" "$case8/shim:$PATH"
[ "$run_status" -eq 1 ] || fail "missing release url exited $run_status"
[ ! -s "$case8/stdout" ] || fail "missing release url stdout"
[ "$(cat "$case8/stderr")" = "agent-sidekick: sidekick-pin.json must define version and release_url" ] || fail "missing release url stderr"
passed=$((passed + 1))

printf '%s passed\n' "$passed"
