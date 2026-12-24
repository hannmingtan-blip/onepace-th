import Foundation

/// Watch progress, resume, watched state, continue-watching.
enum Library {
    private static let progressKey = "opth-progress"
    private static let lastKey = "opth-last"

    static var progress: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: progressKey) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: progressKey) }
    }

    static func save(_ ep: Episode, fraction: Double) {
        guard fraction > 0.01 else { return }
        var all = progress
        all[ep.id] = fraction
        progress = all
        UserDefaults.standard.set(ep.id, forKey: lastKey)
        UserDefaults.standard.set(ep.arc, forKey: lastKey + "-arc")
        UserDefaults.standard.set(ep.number, forKey: lastKey + "-num")
    }

    static func fraction(_ ep: Episode) -> Double { progress[ep.id] ?? 0 }
    static func isWatched(_ ep: Episode) -> Bool { fraction(ep) > 0.9 }

    static var lastEpisodeId: String? {
        UserDefaults.standard.string(forKey: lastKey)
    }
}

/// Offline downloads to Documents/<arcKey>-<ep>.mkv
@MainActor
final class Downloads: ObservableObject {
    static let shared = Downloads()
    @Published var active: [String: Double] = [:]

    static func localURL(_ ep: Episode) -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory,
                                            in: .userDomainMask)[0]
        return docs.appendingPathComponent(
            ep.id.replacingOccurrences(of: "|", with: "-") + ".mkv")
    }

    static func isDownloaded(_ ep: Episode) -> Bool {
        let path = localURL(ep).path
        let size = (try? FileManager.default.attributesOfItem(
            atPath: path)[.size] as? Int) ?? 0
        return size > 1_000_000
    }

    func download(_ ep: Episode) {
        guard active[ep.id] == nil, !Self.isDownloaded(ep) else { return }
        active[ep.id] = 0
        Task {
            do {
                let stream = try await Catalog.resolveStream(ep)
                let (temp, response) = try await URLSession.shared.download(from: stream)
                if let http = response as? HTTPURLResponse,
                   http.statusCode >= 400 {
                    throw URLError(.badServerResponse)
                }
                let size = (try? FileManager.default.attributesOfItem(
                    atPath: temp.path)[.size] as? Int) ?? 0
                guard size > 1_000_000 else { throw URLError(.zeroByteResource) }
                try FileManager.default.moveItem(at: temp, to: Self.localURL(ep))
            } catch {
                print("Download failed for \(ep.id): \(error)")
            }
            active[ep.id] = nil
            objectWillChange.send()
        }
    }

    func delete(_ ep: Episode) {
        try? FileManager.default.removeItem(at: Self.localURL(ep))
        objectWillChange.send()
    }
}

/// UI language: "th" or "en" (UserDefaults "opth-lang").
func tr(_ th: String, _ en: String, _ lang: String) -> String {
    lang == "en" ? en : th
}
