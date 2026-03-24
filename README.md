<img src="assets/banner.svg" alt="PromptLens" width="100%"/>

<br/>

A macOS menu bar app that shows real-time token usage, cost, and context health for [Claude Code](https://claude.ai/code) sessions. No dashboard, no account — just the numbers you need, always one click away.

<br/>

## What it tracks

- **Context window** — how full your active session is, with a color-coded health ring
- **Token breakdown** — input, output, cache read, and cache write with exact counts
- **Cost** — today's spend and a projected monthly estimate based on your current pace
- **Rate limits** — burst and sustained consumption pulled from Anthropic's API response headers
- **Efficiency score** — 0–100 grade based on cache utilization and session patterns, with specific suggestions
- **Session comparison** — today vs. yesterday across tokens, cost, and session count

Everything runs locally. The only network call is an optional rate limit probe using your API key.

<br/>

## Requirements

- macOS 13+
- Claude Code installed and in use
- Anthropic API key *(optional — only needed for rate limit tracking)*

<br/>

## Build & run

```bash
git clone https://github.com/reallydeep/AI-Tracker.git
cd AI-Tracker
swift run
```

The app appears in your menu bar. No Dock icon.

<br/>

## API key setup

To enable rate limit tracking:

1. Click the menu bar icon → **⚙️ Settings**
2. Go to the **API Keys** tab
3. Paste your `ANTHROPIC_API_KEY` and click **Save Keys**

Keys are stored in macOS Keychain.

<br/>

## How it works

Claude Code writes JSONL logs to `~/.claude/logs/`. PromptLens reads these every 30 seconds, groups entries by session, and computes token totals and cost estimates using Anthropic's published pricing. Rate limits come from response headers on a minimal one-token API probe.

<br/>

## Project layout

```
Sources/PromptLens/
├── App/            PromptLensApp.swift       entry point, menu bar, AppDelegate
├── Core/           UsageEngine.swift         central state (@Published, drives UI)
│                   InsightEngine.swift       efficiency scoring
│                   RateLimitPoller.swift     rate limit header fetching
├── Data/           LogParser.swift           JSONL parsing
│                   LocalStore.swift          SQLite persistence via SQLite.swift
├── Models/         Models.swift              TokenUsage, Session, RateLimit, etc.
└── Views/          PopoverView.swift         main popover
                    SettingsView.swift        settings window
```

<br/>

## Stack

| | |
|---|---|
| Language | Swift 5.9 |
| UI | SwiftUI + AppKit |
| Persistence | [SQLite.swift](https://github.com/stephencelis/SQLite.swift) |
| Concurrency | async/await, actors |
| Platform | macOS 13+ |
