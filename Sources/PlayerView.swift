import SwiftUI
import VLCKit
import AVFoundation

/// Clean-source playback: canonical MKV streamed from Pixeldrain,
/// Japanese audio, bundled Thai ASS as external subtitle slave.
struct PlayerView: View {
    let queue: [Episode]
    @State private var idx = 0
    var episode: Episode { queue[min(idx, queue.count - 1)] }
    var hasNext: Bool { idx + 1 < queue.count }
    @StateObject private var model = PlayerModel()
    @Environment(\.dismiss) private var dismiss
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var showRemaining = true
    @State private var scrubbing = false
    @State private var scrubPosition: Double = 0
    @State private var showSubSettings = false
    @AppStorage("opth-sub-size") private var subSize: Double = 1.0
    @AppStorage("opth-sub-color") private var subColor: String = "white"

    private let glass = Color(red: 28/255, green: 28/255, blue: 30/255).opacity(0.72)
    private let hairline = Color.white.opacity(0.14)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCVideoView(model: model)
                .ignoresSafeArea()
            // Transparent tap layer above VLC's view (which swallows
            // touches), below the controls. Double-tap sides = ±10s.
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.jump(-10); pokeControls() }
                    .onTapGesture { toggleControls() }
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.jump(10); pokeControls() }
                    .onTapGesture { toggleControls() }
            }
            .ignoresSafeArea()

            if model.loading {
                VStack(spacing: 10) {
                    ProgressView().tint(.white).scaleEffect(1.4)
                    Text(model.status).font(.footnote).foregroundStyle(.white.opacity(0.7))
                }
            }
            if let error = model.error {
                VStack(spacing: 12) {
                    Text("เล่นไม่ได้ Playback failed").font(.headline)
                    Text(error).font(.footnote).opacity(0.7)
                    Button("ลองอีกครั้ง Retry") { model.start(episode) }
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(glass, in: Capsule())
                        .overlay(Capsule().stroke(hairline, lineWidth: 1))
                }
                .foregroundStyle(.white)
                .padding()
            }

            if showControls {
                VStack {
                    // Top bar: floating glass clusters
                    HStack(alignment: .top) {
                        HStack(spacing: 10) {
                            Button { dismiss() } label: {
                                Image(systemName: "chevron.left")
                                    .font(.headline)
                                    .frame(width: 36, height: 36)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(episode.title).font(.subheadline.bold())
                                Text("One Pace TH · ซับไทย").font(.caption2).opacity(0.7)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .glassCapsule()

                        Spacer()

                        HStack(spacing: 4) {
                            Menu {
                                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { rate in
                                    Button("\(rate, specifier: "%g")×") { model.setRate(Float(rate)) }
                                }
                            } label: {
                                Text("\(model.rate, specifier: "%g")×")
                                    .font(.subheadline.bold())
                                    .frame(width: 52, height: 36)
                            }
                            Button { model.startPiP() } label: {
                                Image(systemName: "pip.enter")
                                    .font(.headline)
                                    .frame(width: 44, height: 36)
                            }
                            Menu {
                                Button("ซับไทย Thai") { model.setSubtitleMode("thai") }
                                Button("English subs") { model.setSubtitleMode("english") }
                                Button("ไทย + English") { model.setSubtitleMode("both") }
                                Button("ปิดซับ Off") { model.setSubtitleMode("off") }
                                Divider()
                                Button("ขนาดและสีซับ Subtitle style…") { showSubSettings = true }
                            } label: {
                                Image(systemName: "captions.bubble")
                                    .font(.headline)
                                    .frame(width: 44, height: 36)
                            }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 8)
                        .glassCapsule()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                    Spacer()

                    // Centre transport
                    HStack(spacing: 40) {
                        transportButton("gobackward.10", size: 32, diameter: 64) {
                            model.jump(-10); pokeControls()
                        }
                        transportButton(model.playing ? "pause.fill" : "play.fill",
                                        size: 38, diameter: 84) {
                            model.togglePlay(); pokeControls()
                        }
                        transportButton("goforward.10", size: 32, diameter: 64) {
                            model.jump(10); pokeControls()
                        }
                    }
                    .foregroundStyle(.white)

                    Spacer()

                    HStack {
                        Spacer()
                        if model.position < 0.15 {
                            Button {
                                model.skipIntro(); pokeControls()
                            } label: {
                                Text("ข้ามอินโทร Skip intro")
                                    .font(.subheadline.bold())
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .glassCapsule()
                            }
                        }
                        if hasNext {
                            Button {
                                idx += 1
                                model.playNext(episode)
                                pokeControls()
                            } label: {
                                HStack(spacing: 6) {
                                    Text("ตอนต่อไป Next")
                                        .font(.subheadline.bold())
                                    Image(systemName: "forward.end.fill")
                                }
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .glassCapsule()
                            }
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)

                    // Bottom floating pill: scrubber
                    HStack(spacing: 12) {
                        Text(model.timeText)
                            .font(.caption.monospacedDigit())
                            .frame(width: 52, alignment: .trailing)
                        scrubTrack
                        Button { showRemaining.toggle() } label: {
                            Text(showRemaining ? model.remainingText : model.durationText)
                                .font(.caption.monospacedDigit())
                                .frame(width: 52, alignment: .leading)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .glassCapsule()
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .navigationBarHidden(true)
        .onChange(of: model.position) { pos in
            if pos > 0.01 { Library.save(episode, fraction: pos) }
        }
        .onChange(of: model.ended) { ended in
            if ended && hasNext {
                idx += 1
                model.playNext(episode)
            }
        }
        .onChange(of: model.playing) { isPlaying in
            if !isPlaying {
                hideTask?.cancel()
                withAnimation(.easeInOut(duration: 0.25)) { showControls = true }
            } else {
                pokeControls()
            }
        }
        .sheet(isPresented: $showSubSettings) {
            SubtitleStyleSheet(size: $subSize, color: $subColor) {
                model.applySubtitleStyle(size: Float(subSize), color: subColor)
            }
            .presentationDetents([.height(340)])
            .presentationDragIndicator(.visible)
        }
        .onAppear {
            model.applySubtitleStyle(size: Float(subSize), color: subColor)
            model.start(episode); pokeControls()
        }
        .onDisappear { model.stop() }
    }

    private func transportButton(_ icon: String, size: CGFloat, diameter: CGFloat,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size))
                .frame(width: diameter, height: diameter)
                .glassCircle()
        }
        .buttonStyle(PressScaleStyle())
    }

    private var scrubTrack: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let fraction = scrubbing ? scrubPosition : model.position
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25))
                    .frame(height: scrubbing ? 8 : 4)
                Capsule().fill(Color.white)
                    .frame(width: max(0, width * fraction),
                           height: scrubbing ? 8 : 4)
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        scrubbing = true
                        scrubPosition = min(1, max(0, value.location.x / width))
                        pokeControls()
                    }
                    .onEnded { _ in
                        model.seek(to: scrubPosition)
                        scrubbing = false
                        pokeControls()
                    }
            )
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: scrubbing)
        }
        .frame(height: 28)
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.25)) { showControls.toggle() }
        if showControls { pokeControls() }
    }

    private func pokeControls() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled && model.playing && !scrubbing {
                withAnimation(.easeInOut(duration: 0.4)) { showControls = false }
            }
        }
    }
}

struct SubtitleStyleSheet: View {
    @Binding var size: Double
    @Binding var color: String
    var onChange: () -> Void

    private let colors: [(String, Color)] = [
        ("white", .white), ("yellow", .yellow), ("cyan", .cyan),
        ("green", .green), ("pink", .pink)
    ]
    private var previewColor: Color {
        colors.first { $0.0 == color }?.1 ?? .white
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("ซับไตเติล Subtitles")
                .font(.title3.bold())

            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(Color.black)
                Text("ข้าจะเป็นราชาโจรสลัด!")
                    .font(.system(size: 22 * size, weight: .semibold))
                    .foregroundStyle(previewColor)
                    .shadow(color: .black, radius: 2, y: 1)
            }
            .frame(height: 84)

            VStack(alignment: .leading, spacing: 10) {
                Text("ขนาด Size").font(.subheadline).foregroundStyle(.secondary)
                Picker("Size", selection: $size) {
                    Text("เล็ก").tag(0.75)
                    Text("ปกติ").tag(1.0)
                    Text("ใหญ่").tag(1.3)
                    Text("ใหญ่มาก").tag(1.6)
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("สี Colour").font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    ForEach(colors, id: \.0) { name, swatch in
                        Button {
                            color = name
                        } label: {
                            Circle()
                                .fill(swatch)
                                .frame(width: 36, height: 36)
                                .overlay(Circle().stroke(
                                    color == name ? Color.accentColor : Color.white.opacity(0.25),
                                    lineWidth: color == name ? 3 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer()
        }
        .padding(24)
        .onChange(of: size) { _ in onChange() }
        .onChange(of: color) { _ in onChange() }
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7),
                       value: configuration.isPressed)
    }
}

/// iOS 26/27 Liquid Glass where available, frosted material fallback.
struct GlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
                    content
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
    }
}

struct GlassCircle: ViewModifier {
    func body(content: Content) -> some View {
                    content
        .background(.ultraThinMaterial, in: Circle())
        .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
    }
}

extension View {
    func glassCapsule() -> some View { modifier(GlassCapsule()) }
    func glassCircle() -> some View { modifier(GlassCircle()) }
}

struct VLCVideoView: UIViewRepresentable {
    let model: PlayerModel
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        model.attachDrawable(to: view)
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// PiP-capable drawable for VLCKit 4.
final class PiPDrawable: NSObject, VLCDrawable, VLCPictureInPictureDrawable,
                         VLCPictureInPictureMediaControlling {
    weak var container: UIView?
    weak var player: VLCMediaPlayer?
    var pipController: VLCPictureInPictureWindowControlling?

    @objc func addSubview(_ view: UIView) {
        guard let container else { return }
        view.frame = container.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(view)
    }

    @objc var bounds: CGRect { container?.bounds ?? .zero }

    @objc var mediaController: VLCPictureInPictureMediaControlling { self }

    @objc var pictureInPictureReady: (VLCPictureInPictureWindowControlling) -> Void {
        { [weak self] controller in self?.pipController = controller }
    }

    @objc func play() { player?.play() }
    @objc func pause() { player?.pause() }
    @objc func seek(by offset: Int64, completion: @escaping () -> Void) {
        _ = player?.jump(withOffset: Int32(offset), completion: completion)
    }
    @objc func mediaLength() -> Int64 { Int64(player?.media?.length.intValue ?? 0) }
    @objc func mediaTime() -> Int64 { Int64(player?.time.intValue ?? 0) }
    @objc func isMediaSeekable() -> Bool { player?.isSeekable ?? false }
    @objc func isMediaPlaying() -> Bool { player?.isPlaying ?? false }
}

@MainActor
final class PlayerModel: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let player = VLCMediaPlayer()
    private let drawable = PiPDrawable()
    @Published var loading = true
    @Published var playing = false
    @Published var rate: Float = 1
    @Published var timeText = "0:00"
    @Published var durationText = "--:--"
    @Published var remainingText = "-:--"
    @Published var position: Double = 0
    @Published var error: String?
    @Published var ended = false
    @Published var status = "กำลังโหลด Loading…"
    private var started = false

    override init() {
        super.init()
        player.delegate = self
        drawable.player = player
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    func attachDrawable(to view: UIView) {
        drawable.container = view
        player.drawable = drawable
    }

    private var subColorValue: Int = 16777215

    func applySubtitleStyle(size: Float, color: String) {
        player.currentSubTitleFontScale = size
        subColorValue = [
            "white": 16777215, "yellow": 16776960, "cyan": 65535,
            "green": 65280, "pink": 16711935
        ][color] ?? 16777215
    }

    func startPiP() {
        drawable.pipController?.startPictureInPicture()
    }

    func start(_ ep: Episode) {
        guard !started else { return }
        started = true
        Task {
            do {
                status = "กำลังหาไฟล์ Resolving stream…"
                let stream = Downloads.isDownloaded(ep)
                    ? Downloads.localURL(ep)
                    : try await Catalog.resolveStream(ep)
                status = "เชื่อมต่อ \(stream.host ?? "")\(stream.path)"
                guard let media = VLCMedia(url: stream) else { throw URLError(.badURL) }
                media.addOptions([
                    "network-caching": 1500,
                    "http-reconnect": true,
                    "http-user-agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                    "freetype-color": subColorValue,
                    "freetype-background-opacity": 0,
                ])
                player.media = media
                player.play()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let self else { return }
                    self.selectJapaneseAudio()
                    self.attachThaiSubs(ep)
                    let resume = Library.fraction(ep)
                    if resume > 0.02 && resume < 0.9 {
                        self.player.position = resume
                    }
                }
            } catch {
                self.error = error.localizedDescription
                self.loading = false
            }
        }
    }

    private func selectJapaneseAudio() {
        // Canonical MKV: Japanese audio track first
        player.audioTracks.first?.isSelectedExclusively = true
    }

    private func attachThaiSubs(_ ep: Episode) {
        let name = ep.id.replacingOccurrences(of: "|", with: "-")
        if let url = Bundle.main.url(forResource: name, withExtension: "ass") {
            _ = player.addPlaybackSlave(url, type: .subtitle, enforce: true)
        }
    }

    func seek(to fraction: Double) {
        position = fraction
        player.position = fraction
    }

    func setSubtitleMode(_ mode: String) {
        if mode == "off" {
            player.deselectAllTextTracks()
            return
        }
        let tracks = player.textTracks
        func isThai(_ t: VLCMediaPlayer.Track) -> Bool {
            t.trackName.lowercased().contains("thai") || (t.language ?? "") == "tha"
        }
        func isEnglish(_ t: VLCMediaPlayer.Track) -> Bool {
            t.trackName.lowercased().contains("english") || (t.language ?? "") == "eng"
        }
        let thai = tracks.last(where: isThai) ?? tracks.last
        let english = tracks.first(where: isEnglish) ?? tracks.first
        switch mode {
        case "english":
            english?.isSelectedExclusively = true
        case "both":
            var selected: [VLCMediaPlayer.Track] = []
            if let thai { selected.append(thai) }
            if let english, english !== thai { selected.append(english) }
            player.selectTextTracks(selected)
        default:
            thai?.isSelectedExclusively = true
        }
    }

    func skipIntro() {
        if player.numberOfChapters(forTitle: 0) > 1 {
            player.nextChapter()
        } else {
            player.jumpForward(90)
        }
    }

    func playNext(_ ep: Episode) {
        player.stop()
        started = false
        loading = true
        error = nil
        ended = false
        position = 0
        start(ep)
    }

    func togglePlay() { player.isPlaying ? player.pause() : player.play() }
    func jump(_ seconds: Int32) {
        if seconds >= 0 { player.jumpForward(Double(seconds)) }
        else { player.jumpBackward(Double(-seconds)) }
    }
    func setRate(_ r: Float) { rate = r; player.rate = r }
    func stop() { player.stop() }

    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        Task { @MainActor in
            playing = player.isPlaying
            status = "VLC state: \(newState.rawValue)"
            if newState == .playing { loading = false }
            if newState == .stopped && position > 0.9 { ended = true }
            if newState == .error {
                error = "Stream error"
                loading = false
            }
            drawable.pipController?.invalidatePlaybackState()
        }
    }

    nonisolated func mediaPlayerBufferingChanged(_ progress: Float) {
        Task { @MainActor in
            if progress < 1 { status = "กำลังบัฟเฟอร์ Buffering…" }
        }
    }

    nonisolated func mediaPlayerLengthChanged(_ length: Int64) {
        Task { @MainActor in drawable.pipController?.invalidatePlaybackState() }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor in
            timeText = player.time.stringValue
            if let len = player.media?.length {
                durationText = len.stringValue
                let remain = max(0, len.intValue - player.time.intValue)
                remainingText = "-" + VLCTime(int: remain).stringValue
            }
            position = player.position
        }
    }
}
