import SwiftUI

struct RootView: View {
    @EnvironmentObject private var playback: Playback
    @AppStorage("opth-lang") private var lang = "th"

    var body: some View {
        tabs.fullScreenCover(item: $playback.request) { request in
            PlayerView(queue: request.queue)
        }
    }

    @ViewBuilder private var tabs: some View {
        if #available(iOS 18.0, *) {
            TabView {
                Tab(tr("หน้าหลัก", "Home", lang), systemImage: "house.fill") { HomeView() }
                Tab(tr("ดาวน์โหลด", "Downloads", lang), systemImage: "arrow.down.circle.fill") { DownloadsView() }
                Tab(role: .search) { SearchView() }
            }
        } else {
            TabView {
                HomeView().tabItem { Label(tr("หน้าหลัก", "Home", lang), systemImage: "house.fill") }
                DownloadsView().tabItem { Label(tr("ดาวน์โหลด", "Downloads", lang), systemImage: "arrow.down.circle.fill") }
                SearchView().tabItem { Label(tr("ค้นหา", "Search", lang), systemImage: "magnifyingglass") }
            }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: Playback
    @AppStorage("opth-lang") private var lang = "th"
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 28) {
                        if let hero { heroView(hero, size: geo.size) }
                        if !upNext.isEmpty { upNextShelf }
                        ForEach(catalog.sagas, id: \.name) { saga in shelf(saga.name, saga.arcs) }
                    }
                    .padding(.bottom, 24)
                }
                .ignoresSafeArea(edges: .top)
            }
            .background(Color.black)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel(Text(tr("ตั้งค่า", "Settings", lang)))
                        .accessibilityIdentifier("settings")
                }
            }
            .clearBarOverArtwork()
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Arc.self) { ArcView(arc: $0) }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    /// Where she is now, or Marineford before anything has been played.
    private var hero: Arc? {
        library.upNext(in: catalog).flatMap(catalog.arc(of:))
            ?? catalog.arcs.first { $0.part == 26 } ?? catalog.arcs.first
    }

    private var upNext: [Episode] {
        guard let next = library.upNext(in: catalog) else { return [] }
        return Array(catalog.queue(from: next).prefix(6))
    }

    private func heroView(_ arc: Arc, size: CGSize) -> some View {
        Artwork(arc: arc) {
            VStack(spacing: 12) {
                Text(arc.title(lang)).font(.largeTitle.bold())
                Text(arc.description(lang))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(3)
                if let next = library.nextEpisode(of: arc) {
                    PlayButton(title: tr("เล่น", "Play", lang) + " " + next.label(lang)) {
                        playback.play(next, in: catalog)
                    }
                }
                NavigationLink(value: arc) {
                    L("ดูทุกตอน", "All Episodes").font(.subheadline.weight(.semibold)).padding(8)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("all-episodes")
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 520)
            .padding(.horizontal, 24)
        }
        .frame(height: max(420, min(size.width * 1.35, size.height * 0.78)))
    }

    private var upNextShelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            L("ดูต่อ", "Continue Watching").font(.title3.bold()).padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(upNext) { ep in
                        Button { playback.play(ep, in: catalog) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                EpisodeStill(episode: ep)
                                Text("\(ep.arcName(lang)) · \(ep.label(lang))")
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(ep.title(lang)).font(.subheadline.weight(.semibold))
                            }
                            .lineLimit(1)
                            .frame(width: 230)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private func shelf(_ saga: String, _ arcs: [Arc]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Catalog.sagaTitle(saga, lang)).font(.title3.bold()).padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(arcs) { arc in
                        NavigationLink(value: arc) { PosterCard(arc: arc) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}

struct ArcView: View {
    let arc: Arc
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var playback: Playback
    @AppStorage("opth-lang") private var lang = "th"
    @State private var expanded = false

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Artwork(arc: arc) {
                        VStack(spacing: 8) {
                            Text(arc.title(lang)).font(.largeTitle.bold())
                            Text(facts).font(.footnote).foregroundStyle(.white.opacity(0.75))
                            if let next = library.nextEpisode(of: arc) {
                                PlayButton(title: playTitle(next)) { playback.play(next, in: catalog) }
                                    .padding(.top, 6)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    }
                    .frame(height: max(360, min(geo.size.width * 1.15, geo.size.height * 0.62)))

                    Text(arc.description(lang))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(expanded ? nil : 3)
                        .onTapGesture { withAnimation { expanded.toggle() } }
                        .padding(.horizontal, 20)

                    L("ตอนทั้งหมด", "Episodes").font(.title3.bold()).padding(.horizontal, 20)
                    ForEach(arc.episodes) { ep in
                        EpisodeRow(episode: ep).padding(.leading, 20).padding(.trailing, 8)
                    }
                }
                .padding(.bottom, 24)
            }
            .ignoresSafeArea(edges: .top)
        }
        .background(Color.black)
        .navigationBarTitleDisplayMode(.inline)
        .clearBarOverArtwork()
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { arc.episodes.forEach(downloads.download) } label: {
                        Label(tr("ดาวน์โหลดทั้งหมด", "Download All", lang), systemImage: "arrow.down.circle")
                    }
                    Button { library.setWatched(arc.episodes, true) } label: {
                        Label(tr("ทำเครื่องหมายว่าดูแล้วทั้งหมด", "Mark All as Watched", lang), systemImage: "checkmark.circle")
                    }
                    Button { library.setWatched(arc.episodes, false) } label: {
                        Label(tr("ทำเครื่องหมายว่ายังไม่ได้ดู", "Mark All as Unwatched", lang), systemImage: "eye.slash")
                    }
                } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel(Text(tr("เพิ่มเติม", "More", lang)))
            }
        }
    }

    private var facts: String {
        let minutes = arc.episodes.reduce(0) { $0 + $1.seconds } / 60
        return "\(Catalog.sagaTitle(arc.saga, lang)) · \(arc.episodes.count) \(tr("ตอน", "episodes", lang)) · "
            + "\(minutes / 60) \(tr("ชม.", "h", lang)) \(minutes % 60) \(tr("นาที", "min", lang))"
    }

    private func playTitle(_ ep: Episode) -> String {
        (library.isStarted(ep) ? tr("ดูต่อ", "Resume", lang) : tr("เล่น", "Play", lang)) + " " + ep.label(lang)
    }
}

struct DownloadsView: View {
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var downloads: Downloads
    @AppStorage("opth-lang") private var lang = "th"

    private var episodes: [Episode] {
        catalog.arcs.flatMap(\.episodes).filter {
            downloads.isDownloaded($0) || downloads.active[$0.fileName] != nil
                || downloads.failed.contains($0.fileName)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if episodes.isEmpty {
                    EmptyState(icon: "arrow.down.circle",
                               title: tr("ยังไม่มีวิดีโอ", "No Downloads", lang),
                               message: tr("ดาวน์โหลดไว้ดูตอนไม่มีอินเทอร์เน็ตได้ แตะลูกศรข้างแต่ละตอน",
                                           "Tap the arrow next to an episode to watch it offline.", lang))
                } else {
                    List {
                        Section {
                            ForEach(episodes) { ep in
                                EpisodeRow(episode: ep, showsArc: true)
                                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 4))
                                    .swipeActions {
                                        Button(tr("ลบ", "Delete", lang), role: .destructive) {
                                            downloads.cancel(ep)
                                            downloads.delete(ep)
                                        }
                                    }
                            }
                        } footer: {
                            Text(tr("ใช้พื้นที่", "Using", lang) + " " + ByteCountFormatter.string(
                                fromByteCount: episodes.reduce(0) { $0 + downloads.size($1) },
                                countStyle: .file))
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(tr("ดาวน์โหลด", "Downloads", lang))
        }
    }
}

struct SearchView: View {
    @EnvironmentObject private var catalog: Catalog
    @AppStorage("opth-lang") private var lang = "th"
    @State private var query = ""

    private var text: String { query.trimmingCharacters(in: .whitespaces) }
    private func hit(_ fields: String...) -> Bool {
        fields.contains { $0.localizedCaseInsensitiveContains(text) }
    }
    private var arcs: [Arc] {
        text.isEmpty ? catalog.arcs : catalog.arcs.filter { hit($0.name, $0.nameTH) }
    }
    private var episodes: [Episode] {
        text.isEmpty ? [] : Array(catalog.arcs.flatMap(\.episodes).filter {
            hit($0.titleEN, $0.titleTH, "\($0.arc) \($0.number)", "\($0.arcTH) \($0.number)")
        }.prefix(40))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)],
                              spacing: 16) {
                        ForEach(arcs) { arc in
                            NavigationLink(value: arc) { GridPoster(arc: arc) }.buttonStyle(.plain)
                        }
                    }
                    ForEach(episodes) { EpisodeRow(episode: $0, showsArc: true) }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .overlay {
                if arcs.isEmpty && episodes.isEmpty {
                    EmptyState(icon: "magnifyingglass", title: tr("ไม่พบผลลัพธ์", "No Results", lang),
                               message: tr("ลองค้นด้วยชื่อภาคหรือชื่อตอน", "Try an arc or episode name.", lang))
                }
            }
            .navigationTitle(tr("ค้นหา", "Search", lang))
            .navigationDestination(for: Arc.self) { ArcView(arc: $0) }
            .searchable(text: $query, prompt: tr("ภาคหรือชื่อตอน", "Arcs and episodes", lang))
        }
    }
}

private struct GridPoster: View {
    let arc: Arc
    @AppStorage("opth-lang") private var lang = "th"
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear.aspectRatio(2 / 3, contentMode: .fit)
                .overlay { RemoteImage(url: arc.posterURL(width: 400) ?? arc.episodes.first?.thumbnailURL) }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(arc.title(lang)).font(.footnote.weight(.medium)).lineLimit(1)
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("opth-lang") private var lang = "th"
    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(tr("ภาษา", "Language", lang), selection: $lang) {
                        Text("ไทย").tag("th")
                        Text("English").tag("en")
                    }
                }
                SubtitleSettings()
                Section {} footer: {
                    // For finding out what went wrong on a real device.
                    Text("One Pace TH \(version) · PiP: \(PiPSubtitlesReport())")
                        .accessibilityIdentifier("pip-report")
                }
            }
            .navigationTitle(tr("ตั้งค่า", "Settings", lang))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("เสร็จ", "Done", lang)) { dismiss() }
                }
            }
        }
    }
}

struct SubtitleSettings: View {
    @AppStorage("opth-lang") private var lang = "th"
    @AppStorage("opth-sub-size") private var size = 1.0
    @AppStorage("opth-sub-color") private var color = "white"

    static let colors: [(id: String, th: String, en: String, color: Color)] = [
        ("white", "ขาว", "White", .white), ("yellow", "เหลือง", "Yellow", .yellow),
        ("cyan", "ฟ้า", "Cyan", .cyan), ("green", "เขียว", "Green", .green), ("pink", "ชมพู", "Pink", .pink),
    ]

    var body: some View {
        Section {
            Text("ฉันจะเป็นราชาโจรสลัดให้ได้!")
                .font(.system(size: 19 * size, weight: .semibold))
                .foregroundStyle(Self.colors.first { $0.id == color }?.color ?? .white)
                .shadow(color: .black, radius: 2, y: 1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, minHeight: 80)
                .listRowBackground(Color(white: 0.25))
            Picker(tr("ขนาด", "Size", lang), selection: $size) {
                Text(tr("เล็ก", "Small", lang)).tag(0.75)
                Text(tr("ปกติ", "Medium", lang)).tag(1.0)
                Text(tr("ใหญ่", "Large", lang)).tag(1.3)
                Text(tr("ใหญ่มาก", "Extra Large", lang)).tag(1.6)
            }
            Picker(tr("สี", "Colour", lang), selection: $color) {
                ForEach(Self.colors, id: \.id) { Text(tr($0.th, $0.en, lang)).tag($0.id) }
            }
        } header: { Text(tr("ซับไตเติล", "Subtitles", lang)) }
    }
}
