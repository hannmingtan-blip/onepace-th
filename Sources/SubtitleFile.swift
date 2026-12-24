import UIKit

/// Writes copies of the bundled ASS files in another size and colour.
enum SubtitleFile {
    static func styled(_ file: URL, color: String, scale: Double, look: String) -> URL {
        // ASS colours are &HAABBGGRR.
        let colors = ["yellow": "&H0000FFFF", "cyan": "&H00FFFF00",
                      "green": "&H0000FF00", "pink": "&H00FF00FF"]
        guard scale != 1 || colors[color] != nil,
              let text = try? String(contentsOf: file, encoding: .utf8) else { return file }
        let thai = Int(54 * scale), sign = Int(42 * scale)
        let lines = text.components(separatedBy: "\n").map { line -> String in
            if line.hasPrefix("Style: Thai,") {
                return line.replacingOccurrences(of: ",54,&H00FFFFFF", with: ",\(thai),\(colors[color] ?? "&H00FFFFFF")")
            }
            if line.hasPrefix("Style: Sign,") {
                return line.replacingOccurrences(of: ",42,", with: ",\(sign),")
            }
            guard line.hasPrefix("Dialogue:") else { return line }
            // Dialogue: Layer,Start,End,Style,Text
            var parts = line.split(separator: ",", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 5 else { return line }
            parts[4] = wrapped(parts[4], size: CGFloat(parts[3] == "Sign" ? sign : thai))
            return parts.joined(separator: ",")
        }
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(file.deletingPathExtension().lastPathComponent)-\(look).ass")
        do {
            try lines.joined(separator: "\n").write(to: copy, atomically: true, encoding: .utf8)
            return copy
        } catch { return file }
    }

    /// Thai has no spaces between words, so VLC would let big text run off the
    /// picture. Breaks lines between words instead, at a space if one is near.
    static func wrapped(_ text: String, size: CGFloat, width: CGFloat = 1780) -> String {
        let font = UIFont.boldSystemFont(ofSize: size * 0.85)
        func measure(_ s: Substring) -> CGFloat { (String(s) as NSString).size(withAttributes: [.font: font]).width }
        return text.components(separatedBy: "\\N").map { line -> String in
            var rest = line[...], out: [String] = []
            while measure(rest) > width {
                var cut = rest.startIndex, space = rest.startIndex
                line.enumerateSubstrings(in: rest.startIndex..., options: [.byWords, .substringNotRequired]) { _, word, _, stop in
                    if measure(rest[..<word.lowerBound]) > width { stop = true; return }
                    cut = word.lowerBound
                    if cut > rest.startIndex, line[line.index(before: cut)] == " " { space = cut }
                }
                if space > rest.startIndex, measure(rest[..<space]) > width * 0.4 { cut = space }
                guard cut > rest.startIndex else { break }
                out.append(rest[..<cut].trimmingCharacters(in: .whitespaces))
                rest = rest[cut...]
            }
            return (out + [String(rest)]).joined(separator: "\\N")
        }.joined(separator: "\\N")
    }
}
