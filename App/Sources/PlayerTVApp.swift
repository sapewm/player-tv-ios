import SwiftUI

@main
struct PlayerTVApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 16) {
                Image("LogoDark")
                Text("Player TV").font(.largeTitle.bold()).foregroundColor(.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color("LaunchBackground").ignoresSafeArea())
        }
    }
}

/// Kept tiny on purpose: the first CI run only proves the pipeline (XcodeGen, tests, IPA, screenshot).
enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
}
