import Foundation

struct LyricLine {
    let time: TimeInterval?
    let text: String
}

struct LyricsResult {
    let lines: [LyricLine]
    let isSynced: Bool
    let source: String
}

enum LyricsParser {
    private static let timestampPattern = #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#
    private static let metaPattern = #"^\[(ar|ti|al|by|offset|length|re|ve):.*\]$"#

    static func parse(_ raw: String, source: String) -> LyricsResult {
        let rawLines = raw.components(separatedBy: .newlines)
        var syncedLines: [LyricLine] = []
        var plainLines: [LyricLine] = []
        var offsetSeconds: TimeInterval = 0

        let tsRegex = try? NSRegularExpression(pattern: timestampPattern, options: [])
        let metaRegex = try? NSRegularExpression(pattern: metaPattern, options: [.caseInsensitive])

        for line in rawLines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                plainLines.append(LyricLine(time: nil, text: ""))
                continue
            }

            let fullRange = NSRange(location: 0, length: (trimmed as NSString).length)
            if let metaRegex = metaRegex, metaRegex.firstMatch(in: trimmed, options: [], range: fullRange) != nil {
                if trimmed.lowercased().hasPrefix("[offset:") {
                    let inner = trimmed.dropFirst(8).dropLast()
                    if let ms = Double(inner.trimmingCharacters(in: .whitespaces)) {
                        offsetSeconds = ms / 1000.0
                    }
                }
                continue
            }

            if let tsRegex = tsRegex {
                let matches = tsRegex.matches(in: trimmed, options: [], range: fullRange)
                if !matches.isEmpty {
                    let ns = trimmed as NSString
                    var text = trimmed
                    for match in matches.reversed() {
                        text = (text as NSString).replacingCharacters(in: match.range, with: "")
                    }
                    let cleanText = text.trimmingCharacters(in: .whitespaces)
                    for match in matches {
                        let minStr = ns.substring(with: match.range(at: 1))
                        let secStr = ns.substring(with: match.range(at: 2))
                        var subSec: Double = 0
                        if match.range(at: 3).location != NSNotFound {
                            let fracStr = ns.substring(with: match.range(at: 3))
                            if let fracVal = Double(fracStr) {
                                subSec = fracStr.count == 3 ? (fracVal / 1000.0) : (fracStr.count == 2 ? fracVal / 100.0 : fracVal / 10.0)
                            }
                        }
                        if let mins = Double(minStr), let secs = Double(secStr) {
                            let t = max(0, mins * 60.0 + secs + subSec - offsetSeconds)
                            syncedLines.append(LyricLine(time: t, text: cleanText.isEmpty ? "♪" : cleanText))
                        }
                    }
                    continue
                }
            }

            plainLines.append(LyricLine(time: nil, text: trimmed))
        }

        if !syncedLines.isEmpty {
            syncedLines.sort { ($0.time ?? 0) < ($1.time ?? 0) }
            return LyricsResult(lines: syncedLines, isSynced: true, source: source)
        }

        return LyricsResult(lines: plainLines, isSynced: false, source: source)
    }
}
