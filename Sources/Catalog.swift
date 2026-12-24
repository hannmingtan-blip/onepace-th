import Foundation

/// Catalog from the official One Pace releases RSS: canonical MKV releases
/// (clean video, dual audio, soft subs) with Pixeldrain go-links.
@MainActor
final class Catalog: ObservableObject {
    @Published var arcs: [Arc] = []
    @Published var loading = false
    @Published var error: String?

    // Story order; arcs not listed append at the end alphabetically.
    static let arcOrder = [
        "Romance Dawn", "Orange Town", "Syrup Village", "Baratie", "Arlong Park",
        "Loguetown", "Reverse Mountain", "Whiskey Peak", "Little Garden",
        "Drum Island", "Alabasta", "Jaya", "Skypiea", "Long Ring Long Land",
        "Water Seven", "Enies Lobby", "Post-Enies Lobby", "Thriller Bark",
        "Sabaody Archipelago", "Amazon Lily", "Impel Down", "Marineford",
        "Post-War", "Return to Sabaody", "Fishman Island", "Punk Hazard",
        "Dressrosa", "Zou", "Whole Cake Island", "Reverie", "Wano", "Egghead",
    ]

    func load() async {
        guard arcs.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            var req = URLRequest(url: URL(string: "https://onepace.net/en/releases/rss.xml")!)
            req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            let xml = String(decoding: data, as: UTF8.self)
            arcs = Self.parse(xml)
        } catch {
            self.error = error.localizedDescription
        }
    }

    static func parse(_ xml: String) -> [Arc] {
        var byArc: [String: [Int: Episode]] = [:]
        let itemRegex = try! NSRegularExpression(pattern: "<item>(.*?)</item>",
                                                 options: [.dotMatchesLineSeparators])
        let titleRegex = try! NSRegularExpression(
            pattern: #"<title>\[One Pace\](?:\[[^\]]*\])?\s*(.+?)\s+(\d+)\s*\[1080p\]\[([0-9A-Fa-f]+)\]\.mkv</title>"#)
        let goRegex = try! NSRegularExpression(pattern: #"(https://onepace\.net/go/[^\s"<>]+)"#)
        let full = NSRange(xml.startIndex..., in: xml)
        for item in itemRegex.matches(in: xml, range: full) {
            guard let itemRange = Range(item.range(at: 1), in: xml) else { continue }
            let body = String(xml[itemRange])
            let bodyRange = NSRange(body.startIndex..., in: body)
            guard let t = titleRegex.firstMatch(in: body, range: bodyRange),
                  let g = goRegex.firstMatch(in: body, range: bodyRange),
                  let arcR = Range(t.range(at: 1), in: body),
                  let epR = Range(t.range(at: 2), in: body),
                  let crcR = Range(t.range(at: 3), in: body),
                  let goR = Range(g.range(at: 1), in: body),
                  let number = Int(body[epR]),
                  let goURL = URL(string: String(body[goR])
                    .replacingOccurrences(of: "&amp;", with: "&"))
            else { continue }
            let arc = String(body[arcR])
            byArc[arc, default: [:]][number] = Episode(
                arc: arc, number: number, crc32: String(body[crcR]), goURL: goURL)
        }
        return byArc.map { name, eps in
            Arc(name: name, episodes: eps.values.sorted { $0.number < $1.number })
        }.sorted {
            let a = arcOrder.firstIndex(of: $0.name) ?? Int.max
            let b = arcOrder.firstIndex(of: $1.name) ?? Int.max
            return a == b ? $0.name < $1.name : a < b
        }
    }

    /// Resolve go-link redirect to the Pixeldrain file API URL (MKV stream).
    static func resolveStream(_ ep: Episode) async throws -> URL {
        var req = URLRequest(url: ep.goURL)
        req.httpMethod = "HEAD"
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await URLSession.shared.data(for: req)
        // URLSession follows redirects; final URL is the Pixeldrain page.
        guard let final = response.url,
              let id = final.pathComponents.last, !id.isEmpty else {
            throw URLError(.badServerResponse)
        }
        return URL(string: "https://pixeldrain.net/api/file/\(id)")!
    }
}
