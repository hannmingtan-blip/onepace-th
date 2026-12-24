import SwiftUI
import MobileVLCKit

/// Clean-source playback: canonical MKV streamed from Pixeldrain,
/// Japanese audio, bundled Thai ASS as external subtitle slave.
struct PlayerView: View {
    let episode: Episode
    @StateObject private var model = PlayerModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCVideoView(player: model.player)
                .ignoresSafeArea()
            if model.loading {
                VStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text(model.status).font(.footnote).foregroundStyle(.white.opacity(0.7))
                }
            }
            if let error = model.error {
                VStack(spacing: 12) {
                    Text("เล่นไม่ได้ Playback failed").font(.headline)
                    Text(error).font(.footnote).opacity(0.7)
                    Button("ลองอีกครั้ง Retry") { model.start(episode) }
                }
                .foregroundStyle(.white)
                .padding()
            }
            VStack {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.headline)
                            .frame(width: 40, height: 40)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    Text(episode.title).font(.headline)
                    Spacer()
                    Menu {
                        ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { rate in
                            Button("\(rate, specifier: "%g")×") { model.setRate(Float(rate)) }
                        }
                    } label: {
                        Text("\(model.rate, specifier: "%g")×")
                            .font(.subheadline.bold())
                            .padding(.horizontal, 14).frame(height: 40)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                Spacer()
                HStack(spacing: 12) {
                    Text(model.timeText).font(.caption.monospacedDigit())
                    Slider(value: Binding(
                        get: { model.position },
                        set: { model.seek(to: $0) }
                    ), in: 0...1)
                    .tint(.white)
                    Text(model.durationText).font(.caption.monospacedDigit())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 26)
                HStack(spacing: 28) {
                    Button { model.togglePlay() } label: {
                        Image(systemName: model.playing ? "pause.fill" : "play.fill")
                            .font(.title2)
                    }
                    Button { model.jump(-10) } label: {
                        Image(systemName: "gobackward.10").font(.title3)
                    }
                    Button { model.jump(10) } label: {
                        Image(systemName: "goforward.10").font(.title3)
                    }
                    Spacer()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 26)
                .padding(.bottom, 22)
            }
        }
        .navigationBarHidden(true)
        .onAppear { model.start(episode) }
        .onDisappear { model.stop() }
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
            if let len = player.media?.length { durationText = len.stringValue }
            position = Double(player.position)
        }
    }
}
