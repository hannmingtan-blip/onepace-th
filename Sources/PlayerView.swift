import SwiftUI
import MobileVLCKit

/// Clean-source playback: canonical MKV streamed from Pixeldrain,
/// Japanese audio, bundled Thai ASS as external subtitle slave.
struct PlayerView: View {
    let episode: Episode
    @StateObject private var model = PlayerModel()
    @Environment(\.dismiss) private var dismiss
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var showRemaining = true
    @State private var scrubbing = false
    @State private var scrubPosition: Double = 0

    private let glass = Color(red: 28/255, green: 28/255, blue: 30/255).opacity(0.72)
    private let hairline = Color.white.opacity(0.14)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCVideoView(player: model.player)
                .ignoresSafeArea()
            // Transparent tap layer above VLC's view (which swallows
            // touches), below the controls.
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { toggleControls() }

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
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(hairline, lineWidth: 1))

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
                            Menu {
                                Button("ซับไทย Thai") { model.setSubtitleMode("thai") }
                                Button("English subs") { model.setSubtitleMode("english") }
                                Button("ปิดซับ Off") { model.setSubtitleMode("off") }
                            } label: {
                                Image(systemName: "captions.bubble")
                                    .font(.headline)
                                    .frame(width: 44, height: 36)
                            }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(hairline, lineWidth: 1))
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
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(hairline, lineWidth: 1))
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
                .transition(.opacity)
            }
        }
        .navigationBarHidden(true)
        .onChange(of: model.playing) { isPlaying in
            if !isPlaying {
                hideTask?.cancel()
                withAnimation(.easeInOut(duration: 0.25)) { showControls = true }
            } else {
                pokeControls()
            }
        }
        .onAppear { model.start(episode); pokeControls() }
        .onDisappear { model.stop() }
    }

    private func transportButton(_ icon: String, size: CGFloat, diameter: CGFloat,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size))
                .frame(width: diameter, height: diameter)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(hairline, lineWidth: 1))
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

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7),
                       value: configuration.isPressed)
    }
}

struct VLCVideoView: UIViewRepresentable {
    let player: VLCMediaPlayer
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        player.drawable = view
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

@MainActor
final class PlayerModel: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let player = VLCMediaPlayer()
    @Published var loading = true
    @Published var playing = false
    @Published var rate: Float = 1
    @Published var timeText = "0:00"
    @Published var durationText = "--:--"
    @Published var remainingText = "-:--"
    @Published var position: Double = 0
    @Published var error: String?
    @Published var status = "กำลังโหลด Loading…"
    private var started = false

    override init() {
        super.init()
        player.delegate = self
    }

    func start(_ ep: Episode) {
        guard !started else { return }
        started = true
        Task {
            do {
                status = "กำลังหาไฟล์ Resolving stream…"
                let stream = try await Catalog.resolveStream(ep)
                status = "เชื่อมต่อ \(stream.host ?? "")\(stream.path)"
                let media = VLCMedia(url: stream)
                media.addOptions([
                    "network-caching": 1500,
                    "http-reconnect": true,
                    "http-user-agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
                ])
                player.media = media
                player.play()
                // Japanese audio track
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    self?.selectJapaneseAudio()
                    self?.attachThaiSubs(ep)
                }
            } catch {
                self.error = error.localizedDescription
                self.loading = false
            }
        }
    }

    private func selectJapaneseAudio() {
        // VLCKit track indexes; pick first audio track (canonical MKV: JP first)
        if let indexes = player.audioTrackIndexes as? [NSNumber], let first = indexes.first {
            player.currentAudioTrackIndex = first.int32Value
        }
    }

    private func attachThaiSubs(_ ep: Episode) {
        let name = ep.id.replacingOccurrences(of: "|", with: "-")
        if let url = Bundle.main.url(forResource: name, withExtension: "ass") {
            player.addPlaybackSlave(url, type: .subtitle, enforce: true)
        }
    }

    func seek(to fraction: Double) {
        position = fraction
        player.position = Float(fraction)
    }

    func setSubtitleMode(_ mode: String) {
        if mode == "off" {
            player.currentVideoSubTitleIndex = -1
            return
        }
        guard let indexes = player.videoSubTitlesIndexes as? [NSNumber],
              let names = player.videoSubTitlesNames as? [String] else { return }
        let pairs = Array(zip(indexes, names))
        let pick: NSNumber?
        if mode == "english" {
            pick = pairs.first { $0.1.lowercased().contains("english") || $0.1.lowercased() == "eng" }?.0
                ?? pairs.first?.0
        } else {
            pick = pairs.last { $0.1.lowercased().contains("thai") }?.0
                ?? pairs.last?.0
        }
        if let pick { player.currentVideoSubTitleIndex = pick.int32Value }
    }

    func togglePlay() { player.isPlaying ? player.pause() : player.play() }
    func jump(_ seconds: Int32) { if seconds >= 0 { player.jumpForward(seconds) } else { player.jumpBackward(-seconds) } }
    func setRate(_ r: Float) { rate = r; player.rate = r }
    func stop() { player.stop() }

    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor in
            playing = player.isPlaying
            status = player.state == .buffering ? "กำลังบัฟเฟอร์ Buffering…" : "VLC state: \(player.state.rawValue)"
            if player.state == .playing { loading = false }
            if player.state == .error {
                error = "Stream error"
                loading = false
            }
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor in
            timeText = player.time.stringValue
            if let len = player.media?.length {
                durationText = len.stringValue
                let remain = max(0, len.intValue - player.time.intValue)
                remainingText = "-" + VLCTime(int: Int32(remain)).stringValue
            }
            position = Double(player.position)
        }
    }
}
