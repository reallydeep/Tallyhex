// DetectorReport.swift: the published accuracy report. It is generated, so the numbers cannot drift from the code.
import Foundation
import PromptLensCore

public enum DetectorReport {
    public static func markdown() -> String {
        let tuning = Benchmark(.tuning), heldOut = Benchmark(.heldOut)
        var text = """
        # Detector accuracy

        **These results come from synthetic data.** The \(tuning.cases + heldOut.cases) sessions are made up, and the rules and the test cases have the same author. They show how the rules behave in known situations. They do not show how often the same situations come up in real work.

        Reproduce this report with `swift run promptlens-eval detectors`.

        ## Held-out results

        \(heldOut.cases) cases in \(heldOut.rows.count) situations that were not used to write the rules. The rules were locked in a commit before these cases were first scored, and have not changed since.

        | Detector | Precision | Recall | Found | False alarms | Missed |
        |---|---|---|---|---|---|

        """
        for kind in Finding.Kind.allCases { text += line(kind, heldOut) }
        text += """

        Precision is how much of what was flagged really was waste. Recall is how much of the waste was flagged. The rules favor precision: a missed problem costs less trust than a false alarm.

        ### By situation

        | Detector | Situation | Really waste? | Flagged |
        |---|---|---|---|

        """
        for row in heldOut.rows { text += situation(row) }
        text += """

        ## Tuning results

        \(tuning.cases) cases that were used while writing the rules, so good scores are expected.

        | Detector | Precision | Recall | Found | False alarms | Missed |
        |---|---|---|---|---|---|

        """
        for kind in Finding.Kind.allCases { text += line(kind, tuning) }
        text += """

        ## Known limits

        - A retry loop is missed when the command or the error text changes slightly, such as a new temporary folder name.
        - A file printed with a shell command is not counted as a read.
        - An expired cache is missed when half or more of the prompt was still cached.
        - Polling without a pause in the command is flagged if it never succeeds.
        - Values are estimates. For loops and repeated reads they cover the replies that asked for the repeats, not the first try.

        """
        return text
    }

    private static func name(_ kind: Finding.Kind) -> String {
        switch kind {
        case .retryLoop:    "Retry loop"
        case .repeatedRead: "Repeated read"
        case .cacheExpiry:  "Cache expiry"
        }
    }
    private static func line(_ kind: Finding.Kind, _ benchmark: Benchmark) -> String {
        let score = benchmark.scores[kind] ?? Score()
        return String(format: "| %@ | %.2f | %.2f | %d | %d | %d |\n", name(kind), score.precision, score.recall, score.found, score.falseAlarms, score.missed)
    }
    private static func situation(_ row: Benchmark.Row) -> String {
        "| \(name(row.scenario.kind)) | \(row.scenario.name) | \(row.scenario.isWaste ? "Yes" : "No") | \(row.flagged) of \(row.cases) |\n"
    }
}
