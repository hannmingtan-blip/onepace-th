import SwiftUI

/// Clean Apple TV-style browse: arc list with season posters,
/// tap an arc for its episode list. Pure black, minimal chrome.
struct ContentView: View {
    @StateObject private var catalog = Catalog()
    @State private var search = ""
    @AppStorage("opth-lang") private var lang = "th"

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if let last = continueEpisode {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(tr("ดูต่อ", "Continue watching", lang))
                                .font(.title3.bold()).foregroundStyle(.white)
                            NavigationLink {
                                PlayerView(queue: queueFrom(last))
                            } label: {
                                HStack(spacing: 16) {
                                    Image(systemName: "play.circle.fill")
                                        .font(.largeTitle).foregroundStyle(.white)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(last.title).font(.body.bold())
                                            .foregroundStyle(.white)
                                        ProgressView(value: Library.fraction(last))
                                            .tint(.white)
                                    }
                                }
                                .padding(16)
                                .glassCapsule()
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.bottom, 10)
                    }
                    if !search.isEmpty {
                        ForEach(episodeResults) { ep in
                            NavigationLink {
                                PlayerView(queue: queueFrom(ep))
                            } label: {
                                HStack {
                                    Text(ep.title).foregroundStyle(.white)
                                    Spacer()
                                    if Library.isWatched(ep) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.green)
                                    }
                                }
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .glassCapsule()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if search.isEmpty, let hero = heroArc {
                        HeroBillboard(arc: hero)
                    }
                    ForEach(sagas, id: \.name) { saga in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(saga.name)
                                .font(.title3.bold()).foregroundStyle(.white)
                                .padding(.horizontal, 4)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 12) {
                                    ForEach(saga.arcs) { arc in
                                        NavigationLink(value: arc.name) {
                                            PosterCard(arc: arc)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(Color.black)
            .navigationTitle("One Pace TH")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Picker("", selection: $lang) {
                        Text("ไทย").tag("th")
                        Text("EN").tag("en")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 110)
                }
            }
            .searchable(text: $search, prompt: tr("ค้นหา", "Search", lang))
            .navigationDestination(for: String.self) { arcName in
                if let arc = catalog.arcs.first(where: { $0.name == arcName }) {
                    EpisodeListView(arc: arc)
                }
            }
            .navigationDestination(for: Episode.self) { ep in
                PlayerView(queue: [ep])
            }
            .overlay {
                if catalog.loading { ProgressView().tint(.white) }
                if let error = catalog.error {
                    VStack(spacing: 12) {
                        Text("โหลดไม่สำเร็จ").font(.headline)
                        Text(error).font(.footnote).opacity(0.7)
                        Button("ลองอีกครั้ง Retry") { Task { await catalog.load() } }
                    }
                    .foregroundStyle(.white)
                }
            }
            .task { await catalog.load() }
        }
        .preferredColorScheme(.dark)
    }

    private var continueEpisode: Episode? {
        guard let id = Library.lastEpisodeId else { return nil }
        return catalog.arcs.flatMap(\.episodes).first { $0.id == id }
    }

    private func queueFrom(_ ep: Episode) -> [Episode] {
        guard let arc = catalog.arcs.first(where: { $0.name == ep.arc }),
              let i = arc.episodes.firstIndex(where: { $0.id == ep.id })
        else { return [ep] }
        return Array(arc.episodes[i...])
    }

    private var episodeResults: [Episode] {
        catalog.arcs.flatMap(\.episodes)
            .filter { $0.title.localizedCaseInsensitiveContains(search) }
            .prefix(30).map { $0 }
    }

    private var heroArc: Arc? {
        catalog.arcs.last { $0.name == "Egghead" } ?? catalog.arcs.last
    }

    private var sagas: [(name: String, arcs: [Arc])] {
        let order = ["East Blue", "Arabasta", "Skypiea", "Water Seven",
                     "Thriller Bark", "Summit War", "Fishman Island",
                     "Dressrosa", "Four Emperors", "Final Saga", "Specials"]
        let grouped = Dictionary(grouping: filteredArcs) {
            Posters.saga(for: $0.name)
        }
        return order.compactMap { name in
            grouped[name].map { (name, $0) }
        }
    }

    private var filteredArcs: [Arc] {
        guard !search.isEmpty else { return catalog.arcs }
        return catalog.arcs.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }
}

enum Posters {
    static let parts: [String: Int] = [
        "Specials": 0, "Romance Dawn": 1, "Orange Town": 2, "Syrup Village": 3,
        "Gaimon": 4, "Baratie": 5, "Arlong Park": 6,
        "The Adventures of Buggy's Crew": 7, "Loguetown": 8,
        "Reverse Mountain": 9, "Whisky Peak": 10,
        "The Trials of Koby-Meppo": 11, "Little Garden": 12,
        "Drum Island": 13, "Alabasta": 14, "Jaya": 15, "Skypiea": 16,
        "Long Ring Long Land": 17, "Water Seven": 18, "Enies Lobby": 19,
        "Post-Enies Lobby": 20, "Thriller Bark": 21,
        "Sabaody Archipelago": 22, "Amazon Lily": 23, "Impel Down": 24,
        "The Adventures of the Straw Hats": 25, "Marineford": 26,
        "Post-War": 27, "Return to Sabaody": 28, "Fishman Island": 29,
        "Punk Hazard": 30, "Dressrosa": 31, "Zou": 32,
        "Whole Cake Island": 33, "Reverie": 34, "Wano": 35, "Egghead": 36
    ]

    static func saga(for arcName: String) -> String {
        switch parts[arcName] ?? 0 {
        case 0: return "Specials"
        case 1...8: return "East Blue"
        case 9...14: return "Arabasta"
        case 15...16: return "Skypiea"
        case 17...20: return "Water Seven"
        case 21: return "Thriller Bark"
        case 22...27: return "Summit War"
        case 28...29: return "Fishman Island"
        case 30...31: return "Dressrosa"
        case 32...35: return "Four Emperors"
        default: return "Final Saga"
        }
    }

    static func url(for arcName: String, width: Int = 240) -> URL? {
        guard let part = parts[arcName] else { return nil }
        let raw = "raw.githubusercontent.com/ladyisatis/OnePaceOrganizer/main/posters/\(part)/poster.png"
        return URL(string: "https://images.weserv.nl/?url=\(raw)&w=\(width)&output=jpg&q=80")
    }
}

struct ArcRow: View {
    let arc: Arc

    var body: some View {
        HStack(spacing: 16) {
            AsyncImage(url: Posters.url(for: arc.name)) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Color.white.opacity(0.08)
            }
            .frame(width: 56, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                Text(arc.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                Text("\(arc.episodes.count) ตอน · ดูแล้ว \(arc.episodes.filter { Library.isWatched($0) }.count) · เสียงญี่ปุ่น")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.white.opacity(0.35))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassCapsule()
        .contentShape(Rectangle())
    }
}

struct EpisodeListView: View {
    let arc: Arc

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                AsyncImage(url: Posters.url(for: arc.name, width: 800)) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    Color.white.opacity(0.08)
                }
                .frame(height: 220)
                .frame(maxWidth: .infinity)
                .clipped()

                ForEach(Array(arc.episodes.enumerated()), id: \.element.id) { index, ep in
                    NavigationLink {
                        PlayerView(queue: Array(arc.episodes[index...]))
                    } label: {
                        HStack(spacing: 16) {
                            Text("\(ep.number)")
                                .font(.title3.bold().monospacedDigit())
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 44, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ep.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.white)
                                Text(ThaiSubs.hasThai(ep) ? "ซับไทย · เสียงญี่ปุ่น" : "เสียงญี่ปุ่น")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                            Spacer()
                            if Library.isWatched(ep) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                            DownloadButton(episode: ep)
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Color.white.opacity(0.08))
                        .padding(.leading, 80)
                }
            }
        }
        .background(Color.black)
        .navigationTitle(arc.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}


struct DownloadButton: View {
    let episode: Episode
    @ObservedObject private var downloads = Downloads.shared

    var body: some View {
        if Downloads.isDownloaded(episode) {
            Button { downloads.delete(episode) } label: {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(.green)
            }
            .buttonStyle(.plain)
        } else if downloads.active[episode.id] != nil {
            ProgressView().tint(.white)
        } else {
            Button { downloads.download(episode) } label: {
                let failed = downloads.failed.contains(episode.id)
                Image(systemName: failed ? "exclamationmark.circle" : "arrow.down.circle")
                    .foregroundStyle(failed ? Color.red : Color.white.opacity(0.7))
            }
            .buttonStyle(.plain)
        }
    }
}


/// Netflix-style hero billboard with Liquid Glass actions.
struct HeroBillboard: View {
    let arc: Arc
    @AppStorage("opth-lang") private var lang = "th"

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: Posters.url(for: arc.name, width: 900)) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Color.white.opacity(0.08)
            }
            .frame(height: 380)
            .frame(maxWidth: .infinity)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.85)],
                           startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 10) {
                Text(arc.name).font(.largeTitle.bold()).foregroundStyle(.white)
                Text("\(arc.episodes.count) \(tr("ตอน", "episodes", lang)) · \(tr("เสียงญี่ปุ่น", "Japanese audio", lang))")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.85))
                HStack(spacing: 12) {
                    if let first = arc.episodes.first {
                        NavigationLink {
                            PlayerView(queue: arc.episodes)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill")
                                Text(tr("เล่น", "Play", lang)).bold()
                            }
                            .foregroundStyle(.black)
                            .padding(.horizontal, 26).padding(.vertical, 12)
                            .background(.white, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                    NavigationLink(value: arc.name) {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle")
                            Text(tr("ตอนทั้งหมด", "Episodes", lang)).bold()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20).padding(.vertical, 12)
                        .glassCapsule()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}

/// Netflix shelf poster card with glass caption + progress.
struct PosterCard: View {
    let arc: Arc
    @AppStorage("opth-lang") private var lang = "th"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AsyncImage(url: Posters.url(for: arc.name, width: 360)) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Color.white.opacity(0.08)
            }
            .frame(width: 132, height: 188)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            Text(arc.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text("\(arc.episodes.count) \(tr("ตอน", "episodes", lang))")
                .font(.caption).foregroundStyle(.white.opacity(0.55))
            let watched = arc.episodes.filter { Library.isWatched($0) }.count
            if watched > 0 {
                ProgressView(value: Double(watched),
                             total: Double(max(arc.episodes.count, 1)))
                    .tint(.red)
                    .frame(width: 132)
            }
        }
        .frame(width: 132)
    }
}
