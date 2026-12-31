<img src="assets/banner.svg" alt="PromptLens" width="100%"/>

A macOS menu bar app that shows what your [Claude Code](https://claude.ai/code) usage is worth at API prices, and checks that number against Claude Code's own total.

Version 2 is in progress. See [the plan](docs/PLAN.md).

## What it shows

- **Today's value** at API list prices, hour by hour
- **Where it went**: commands, reading, each MCP server, subagents and conversation, adding up to the cent
- **Whether the total checks out**, and any amount Claude Code recorded but did not itemize
- **Context**: how full the latest session's context window is

Choose **All sessions** to see the past week. Each session opens as a statement with its full breakdown and a timeline. Select any block to see the log record behind it. "Worth checking" lists possible waste: retry loops, repeated reads and expired caches. On synthetic held-out cases the rules raised no false alarms, but they miss 19% to 50% of the waste, depending on the detector. See [docs/DETECTORS.md](docs/DETECTORS.md). The arrow keys, Tab, Home, End, Cmd = and Cmd - all work.

On a subscription, dollar amounts are not a bill. If you pay per token, change the wording in Settings.

## Privacy

PromptLens only reads `~/.claude/projects`. It makes no network requests, needs no API key, and stores nothing from your conversations. Prompts and tool results are read only for when they arrived, whether a tool failed, and whether two results are the same. Commands and results are compared by hashes that change every launch and are never saved. Findings you mark as "Not a problem" are saved by ID only. Session titles and folder names appear in the window and are not saved.

## Run it

Needs macOS 14 or later and Xcode.

```bash
swift run PromptLens
```

## Check the numbers

```bash
swift test
swift run -c release promptlens-eval
```

`promptlens-eval` compares calculated costs with the totals in your own logs. It prints numbers only.

## Limits

- Cost by cause is a rule, not a measurement: a reply's value is split evenly between the tools it asked for.
- Prices are built in and were last checked on 2026-12-31. A model with no known price is left out of the total and named.
- Claude Code does not itemize some calls, such as context compaction. They appear in a session's total once Claude Code records it. Today's total includes them only for sessions that started today.
