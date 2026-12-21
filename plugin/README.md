# Agent Sidekick plugin

Install in Claude Code 2.1.275 or later in one step:

```
/plugin install agent-sidekick --marketplace markadv/agent-sidekick-plugin
```

Or in two steps:

```
/plugin marketplace add markadv/agent-sidekick-plugin
/plugin install agent-sidekick
```

On first start the plugin downloads the sidekick binary for your platform from the project's GitHub release and checks it against the SHA-256 pinned in `sidekick-pin.json`. The agent CLIs it drives are your own: it finds them on your `PATH`.

The plugin runs on macOS and Linux only. Windows has no launcher yet: the release still ships a Windows binary, built and tested on CI, which you can run from the release page.
