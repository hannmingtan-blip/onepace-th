import Foundation

struct Episode: Identifiable, Hashable {
    let arc: String        // English name, also the key for progress and files
    let arcTH: String
    let number: Int
    let code: String       // as One Pace writes it, e.g. "03"
    let crc32: String
    let fileID: String     // Pixeldrain file, empty when only the link is known
    let seconds: Int
    let titleEN: String
    let titleTH: String

    var id: String { "\(arcKey)|\(number)" }
    var fileName: String { "\(arcKey)-\(number)" }
    var arcKey: String {
        arc.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "",
                                              options: .regularExpression)
    }
    var minutes: Int { max(1, seconds / 60) }

    func title(_ lang: String) -> String {
        let title = lang == "th" && !titleTH.isEmpty ? titleTH : titleEN
        return title.isEmpty ? label(lang) : title
    }
    func label(_ lang: String) -> String {
        "\(tr("ตอนที่", "Episode", lang)) \(number)"
    }
    func arcName(_ lang: String) -> String { lang == "th" ? arcTH : arc }

    var thumbnailURL: URL? {
        fileID.isEmpty ? nil : URL(string: "https://pixeldrain.net/api/file/\(fileID)/thumbnail")
    }
    /// onepace.net link that redirects to the current Pixeldrain file.
    var linkURL: URL? {
        let slug = arc.lowercased()
            .replacingOccurrences(of: "'", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        return URL(string: "https://onepace.net/go/\(slug)-\(code)?crc32=\(crc32)")
    }
}

struct Arc: Identifiable, Hashable {
    let part: Int
    let name: String
    let nameTH: String
    let saga: String
    let about: String
    let aboutTH: String
    let episodes: [Episode]

    var id: Int { part }
    func title(_ lang: String) -> String { lang == "th" ? nameTH : name }
    func description(_ lang: String) -> String { lang == "th" ? aboutTH : about }

    /// These short arcs have no poster of their own.
    var hasPoster: Bool { ![7, 11, 25].contains(part) }
    func posterURL(width: Int) -> URL? {
        guard hasPoster else { return nil }
        let raw = "raw.githubusercontent.com/ladyisatis/OnePaceOrganizer/main/posters/\(part)/poster.png"
        return URL(string: "https://images.weserv.nl/?url=\(raw)&w=\(width)&output=jpg&q=85")
    }
}

/// Bundled Thai subtitles: Resources/thai/<arcKey>-<ep>.ass
enum ThaiSubs {
    static func url(_ ep: Episode) -> URL? {
        Bundle.main.url(forResource: ep.fileName, withExtension: "ass")
    }
    static func hasThai(_ ep: Episode) -> Bool { url(ep) != nil }
}

/// UI language: "th" or "en" (UserDefaults "opth-lang").
func tr(_ th: String, _ en: String, _ lang: String) -> String {
    lang == "en" ? en : th
}
