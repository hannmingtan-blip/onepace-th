import SwiftUI
import VLCKit
import AVFoundation
import AVKit
import MediaPlayer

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
    @State private var introSkipped = false
    @State private var locked = false
    @State private var showInfo = false
    @AppStorage("opth-sub-size") private var subSize: Double = 1.0
    @AppStorage("opth-sub-color") private var subColor: String = "white"
    @AppStorage("opth-lang") private var lang = "th"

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
                    .onTapGesture(count: 2) { if !locked { model.jump(-10); pokeControls() } }
                    .onTapGesture { toggleControls() }
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { if !locked { model.jump(10); pokeControls() } }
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

            if locked {
                VStack {
                    HStack {
                        Spacer()
                        Button { locked = false; pokeControls() } label: {
                            Image(systemName: "lock.fill")
                                .font(.headline)
                                .frame(width: 52, height: 52)
                                .glassCircle()
                        }
                        .foregroundStyle(.white)
                    }
                    Spacer()
                }
                .padding(24)
            }

            if showControls && !locked {
                VStack {
                    // Top bar, Apple TV style: X + pill left, volume right
                    HStack(alignment: .top) {
                        HStack(spacing: 12) {
                            Button { dismiss() } label: {
                                Image(systemName: "xmark")
                                    .font(.headline)
                                    .frame(width: 52, height: 52)
                                    .glassCircle()
                            }
                            HStack(spacing: 26) {
                                Button { model.startPiP() } label: {
                                    Image(systemName: "pip.enter").font(.title3)
                                }
                                AirPlayButton().frame(width: 26, height: 26)
                                ShareLink(item: "One Pace \(episode.title)") {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.title3)
                                }
                            }
                            .padding(.horizontal, 22)
                            .frame(height: 52)
                            .glassCapsule()
                        }

                        Spacer()

                        HStack(spacing: 12) {
                            VolumeSlider().frame(width: 150, height: 24)
                            Image(systemName: "speaker.wave.2.fill")
                        }
                        .padding(.horizontal, 22)
                        .frame(height: 52)
                        .glassCapsule()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)

                    Spacer()

                    if !locked {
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

                    HStack(alignment: .bottom) {
                        HStack(spacing: 10) {
                            Button { showInfo = true } label: {
                                Text("Info").font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 20).frame(height: 44)
                                    .glassCapsule()
                            }
                            Button { dismiss() } label: {
                                Text(tr("กลับ", "Back", lang))
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 20).frame(height: 44)
                                    .glassCapsule()
                            }
                        }
                        Spacer()
                        // speed / audio / CC pill
                        HStack(spacing: 26) {
                            Menu {
                                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { rate in
                                    Button("\(rate, specifier: "%g")×") { model.setRate(Float(rate)) }
                                }
                                Divider()
                                Menu(tr("ตั้งเวลาปิด", "Sleep timer", lang)) {
                                    Button(tr("ปิด", "Off", lang)) { model.setSleepTimer(minutes: 0) }
                                    ForEach([15, 30, 45, 60], id: \.self) { mins in
                                        Button("\(mins) \(tr("นาที", "min", lang))") {
                                            model.setSleepTimer(minutes: mins)
                                        }
                                    }
                                }
                                Button(locked ? tr("ปลดล็อก", "Unlock controls", lang)
                                              : tr("ล็อกปุ่ม", "Lock controls", lang)) {
                                    locked.toggle()
                                }
                            } label: {
                                Image(systemName: "gauge.with.dots.needle.33percent")
                                    .font(.title3)
                            }
                            Menu {
                                ForEach(Array(model.audioTrackNames.enumerated()),
                                        id: \.offset) { index, name in
                                    Button(name) { model.selectAudioTrack(index) }
                                }
                            } label: {
                                Image(systemName: "waveform").font(.title3)
                            }
                            Menu {
                                Button("ซับไทย Thai") { model.setSubtitleMode("thai") }
                                Button("English subs") { model.setSubtitleMode("english") }
                                Button("ไทย + English") { model.setSubtitleMode("both") }
                                Button("ปิดซับ Off") { model.setSubtitleMode("off") }
                                Divider()
                                Button("ขนาดและสีซับ Subtitle style…") { showSubSettings = true }
                            } label: {
                                Image(systemName: "captions.bubble").font(.title3)
                            }
                        }
                        .padding(.horizontal, 22)
                        .frame(height: 52)
                        .glassCapsule()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 14)

                    HStack {
                        Spacer()
                        if let outro = model.outroStart, model.elapsed >= outro,
                           hasNext {
                            Button {
                                idx += 1
                                introSkipped = false
                                model.playNext(episode)
                                pokeControls()
                            } label: {
                                Text(tr("ข้ามตอนจบ", "Skip Credits", lang))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 18).padding(.vertical, 12)
                                    .background(Color.black.opacity(0.55),
                                                in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.white.opacity(0.85), lineWidth: 1.5))
                            }
                            .buttonStyle(PressScaleStyle())
                        } else if model.position > 0.92 && hasNext {
                            Button {
                                idx += 1
                                introSkipped = false
                                model.playNext(episode)
                                pokeControls()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tr("ตอนต่อไป", "Next episode", lang))
                                        .font(.caption).opacity(0.75)
                                    Text(queue[idx + 1].title)
                                        .font(.subheadline.bold())
                                }
                                .foregroundStyle(.black)
                                .padding(.horizontal, 18).padding(.vertical, 12)
                                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(PressScaleStyle())
                        } else if !introSkipped && model.elapsed >= model.introStart && model.elapsed < model.introEnd {
                            Button {
                                introSkipped = true; model.skipIntro(); pokeControls()
                            } label: {
                                Text(tr("ข้ามอินโทร", "Skip Intro", lang))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 18).padding(.vertical, 12)
                                    .background(Color.black.opacity(0.55),
                                                in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.white.opacity(0.85), lineWidth: 1.5))
                            }
                            .buttonStyle(PressScaleStyle())
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)
                    .animation(.spring(response: 0.35, dampingFraction: 0.85),
                               value: model.position > 0.92)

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
                    .shadow(color: .black.opacity(0.6), radius: 4)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                    }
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
                introSkipped = false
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
        .sheet(isPresented: $showInfo) {
            VStack(alignment: .leading, spacing: 14) {
                Text(episode.title).font(.title2.bold())
                Text("\(episode.arc) · \(tr("ตอนที่", "Episode", lang)) \(episode.number)")
                    .foregroundStyle(.secondary)
                Text(tr("เสียงญี่ปุ่น · ซับไทย (แปลอัตโนมัติ) / English",
                        "Japanese audio · Thai subs (auto-translated) / English", lang))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(28)
            .presentationDetents([.height(240)])
            .presentationBackground(.ultraThinMaterial)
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
                ForEach(Array(model.chapters.enumerated()), id: \.offset) { _, ch in
                    if model.durationSeconds > 0, ch.start > 0 {
                        Rectangle().fill(Color.white.opacity(0.85))
                            .frame(width: 2, height: 8)
                            .offset(x: width * CGFloat(ch.start)
                                    / CGFloat(model.durationSeconds) - 1)
                    }
                }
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

/// System volume slider, Apple TV style.
struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView()
        view.showsRouteButton = false
        view.tintColor = .white
        return view
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

/// Native AirPlay route picker, Apple-style.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .white
        view.prioritizesVideoDevices = true
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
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
    @Published var elapsed: Int = 0
    @Published var introStart: Int = 0
    @Published var introEnd: Int = 0
    @Published var chapters: [(start: Int, duration: Int, name: String)] = []
    @Published var durationSeconds: Int = 0
    private var sleepTimer: Timer?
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
        // The colour is baked into the ASS style, so a change during
        // playback needs the recoloured file attached again.
        if let thaiSubs, subColorValue != attachedColor {
            _ = player.addPlaybackSlave(colouredSubs(thaiSubs), type: .subtitle, enforce: true)
        }
    }

    private var thaiSubs: URL?
    private var attachedColor: Int?

    /// Copy of the bundled ASS with the chosen colour as its primary
    /// colour. ASS carries its own styling and ignores freetype-color.
    private func colouredSubs(_ bundled: URL) -> URL {
        attachedColor = subColorValue
        guard let text = try? String(contentsOf: bundled, encoding: .utf8) else { return bundled }
        // ASS colours are &HAABBGGRR.
        let r = (subColorValue >> 16) & 0xFF, g = (subColorValue >> 8) & 0xFF, b = subColorValue & 0xFF
        let ass = String(format: "&H00%02X%02X%02X", b, g, r)
        let base = bundled.deletingPathExtension().lastPathComponent
        let out = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(base)-\(subColorValue).ass")
        do {
            try text.replacingOccurrences(of: "Style: Thai,Helvetica,54,&H00FFFFFF",
                                          with: "Style: Thai,Helvetica,54,\(ass)")
                .write(to: out, atomically: true, encoding: .utf8)
            return out
        } catch { return bundled }
    }

    func startPiP() {
        drawable.pipController?.startPictureInPicture()
    }

    func start(_ ep: Episode) {
        guard !started else { return }
        started = true
        loading = true
        error = nil
        startTask?.cancel()
        startTask = Task {
            do {
                status = "กำลังหาไฟล์ Resolving stream…"
                let stream = Downloads.isDownloaded(ep)
                    ? Downloads.localURL(ep)
                    : try await Catalog.resolveStream(ep)
                // The player may have been closed while resolving.
                guard !Task.isCancelled else { return }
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
                self.beginSetup(ep)
            } catch {
                guard !Task.isCancelled else { return }
                self.started = false  // lets Retry run
                self.error = error.localizedDescription
                self.loading = false
            }
        }
    }

    private var startTask: Task<Void, Never>?
    private var setupTask: Task<Void, Never>?

    /// Apply audio, subs and resume once this media is really playing and
    /// has tracks, however long a slow connection takes to get there.
    private func beginSetup(_ ep: Episode) {
        setupTask?.cancel()
        setupTask = Task { [weak self] in
            while !Task.isCancelled {
                // Wait first: right after a switch the player can still
                // report the previous episode's tracks.
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, !Task.isCancelled else { return }
                guard self.player.state == .playing,
                      !self.player.audioTracks.isEmpty else { continue }
                self.selectJapaneseAudio()
                self.attachThaiSubs(ep)
                self.detectIntro()
                let resume = Library.fraction(ep)
                if resume > 0.02 && resume < 0.9 { self.player.position = resume }
                return
            }
        }
    }

    private func selectJapaneseAudio() {
        // Canonical MKV: Japanese audio track first
        player.audioTracks.first?.isSelectedExclusively = true
    }

    private func attachThaiSubs(_ ep: Episode) {
        let name = ep.id.replacingOccurrences(of: "|", with: "-")
        if let bundled = Bundle.main.url(forResource: name, withExtension: "ass") {
            thaiSubs = bundled
            let url = colouredSubs(bundled)
            _ = player.addPlaybackSlave(url, type: .subtitle, enforce: true)
        } else {
            thaiSubs = nil
            // No Thai yet for this arc: default to English, never a
            // random embedded track (e.g. Spanish).
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.setSubtitleMode("english")
            }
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

    /// Smart intro detection from MKV chapters: opening chapter by
    /// name, else a 60-120s chapter starting in the first 3 minutes.
    func detectIntro() {
        let chapters = player.chapterDescriptions(ofTitle: 0)
        self.chapters = chapters.map { ch in
            (start: Int(ch.timeOffset.intValue) / 1000,
             duration: Int(ch.durationTime.intValue) / 1000,
             name: ch.name ?? "")
        }
        for ch in chapters {
            let name = (ch.name ?? "").lowercased()
            let start = Int(ch.timeOffset.intValue) / 1000
            let dur = Int(ch.durationTime.intValue) / 1000
            let named = name.contains("opening") || name == "op"
                || name.contains("intro") || name.contains("theme")
            let shaped = start < 180 && dur >= 60 && dur <= 130
            if named || shaped {
                introStart = start
                introEnd = start + dur
                return
            }
        }
    }

    func setSleepTimer(minutes: Int) {
        sleepTimer?.invalidate()
        guard minutes > 0 else { return }
        sleepTimer = Timer.scheduledTimer(withTimeInterval: Double(minutes * 60),
                                          repeats: false) { [weak self] _ in
            self?.player.pause()
            self?.playing = false
        }
    }

    var outroStart: Int? {
        for ch in chapters {
            let name = ch.name.lowercased()
            if name.contains("ending") || name == "ed" || name.contains("outro")
                || name.contains("credits") {
                return ch.start
            }
        }
        return nil
    }

    func skipIntro() {
        player.time = VLCTime(int: Int32(introEnd * 1000))
    }

    func playNext(_ ep: Episode) {
        setupTask?.cancel()
        thaiSubs = nil
        introStart = 0
        introEnd = 0
        chapters = []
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
    func stop() {
        startTask?.cancel()
        setupTask?.cancel()
        sleepTimer?.invalidate()
        player.stop()
    }

    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        Task { @MainActor in
            playing = player.isPlaying
            status = "VLC state: \(newState.rawValue)"
            if newState == .playing { loading = false }
            if newState == .stopped && position > 0.9 { ended = true }
            if newState == .error {
                error = "Stream error"
                loading = false
                started = false  // lets Retry run
                setupTask?.cancel()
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
            elapsed = Int(player.time.intValue) / 1000
            if let len = player.media?.length {
                durationText = len.stringValue
                durationSeconds = Int(len.intValue) / 1000
                let remain = max(0, len.intValue - player.time.intValue)
                remainingText = "-" + VLCTime(int: remain).stringValue
            }
            position = player.position
        }
    }
}
