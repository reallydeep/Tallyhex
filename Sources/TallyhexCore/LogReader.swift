// LogReader.swift: reads Claude Code logs, only the new lines each time. Never writes or sends anything.
import Foundation

public actor LogReader {
    public private(set) var ledger = Ledger()
    private let root: URL
    private var offsets: [URL: Int] = [:]

    public init(root: URL) { self.root = root }

    /// Reads whatever was added since the last call. Files untouched since `modifiedSince` are skipped.
    @discardableResult
    public func refresh(modifiedSince: Date = .distantPast) throws -> Ledger {
        _ = try FileManager.default.contentsOfDirectory(atPath: root.path) // throws when the folder is missing or blocked
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys))

        while let file = files?.nextObject() as? URL {
            guard file.pathExtension == "jsonl", let info = try? file.resourceValues(forKeys: keys),
                  let size = info.fileSize, let modified = info.contentModificationDate, modified >= modifiedSince else { continue }
            var offset = offsets[file] ?? 0
            if size < offset { offset = 0 } // the file was replaced
            guard size > offset else { continue }
            offsets[file] = try read(file, from: offset)
        }
        return ledger
    }

    /// Returns where to continue next time. A last line without a newline is still being written, so it waits.
    private func read(_ file: URL, from start: Int) throws -> Int {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        let session = file.deletingPathExtension().lastPathComponent
        var lineStart = start
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            guard let base = bytes.baseAddress else { return }
            while lineStart < bytes.count, let newline = memchr(base + lineStart, 0x0A, bytes.count - lineStart) {
                let length = base.distance(to: newline) - lineStart
                if Self.markers.contains(where: { memmem(base + lineStart, length, $0, $0.count) != nil }) {
                    autoreleasepool { ledger.read(line: Data(bytes: base + lineStart, count: length), fallbackSession: session) }
                }
                lineStart += length + 1
            }
        }
        return lineStart
    }

    /// Replies, recorded totals, titles, compactions, and the rows that say when a prompt or tool result arrived. Everything else is skipped unparsed.
    private static let markers = [#""usage""#, #""cost-state""#, #""type":"user""#, #""ai-title""#, #""compact_boundary""#].map { Array($0.utf8) }
}
