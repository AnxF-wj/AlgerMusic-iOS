import Foundation

enum LyricsParser {

    static func parse(_ lrc: String, translation: String? = nil) -> LyricResult {
        var result = LyricResult(raw: lrc)
        let lines = parseLines(lrc)
        result.lines = lines
        if let t = translation, !t.isEmpty {
            for item in parseLines(t) {
                result.translation[item.time] = item.text
            }
        }
        return result
    }

    static func parseLines(_ text: String) -> [LyricLine] {
        var items: [LyricLine] = []
        let rawLines = text.components(separatedBy: CharacterSet.newlines)
        let pattern = "\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }

        for raw in rawLines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let ns = line as NSString
            let matches = regex.matches(in: line, options: [], range: NSRange(location: 0, length: ns.length))
            if matches.isEmpty { continue }

            var contentRange = NSRange(location: 0, length: 0)
            if let last = matches.last {
                let end = last.range.location + last.range.length
                contentRange = NSRange(location: end, length: max(0, ns.length - end))
            }
            let content = ns.substring(with: contentRange).trimmingCharacters(in: .whitespaces)
            if content.isEmpty { continue }

            for m in matches {
                let minute = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let second = Double(ns.substring(with: m.range(at: 2))) ?? 0
                var ms = 0.0
                if m.range(at: 3).location != NSNotFound {
                    let fracRaw = ns.substring(with: m.range(at: 3))
                    if let v = Double(fracRaw) {
                        if fracRaw.count == 1 {
                            ms = v * 100
                        } else if fracRaw.count == 2 {
                            ms = v * 10
                        } else {
                            ms = v
                        }
                    }
                }
                let time = minute * 60 + second + ms / 1000
                items.append(LyricLine(time: time, text: content))
            }
        }

        items.sort { $0.time < $1.time }
        var merged: [LyricLine] = []
        for item in items {
            if let last = merged.last, abs(last.time - item.time) < 0.02, last.text == item.text { continue }
            merged.append(item)
        }
        return merged
    }

    static func currentIndex(lines: [LyricLine], time: Double) -> Int {
        guard !lines.isEmpty else { return -1 }
        var lo = 0
        var hi = lines.count - 1
        var ans = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= time + 0.15 {
                ans = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return ans
    }
}
