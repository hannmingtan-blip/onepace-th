import SwiftUI

/// Apple TV / Netflix / Crunchyroll-style browse: large title,
/// arc shelves of episode cards, clean black interface.
struct ContentView: View {
    @StateObject private var catalog = Catalog()
    @State private var search = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 30) {
                    ForEach(filteredArcs) { arc in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(arc.name)
                                .font(.title3.bold())
                                .padding(.horizontal, 20)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 14) {
                                    ForEach(arc.episodes) { ep in
                                        NavigationLink(value: ep) {
                                            EpisodeCard(episode: ep)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 20)
                            }
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .background(Color.black)
            .navigationTitle("One Pace TH")
            .searchable(text: $search, prompt: "ค้นหาภาค Search arcs")
            .navigationDestination(for: Episode.self) { ep in
                PlayerView(episode: ep)
            }
            .overlay {
                if catalog.loading { ProgressView().tint(.white) }
                if let error = catalog.error {
                    VStack(spacing: 12) {
                        Text("โหลดไม่สำเร็จ").font(.headline)
                        Text(error).font(.footnote).opacity(0.7)
                        Button("ลองอีกครั้ง Retry") { Task { await catalog.load() } }
                    }
                }
            }
            .task { await catalog.load() }
        }
    }

    private var filteredArcs: [Arc] {
        guard !search.isEmpty else { return catalog.arcs }
        return catalog.arcs.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }
}

struct EpisodeCard: View {
    let episode: Episode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(LinearGradient(colors: [.indigo.opacity(0.8), .black],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Text("\(episode.number)")
                    .font(.system(size: 44, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.9))
                if ThaiSubs.hasThai(episode) {
                    VStack {
                        Spacer()
                        HStack {
                            Text("ซับไทย")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(.yellow, in: Capsule())
                                .foregroundStyle(.black)
                            Spacer()
                        }
                        .padding(10)
                    }
                }
            }
            .frame(width: 150, height: 210)
            Text(episode.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text("JP audio · clean")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: 150)
    }
}
