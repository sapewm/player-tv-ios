import AVFoundation
import SwiftUI
import UIKit

@main
struct PlayerTVApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask =
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // First: crash catchers, how the previous run ended, life of the app (all in the log).
        RunMonitor.install()
        // Posters and logos: a large shared cache, reused even when the server says not to.
        URLCache.shared = URLCache(memoryCapacity: 64 << 20, diskCapacity: 512 << 20)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        return true
    }

    /// iOS wakes the app when a background (unlimited-speed) download ends while the app was closed.
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        AppLog.i("Téléchargement", "iOS réveille l'appli : fin d'un téléchargement en arrière-plan")
        MainActor.assumeIsolated {
            DownloadManager.shared.backgroundCompletion = completionHandler
        }
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientationLock
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
}

/// Onboarding until a profile exists, then the tabs; the player covers everything while a video is open.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var minute = 0
    private let clock = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        let _ = minute   // the automatic look follows the hour (re-evaluated every minute)
        let palette = Palette.of(model.ambiance)
        ZStack(alignment: .bottom) {
            palette.background.ignoresSafeArea()
            if model.profiles.isEmpty {
                OnboardingView(first: true)
            } else {
                MainTabs()
            }
            if !model.profiles.isEmpty && model.nowPlaying == nil {
                VStack { DownloadBanner(); Spacer() }.allowsHitTesting(false)
            }
            if let n = model.notice {
                Text(n).font(.subheadline.weight(.semibold)).foregroundColor(.white)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(Capsule().fill(Color(hex: 0x131A2B, alpha: 0.95)))
                    .padding(.bottom, 70)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.notice)
        .environment(\.palette, palette)
        .environment(\.layoutDirection, model.isRTL ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: model.lang))
        .preferredColorScheme(palette.isDark ? .dark : .light)
        .tint(palette.primary)
        .onReceive(clock) { _ in if model.ambiance == .auto { minute += 1 } }
        .modifier(DownloadAskModifier())
        .fullScreenCover(item: $model.nowPlaying) { req in
            PlayerScreen(request: req, model: model).environmentObject(model)
        }
    }
}

struct MainTabs: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var dm = DownloadManager.shared

    /// Favoris tab: downloads in progress, and series with new episodes.
    private var favBadge: Int { dm.items.filter(\.isActive).count + model.newSeries.count }

    var body: some View {
        let s = model.s
        TabView(selection: $model.selectedTab) {
            CatalogTab(section: .live)
                .tabItem { Label(s.live, systemImage: "dot.radiowaves.left.and.right") }.tag(0)
            CatalogTab(section: .movies)
                .tabItem { Label(s.movies, systemImage: "film") }.tag(1)
            SeriesTab()
                .tabItem { Label(s.series, systemImage: "rectangle.stack") }.tag(2)
            FavoritesView()
                .tabItem { Label(s.favorites, systemImage: "star") }.tag(3)
                .badge(favBadge)
            SettingsView()
                .tabItem { Label(s.settings, systemImage: "gearshape") }.tag(4)
        }
        .onAppear {
            model.ensure(.live)
            Task {
                try? await Task.sleep(nanoseconds: 800_000_000)
                model.ensure(.movies)
                model.ensure(.series)
            }
        }
    }
}
