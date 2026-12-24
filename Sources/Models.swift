import Foundation

struct Episode: Identifiable, Hashable {
    let arc: String        // display name, e.g. "Post-War"
    let number: Int
    let crc32: String
    let goURL: URL         // onepace.net/go/... resolves to Pixeldrain MKV
    var id: String { "\(arcKey)|\(number)" }
    var arcKey: String {
        arc.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "",
                                               options: .regularExpression)
    }
    var title: String { "\(arc) \(String(format: "%02d", number))" }
}

struct Arc: Identifiable, Hashable {
    let name: String
    var episodes: [Episode]
    var id: String { name }
}

/// Bundled Thai subtitles as ASS files in Resources/thai/<arcKey>-<ep>.ass
enum ThaiSubs {
    static func hasThai(_ ep: Episode) -> Bool {
        let name = ep.id.replacingOccurrences(of: "|", with: "-")
        return Bundle.main.url(forResource: name, withExtension: "ass",
                               subdirectory: "thai") != nil
    }
}
