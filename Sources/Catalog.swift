import Foundation

/// The catalog ships with the app (tools/build_catalog.py), so it opens at
/// once and works offline.
@MainActor
final class Catalog: ObservableObject {
    let arcs: [Arc]
    let episodes: [Episode]

    private struct BundledArc: Decodable {
        let part: Int
        let name, nameTH, saga, about, aboutTH: String
        let episodes: [BundledEpisode]
    }
    private struct BundledEpisode: Decodable {
        let number, seconds: Int
        let code, crc, file, title, titleTH: String
    }

    init() {
        var bundled: [BundledArc] = []
        if let url = Bundle.main.url(forResource: "catalog", withExtension: "json"),
           let data = try? Data(contentsOf: url) {
            bundled = (try? JSONDecoder().decode([BundledArc].self, from: data)) ?? []
        }
        arcs = bundled.map { arc in
            Arc(part: arc.part, name: arc.name, nameTH: arc.nameTH, saga: arc.saga,
                about: arc.about, aboutTH: arc.aboutTH,
                episodes: arc.episodes.map { ep in
                    Episode(arc: arc.name, arcTH: arc.nameTH, number: ep.number,
                            code: ep.code, crc32: ep.crc, fileID: ep.file,
                            seconds: ep.seconds, titleEN: ep.title, titleTH: ep.titleTH)
                })
        }
        // Specials sit outside the story, so nothing "continues" into them.
        episodes = arcs.filter { $0.part > 0 }.flatMap(\.episodes)
    }

    func arc(of ep: Episode) -> Arc? { arcs.first { $0.name == ep.arc } }

    func episode(id: String) -> Episode? {
        arcs.lazy.flatMap(\.episodes).first { $0.id == id }
    }

    /// The episode and everything after it, across arcs.
    func queue(from ep: Episode) -> [Episode] {
        guard let i = episodes.firstIndex(of: ep) else { return [ep] }
        return Array(episodes[i...])
    }

    var sagas: [(name: String, arcs: [Arc])] {
        var order: [String] = []
        for arc in arcs where arc.part > 0 && !order.contains(arc.saga) { order.append(arc.saga) }
        order.append("Specials")
        return order.map { saga in (saga, arcs.filter { $0.saga == saga }) }
            .filter { !$0.arcs.isEmpty }
    }

    static func sagaTitle(_ saga: String, _ lang: String) -> String {
        guard lang == "th" else { return saga }
        return ["East Blue": "อีสต์บลู", "Arabasta": "อลาบัสต้า", "Skypiea": "เกาะแห่งท้องฟ้า",
                "Water Seven": "วอเตอร์เซเว่น", "Thriller Bark": "ทริลเลอร์บาร์ค",
                "Summit War": "สงครามมหายุทธ", "Fishman Island": "เกาะมนุษย์เงือก",
                "Dressrosa": "เดรสโรซ่า", "Four Emperors": "สี่จักรพรรดิ",
                "Final Saga": "บทสุดท้าย", "Specials": "ตอนพิเศษ"][saga] ?? saga
    }

    /// Video URL. Uses the known file while it exists, else asks onepace.net.
    static func resolveStream(_ ep: Episode) async throws -> URL {
        if !ep.fileID.isEmpty {
            let known = fileURL(ep.fileID)
            var check = URLRequest(url: known, timeoutInterval: 15)
            check.httpMethod = "HEAD"
            let (_, response) = try await URLSession.shared.data(for: check)
            if (response as? HTTPURLResponse).map({ $0.statusCode < 400 }) == true { return known }
        }
        guard let link = ep.linkURL else { throw URLError(.badURL) }
        var request = URLRequest(url: link, timeoutInterval: 15)
        request.httpMethod = "HEAD"
        let (_, response) = try await URLSession.shared.data(
            for: request, delegate: StopAtPixeldrain())
        guard let http = response as? HTTPURLResponse, http.statusCode < 400,
              let target = http.value(forHTTPHeaderField: "Location").flatMap({ URL(string: $0) }),
              target.host?.contains("pixeldrain") == true,
              let id = target.pathComponents.last, id.count > 1 else {
            throw URLError(.fileDoesNotExist)
        }
        return fileURL(id)
    }

    private static func fileURL(_ id: String) -> URL {
        URL(string: "https://pixeldrain.net/api/file/\(id)")!
    }
}

/// Follows redirects until one points at Pixeldrain, then stops there.
private final class StopAtPixeldrain: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let stop = request.url?.host?.contains("pixeldrain") == true
        completionHandler(stop ? nil : request)
    }
}
