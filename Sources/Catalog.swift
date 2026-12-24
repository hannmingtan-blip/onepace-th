import Foundation

/// Full catalog from ladyisatis/one-pace-metadata (all arcs/episodes,
/// story order by part, Egghead last). Each episode's canonical MKV
/// resolves via onepace.net/go/<slug>-<ep>?crc32=<CRC> → Pixeldrain.
@MainActor
final class Catalog: ObservableObject {
    @Published var arcs: [Arc] = []
    @Published var loading = false
    @Published var error: String?

    private struct Root: Decodable { let en: [MetaArc] }
    private struct MetaArc: Decodable {
        let part: Int
        let title: String
        let episodes: [MetaEpisode]
    }
    private struct MetaEpisode: Decodable {
        let episode: String
        let standard: String
    }

    func load() async {
        guard arcs.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let url = URL(string: "https://raw.githubusercontent.com/ladyisatis/one-pace-metadata/refs/heads/v2/metadata/arcs.json")!
            let (data, _) = try await URLSession.shared.data(from: url)
            let root = try JSONDecoder().decode(Root.self, from: data)
            arcs = root.en
                .sorted { $0.part < $1.part }
                .compactMap { meta in
                    let episodes = meta.episodes.compactMap { ep -> Episode? in
                        guard !ep.standard.isEmpty,
                              let number = Int(ep.episode) else { return nil }
                        let slug = Self.slug(meta.title)
                        let go = URL(string: "https://onepace.net/go/\(slug)-\(ep.episode)?crc32=\(ep.standard)")!
                        return Episode(arc: meta.title, number: number,
                                       crc32: ep.standard, goURL: go)
                    }
                    return episodes.isEmpty ? nil
                        : Arc(name: meta.title, episodes: episodes)
                }
        } catch {
            self.error = error.localizedDescription
        }
    }

    static func slug(_ title: String) -> String {
        title.lowercased()
            .replacingOccurrences(of: "'", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }

    /// Resolve go-link redirect to the Pixeldrain file API URL (MKV stream).
    static func resolveStream(_ ep: Episode) async throws -> URL {
        var req = URLRequest(url: ep.goURL)
        req.httpMethod = "HEAD"
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let final = response.url,
              let id = final.pathComponents.last, !id.isEmpty else {
            throw URLError(.badServerResponse)
        }
        return URL(string: "https://pixeldrain.net/api/file/\(id)")!
    }
}
