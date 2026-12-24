import SwiftUI

@main
struct OnePaceTHApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var catalog = Catalog()
    @StateObject private var playback = Playback()

    init() {
        // Posters and thumbnails: keep them between launches.
        URLCache.shared = URLCache(memoryCapacity: 50_000_000, diskCapacity: 300_000_000)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(catalog)
                .environmentObject(playback)
                .environmentObject(Library.shared)
                .environmentObject(Downloads.shared)
                .preferredColorScheme(.dark)
                .tint(.white)
        }
    }
}

/// Browsing is portrait on iPhone; video turns to landscape, even with the
/// rotation lock on.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientations: UIInterfaceOrientationMask = browsing
    static var browsing: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
    }

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientations
    }

    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        Downloads.shared.backgroundDone = completionHandler
    }

    @MainActor static func use(_ mask: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        orientations = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}

/// The video being shown, if any. Any screen can start one.
@MainActor
final class Playback: ObservableObject {
    struct Request: Identifiable {
        let id = UUID()
        let queue: [Episode]
    }
    @Published var request: Request?

    func play(_ ep: Episode, in catalog: Catalog) {
        request = Request(queue: catalog.queue(from: ep))
    }
}
