import AVKit
import SwiftUI

/// Laid out like the iOS system player, which cannot open MKV itself.
struct PlayerView: View {
    let queue: [Episode]
    @StateObject private var model = PlayerModel()
    @Environment(\.dismiss) private var dismiss
    @AppStorage("opth-lang") private var lang = "th"
    @AppStorage("opth-sub-size") private var subtitleSize = 1.0
    @AppStorage("opth-sub-color") private var subtitleColor = "white"
    @State private var index = 0
    @State private var controls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrub: Double?
    @State private var scrubStart: Double?
    @State private var showStyle = false

    private var episode: Episode { queue[min(index, queue.count - 1)] }
    private var next: Episode? { index + 1 < queue.count ? queue[index + 1] : nil }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let small = geo.size.width < 500
            ZStack {
                VideoSurface(model: model).ignoresSafeArea()
                gestures.ignoresSafeArea()
                if controls || model.failure != nil {
                    Color.black.opacity(0.4).ignoresSafeArea().allowsHitTesting(false)
                }
                center
                VStack(spacing: 0) {
                    if controls || model.failure != nil { topBar(wide: wide) }
                    Spacer(minLength: 0)
                    if model.failure == nil { bottom(wide: wide) }
                }
                .padding(.horizontal, wide ? 12 : 16)
                .padding(.vertical, 8)
            }
            .onAppear { model.smallPicture = small }
            .onChange(of: small) { model.smallPicture = $0 }
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .statusBarHidden(!controls)
        .persistentSystemOverlays(controls ? .automatic : .hidden)
        .sheet(isPresented: $showStyle, onDismiss: showControls) { styleSheet }
        .onAppear {
            AppDelegate.use(.allButUpsideDown)
            model.play(episode)
            showControls()
        }
        .onDisappear {
            hideTask?.cancel()
            model.close()
            UIApplication.shared.isIdleTimerDisabled = false
            AppDelegate.use(AppDelegate.browsing)
        }
        .onChange(of: model.playing) { _ in showControls() }
        .onChange(of: model.ended) { ended in
            if ended { if next != nil { playNext() } else { dismiss() } }
        }
        .onChange(of: subtitleSize) { _ in model.applySubtitleStyle() }
        .onChange(of: subtitleColor) { _ in model.applySubtitleStyle() }
    }

    // MARK: Gestures

    private var gestures: some View {
        HStack(spacing: 0) {
            tapArea(-10)
            tapArea(10)
        }
        .simultaneousGesture(MagnificationGesture().onEnded { scale in
            withAnimation { model.zoomed = scale > 1 }
        })
    }

    private func tapArea(_ seconds: Double) -> some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture(count: 2) { model.skip(seconds) }
            .onTapGesture {
                if controls {
                    hideTask?.cancel()
                    withAnimation(.easeOut(duration: 0.2)) { controls = false }
                } else { showControls() }
            }
            .accessibilityHidden(true)
    }

    private func showControls() {
        withAnimation(.easeOut(duration: 0.2)) { controls = true }
        hideTask?.cancel()
        hideTask = Task {
            // The UI test asks for longer: simulators can be very slow.
            let seconds = UserDefaults.standard.double(forKey: "opth-controls-seconds")
            try? await Task.sleep(nanoseconds: UInt64((seconds > 0 ? seconds : 4) * 1_000_000_000))
            guard !Task.isCancelled, model.playing, model.started, scrub == nil, !showStyle else { return }
            withAnimation(.easeOut(duration: 0.3)) { controls = false }
        }
    }

    private func playNext() {
        guard next != nil else { return }
        index += 1
        model.play(episode)
        showControls()
    }

    // MARK: Top

    private func topBar(wide: Bool) -> some View {
        HStack(spacing: 12) {
            circle("xmark", tr("ปิด", "Close", lang)) { dismiss() }
                .accessibilityIdentifier("close")
            HStack(spacing: 0) {
                icon("pip.enter", tr("ภาพซ้อนภาพ", "Picture in Picture", lang)) { model.startPiP() }
                    .accessibilityIdentifier("pip")
                AirPlayButton().frame(width: 44, height: 44)
                    .accessibilityLabel(Text("AirPlay"))
            }
            .glass(in: Capsule())
            Spacer(minLength: 0)
            if UIDevice.current.userInterfaceIdiom == .phone {
                circle(wide ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                       wide ? tr("แนวตั้ง", "Portrait", lang) : tr("เต็มจอ", "Full Screen", lang)) {
                    AppDelegate.use(wide ? .portrait : .landscape)
                    showControls()
                }
                .accessibilityIdentifier("rotate")
            }
        }
        .transition(.opacity)
    }

    // MARK: Centre

    @ViewBuilder private var center: some View {
        if let failure = model.failure {
            VStack(spacing: 14) {
                Image(systemName: failure == .missing ? "film" : "wifi.exclamationmark").font(.largeTitle)
                Text(failure == .missing
                     ? tr("ตอนนี้ยังเล่นไม่ได้", "This episode isn't available right now", lang)
                     : tr("เล่นวิดีโอไม่ได้", "Can't Play Video", lang)).font(.headline)
                Text(tr("ตรวจอินเทอร์เน็ตแล้วลองใหม่อีกครั้ง", "Check your connection and try again.", lang))
                    .font(.subheadline).foregroundStyle(.white.opacity(0.7))
                Button(tr("ลองอีกครั้ง", "Try Again", lang)) { model.retry() }
                    .font(.headline).padding(.horizontal, 24).frame(minHeight: 44).glass(in: Capsule())
            }
            .multilineTextAlignment(.center)
            .padding(24)
        } else if !model.started {
            VStack(spacing: 14) {
                ProgressView().controlSize(.large).tint(.white)
                if model.slow {
                    Text(tr("อินเทอร์เน็ตช้า รออีกสักครู่นะ", "Slow connection. Hang on…", lang))
                        .font(.subheadline)
                }
            }
            .accessibilityIdentifier("loading")
        } else if controls {
            HStack(spacing: 36) {
                transport("gobackward.10", 26, 56, tr("ย้อน 10 วินาที", "Back 10 Seconds", lang)) { model.skip(-10) }
                Group {
                    if model.buffering && !model.playing {
                        ProgressView().controlSize(.large).tint(.white).frame(width: 76, height: 76)
                    } else {
                        transport(model.playing ? "pause.fill" : "play.fill", 38, 76,
                                  model.playing ? tr("หยุดชั่วคราว", "Pause", lang) : tr("เล่น", "Play", lang)) {
                            model.togglePlay()
                        }
                        .accessibilityIdentifier("play-pause")
                    }
                }
                transport("goforward.10", 26, 56, tr("ข้าม 10 วินาที", "Forward 10 Seconds", lang)) { model.skip(10) }
            }
            .transition(.opacity)
        } else if model.buffering {
            ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
        }
    }

    // MARK: Bottom

    private func bottom(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                if let intro = model.intro, model.started, intro.contains(model.elapsed) {
                    pill(tr("ข้ามเพลงเปิด", "Skip Intro", lang), "forward.end.fill") { model.seek(to: intro.upperBound) }
                } else if next != nil, model.started, model.remaining < 30 {
                    pill(tr("ตอนต่อไป", "Next Episode", lang), "forward.end.fill", playNext)
                }
            }
            // Hidden, not removed: removing it would close an open menu.
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(episode.arcName(lang)) · \(episode.label(lang))")
                            .font(.footnote).foregroundStyle(.white.opacity(0.7))
                        Text(episode.title(lang)).font(.headline)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        tracksMenu
                        moreMenu
                    }
                    .glass(in: Capsule())
                    .fixedSize()
                }
                scrubber
            }
            .opacity(controls ? 1 : 0)
            .allowsHitTesting(controls)
            .accessibilityHidden(!controls)
        }
        .padding(.bottom, wide ? 4 : 12)
    }

    private var tracksMenu: some View {
        Menu {
            Section(tr("ซับไตเติล", "Subtitles", lang)) {
                if model.isThaiAvailable { subtitleChoice(.thai, "ไทย") }
                subtitleChoice(.english, tr("อังกฤษ", "English", lang))
                subtitleChoice(.off, tr("ปิด", "Off", lang))
            }
            Section(tr("เสียง", "Audio", lang)) {
                ForEach(Array(model.audioNames.enumerated()), id: \.offset) { i, name in
                    choice(name, model.audioIndex == i) { model.chooseAudio(i) }
                }
            }
        } label: { menuIcon("captions.bubble") }
            .accessibilityLabel(Text(tr("เสียงและซับไตเติล", "Audio and Subtitles", lang)))
            .accessibilityValue(Text(model.shownSubtitle.map {
                let audio = model.audioNames.indices.contains(model.audioIndex)
                    ? " · " + model.audioNames[model.audioIndex] : ""
                switch $0 {
                case .thai: return "ไทย" + audio
                case .english: return tr("อังกฤษ", "English", lang) + audio
                case .off: return tr("ปิด", "Off", lang) + audio
                }
            } ?? ""))
            .accessibilityIdentifier("tracks")
    }

    private var moreMenu: some View {
        Menu {
            Menu {
                ForEach([0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { rate in
                    choice("\(rate.formatted())×", model.rate == rate) { model.setRate(rate) }
                }
            } label: { Label(tr("ความเร็ว", "Playback Speed", lang), systemImage: "speedometer") }
            Menu {
                choice(tr("ปิด", "Off", lang), model.sleepMinutes == 0) { model.setSleep(minutes: 0) }
                ForEach([15, 30, 45, 60], id: \.self) { minutes in
                    choice("\(minutes) \(tr("นาที", "Minutes", lang))", model.sleepMinutes == minutes) {
                        model.setSleep(minutes: minutes)
                    }
                }
            } label: { Label(tr("ตั้งเวลาหยุด", "Sleep Timer", lang), systemImage: "moon.zzz") }
            Button { showStyle = true } label: {
                Label(tr("รูปแบบซับไตเติล", "Subtitle Style", lang), systemImage: "textformat.size")
            }
            if next != nil {
                Button(action: playNext) {
                    Label(tr("ตอนต่อไป", "Next Episode", lang), systemImage: "forward.end")
                }
            }
        } label: { menuIcon("ellipsis") }
            .accessibilityLabel(Text(tr("เพิ่มเติม", "More", lang)))
            .accessibilityIdentifier("more")
    }

    private var scrubber: some View {
        let shown = scrub ?? model.elapsed
        return VStack(spacing: 6) {
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.3))
                    .overlay(alignment: .leading) {
                        Rectangle().fill(.white)
                            .frame(width: model.duration > 0 ? geo.size.width * min(1, shown / model.duration) : 0)
                    }
                    .clipShape(Capsule())
                    .frame(height: scrub == nil ? 7 : 13)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 2)
                        .onChanged { drag in
                            guard model.started else { return }
                            // Moves by the distance dragged, like the system player.
                            let start = scrubStart ?? model.elapsed
                            scrubStart = start
                            scrub = min(max(0, start + drag.translation.width / geo.size.width * model.duration),
                                        model.duration)
                        }
                        .onEnded { _ in
                            if let scrub { model.seek(to: scrub) }
                            scrub = nil
                            scrubStart = nil
                            showControls()
                        })
            }
            .frame(height: 28)
            HStack {
                Text(Self.clock(shown))
                Spacer()
                Text("-" + Self.clock(max(0, model.duration - shown)))
            }
            .font(.caption.weight(.medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.8))
        }
        .animation(.spring(response: 0.3), value: scrub == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(tr("ตำแหน่งวิดีโอ", "Playback Position", lang)))
        .accessibilityValue(Text(Self.clock(shown)))
        .accessibilityIdentifier("position")
        .accessibilityAdjustableAction { model.skip($0 == .increment ? 10 : -10) }
    }

    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }

    private var styleSheet: some View {
        NavigationStack {
            Form { SubtitleSettings() }
                .navigationTitle(tr("รูปแบบซับไตเติล", "Subtitle Style", lang))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("เสร็จ", "Done", lang)) { showStyle = false }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: Pieces

    private func subtitleChoice(_ mode: PlayerModel.SubtitleMode, _ name: String) -> some View {
        choice(name, model.subtitles == mode) { model.setSubtitles(mode) }
    }

    private func choice(_ name: String, _ selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button { action(); showControls() } label: {
            if selected { Label(name, systemImage: "checkmark") } else { Text(name) }
        }
    }

    private func menuIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 18, weight: .medium))
            .frame(width: 48, height: 44).contentShape(Rectangle())
    }

    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 18, weight: .medium))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    private func circle(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        icon(name, label, action).glass(in: Circle())
    }

    private func transport(_ name: String, _ size: CGFloat, _ box: CGFloat, _ label: String,
                           _ action: @escaping () -> Void) -> some View {
        Button { action(); showControls() } label: {
            Image(systemName: name).font(.system(size: size, weight: .semibold))
                .frame(width: box, height: box).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(in: Circle())
        .accessibilityLabel(Text(label))
    }

    private func pill(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 18).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .glass(in: Capsule())
    }
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .systemBlue
        view.prioritizesVideoDevices = true
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct VideoSurface: UIViewRepresentable {
    let model: PlayerModel
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        model.attach(to: view)
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
