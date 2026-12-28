import AVFoundation
import MediaPlayer
import SwiftUI
import VLCKit

/// Plays One Pace MKVs with VLC: Japanese audio, or the dub where the video has
/// one and the viewer chose it, and bundled Thai subtitles.
@MainActor
final class PlayerModel: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    enum SubtitleMode: String { case thai, english, off }
    enum Failure { case missing, connection }

    @Published private(set) var episode: Episode?
    @Published private(set) var started = false      // first picture is up
    @Published private(set) var buffering = false
    @Published private(set) var slow = false
    @Published private(set) var playing = false
    @Published private(set) var ended = false
    @Published private(set) var failure: Failure?
    @Published private(set) var elapsed = 0.0        // seconds
    @Published private(set) var duration = 0.0
    @Published private(set) var rate: Float = 1
    @Published private(set) var subtitles = SubtitleMode.thai
    @Published private(set) var shownSubtitle: SubtitleMode?   // nil until a track is on
    @Published private(set) var audioIndex = 0
    @Published private(set) var audioNames: [String] = []
    @Published private(set) var intro: Range<Double>?
    @Published private(set) var sleepMinutes = 0
    @Published var zoomed = false { didSet { player.videoFitMode = zoomed ? .larger : .smaller } }

    private let player = VLCMediaPlayer()
    private let drawable = PiPDrawable()
    private var startTask: Task<Void, Never>?
    private var setupTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var ignoreTimeUntil = Date.distantPast
    private var lastSaved = 0.0
    private var thaiFile: URL?
    private var thaiTask: Task<Void, Never>?
    private var thaiTrackID: String?
    private var otherTrackIDs: Set<String> = []      // tracks already seen
    private var thaiTrackIDs: [String: String] = [:] // one per look used so far
    private var restyle = false                      // the look changed while attaching
    /// Set by the view when the picture is as small as on an upright phone.
    private var inPiP = false { didSet { if inPiP != oldValue { applySubtitleStyle() } } }
    var smallPicture = false { didSet { if smallPicture != oldValue { applySubtitleStyle() } } }

    var isThaiAvailable: Bool { episode.map(ThaiSubs.hasThai) ?? false }
    var remaining: Double { max(0, duration - elapsed) }

    override init() {
        super.init()
        player.delegate = self
        drawable.player = player
        drawable.pipStateChanged = { [weak self] active in
            MainActor.assumeIsolated { self?.inPiP = active }
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        setUpRemote()
    }

    func attach(to view: UIView) {
        drawable.container = view
        player.drawable = drawable
    }

    // MARK: Playing

    func play(_ ep: Episode) {
        saveProgress()
        startTask?.cancel()
        setupTask?.cancel()
        thaiTask?.cancel()
        thaiTask = nil
        thaiTrackIDs = [:]
        restyle = false
        if player.media != nil { player.stop() }
        episode = ep
        started = false
        buffering = false
        slow = false
        ended = false
        failure = nil
        elapsed = 0
        duration = Double(ep.seconds)
        lastSaved = 0
        intro = nil
        audioNames = []
        thaiFile = nil
        thaiTrackID = nil
        shownSubtitle = nil
        startTask = Task {
            do {
                let stream = Downloads.shared.isDownloaded(ep)
                    ? Downloads.localURL(ep) : try await Catalog.resolveStream(ep)
                // The player may have been closed while resolving.
                guard !Task.isCancelled else { return }
                guard let media = VLCMedia(url: stream) else { throw URLError(.badURL) }
                media.addOptions([
                    "network-caching": 1500,
                    "http-reconnect": true,
                    "freetype-background-opacity": 0,
                ])
                player.media = media
                player.play()
                setUpTracks(ep)
            } catch {
                guard !Task.isCancelled else { return }
                failure = (error as? URLError)?.code == .fileDoesNotExist ? .missing : .connection
            }
        }
    }

    func retry() { if let episode { play(episode) } }

    func close() {
        saveProgress()
        startTask?.cancel()
        setupTask?.cancel()
        thaiTask?.cancel()
        sleepTask?.cancel()
        player.stop()
        let remote = MPRemoteCommandCenter.shared()
        for command in [remote.playCommand, remote.pauseCommand, remote.togglePlayPauseCommand,
                        remote.skipForwardCommand, remote.skipBackwardCommand] {
            command.removeTarget(nil)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func togglePlay() { playing ? player.pause() : player.play() }

    func skip(_ seconds: Double) { seek(to: elapsed + seconds) }

    func seek(to seconds: Double) {
        guard started else { return }
        let target = min(max(0, seconds), max(0, duration - 1))
        elapsed = target
        // VLC reports the old time for a moment after a seek.
        ignoreTimeUntil = Date().addingTimeInterval(0.7)
        player.time = VLCTime(int: Int32(target * 1000))
        updateNowPlaying()
    }

    func setRate(_ value: Float) {
        rate = value
        player.rate = value
        updateNowPlaying()
    }

    func startPiP() { drawable.pipController?.startPictureInPicture() }

    func setSleep(minutes: Int) {
        sleepTask?.cancel()
        sleepMinutes = minutes
        guard minutes > 0 else { return }
        sleepTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60_000_000_000)
            guard !Task.isCancelled else { return }
            player.pause()
            sleepMinutes = 0
        }
    }

    // MARK: Tracks

    /// Applies audio, subtitles and the resume point once this media really
    /// plays and has tracks, however long a slow connection takes.
    private func setUpTracks(_ ep: Episode) {
        setupTask = Task { [weak self] in
            var waited = 0.0
            while !Task.isCancelled {
                // Wait first: right after a switch the player can still
                // report the previous episode's tracks.
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard let self, !Task.isCancelled else { return }
                waited += 0.3
                if waited > 15 { self.slow = true }
                guard self.player.state == .playing, !self.player.audioTracks.isEmpty else { continue }
                let resume = Library.shared.fraction(ep)
                if resume > 0.02 && resume < 0.92 {
                    self.player.position = resume
                    self.elapsed = resume * self.duration
                    self.ignoreTimeUntil = Date().addingTimeInterval(0.7)
                }
                self.audioNames = self.player.audioTracks.enumerated().map(Self.audioName)
                // Many videos with only Japanese audio have it tagged as English.
                if self.audioNames.count == 1 {
                    let lang = UserDefaults.standard.string(forKey: "opth-lang") ?? "th"
                    self.audioNames = [tr("ญี่ปุ่น", "Japanese", lang)]
                }
                self.selectAudio(self.preferredAudio())
                self.player.rate = self.rate
                self.findIntro()
                self.thaiFile = ThaiSubs.url(ep)
                self.otherTrackIDs = Set(self.player.textTracks.map(\.trackId))
                self.applySubtitleStyle()
                self.setSubtitles(self.subtitles == .thai && self.thaiFile == nil ? .english : self.subtitles)
                self.started = true
                self.slow = false
                self.updateNowPlaying()
                return
            }
        }
    }

    private static func isJapanese(_ track: VLCMediaPlayer.Track) -> Bool {
        ["jpn", "ja", "japanese"].contains((track.language ?? "").lowercased())
            || track.trackName.lowercased().contains("japanese")
    }

    private static func isEnglish(_ track: VLCMediaPlayer.Track) -> Bool {
        ["eng", "en", "english"].contains((track.language ?? "").lowercased())
            || track.trackName.lowercased().contains("english")
    }

    private static func audioName(_ index: Int, _ track: VLCMediaPlayer.Track) -> String {
        let lang = UserDefaults.standard.string(forKey: "opth-lang") ?? "th"
        if isJapanese(track) { return tr("ญี่ปุ่น", "Japanese", lang) }
        if isEnglish(track) { return tr("อังกฤษ", "English", lang) }
        return track.trackName.isEmpty ? "\(tr("เสียง", "Audio", lang)) \(index + 1)" : track.trackName
    }

    /// The language chosen last, else Japanese: not every video has a dub.
    private func preferredAudio() -> Int {
        let tracks = player.audioTracks
        if tracks.count > 1, let wanted = UserDefaults.standard.string(forKey: "opth-audio"),
           let match = tracks.firstIndex(where: { Self.audioKey($0) == wanted }) {
            return match
        }
        return tracks.firstIndex(where: Self.isJapanese) ?? 0
    }

    private static func audioKey(_ track: VLCMediaPlayer.Track) -> String {
        isJapanese(track) ? "jpn" : isEnglish(track) ? "eng" : (track.language ?? "").lowercased()
    }

    /// The viewer's own choice, kept for the next episodes. A video with one
    /// track offers no choice, and its language tag is often wrong.
    func chooseAudio(_ index: Int) {
        selectAudio(index)
        let tracks = player.audioTracks
        guard tracks.count > 1, tracks.indices.contains(index) else { return }
        UserDefaults.standard.set(Self.audioKey(tracks[index]), forKey: "opth-audio")
    }

    func selectAudio(_ index: Int) {
        let tracks = player.audioTracks
        guard tracks.indices.contains(index) else { return }
        tracks[index].isSelectedExclusively = true
        audioIndex = index
    }

    func setSubtitles(_ mode: SubtitleMode) {
        subtitles = mode
        let tracks = player.textTracks
        switch mode {
        case .off:
            player.deselectAllTextTracks()
        case .thai:
            // Until the file has become a track, show nothing rather than
            // whichever language the video would pick by itself.
            if let thai = tracks.first(where: { $0.trackId == thaiTrackID }) {
                thai.isSelectedExclusively = true
            } else {
                player.deselectAllTextTracks()
            }
        case .english:
            let embedded = tracks.filter { !thaiTrackIDs.values.contains($0.trackId) }
            let english = embedded.first {
                ["eng", "en", "english"].contains(($0.language ?? "").lowercased())
                    || $0.trackName.lowercased().contains("english")
            }
            (english ?? embedded.first)?.isSelectedExclusively = true
        }
        shownSubtitle = mode == .thai && thaiTrackID == nil ? nil : mode
    }

    /// Shows the bundled file in the chosen size and colour. Both are part of
    /// the ASS file, so each new look is attached once as its own track.
    func applySubtitleStyle() {
        guard let thaiFile else { return }
        guard thaiTask == nil else { restyle = true; return }
        let defaults = UserDefaults.standard
        let size = defaults.double(forKey: "opth-sub-size")
        // Upright phones and picture in picture show a small picture, so its
        // text must grow.
        let scale = (size > 0 ? size : 1) * (inPiP ? 2 : smallPicture ? 1.5 : 1)
        let color = defaults.string(forKey: "opth-sub-color") ?? "white"
        let look = "\(color)-\(Int(scale * 100))"
        if let known = thaiTrackIDs[look] {
            thaiTrackID = known
            setSubtitles(subtitles)
            return
        }
        let file = SubtitleFile.styled(thaiFile, color: color, scale: scale, look: look)
        _ = player.addPlaybackSlave(file, type: .subtitle, enforce: subtitles == .thai)
        waitForThaiTrack(look)
    }

    /// An added subtitle file becomes a track after a moment, longer on a slow
    /// connection, and not always as the last one: find it by its new ID.
    private func waitForThaiTrack(_ look: String) {
        thaiTask = Task { [weak self] in
            for _ in 0..<300 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self, !Task.isCancelled else { return }
                let tracks = self.player.textTracks
                let new = tracks.first {
                    // The video's own subtitles all name their language.
                    !self.otherTrackIDs.contains($0.trackId)
                        && ["", "th", "tha", "thai", "und"].contains(($0.language ?? "").lowercased())
                }
                self.otherTrackIDs.formUnion(tracks.map(\.trackId))
                guard let new else { continue }
                self.thaiTrackID = new.trackId
                self.thaiTrackIDs[look] = new.trackId
                self.finishThaiTask()
                return
            }
            guard let self, !Task.isCancelled else { return }
            if self.thaiTrackID == nil, self.subtitles == .thai { self.setSubtitles(.english) }
            self.restyle = false
            self.thaiTask = nil
        }
    }

    private func finishThaiTask() {
        thaiTask = nil
        setSubtitles(subtitles)
        if restyle {
            restyle = false
            applySubtitleStyle()
        }
    }

    /// The opening: a chapter named so, or a 60–130 s one near the start.
    private func findIntro() {
        for chapter in player.chapterDescriptions(ofTitle: 0) {
            let name = (chapter.name ?? "").lowercased()
            let start = Double(chapter.timeOffset.intValue) / 1000
            let length = Double(chapter.durationTime.intValue) / 1000
            let named = name.contains("opening") || name == "op" || name.contains("intro")
            if length > 5, named || (start < 180 && (60...130).contains(length)) {
                intro = start..<(start + length)
                return
            }
        }
    }

    // MARK: Progress and lock screen

    private func saveProgress() {
        guard let episode, started, duration > 0 else { return }
        Library.shared.save(episode, fraction: ended ? 1 : elapsed / duration)
        lastSaved = elapsed
    }

    private func setUpRemote() {
        let remote = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (PlayerModel) -> Void) {
            command.addTarget { [weak self] _ in
                Task { @MainActor in if let self { action(self) } }
                return .success
            }
        }
        on(remote.playCommand) { $0.player.play() }
        on(remote.pauseCommand) { $0.player.pause() }
        on(remote.togglePlayPauseCommand) { $0.togglePlay() }
        remote.skipForwardCommand.preferredIntervals = [10]
        remote.skipBackwardCommand.preferredIntervals = [10]
        on(remote.skipForwardCommand) { $0.skip(10) }
        on(remote.skipBackwardCommand) { $0.skip(-10) }
    }

    private func updateNowPlaying() {
        guard let episode else { return }
        let lang = UserDefaults.standard.string(forKey: "opth-lang") ?? "th"
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: episode.title(lang),
            MPMediaItemPropertyArtist: "\(episode.arcName(lang)) · \(episode.label(lang))",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? Double(rate) : 0,
        ]
    }

    // MARK: VLC callbacks

    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        Task { @MainActor in
            playing = newState == .playing
            UIApplication.shared.isIdleTimerDisabled = playing
            if newState == .paused { saveProgress() }
            if newState == .stopped, started, duration > 0, remaining < 15 {
                ended = true
                saveProgress()
            }
            if newState == .error {
                failure = .connection
                setupTask?.cancel()
            }
            updateNowPlaying()
            drawable.pipController?.invalidatePlaybackState()
        }
    }

    nonisolated func mediaPlayerBufferingChanged(_ progress: Float) {
        Task { @MainActor in buffering = progress < 1 }
    }

    nonisolated func mediaPlayerLengthChanged(_ length: Int64) {
        Task { @MainActor in
            if length > 0 { duration = Double(length) / 1000 }
            drawable.pipController?.invalidatePlaybackState()
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor in
            guard started, Date() > ignoreTimeUntil else { return }
            elapsed = Double(player.time.intValue) / 1000
            buffering = false
            if abs(elapsed - lastSaved) > 5 { saveProgress() }
        }
    }
}
