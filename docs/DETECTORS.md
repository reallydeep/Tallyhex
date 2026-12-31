# Detector accuracy

**These results come from synthetic data.** The 312 sessions are made up, and the rules and the test cases have the same author. They show how the rules behave in known situations. They do not show how often the same situations come up in real work.

Reproduce this report with `swift run promptlens-eval detectors`.

## Held-out results

208 cases in 26 situations that were not used to write the rules. The rules were locked in a commit before these cases were first scored, and have not changed since.

| Detector | Precision | Recall | Found | False alarms | Missed |
|---|---|---|---|---|---|
| Retry loop | 1.00 | 0.50 | 16 | 0 | 16 |
| Repeated read | 1.00 | 0.75 | 24 | 0 | 8 |
| Cache expiry | 1.00 | 0.81 | 26 | 0 | 6 |

Precision is how much of what was flagged really was waste. Recall is how much of the waste was flagged. The rules favor precision: a missed problem costs less trust than a false alarm.

### By situation

| Detector | Situation | Really waste? | Flagged |
|---|---|---|---|
| Retry loop | Failing MCP tool called again and again | Yes | 8 of 8 |
| Retry loop | Loop inside a subagent | Yes | 8 of 8 |
| Retry loop | Error names a new temporary folder each time | Yes | 0 of 8 |
| Retry loop | Same command with a harmless flag added | Yes | 0 of 8 |
| Retry loop | Files changed through the shell | No | 0 of 8 |
| Retry loop | The user fixed something in between | No | 0 of 8 |
| Retry loop | Flaky command that then works | No | 0 of 8 |
| Retry loop | Each run fails on something new | No | 0 of 8 |
| Retry loop | Polling a server without a pause in the command | No | 0 of 8 |
| Repeated read | Read again after editing a different file | Yes | 8 of 8 |
| Repeated read | Unchanged image opened twice | Yes | 8 of 8 |
| Repeated read | Subagent reads its own file twice | Yes | 8 of 8 |
| Repeated read | File printed twice with a shell command | Yes | 0 of 8 |
| Repeated read | Screenshot redrawn between looks | No | 0 of 8 |
| Repeated read | Main conversation and subagent each read it once | No | 0 of 8 |
| Repeated read | Two files with the same text | No | 0 of 8 |
| Repeated read | Log file that keeps growing | No | 0 of 8 |
| Repeated read | Checked again to confirm an undo | No | 0 of 8 |
| Cache expiry | Two long breaks in one session | Yes | 8 of 8 |
| Cache expiry | Small prompt, just over the size limit | Yes | 8 of 8 |
| Cache expiry | Subagent paused past a five-minute cache | Yes | 8 of 8 |
| Cache expiry | Large shared start survives the break | Yes | 2 of 8 |
| Cache expiry | Compacted after a break | No | 0 of 8 |
| Cache expiry | Cache lost with no break | No | 0 of 8 |
| Cache expiry | Twenty-minute break inside a one-hour cache | No | 0 of 8 |
| Cache expiry | Subagent starts after a break | No | 0 of 8 |

## Tuning results

104 cases that were used while writing the rules, so good scores are expected.

| Detector | Precision | Recall | Found | False alarms | Missed |
|---|---|---|---|---|---|
| Retry loop | 1.00 | 1.00 | 16 | 0 | 0 |
| Repeated read | 1.00 | 1.00 | 8 | 0 | 0 |
| Cache expiry | 1.00 | 1.00 | 16 | 0 | 0 |

## Known limits

- A retry loop is missed when the command or the error text changes slightly, such as a new temporary folder name.
- A file printed with a shell command is not counted as a read.
- An expired cache is missed when half or more of the prompt was still cached.
- Polling without a pause in the command is flagged if it never succeeds.
- Values are estimates. For loops and repeated reads they cover the replies that asked for the repeats, not the first try.
