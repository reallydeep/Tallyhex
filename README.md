# Tallyhex

<picture><source media="(prefers-color-scheme: light)" srcset="site/img/window-light.png"><img src="site/img/window-dark.png" alt="A Tallyhex session, with four failed commands outlined on the timeline. Made-up data."></picture>

A macOS menu bar app that shows what your [Claude Code](https://claude.ai/code) usage is worth at API prices, and checks that number against Claude Code's own total.

## Install

1. Download the disk image from [Releases](https://github.com/reallydeep/Tallyhex/releases/latest), open it, and drag Tallyhex to Applications.
2. Open Tallyhex. macOS says it could not verify the app, because it is not signed with a paid Apple account. Choose **Done**.
3. In System Settings, open **Privacy & Security**, scroll down, and choose **Open Anyway**.
4. Look for the hexagon in the menu bar.

Or build it with Homebrew, which needs up-to-date Apple Command Line Tools:

```bash
brew install reallydeep/tap/tallyhex
```

## What it shows

- **Today's value** at API list prices, hour by hour
- **Where it went**: commands, reading, each MCP server, subagents and conversation, adding up to the cent
- **Whether the total checks out**, and any amount Claude Code recorded but did not itemize
- **Context**: how full the latest session's context window is

Choose **All sessions** to see the past week. Each session opens as a statement with its full breakdown and a timeline. Select any block to see the log record behind it. "Worth checking" lists possible waste: retry loops, repeated reads and expired caches. On synthetic held-out cases the rules raised no false alarms, but they miss 19% to 50% of the waste, depending on the detector. See [docs/DETECTORS.md](docs/DETECTORS.md). The arrow keys, Tab, Home, End, Cmd = and Cmd - all work.

On a subscription, dollar amounts are not a bill. If you pay per token, change the wording in Settings.

## Privacy

Tallyhex only reads `~/.claude/projects`. It makes no network requests, needs no API key, and stores nothing from your conversations. Prompts and tool results are read only for when they arrived, whether a tool failed, and whether two results are the same. Commands and results are compared by hashes that change every launch and are never saved. Findings you mark as "Not a problem" are saved by ID only. Session titles and folder names appear in the window and are not saved.

## Run it from source

Needs macOS 14 or later and Xcode.

```bash
swift run Tallyhex
```

## Check the numbers

```bash
swift test
swift run -c release tallyhex-eval
```

`tallyhex-eval` compares calculated costs with the totals in your own logs. It prints numbers only.

## Limits

- Cost by cause is a rule, not a measurement: a reply's value is split evenly between the tools it asked for.
- Prices are built in and were last checked on 2026-12-31. A model with no known price is left out of the total and named.
- Claude Code does not itemize some calls, such as context compaction. They appear in a session's total once Claude Code records it. Today's total includes them only for sessions that started today.

## How it is built

- `TallyhexCore` parses the logs, prices each reply, splits the value and finds waste. It has no interface code.
- `Tallyhex` is the SwiftUI app.
- `TallyhexBenchmark` holds the synthetic cases behind [the detector report](docs/DETECTORS.md).

The reasoning is in [the plan](docs/PLAN.md). `scripts/build-dmg.sh` makes the download.

## License

[MIT](LICENSE). Tallyhex is an independent project and is not affiliated with Anthropic.
