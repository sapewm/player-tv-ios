import SwiftUI

/// Poster, logo or episode picture from the server (cached by URLCache), with a quiet placeholder.
struct RemoteImage: View {
    let url: String
    var systemPlaceholder = "film"
    var contentMode: ContentMode = .fill
    @Environment(\.palette) private var p

    var body: some View {
        if let u = URL(string: url), !url.isEmpty, u.scheme?.hasPrefix("http") == true {
            AsyncImage(url: u, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                switch phase {
                case .success(let img): img.resizable().aspectRatio(contentMode: contentMode)
                default: placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        ZStack {
            p.surfaceVariant
            Image(systemName: systemPlaceholder).font(.title2).foregroundColor(p.onSurfaceVariant.opacity(0.7))
        }
    }
}

/// Watched bar under a poster or an episode: green when finished, amber while in progress.
struct ProgressStripe: View {
    let fraction: Double
    @Environment(\.palette) private var p

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.black.opacity(0.35))
                Rectangle().fill(fraction > 0.95 ? p.seen : p.inProgress).frame(width: g.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Loading / error / empty states shared by the sections.
struct StateMessage: View {
    let text: String
    var systemImage = "tray"
    var percent: Double?
    var loading = false
    var retry: (() -> Void)?
    @Environment(\.palette) private var p
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            if loading {
                ProgressView().scaleEffect(1.3)
            } else {
                Image(systemName: systemImage).font(.system(size: 40)).foregroundColor(p.onSurfaceVariant)
            }
            Text(text).font(.headline).foregroundColor(p.onSurface).multilineTextAlignment(.center)
            if let percent {
                Text(String(format: model.s.downloadingPct, String(Int(percent)))).font(.subheadline).foregroundColor(p.onSurfaceVariant)
            }
            if let retry {
                Button(model.s.retry, action: retry).buttonStyle(.borderedProminent)
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Star shown on favourite items.
struct FavBadge: View {
    @Environment(\.palette) private var p
    var body: some View {
        Image(systemName: "star.fill").font(.caption.bold()).foregroundColor(p.star)
            .padding(5).background(Circle().fill(Color.black.opacity(0.55)))
    }
}

extension View {
    /// Section background following the current look.
    func screenBackground(_ p: Palette) -> some View {
        self.scrollContentBackground(.hidden).background(p.background.ignoresSafeArea())
    }
}
