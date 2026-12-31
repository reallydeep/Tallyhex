// Scenarios.swift: the situations in the benchmark. "waste" and "near miss" are decided here, by what happened, not by any rule.
import Foundation
import PromptLensCore

extension Scenario {
    public static let all = tuning + heldOut

    private static func waste(_ kind: Finding.Kind, _ split: Split, _ name: String, _ build: @escaping @Sendable (inout Session) -> Void) -> Scenario {
        Scenario(name: name, kind: kind, split: split, isWaste: true, build: build)
    }
    private static func nearMiss(_ kind: Finding.Kind, _ split: Split, _ name: String, _ build: @escaping @Sendable (inout Session) -> Void) -> Scenario {
        Scenario(name: name, kind: kind, split: split, isWaste: false, build: build)
    }
    private static let commands = ["npm test", "swift build", "pytest -q", "make check", "cargo test"]

    // MARK: Tuning

    static let tuning: [Scenario] = [
        waste(.retryLoop, .tuning, "Same failing command run 3 to 6 times") { s in
            let command = s.pick(commands)
            for _ in 0..<s.number(3...6) { s.waste.insert(s.shell(command, fails: "Exit code 1\n2 failed")); s.lookAround(0...1) }
        },
        waste(.retryLoop, .tuning, "Error differs only in timings and run IDs") { s in
            let command = s.pick(commands)
            for _ in 0..<s.number(3...5) { s.waste.insert(s.shell(command, fails: "2 failed in \(s.number(100...9999)) ms, run \(String(s.random.next(), radix: 16))")) }
        },
        nearMiss(.retryLoop, .tuning, "File edited between runs") { s in
            let command = s.pick(commands)
            for _ in 0..<4 { _ = s.shell(command, fails: "1 failed"); s.use("Edit", ["file_path": "/p/a.swift", "new_string": "\(s.count)"]) }
        },
        nearMiss(.retryLoop, .tuning, "Only two failures") { s in
            let command = s.pick(commands)
            for _ in 0..<2 { _ = s.shell(command, fails: "1 failed"); s.lookAround() }
        },
        nearMiss(.retryLoop, .tuning, "Polling with a pause") { s in
            for _ in 0..<5 { _ = s.shell("sleep 30; gh run view 81", fails: "still in progress") }
        },

        waste(.repeatedRead, .tuning, "Same file read 2 to 4 times") { s in
            for _ in 0..<s.number(2...4) { s.waste.insert(s.use("Read", ["file_path": "/p/a.swift"], returns: "let a = 1")); s.lookAround(0...2) }
        },
        nearMiss(.repeatedRead, .tuning, "Read again after an edit") { s in
            for version in 0..<3 { s.use("Read", ["file_path": "/p/a.swift"], returns: "version \(version)"); s.use("Edit", ["file_path": "/p/a.swift"]) }
        },
        nearMiss(.repeatedRead, .tuning, "Different parts of one file") { s in
            for part in 0..<4 { s.use("Read", ["file_path": "/p/a.swift", "offset": part * 200, "limit": 200], returns: "part \(part)") }
        },
        nearMiss(.repeatedRead, .tuning, "Read again after compaction") { s in
            s.use("Read", ["file_path": "/p/a.swift"], returns: "same"); s.lookAround(); s.compact(); s.use("Read", ["file_path": "/p/a.swift"], returns: "same")
        },

        waste(.cacheExpiry, .tuning, "One-hour cache, long break") { s in
            s.prompt = s.number(80_000...400_000); s.waste.insert(s.reply()); s.wait(3700...40_000); s.say(); s.waste.insert(s.reply(reload: true, kept: 18_000))
        },
        waste(.cacheExpiry, .tuning, "Five-minute cache, short break") { s in
            s.longCache = false; s.prompt = s.number(80_000...400_000); s.waste.insert(s.reply()); s.wait(330...3000); s.say(); s.waste.insert(s.reply(reload: true))
        },
        nearMiss(.cacheExpiry, .tuning, "Model changed after a break") { s in
            s.prompt = 200_000; s.reply(); s.wait(4000...9000); s.say(); s.model = "claude-sonnet-5-6"; s.reply(reload: true)
        },
        nearMiss(.cacheExpiry, .tuning, "Long break, cache still there") { s in
            s.prompt = 200_000; s.reply(); s.wait(4000...9000); s.say(); s.reply()
        }
    ]

    // MARK: Held out

    static let heldOut: [Scenario] = [
        waste(.retryLoop, .heldOut, "Failing MCP tool called again and again") { s in
            for _ in 0..<s.number(3...5) { s.waste.insert(s.use("mcp__playwright__click", ["ref": "button-4"], fails: "Element not found")); s.lookAround(0...1) }
        },
        waste(.retryLoop, .heldOut, "Loop inside a subagent") { s in
            s.agent = "helper"
            for _ in 0..<s.number(3...5) { s.waste.insert(s.shell("go test ./...", fails: "FAIL shop/cart")) }
            s.agent = nil
        },
        waste(.retryLoop, .heldOut, "Error names a new temporary folder each time") { s in
            for _ in 0..<4 {
                let folder = String((0..<6).map { _ in "GHJKMNPQRSTVWXYZghjkmnpqrstvwxyz".randomElement(using: &s.random)! })
                s.waste.insert(s.shell("make package", fails: "cannot open /tmp/build.\(folder)/out"))
            }
        },
        waste(.retryLoop, .heldOut, "Same command with a harmless flag added") { s in
            for flag in ["", " --verbose", " --color=never", " -v"] { s.waste.insert(s.shell("npm test" + flag, fails: "2 failed")) }
        },
        nearMiss(.retryLoop, .heldOut, "Files changed through the shell") { s in
            for _ in 0..<4 { _ = s.shell("npm test", fails: "1 failed"); _ = s.shell("python3 fix.py --step \(s.count)") }
        },
        nearMiss(.retryLoop, .heldOut, "The user fixed something in between") { s in
            for _ in 0..<4 { _ = s.shell("npm run deploy", fails: "Not signed in"); s.wait(20...200); s.say() }
        },
        nearMiss(.retryLoop, .heldOut, "Flaky command that then works") { s in
            for _ in 0..<3 { _ = s.shell("npm install", fails: "network timeout") }
            _ = s.shell("npm install")
        },
        nearMiss(.retryLoop, .heldOut, "Each run fails on something new") { s in
            for name in ["cart", "login", "search", "refund"] { _ = s.shell("npm test", fails: "FAIL \(name) test") }
        },
        nearMiss(.retryLoop, .heldOut, "Polling a server without a pause in the command") { s in
            for _ in 0..<4 { _ = s.shell("curl -sf localhost:3000/health", fails: "Exit code 7"); s.wait(20...60) }
            _ = s.shell("curl -sf localhost:3000/health")
        },

        waste(.repeatedRead, .heldOut, "Read again after editing a different file") { s in
            s.waste.insert(s.use("Read", ["file_path": "/p/a.swift"], returns: "same")); s.use("Edit", ["file_path": "/p/b.swift"])
            s.waste.insert(s.use("Read", ["file_path": "/p/a.swift"], returns: "same"))
        },
        waste(.repeatedRead, .heldOut, "Unchanged image opened twice") { s in
            let image: [[String: Any]] = [["type": "image", "source": ["type": "base64", "data": "iVBOR\(s.count)"]]]
            for _ in 0..<2 { s.waste.insert(s.use("Read", ["file_path": "/p/shot.png"], returns: image)); s.lookAround() }
        },
        waste(.repeatedRead, .heldOut, "Subagent reads its own file twice") { s in
            s.agent = "helper"
            for _ in 0..<2 { s.waste.insert(s.use("Read", ["file_path": "/p/a.swift"], returns: "same")) }
            s.agent = nil
        },
        waste(.repeatedRead, .heldOut, "File printed twice with a shell command") { s in
            for _ in 0..<2 { s.waste.insert(s.use("Bash", ["command": "cat a.swift"], returns: "same")); s.lookAround() }
        },
        nearMiss(.repeatedRead, .heldOut, "Screenshot redrawn between looks") { s in
            for version in 0..<4 {
                _ = s.shell("./render"); s.use("Read", ["file_path": "/p/shot.png"], returns: [["type": "image", "source": ["type": "base64", "data": "v\(version)"]] as [String: Any]])
            }
        },
        nearMiss(.repeatedRead, .heldOut, "Main conversation and subagent each read it once") { s in
            s.use("Read", ["file_path": "/p/a.swift"], returns: "same"); s.agent = "helper"; s.use("Read", ["file_path": "/p/a.swift"], returns: "same"); s.agent = nil
        },
        nearMiss(.repeatedRead, .heldOut, "Two files with the same text") { s in
            for name in ["a", "b", "c"] { s.use("Read", ["file_path": "/p/\(name).json"], returns: "{}") }
        },
        nearMiss(.repeatedRead, .heldOut, "Log file that keeps growing") { s in
            for size in 1...4 { s.use("Read", ["file_path": "/p/out.log"], returns: String(repeating: "line\n", count: size)); s.lookAround(0...1) }
        },
        nearMiss(.repeatedRead, .heldOut, "Checked again to confirm an undo") { s in
            s.use("Read", ["file_path": "/p/a.swift"], returns: "same"); s.use("Edit", ["file_path": "/p/a.swift", "new_string": "x"])
            s.use("Edit", ["file_path": "/p/a.swift", "new_string": "y"]); s.use("Read", ["file_path": "/p/a.swift"], returns: "same")
        },

        waste(.cacheExpiry, .heldOut, "Two long breaks in one session") { s in
            s.prompt = s.number(60_000...300_000); s.waste.insert(s.reply())
            for _ in 0..<2 { s.wait(4000...50_000); s.say(); s.waste.insert(s.reply(reload: true, kept: 20_000)); s.lookAround() }
        },
        waste(.cacheExpiry, .heldOut, "Small prompt, just over the size limit") { s in
            s.prompt = s.number(24_000...40_000); s.waste.insert(s.reply()); s.wait(3700...9000); s.say(); s.waste.insert(s.reply(reload: true))
        },
        waste(.cacheExpiry, .heldOut, "Subagent paused past a five-minute cache") { s in
            s.agent = "helper"; s.longCache = false; s.prompt = s.number(60_000...200_000); s.waste.insert(s.reply()); s.wait(400...2000)
            s.waste.insert(s.reply(reload: true)); s.agent = nil
        },
        waste(.cacheExpiry, .heldOut, "Large shared start survives the break") { s in
            s.prompt = s.number(100_000...160_000); s.waste.insert(s.reply()); s.wait(3700...9000); s.say(); s.waste.insert(s.reply(reload: true, kept: 60_000))
        },
        nearMiss(.cacheExpiry, .heldOut, "Compacted after a break") { s in
            s.prompt = 300_000; s.reply(); s.wait(4000...9000); s.say(); s.compact(); s.prompt = 60_000; s.reply(reload: true)
        },
        nearMiss(.cacheExpiry, .heldOut, "Cache lost with no break") { s in
            s.prompt = 200_000; s.reply(); s.wait(5...60); s.reply(reload: true, kept: 20_000)
        },
        nearMiss(.cacheExpiry, .heldOut, "Twenty-minute break inside a one-hour cache") { s in
            s.prompt = 200_000; s.reply(); s.wait(1000...1500); s.say(); s.reply(reload: true)
        },
        nearMiss(.cacheExpiry, .heldOut, "Subagent starts after a break") { s in
            s.prompt = 200_000; s.reply(); s.wait(4000...9000); s.agent = "helper"; let main = s.prompt; s.prompt = 40_000; s.reply(reload: true); s.agent = nil; s.prompt = main
        }
    ]
}
