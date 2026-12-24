import SwiftUI

extension View {
    /// Liquid Glass on iOS 26, frosted material before that.
    @ViewBuilder func glass<S: Shape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
        #else
        background(.ultraThinMaterial, in: shape)
        #endif
    }
}

extension View {
    /// iOS 26 fades content under its floating buttons. Earlier versions need
    /// their usual bar, which appears once the page is scrolled.
    @ViewBuilder func clearBarOverArtwork() -> some View {
        if #available(iOS 26.0, *) { toolbarBackground(.hidden, for: .navigationBar) } else { self }
    }
}

/// Text that follows the app's language setting.
struct L: View {
    let th: String, en: String
    @AppStorage("opth-lang") private var lang = "th"
    init(_ th: String, _ en: String) { self.th = th; self.en = en }
    var body: some View { Text(tr(th, en, lang)) }
}

struct RemoteImage: View {
    let url: URL?
    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Rectangle().fill(Color(.secondarySystemBackground))
            }
        }
    }
}

struct PosterCard: View {
    let arc: Arc
    @AppStorage("opth-lang") private var lang = "th"
    @ScaledMetric private var width: CGFloat = 124

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay {
                    if arc.hasPoster {
                        RemoteImage(url: arc.posterURL(width: 400))
                    } else {
                        RemoteImage(url: arc.episodes.first?.thumbnailURL)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(arc.title(lang))
                .font(.footnote.weight(.medium))
                .lineLimit(1)
            Text("\(arc.episodes.count) \(tr("ตอน", "episodes", lang))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: min(width, 180))
    }
}

/// 16:9 still with a progress bar or watched tick.
struct EpisodeStill: View {
    let episode: Episode
    @EnvironmentObject private var library: Library

    var body: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { RemoteImage(url: episode.thumbnailURL) }
            .overlay(alignment: .bottom) {
                if library.isStarted(episode) {
                    ProgressLine(value: library.fraction(episode)).padding(8)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if library.isWatched(episode) {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white)
                        .padding(6)
                        .accessibilityLabel(L("ดูแล้ว", "Watched").text)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

extension L {
    /// For modifiers that take a Text.
    var text: Text { Text(tr(th, en, UserDefaults.standard.string(forKey: "opth-lang") ?? "th")) }
}

struct ProgressLine: View {
    let value: Double
    var body: some View {
        GeometryReader { geo in
            Capsule().fill(.white.opacity(0.35))
                .overlay(alignment: .leading) {
                    Capsule().fill(.white).frame(width: geo.size.width * min(max(value, 0), 1))
                }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

struct EpisodeRow: View {
    let episode: Episode
    var showsArc = false
    @AppStorage("opth-lang") private var lang = "th"
    @ScaledMetric private var stillWidth: CGFloat = 128
    @EnvironmentObject private var catalog: Catalog
    @EnvironmentObject private var playback: Playback
    @EnvironmentObject private var library: Library

    var body: some View {
        HStack(spacing: 12) {
            Button { playback.play(episode, in: catalog) } label: {
                HStack(spacing: 12) {
                    EpisodeStill(episode: episode).frame(width: min(stillWidth, 170))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(showsArc ? "\(episode.arcName(lang)) · \(episode.label(lang))"
                                      : episode.label(lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(episode.title(lang))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("episode-\(episode.fileName)")
            DownloadButton(episode: episode)
        }
        .contextMenu {
            Button {
                library.setWatched([episode], !library.isWatched(episode))
            } label: {
                if library.isWatched(episode) {
                    Label(tr("ทำเครื่องหมายว่ายังไม่ได้ดู", "Mark as Unwatched", lang), systemImage: "eye.slash")
                } else {
                    Label(tr("ทำเครื่องหมายว่าดูแล้ว", "Mark as Watched", lang), systemImage: "checkmark.circle")
                }
            }
        }
    }

    private var detail: String {
        let time = "\(episode.minutes) \(tr("นาที", "min", lang))"
        return ThaiSubs.hasThai(episode) ? time + " · " + tr("ซับไทย", "Thai subs", lang)
                                         : time + " · " + tr("ซับอังกฤษ", "English subs", lang)
    }
}

struct DownloadButton: View {
    let episode: Episode
    @AppStorage("opth-lang") private var lang = "th"
    @EnvironmentObject private var downloads: Downloads
    @State private var confirmDelete = false

    var body: some View {
        Button(action: tap) {
            Group {
                if let fraction = downloads.active[episode.fileName] {
                    ZStack {
                        Circle().stroke(.white.opacity(0.25), lineWidth: 2.5)
                        Circle().trim(from: 0, to: max(0.03, fraction))
                            .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        RoundedRectangle(cornerRadius: 1.5).frame(width: 7, height: 7)
                    }
                    .frame(width: 22, height: 22)
                } else if downloads.isDownloaded(episode) {
                    Image(systemName: "checkmark.circle.fill")
                } else if downloads.failed.contains(episode.fileName) {
                    Image(systemName: "exclamationmark.arrow.circlepath").foregroundStyle(.orange)
                } else {
                    Image(systemName: "arrow.down.circle")
                }
            }
            .font(.title3)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(Text(label))
        .confirmationDialog(tr("ลบวิดีโอที่ดาวน์โหลด?", "Remove download?", lang),
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(tr("ลบ", "Remove", lang), role: .destructive) { downloads.delete(episode) }
            Button(tr("ยกเลิก", "Cancel", lang), role: .cancel) {}
        }
    }

    private func tap() {
        if downloads.active[episode.fileName] != nil { downloads.cancel(episode) }
        else if downloads.isDownloaded(episode) { confirmDelete = true }
        else { downloads.download(episode) }
    }

    private var label: String {
        if downloads.active[episode.fileName] != nil { return tr("หยุดดาวน์โหลด", "Stop download", lang) }
        if downloads.isDownloaded(episode) { return tr("ลบวิดีโอที่ดาวน์โหลด", "Remove download", lang) }
        return tr("ดาวน์โหลด", "Download", lang)
    }
}

/// White play button, as on an Apple TV app title page.
struct PlayButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "play.fill")
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: 360, minHeight: 50)
                .padding(.horizontal, 16)
                .background(.white, in: Capsule())
                .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("play")
    }
}

/// The drawing inside an arc's poster, without its paper frame, fading to black.
struct Artwork<Content: View>: View {
    let arc: Arc
    @ViewBuilder var content: Content
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width * 1.125
            Group {
                if arc.hasPoster {
                    RemoteImage(url: arc.posterURL(width: 1000))
                        .frame(width: width, height: width * 1.5)
                        .offset(x: -width * 0.055, y: -width * 0.055)
                } else {
                    RemoteImage(url: arc.episodes.first?.thumbnailURL)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
            .overlay {
                LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0),
                                       .init(color: .clear, location: 0.22),
                                       .init(color: .clear, location: 0.38),
                                       .init(color: .black.opacity(0.75), location: 0.64),
                                       .init(color: .black, location: 0.86)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .accessibilityHidden(true)
        .overlay(alignment: .bottom) { content }
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 48)).foregroundStyle(.secondary)
            Text(title).font(.title2.bold())
            Text(message).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
