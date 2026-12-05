import SwiftUI

/// « Télécharger » on a film page or an episode row: shows the state of the download once asked.
struct DownloadButton: View {
    let id: String
    let make: () -> [DownloadItem]
    var compact = false
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var dm = DownloadManager.shared
    @Environment(\.palette) private var p

    var body: some View {
        let t = model.t
        let d = dm.item(id)
        Button {
            if let d, d.state == .failed { dm.retry(id) } else if d == nil { dm.request(make()) }
        } label: {
            HStack(spacing: 6) {
                icon(d)
                if !compact { Text(label(d, t)).lineLimit(1) }
            }
            .font(compact ? .title3 : .subheadline.bold())
            .foregroundColor(d?.state == .done ? p.primary : p.onSurface)
            .padding(.horizontal, compact ? 4 : 14).padding(.vertical, compact ? 4 : 10)
            .background(Capsule().fill(compact ? Color.clear : p.surfaceVariant))
        }
        .buttonStyle(.plain)
        .disabled(dm.checking || (d != nil && d?.state != .failed))
        .accessibilityLabel(label(d, t))
        .accessibilityIdentifier("download-\(id)")
    }

    @ViewBuilder private func icon(_ d: DownloadItem?) -> some View {
        if let d {
            if d.state == .done {
                Image(systemName: "checkmark.circle.fill")
            } else if d.state == .failed {
                Image(systemName: "exclamationmark.arrow.circlepath")
            } else {
                ZStack {
                    Circle().stroke(p.onSurfaceVariant.opacity(0.3), lineWidth: 3)
                    Circle().trim(from: 0, to: d.fraction).stroke(p.primary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 18, height: 18)
            }
        } else {
            Image(systemName: "arrow.down.circle")
        }
    }

    private func label(_ d: DownloadItem?, _ t: Tx) -> String {
        guard let d else { return dm.checking ? t.dlCheckingSize : t.download }
        switch d.state {
        case .done: return t.downloaded
        case .failed: return t.dlRetry
        case .downloading: return t.dlRunning("\(Int(d.fraction * 100)) %")
        case .saving: return t.dlSaving
        default: return t.dlQueued
        }
    }
}

/// The confirmation before a download: size, estimated time at the chosen speed, room on the phone.
struct DownloadAskModifier: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var dm = DownloadManager.shared

    func body(content: Content) -> some View {
        let t = model.t
        content.alert(t.dlAskTitle, isPresented: Binding(get: { dm.ask != nil }, set: { if !$0 { dm.ask = nil } }),
                      presenting: dm.ask) { a in
            if a.enoughSpace {
                Button(t.download) { dm.confirm(a) }
                Button(t.dlCancel, role: .cancel) {
                    AppLog.i("Téléchargement", "Confirmation annulée")
                    dm.ask = nil
                }
            } else {
                Button("OK", role: .cancel) { dm.confirm(a) }   // logs the refusal
            }
        } message: { a in
            Text(message(a, t))
        }
    }

    private func message(_ a: DownloadAsk, _ t: Tx) -> String {
        var lines: [String] = []
        let first = a.entries.first
        if a.entries.count == 1, let first { lines.append(first.fileName) } else { lines.append(t.dlEpisodes(a.entries.count)) }
        if !a.enoughSpace {
            lines.append(t.dlNoSpace(t.size(a.need), t.size(a.free ?? 0)))
            return lines.joined(separator: "\n")
        }
        if a.total > 0 { lines.append(t.dlAskSize(t.size(a.total))) }
        if a.unknown > 0 { lines.append(t.dlAskUnknown) }
        if dm.speedLimit > 0 {
            if let secs = DownloadManager.estimate(bytes: a.total, limit: dm.speedLimit) {
                lines.append(t.dlAskTime(t.duration(secs), t.mbps(Double(dm.speedLimit))))
            }
            lines.append(t.dlAskKeepOpen)
        } else {
            lines.append(t.dlAskUnlimited)
        }
        if dm.wifiOnly { lines.append(t.dlWifiOnly + " ✓") }
        return lines.joined(separator: "\n")
    }
}

/// Banner while a limited-speed download runs: the app has to stay open.
struct DownloadBanner: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var dm = DownloadManager.shared
    @Environment(\.palette) private var p

    var body: some View {
        if dm.foregroundRunning, let d = dm.items.first(where: { $0.state == .downloading }) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle.fill").foregroundColor(p.primary)
                Text(model.t.dlBanner("\(Int(d.fraction * 100)) %") + (dm.speed > 0 ? " · " + model.t.mbps(dm.speed / 1_000_000) : ""))
                    .font(.caption.weight(.semibold)).foregroundColor(p.onSurface).lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(p.surfaceVariant)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("download-banner")
        }
    }
}

/// Favoris > Téléchargés: progress, offline playback, delete, cancel, retry.
struct DownloadsList: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var dm = DownloadManager.shared
    @Environment(\.palette) private var p

    var body: some View {
        let t = model.t
        List {
            if dm.items.isEmpty {
                Text(t.dlEmpty).font(.body).foregroundColor(p.onSurfaceVariant).listRowBackground(p.surface)
            }
            ForEach(dm.items.sorted { $0.added > $1.added }) { d in
                DownloadRow(d: d) { open(d) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { dm.remove(d.id) } label: {
                            Label(d.state == .done ? t.dlDelete : t.dlCancel, systemImage: "trash")
                        }
                    }
                    .contextMenu {
                        if d.state == .failed { Button { dm.retry(d.id) } label: { Label(t.dlRetry, systemImage: "arrow.clockwise") } }
                        Button(role: .destructive) { dm.remove(d.id) } label: {
                            Label(d.state == .done ? t.dlDelete : t.dlCancel, systemImage: "trash")
                        }
                    }
            }
            Section {
                Text(t.dlWhereHint).font(.footnote).foregroundColor(p.onSurfaceVariant)
                Text(t.dlSettingsHint).font(.footnote).foregroundColor(p.onSurfaceVariant)
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("downloads-list")
        .task {
            // Screenshot run: plays the first finished download (offline playback).
            guard model.demoScreen == "downloadplay" else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            // A file of the app first (a video in Photos needs the full Photos access to be read back).
            let done = dm.items.filter { $0.state == .done }
            if let d = done.first(where: { $0.filePath != nil }) ?? done.first { open(d) }
        }
    }

    private func open(_ d: DownloadItem) {
        switch d.state {
        case .done:
            let item = dm.mediaItem(d)
            let queue = d.kind == .episode ? dm.downloadedEpisodes(d.seriesId) : []
            AppLog.i("Téléchargement", "Lecture hors connexion : « \(d.name) »")
            model.play(item, queue: queue)
        case .failed:
            dm.retry(d.id)
        default:
            break
        }
    }
}

struct DownloadRow: View {
    let d: DownloadItem
    let action: () -> Void
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var dm = DownloadManager.shared
    @Environment(\.palette) private var p

    var body: some View {
        let t = model.t
        Button(action: action) {
            HStack(spacing: 12) {
                RemoteImage(url: d.logo, systemPlaceholder: d.kind == .episode ? "play.rectangle" : "film", contentMode: .fill)
                    .frame(width: 44, height: 64)
                    .background(p.surfaceVariant)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(d.kind == .episode && !d.seriesName.isEmpty ? "\(d.seriesName) · \(d.name)" : d.name)
                        .font(.body.weight(.medium)).foregroundColor(p.onSurface).lineLimit(2)
                    Text(status(t)).font(.caption).foregroundColor(d.state == .failed ? .red : p.onSurfaceVariant).lineLimit(2)
                    if d.isActive && d.total > 0 {
                        ProgressView(value: d.fraction).tint(p.primary)
                    }
                }
                Spacer(minLength: 0)
                switch d.state {
                case .done: Image(systemName: "play.circle.fill").font(.title2).foregroundColor(p.primary)
                case .failed: Image(systemName: "arrow.clockwise.circle.fill").font(.title2).foregroundColor(p.primary)
                default: EmptyView()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(p.surface)
        .accessibilityIdentifier("dl-row-\(d.id)")
    }

    private func status(_ t: Tx) -> String {
        let sizes = d.total > 0 ? "\(t.size(d.received)) / \(t.size(d.total))" : t.size(d.received)
        switch d.state {
        case .queued: return t.dlQueued
        case .downloading:
            let sp = dm.speed > 0 ? " · " + t.mbps(dm.speed / 1_000_000) : ""
            return t.dlRunning("\(Int(d.fraction * 100)) %") + " · " + sizes + sp
        case .waiting:
            switch d.reason {
            case "playback": return t.dlWaitPlayback + " · " + sizes
            case "refused": return t.dlWaitRefused(EPGStore.clock(Date(timeIntervalSince1970: d.nextTry))) + " · " + sizes
            case "wifi": return t.dlWaitWifi + " · " + sizes
            case "offline": return t.dlWaitOffline + " · " + sizes
            default: return t.dlWaitApp + " · " + sizes
            }
        case .saving: return t.dlSaving
        case .done: return (d.photoId != nil ? (d.inAlbum == false ? t.dlInPhotosNoAlbum : t.dlInPhotos) : t.dlInFiles) + " · " + t.size(d.total > 0 ? d.total : d.received)
        case .failed:
            let why: String
            switch d.reason {
            case "space": why = t.dlWhySpace
            case "tries": why = t.dlWhyTries
            case "gone": why = t.dlWhyGone
            default: why = t.dlWhyError
            }
            return t.dlFailed(why)
        }
    }
}

/// Réglages > Téléchargements: maximum speed, Wi-Fi only.
struct DownloadSettingsSection: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var dm = DownloadManager.shared

    var body: some View {
        let t = model.t
        Section {
            Picker(t.dlSpeed, selection: $dm.speedLimit) {
                Text(t.mbps(1)).tag(1)
                Text(t.mbps(3)).tag(3)
                Text(t.mbps(5)).tag(5)
                Text(t.dlUnlimited).tag(0)
            }
            .accessibilityIdentifier("dl-speed")
            Toggle(t.dlWifiOnly, isOn: $dm.wifiOnly).accessibilityIdentifier("dl-wifi")
        } header: {
            Text(t.downloadsSettings)
        } footer: {
            Text(t.dlSettingsHint + "\n\n" + t.dlWhereHint)
        }
    }
}
