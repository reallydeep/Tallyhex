# Tallyhex 2.0 plan

Status: approved 2026-12-31 with design B and the four v2.0 features. Milestones 1 to 4 are built. One Milestone 1 target was missed (see section 7). Mockups: `docs/mockups/index.html`.

## 1. The idea

**Tallyhex is a clear bill for AI coding agents.** It shows what a session cost, what caused the cost, what was avoidable, and whether the total can be trusted.

Usage meters are crowded, and [Claudoscope](https://github.com/cordwainersmith/Claudoscope) already has a session timeline, replay and an MCP server. A timeline alone will not stand out. The openings I found are:

1. **Checked totals.** Compare our cost with the cost Claude Code records, and show the difference.
2. **Dollar cost by cause.** Split spend by tool, MCP server, skill and subagent.
3. **Measured detectors.** Publish precision and recall. None of the three closest tools publishes either.

Audience: people who use Claude Code daily and want to know why a session was expensive.

## 2. What is wrong today

Measured across 122 local log files, reading only keys, counts and numbers.

| # | Finding | Evidence | Result |
|---|---|---|---|
| 1 | Replies counted more than once | `LogParser.swift:98-139` adds every row and never reads `message.id`. 11,940 rows hold 5,355 unique replies | Tokens inflated 2.37x |
| 2 | Costs missing | `LogParser.swift:113` needs an exact model match. No model name in these logs matches, and no row has a logged cost | Cost shows $0 for all this data |
| 3 | Wrong limits | `RateLimitPoller.swift:55-63` reads API request and token limits, and `PopoverView.swift` labels them "5-hr burst" and "7-day cap" | Misleading bars |
| 4 | Arbitrary score | `InsightEngine.swift:11-14` uses fixed weights with no validation | Remove it |

All four suspected defects are confirmed. Reading the code turned up more:

| # | Finding | Evidence |
|---|---|---|
| 5 | Context fill is wrong: it adds input and output over the whole session and ignores cache | `UsageEngine.swift`, `buildSessions` |
| 6 | Sessions can be miscounted: the parser reads `session_id`, but 4,518 of 11,990 rows only have `sessionId`, so each gets a random ID | `LogParser.swift`, `CodingKeys` |
| 7 | Two engines run at once: the popover creates its own | `PopoverView.swift:7`, `TallyhexApp.swift`, `setupPopover` |
| 8 | With an API key saved, each refresh sends a real API request, every 30 seconds per engine | `RateLimitPoller.swift`, `fetchClaudeRateLimit` |
| 9 | Every refresh rereads every log file twice (904 MB here) | `UsageEngine.swift`, `refresh` |
| 10 | Prices are wrong: Opus 4.6 is listed at $15/$75, now $5/$25. Haiku 4.5 is listed at $0.25/$1.25, now $1/$5 | `Models.swift:36-38`, [pricing](https://platform.claude.com/docs/en/about-claude/pricing) |

### Can the numbers be made right?

A prototype counted each reply once and used current prices. 100 log files also contain a total recorded by Claude Code:

- 64 of 100 were within 1%.
- 85 of 100 were within 5%.
- Counting duplicates, all logs come to $1,185. Counting once, $438.

**Why some files differ** (found in Milestone 1):

- Claude Code's total restarts when a session is resumed. The largest file held two runs, recorded at $102.75 and $34.46. Together they match our $137.23.
- Some calls are recorded in the total but not itemized in the log. Context compaction is one: 27 of 28 compacted sessions had a gap.
- The other gaps look like short background calls: large cached prompts with almost no output. This is inferred from token counts.
- Our figure was never above the recorded one. The price table reproduced the recorded cost exactly in 101 of 102 checks; the other record lacks the cache detail needed.

The app adds the unlisted amount to the session total and says so.

### Money wording

Dollar figures are API prices. On a subscription they are not a bill. The default is "Worth $11.36 at API prices". People who pay per token can switch to "Spent $11.36" in Settings.

## 3. Competitors

"Not stated" means the page does not mention it.

| Tool | Timeline | Cost by tool or MCP | Waste detection | Published accuracy | OTel export | Free install without Apple signing |
|---|---|---|---|---|---|---|
| [Claudoscope](https://github.com/cordwainersmith/Claudoscope) | Yes, with replay | Partial | Health rules | Not stated | Not stated | Not stated |
| [agent-waste-audit](https://github.com/Nithinfgs/agent-waste-audit) | No | Tokens per finding | Yes | No | No | Python package |
| [claude-session-analyzer](https://github.com/yonk-labs/claude-session-analyzer) | By turn | Tokens, not dollars | Friction flags | Not stated | Not stated | Python package |
| [ccusage](https://github.com/ryoppippi/ccusage) | No | By model and project | Not stated | Not stated | Not stated | npm |
| [CCSeva](https://github.com/Iamshankhadeep/ccseva) | No | By model and project | Not stated | Not stated | Not stated | Yes, ad-hoc signed |
| [Claude Usage](https://github.com/Ol775/Claude-Usage) | No | By model and project | Not stated | Not stated | Not stated | Yes, ad-hoc signed |
| [Claude Usage Tracker](https://github.com/hamed-elfayome/Claude-Usage-Tracker) | No | No | Not stated | Not stated | Not stated | Signed and notarized |

## 4. Features

Scores are 1 to 5 and are my judgment. A high effort score means more work.

| Feature | Value | Unique | Skill shown | Effort | Decision |
|---|---|---|---|---|---|
| Checked cost ledger | 5 | 5 | 5 | 3 | **v2.0** |
| Cost by cause | 5 | 4 | 4 | 3 | **v2.0** |
| Waste detectors with published accuracy | 5 | 5 | 5 | 4 | **v2.0** |
| Session timeline as evidence | 4 | 2 | 4 | 4 | **v2.0** |
| OpenTelemetry export | 3 | 4 | 5 | 3 | v2.1 |
| Read-only MCP server | 4 | 2 | 4 | 3 | v2.1 |
| Before and after comparison: did a CLAUDE.md or skill change lower cost? (new idea) | 4 | 4 | 5 | 4 | v2.2 |
| What-if pricing | 3 | 2 | 2 | 2 | v2.2 |
| Budget alerts and forecast | 3 | 1 | 2 | 2 | Later |
| Efficiency score | 1 | 1 | 1 | 1 | Cut |
| OpenAI and Gemini key fields | 1 | 1 | 1 | 3 | Cut until their logs are supported |

OpenTelemetry waits because its GenAI conventions are [still in development](https://github.com/open-telemetry/semantic-conventions-genai), and Claude Code [already exports telemetry](https://code.claude.com/docs/en/monitoring-usage). Our export must add findings and cost by cause, not repeat that data.

### How cost by cause works

Each reply's cost goes to the tools it calls, split evenly if there are several. A reply with no tool call goes to Conversation. The MCP server comes from the tool name, which is exact. Subagent calls go to the subagent. Skills are not a cause, because a skill overlaps with the tools it uses. They can become a separate view later. This is an allocation rule, not a measured fact, so the app explains it. Causes always add up to the total, to the cent. Amounts Claude Code did not itemize get their own line. They count toward a day only when the whole session happened that day.

### First three detectors

| Detector | Flags | Does not flag |
|---|---|---|
| Retry loop | Same call and same error 3+ times with no file change seen between | A rerun after an edit, a shell command that may change files, or a new prompt |
| Repeated read | Same file and range read again, unchanged | A read after an edit or context compaction |
| Cache expiry | A large cache rebuild after an idle gap | First call, or a model change |

Each finding shows the calls behind it, an estimated cost, and a "Not a problem" button.

## 5. Architecture

- **TallyhexCore:** parsing, pricing, allocation and detectors. No interface code, fully testable.
- **Tallyhex:** the SwiftUI app, with one shared engine.
- **tallyhex-eval:** a command-line tool that scores detectors and prints a report.

Logs are read incrementally: remember each file's position, read only new lines, and hold back a partial last line. One reply has one record, keyed by message ID.

| Table | Holds |
|---|---|
| source_file | Path, size, last position |
| session | ID, project, start, end, recorded cost |
| api_call | Message ID, model, token counts, time, cost, price version |
| tool_call | ID, tool, MCP server, skill, start, end, status, input hash |
| finding | Detector, version, evidence IDs, estimated cost, dismissed |
| price | Model, rates, effective date, source link |

The old database holds inflated totals. Milestone 1 stops using it and leaves the file untouched. Storage returns when a feature needs history, so the SQLite dependency is removed for now.

Unknown models are shown as "price missing" and left out of the total. They are never counted as $0.

Tool time is measured from call to result, so it can include waiting for approval. The app labels it "elapsed", not "latency".

### Privacy

- Everything stays on the Mac. No account and no analytics.
- Prompts, replies, file contents and raw commands are never stored. Tool inputs and results are kept only in memory, as hashes that are random per launch.
- Evidence text is read from the original log when you open it.
- Milestone 1 removes the API key field and the background API requests.
- Tests, screenshots and demos use synthetic sessions only.

## 6. Design

Taste dials: variance 5, motion 5, density 7.

**Recommended: B, Statement.** It answers "why did this cost so much?" in one screen, and it looks different from the timeline-first competitor. A, Recorder, is more dramatic but closer to Claudoscope.

| Element | Rule |
|---|---|
| Hexagon | Becomes the context gauge, so the logo does a job |
| Color | One muted violet: `#A99BD0` dark, `#66569B` light. Amber, red and green only for status |
| Glass | Native Liquid Glass on macOS 26 for the sidebar, popover edge and buttons. Standard material on macOS 14 and 15. Data stays on solid surfaces |
| Corners | Continuous and concentric: 26 outside, 8 gap, 18 inside |
| Type | SF Pro with monospaced digits. The Styrene trial fonts are not used |
| Motion | Springs for opening a finding or switching sessions. Nothing loops |
| Access | VoiceOver, keyboard, Reduce Motion, Reduce Transparency, and patterns as well as color |
| States | Loading, empty, price missing and stale data are all in the mockup |

Minimum version moves from macOS 13 to macOS 14.

## 7. Milestones

Each one ends with an app that runs.

### 1. True numbers
- [x] A synthetic log with duplicate rows gives exact expected tokens and cost
- [x] Parsing twice, or in chunks, gives identical totals
- [x] An unknown model is reported as missing, never as $0
- [ ] At least 95% of comparable local files are within 5% of the recorded cost, and every exclusion has a written reason. **Missed: 87 of 100 are within 5%.** Compacted sessions account for 8 of the rest. The remaining gaps are shown in the app as not itemized
- [x] The app makes no network requests
- [x] Wrong limit bars, efficiency score and second engine are gone

### 2. Statement popover
- [x] Causes add up to the total to the cent in every fixture
- [x] A refresh with no new lines takes under 100 ms on this Mac
- [x] All four states appear, in light and dark
- [x] VoiceOver reads the total, causes and context gauge in order

### 3. Main window and timeline
- [x] A 5,000-event session scrolls without visible stutter. Measured by moving the real scroll view every frame, not in Instruments, because simulated scroll events could not be confirmed to move it: 0 late frames in 958 at 120 Hz, slowest 5.5 ms of the 8.3 ms available
- [x] Every timeline block traces to a log record
- [x] The window works by keyboard alone, driven in the real app: list, timeline, zoom and close

### 4. Detectors with proof
- [x] At least 200 synthetic cases, split into tuning and held-out sets, including near misses (104 and 208)
- [x] Held-out precision is at least 0.90, or the detector does not ship (1.00 for all three; recall 0.50, 0.75 and 0.81)
- [x] One command reproduces the published precision and recall
- [x] The report says the results come from synthetic data

### 5. Free launch
- [ ] A clean Mac user account can install from the published steps
- [ ] The download checksum matches the website
- [ ] No private data, keys or trial fonts in the repo or its history
- [ ] Demo, README and website use synthetic data

## 8. Free launch

Total planned cost: **$0**.

| Piece | Free choice | Catch |
|---|---|---|
| Second install | Homebrew formula in our own tap, built from source | People must [trust a non-official tap](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap) and need up-to-date Apple Command Line Tools, or Homebrew refuses to build |
| Main install | Ad-hoc signed DMG on GitHub Releases, with a checksum | First launch needs System Settings, Privacy & Security, [Open Anyway](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac) |
| Website | One page on a free Vercel subdomain | No custom domain |
| Updates | `brew upgrade`, plus a "Check for updates" link to the release page | Not automatic |
| License | MIT | Others may reuse the code |

- The main Homebrew cask list is out: apps there [must pass Gatekeeper](https://docs.brew.sh/Acceptable-Casks).
- [Sparkle](https://sparkle-project.org/documentation/) can work without a paid account, but ad-hoc signing adds a loading risk. It can wait.
- Whether a Homebrew source build opens with no warning is [uncertain]. Test it in Milestone 5.
- Paying Apple's $99 a year later removes the first-launch warning. Nothing in this plan depends on it.

**Website:** headline, one real app screenshot, the two install options, how totals are checked, detector results, privacy, and a GitHub link.

**Only you can do:** pick the public name, approve making the repo public, and record or approve the demo.

### Name

The app was called PromptLens until 2026-12-31. That name is taken several times, including a [prompt testing platform](https://www.g2.com/products/promptlens/discuss) and [Chrome](https://chromewebstore.google.com/detail/immaimpdiapollebfajdjgjgkkoeedgm) [extensions](https://chromewebstore.google.com/detail/nddlkabmlfbdcphndjkmbkoapgndkkdf). It is now Tallyhex. On that date the name was free on GitHub, Homebrew, npm, .com and .app, and a web search found no product using it. This was not a trademark search.

### 45-second demo

| Time | Shot |
|---|---|
| 0 to 6 s | "This session was worth $4.87. Why?" |
| 6 to 16 s | Popover opens, then the statement |
| 16 to 28 s | Click the failed test and see the four identical calls on the timeline |
| 28 to 37 s | Show the check against Claude Code's own total |
| 37 to 45 s | Show the detector report and install command |

### README outline

What it answers, screenshot, install, how totals are checked, how cost is allocated, detector results and limits, privacy, architecture, contributing.

## 9. Risks

| Risk | Response |
|---|---|
| Claude Code changes its log format | Tolerant parser, fixtures per version, and a visible warning when rows are not understood |
| Recorded cost is not a clean reference | Explain mismatches first, and show "not checked" when no fair comparison exists |
| Claudoscope adds the same features | Compete on published accuracy and clarity |
| Synthetic tests flatter the detectors | Hold out cases, include near misses, state the limit |
| The first-launch warning scares people off | Explain the warning plainly, step by step, and offer a Homebrew build |

## 10. Decisions needed

1. Design: B, Statement (recommended), or A, Recorder.
2. Scope: the four v2.0 features above.
3. Name: renamed to Tallyhex on 2026-12-31.
