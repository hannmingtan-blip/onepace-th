import Foundation

/// Watch progress. Keys match earlier builds, so nobody loses their place.
@MainActor
final class Library: ObservableObject {
    static let shared = Library()

    @Published private(set) var progress: [String: Double]
    @Published private(set) var lastID: String?
    private let defaults = UserDefaults.standard

    private init() {
        progress = defaults.dictionary(forKey: "opth-progress") as? [String: Double] ?? [:]
        lastID = defaults.string(forKey: "opth-last")
    }

    func fraction(_ ep: Episode) -> Double { progress[ep.id] ?? 0 }
    func isWatched(_ ep: Episode) -> Bool { fraction(ep) > 0.92 }
    func isStarted(_ ep: Episode) -> Bool { fraction(ep) > 0.01 && !isWatched(ep) }

    func save(_ ep: Episode, fraction: Double) {
        guard fraction > 0.01 else { return }
        progress[ep.id] = fraction
        lastID = ep.id
        store()
    }

    func setWatched(_ episodes: [Episode], _ watched: Bool) {
        for ep in episodes { progress[ep.id] = watched ? 1 : nil }
        if watched, let last = episodes.last { lastID = last.id }
        store()
    }

    /// What to play next: the episode in progress, else the one after it.
    func upNext(in catalog: Catalog) -> Episode? {
        guard let lastID, let last = catalog.episode(id: lastID) else { return nil }
        guard isWatched(last) else { return last }
        return catalog.queue(from: last).dropFirst().first { !isWatched($0) }
    }

    func nextEpisode(of arc: Arc) -> Episode? {
        arc.episodes.first(where: isStarted)
            ?? arc.episodes.first { !isWatched($0) }
            ?? arc.episodes.first
    }

    private func store() {
        defaults.set(progress, forKey: "opth-progress")
        defaults.set(lastID, forKey: "opth-last")
    }
}

/// Offline episodes in Documents/<arcKey>-<ep>.mkv
@MainActor
final class Downloads: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = Downloads()

    @Published private(set) var active: [String: Double] = [:]
    @Published private(set) var failed: Set<String> = []
    @Published private(set) var saved: Set<String> = []
    private var tasks: [String: URLSessionDownloadTask] = [:]
    /// Set by the app delegate when iOS wakes the app for finished downloads.
    var backgroundDone: (() -> Void)?
    // Keeps downloading while the phone is locked or another app is open.
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: "app.onepaceth.downloads")
        config.sessionSendsLaunchEvents = true
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    private override init() {
        super.init()
        refresh()
        // Pick up downloads that were running when the app was closed.
        session.getAllTasks { [weak self] running in
            Task { @MainActor in
                guard let self else { return }
                for case let task as URLSessionDownloadTask in running where task.state == .running {
                    guard let name = task.taskDescription else { continue }
                    self.tasks[name] = task
                    self.active[name] = task.progress.fractionCompleted
                }
            }
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            backgroundDone?()
            backgroundDone = nil
        }
    }

    nonisolated static func localURL(_ ep: Episode) -> URL { localURL(name: ep.fileName) }
    nonisolated private static func localURL(name: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name + ".mkv")
    }

    func isDownloaded(_ ep: Episode) -> Bool { saved.contains(ep.fileName) }

    func size(_ ep: Episode) -> Int64 {
        let path = Self.localURL(ep).path
        return (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
    }

    func download(_ ep: Episode) {
        let name = ep.fileName
        guard active[name] == nil, !isDownloaded(ep) else { return }
        active[name] = 0
        failed.remove(name)
        Task {
            do {
                let url = try await Catalog.resolveStream(ep)
                guard active[name] != nil else { return }  // cancelled meanwhile
                let task = session.downloadTask(with: url)
                task.taskDescription = name
                tasks[name] = task
                task.resume()
            } catch { finish(name, failed: true) }
        }
    }

    func cancel(_ ep: Episode) {
        tasks[ep.fileName]?.cancel()
        finish(ep.fileName, failed: false)
    }

    func delete(_ ep: Episode) {
        try? FileManager.default.removeItem(at: Self.localURL(ep))
        refresh()
    }

    private func finish(_ name: String, failed didFail: Bool) {
        active[name] = nil
        tasks[name] = nil
        if didFail { failed.insert(name) }
        refresh()
    }

    private func refresh() {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        saved = Set(files.filter { file in
            // Early builds could save a small error page as a video.
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return file.pathExtension == "mkv" && size > 1_000_000
        }.map { $0.deletingPathExtension().lastPathComponent })
    }

    // The session's delegate queue is the main queue.
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                                totalBytesExpectedToWrite: Int64) {
        guard let name = downloadTask.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        MainActor.assumeIsolated {
            if fraction - (active[name] ?? 0) > 0.005 { active[name] = fraction }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        // The temporary file is deleted as soon as this returns.
        guard let name = downloadTask.taskDescription else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        var target = Self.localURL(name: name)
        var moved = false
        if (200..<300).contains(status) {
            try? FileManager.default.removeItem(at: target)
            moved = (try? FileManager.default.moveItem(at: location, to: target)) != nil
            // Re-downloadable video must not fill the iCloud backup.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? target.setResourceValues(values)
        }
        let ok = moved
        MainActor.assumeIsolated { finish(name, failed: !ok) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                didCompleteWithError error: Error?) {
        guard let error, (error as? URLError)?.code != .cancelled,
              let name = task.taskDescription else { return }
        MainActor.assumeIsolated { finish(name, failed: true) }
    }
}
