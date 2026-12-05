import SwiftUI

/// Réglages: servers, account, lists, playback, language, look, log, about.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var adding = false
    @State private var editing: SourceConfig?
    @State private var removeAsk: Int?
    @State private var clearAsk: CatalogSection?
    @State private var showCategories = false
    /// v1.4: remote activation (« Recevoir un profil »), and the form when the profile received was refused.
    @ObservedObject private var relay = RelayClient.shared
    @State private var refusedProfile: RefusedProfile?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let s = model.s
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                serversSection
                if relay.enabled { relaySection.id("relay") }
                if model.activeSource?.type == .xtream { accountSection }
                listsSection
                Section(s.sortTitle) {
                    sortPicker(s.live, 0)
                    sortPicker(s.movies, 1)
                    sortPicker(s.series, 2)
                }
                Section(s.historyTitle) {
                    ForEach(CatalogSection.allCases, id: \.self) { sec in
                        Button(role: .destructive) { clearAsk = sec } label: { Text(sectionName(sec)) }
                    }
                }
                playbackSection
                subtitlesSection.id("subtitles")
                DownloadSettingsSection().listRowBackground(p.surface).id("downloads")
                Section {
                    NavigationLink { CategoriesSettingsView() } label: {
                        Label(model.t.categoriesSettings, systemImage: "eye.slash")
                    }
                    .accessibilityIdentifier("categories-settings")
                }
                .listRowBackground(p.surface)
                .id("categories")
                Section {
                    Picker(s.language, selection: $model.lang) {
                        Text("Français").tag("fr")
                        Text("English").tag("en")
                        Text("العربية").tag("ar")
                    }
                    Picker(s.ambiance, selection: $model.ambiance) {
                        Text(s.ambAuto).tag(Ambiance.auto)
                        Text(s.ambDay).tag(Ambiance.day)
                        Text(s.ambEvening).tag(Ambiance.evening)
                        Text(s.ambNight).tag(Ambiance.night)
                    }
                }
                .listRowBackground(p.surface)
                Section(footer: Text(model.t.logHint)) {
                    NavigationLink(s.logTitle) { LogView() }
                    let files = AppLog.shareables()
                    if !files.isEmpty {
                        ShareLink(items: files) { Label(s.shareLog, systemImage: "square.and.arrow.up") }
                    }
                }
                .listRowBackground(p.surface)
                .id("log")
                Section(s.about) {
                    HStack(spacing: 14) {
                        Image(p.isDark ? "LogoDark" : "LogoLight").resizable().scaledToFit().frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text(String(format: s.aboutText, AppInfo.version)).font(.footnote).foregroundColor(p.onSurfaceVariant)
                    }
                }
                .listRowBackground(p.surface)
            }
            .onAppear {
                // Screenshots: scroll to the section shown (-PTSettingsAnchor downloads / subtitles / categories / log).
                if let a = UserDefaults.standard.string(forKey: "PTSettingsAnchor") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { proxy.scrollTo(a, anchor: .top) }
                }
            }
            }
            .navigationTitle(s.settings)
            .navigationDestination(isPresented: $showCategories) { CategoriesSettingsView() }
            .onAppear {
                if model.demoScreen == "categories" && !showCategories { showCategories = true }
                // Screenshots: « Recevoir un profil » already touched.
                if UserDefaults.standard.bool(forKey: "PTRelayReceive") && relay.receiveUntil == nil { relay.startReceive() }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .background { relay.stopReceive("arrêtée (appli en arrière-plan)") }
            }
            .alert(model.t.relayAskTitle,
                   isPresented: Binding(get: { relay.offer != nil }, set: { if !$0 && relay.offer != nil { relay.offer = nil } }),
                   presenting: relay.offer) { o in
                Button(model.t.no, role: .cancel) { relay.refuse(o) }
                Button(model.t.yes) {
                    Task {
                        if !(await relay.accept(o)) { refusedProfile = RefusedProfile(config: o.config) }
                    }
                }
            } message: { o in
                Text(model.t.relayAsk(o.config.name.isEmpty ? o.config.label : o.config.name, Self.serverLabel(o.config)))
            }
            .sheet(item: $refusedProfile) { r in OnboardingView(first: false, prefill: r.config).environmentObject(model) }
            .screenBackground(p)
            .sheet(isPresented: $adding) { OnboardingView(first: false).environmentObject(model) }
            .sheet(item: $editing) { cfg in OnboardingView(first: false, editing: cfg).environmentObject(model) }
            .confirmationDialog(removeAsk.map { String(format: s.removeServerAsk, model.profiles[safe: $0]?.label ?? "") } ?? "",
                                isPresented: Binding(get: { removeAsk != nil }, set: { if !$0 { removeAsk = nil } }),
                                titleVisibility: .visible) {
                Button(s.removeServerDo, role: .destructive) {
                    if let i = removeAsk { model.removeProfile(i) }
                    removeAsk = nil
                }
                Button(s.cancel, role: .cancel) { removeAsk = nil }
            }
            .confirmationDialog(clearAsk.map { String(format: s.clearAsk, sectionName($0)) } ?? "",
                                isPresented: Binding(get: { clearAsk != nil }, set: { if !$0 { clearAsk = nil } }),
                                titleVisibility: .visible) {
                Button(s.clearDo, role: .destructive) {
                    if let sec = clearAsk {
                        model.clearHistory(sec)
                        model.show(String(format: s.cleared, sectionName(sec)))
                    }
                    clearAsk = nil
                }
                Button(s.cancel, role: .cancel) { clearAsk = nil }
            }
        }
    }

    private var serversSection: some View {
        let s = model.s
        return Section(s.myServers) {
            ForEach(Array(model.profiles.enumerated()), id: \.offset) { i, cfg in
                HStack {
                    Button { model.setActive(i) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: i == model.activeIndex ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(i == model.activeIndex ? p.primary : p.onSurfaceVariant)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cfg.label).foregroundColor(p.onSurface)
                                Text(cfg.type == .xtream ? s.xtream : s.m3u).font(.caption).foregroundColor(p.onSurfaceVariant)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Menu {
                        Button { editing = cfg } label: { Label(s.edit, systemImage: "pencil") }
                        Button(role: .destructive) { removeAsk = i } label: { Label(s.removeServerDo, systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).foregroundColor(p.primary)
                    }
                }
            }
            Button { adding = true } label: { Label(s.addServer, systemImage: "plus.circle.fill") }
        }
        .listRowBackground(p.surface)
    }

    /// Code of the device, « Recevoir un profil » (3 min at most, with a countdown and « Arrêter »).
    private var relaySection: some View {
        let t = model.t
        return Section {
            HStack {
                Text(t.relayCodeRow).foregroundColor(p.onSurface)
                Spacer()
                Text(relay.display)
                    .font(.system(.title3, design: .monospaced).weight(.bold))
                    .foregroundColor(p.primary)
                    .environment(\.layoutDirection, .leftToRight)
                    .textSelection(.enabled)
                    .accessibilityLabel(Text(relay.display))
                    .accessibilityIdentifier("device-code")
            }
            .contentShape(Rectangle())
            .onTapGesture {
                relay.copyCode()
                model.show(t.relayCopied)
            }
            if let end = relay.receiveUntil {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = max(Int(end.timeIntervalSince(ctx.date).rounded(.up)), 0)
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(t.relayReceiving(String(format: "%d:%02d", left / 60, left % 60)))
                            .foregroundColor(p.onSurfaceVariant)
                            .monospacedDigit()
                    }
                }
                Button(role: .destructive) { relay.stopReceive() } label: {
                    Label(t.relayStop, systemImage: "stop.circle")
                }
                .accessibilityIdentifier("relay-stop")
            } else {
                Button { relay.startReceive() } label: {
                    Label(t.relayReceive, systemImage: "antenna.radiowaves.left.and.right")
                }
                .accessibilityIdentifier("relay-receive")
            }
        } header: {
            Text(t.relaySection)
        } footer: {
            Text(t.relaySettingsHint)
        }
        .listRowBackground(p.surface)
    }

    /// « serveur 127.0.0.1:8099 » in the question (the M3U address without its query, which holds the password).
    static func serverLabel(_ c: SourceConfig) -> String {
        if c.type == .xtream { return SourceConfig.hostLabel(c.host) }
        guard let u = URL(string: c.m3uUrl), let h = u.host else { return "M3U" }
        return u.port.map { "\(h):\($0)" } ?? h
    }

    private var accountSection: some View {
        let s = model.s
        return Section(s.account) {
            if let a = model.account {
                row(s.status, a.status.isEmpty ? "—" : (a.status.lowercased() == "active" ? s.active : a.status.capitalized))
                row(s.expires, a.expiry.map { $0.formatted(.dateTime.day().month(.wide).year().locale(locale)) } ?? s.never)
                row(s.connections, a.maxConnections.isEmpty ? "—" : "\(a.activeConnections.isEmpty ? "0" : a.activeConnections) / \(a.maxConnections)")
            } else {
                HStack { ProgressView(); Text(s.loading).foregroundColor(p.onSurfaceVariant) }
            }
        }
        .listRowBackground(p.surface)
        .task(id: model.activeIndex) { await model.loadAccount() }
    }

    private var listsSection: some View {
        let s = model.s
        let dates = [model.live.value?.loadedAt, model.movies.value?.loadedAt, model.series.value?.loadedAt].compactMap { $0 }
        return Section(footer: Text(s.refreshHintIOS + "\n\n" + s.restartHintIOS)) {
            Button { model.refreshAll(); model.show(s.refreshing) } label: { Label(s.refreshLists, systemImage: "arrow.clockwise") }
            Button { model.restartConnection(); model.show(s.restarting) } label: { Label(s.restartConn, systemImage: "bolt.horizontal.circle") }
            if let d = dates.min(), d > .distantPast {
                Text(String(format: s.updatedAt, d.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(locale))))
                    .font(.footnote).foregroundColor(p.onSurfaceVariant)
            }
        }
        .listRowBackground(p.surface)
    }

    private var playbackSection: some View {
        let s = model.s
        return Section(s.playback) {
            Picker(s.audioDefault, selection: $model.audioLang) {
                Text(s.auto).tag("")
                ForEach(LanguageNames.codes, id: \.self) { Text(LanguageNames.display($0, lang: model.lang)).tag($0) }
            }
            Picker(s.subsDefault, selection: $model.subsLang) {
                Text(s.auto).tag("")
                Text(s.disabled).tag("off")
                ForEach(LanguageNames.codes, id: \.self) { Text(LanguageNames.display($0, lang: model.lang)).tag($0) }
            }
            Picker(s.endingLength, selection: $model.endingSec) {
                Text(s.disabled).tag(0)
                ForEach([30, 60, 90, 120, 180, 240, 300], id: \.self) { Text(String(format: s.seconds, String($0))).tag($0) }
            }
            Picker(s.speed, selection: $model.speed) {
                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { Text(String(format: "%g×", $0)).tag($0) }
            }
            row(s.engine, Engines.vlcVersion.map { "AVPlayer + VLC \($0)" } ?? "AVPlayer")
        }
        .listRowBackground(p.surface)
    }

    /// Size and background of the subtitles (AVPlayer and VLC); the delay is in the player (VLC).
    private var subtitlesSection: some View {
        let t = model.t
        return Section {
            Picker(t.subsSize, selection: $model.subsSize) {
                Text(t.subsSmall).tag(0)
                Text(t.subsNormal).tag(1)
                Text(t.subsLarge).tag(2)
                Text(t.subsXLarge).tag(3)
            }
            .accessibilityIdentifier("subs-size")
            Picker(t.subsBackground, selection: $model.subsBg) {
                Text(t.subsBgNone).tag(0)
                Text(t.subsBgShadow).tag(1)
                Text(t.subsBgOpaque).tag(2)
            }
            .accessibilityIdentifier("subs-bg")
        } header: {
            Text(t.subsStyle)
        } footer: {
            Text(t.subsStyleHint)
        }
        .listRowBackground(p.surface)
    }

    private func sortPicker(_ title: String, _ i: Int) -> some View {
        let s = model.s
        return Picker(title, selection: Binding(get: { model.sortModes[i] }, set: { model.sortModes[i] = $0 })) {
            Text(s.sortDefault).tag(0)
            Text(s.sortAz).tag(1)
            Text(s.sortZa).tag(2)
        }
        .listRowBackground(p.surface)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(p.onSurface)
            Spacer()
            Text(value).foregroundColor(p.onSurfaceVariant).multilineTextAlignment(.trailing)
        }
    }

    private var locale: Locale { Locale(identifier: model.lang == "ar" ? "ar-u-nu-latn" : model.lang) }

    private func sectionName(_ sec: CatalogSection) -> String {
        let s = model.s
        switch sec {
        case .live: return s.live
        case .movies: return s.movies
        case .series: return s.series
        }
    }
}

/// The last log lines, newest at the bottom (they contain the server, the user name and the password: v1.3).
struct LogView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var text = ""

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(text).font(.system(.caption2, design: .monospaced)).foregroundColor(p.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .textSelection(.enabled)
                Color.clear.frame(height: 1).id("end")
            }
            .onChange(of: text) { _ in proxy.scrollTo("end", anchor: .bottom) }
        }
        .navigationTitle(model.s.logTitle)
        .navigationBarTitleDisplayMode(.inline)
        .screenBackground(p)
        .task {
            text = await Task.detached {
                let all = AppLog.files().reversed().compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
                return String(all.suffix(60_000))
            }.value
        }
    }
}

/// A profile received from the relay that the server refused: the form opens with it (sheet item).
struct RefusedProfile: Identifiable {
    let id = UUID()
    let config: SourceConfig
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
