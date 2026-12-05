import SwiftUI

/// Connexion: an Xtream server (address, user, password) or an M3U playlist, checked before it is saved.
struct OnboardingView: View {
    let first: Bool
    var editing: SourceConfig?
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// v1.4: remote activation (device code shown on the first screen, polling of the relay).
    @ObservedObject private var relay = RelayClient.shared
    private var prefillFailed = false
    @State private var type: SourceConfig.Kind = .xtream
    @State private var name = ""
    @State private var host = ""
    @State private var user = ""
    @State private var password = ""
    @State private var m3u = ""
    @State private var reveal = false
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field { case name, host, user, password, m3u }

    /// `prefill`: a profile received from the relay whose check failed (shown with the usual error).
    init(first: Bool, editing: SourceConfig? = nil, prefill: SourceConfig? = nil) {
        self.first = first
        self.editing = editing
        self.prefillFailed = prefill != nil
        if let e = editing ?? prefill {
            _type = State(initialValue: e.type)
            _name = State(initialValue: e.name)
            _host = State(initialValue: e.host)
            _user = State(initialValue: e.username)
            _password = State(initialValue: e.password)
            _m3u = State(initialValue: e.m3uUrl)
        }
    }

    private var canConnect: Bool {
        guard !busy else { return false }
        if type == .xtream {
            return !host.trimmingCharacters(in: .whitespaces).isEmpty && !user.isEmpty && !password.isEmpty
        }
        return !m3u.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        let s = model.s
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        BrandMark(height: 40)
                        Text(s.sourceTitle).font(.title3.weight(.semibold)).foregroundColor(p.onSurface)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, first ? 30 : 6)

                    if first && relay.enabled { relayCard }

                    Picker("", selection: $type) {
                        Text(s.xtream).tag(SourceConfig.Kind.xtream)
                        Text(s.m3u).tag(SourceConfig.Kind.m3u)
                    }
                    .pickerStyle(.segmented)

                    VStack(spacing: 12) {
                        field(s.optionalName, text: $name, icon: "tag", kind: .name)
                        if type == .xtream {
                            field(s.serverHint, text: $host, icon: "server.rack", kind: .host, keyboard: .URL)
                            field(s.user, text: $user, icon: "person", kind: .user)
                            HStack(spacing: 10) {
                                Image(systemName: "key").foregroundColor(p.onSurfaceVariant).frame(width: 22)
                                Group {
                                    if reveal {
                                        TextField(s.password, text: $password)
                                    } else {
                                        SecureField(s.password, text: $password)
                                    }
                                }
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($focus, equals: .password)
                                .submitLabel(.go)
                                .onSubmit(connect)
                                Button { reveal.toggle() } label: {
                                    Image(systemName: reveal ? "eye.slash" : "eye").foregroundColor(p.onSurfaceVariant)
                                }
                                .accessibilityLabel(s.reveal)
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
                        } else {
                            field(s.m3uHint, text: $m3u, icon: "link", kind: .m3u, keyboard: .URL)
                        }
                    }

                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline).foregroundColor(p.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button(action: connect) {
                        HStack(spacing: 10) {
                            if busy { ProgressView().tint(p.onPrimary) }
                            Text(busy ? s.connecting : s.connect).font(.headline)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(!canConnect)

                    if first {
                        Picker(s.language, selection: $model.lang) {
                            Text("Français").tag("fr")
                            Text("English").tag("en")
                            Text("العربية").tag("ar")
                        }
                        .pickerStyle(.segmented)
                        .padding(.top, 10)
                    }
                }
                .padding(22)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground(p)
            .toolbar {
                if !first {
                    ToolbarItem(placement: .cancellationAction) { Button(s.cancel) { dismiss() } }
                }
            }
        }
        .onAppear {
            // Screenshot mode: the form filled with the local fake server.
            if first, let demo = UserDefaults.standard.string(forKey: "PTDemoFill"), host.isEmpty {
                host = demo; user = "demo"; password = "demo"
            }
            if prefillFailed && error == nil { error = model.s.badCreds }
            if first { relay.startWaiting() }
        }
        .onDisappear { if first { relay.stopWaiting() } }
        .onChange(of: scenePhase) { phase in
            guard first else { return }
            // Only while the screen is visible and the app in front; the counters start again from zero.
            if phase == .active { relay.startWaiting() } else if phase == .background { relay.stopWaiting() }
        }
        .onChange(of: relay.prefill) { received in
            // The profile received was refused by the server: the form shows it, with the usual error.
            guard first, let c = received?.config else { return }
            type = c.type; name = c.name; host = c.host; user = c.username; password = c.password; m3u = c.m3uUrl
            error = model.s.badCreds
        }
    }

    /// « Code de cet appareil : K7P2-9XQM », the help and the state of the polling. Touching the code copies it.
    private var relayCard: some View {
        let t = model.t
        return VStack(spacing: 8) {
            Text(t.relayCodeTitle).font(.headline).foregroundColor(p.onSurface)
            Text(relay.display)
                .font(.system(size: 38, weight: .bold, design: .monospaced))
                .foregroundColor(p.primary)
                .environment(\.layoutDirection, .leftToRight)
                .textSelection(.enabled)
                .accessibilityLabel(Text(relay.display))
                .accessibilityIdentifier("device-code")
                .onTapGesture {
                    relay.copyCode()
                    model.show(t.relayCopied)
                }
            Text(t.relayHelp).font(.subheadline).foregroundColor(p.onSurfaceVariant).multilineTextAlignment(.center)
            Text(t.relayTapToCopy).font(.caption).foregroundColor(p.onSurfaceVariant)
            Group {
                switch relay.phase {
                case .stopped:
                    Button { relay.restartWaiting() } label: {
                        Label(t.relayStopped, systemImage: "arrow.clockwise").font(.footnote.weight(.semibold))
                    }
                    .accessibilityIdentifier("relay-restart")
                case .checking:
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(t.relayChecking) }
                        .font(.footnote).foregroundColor(p.onSurfaceVariant)
                default:
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(t.relayWaiting) }
                        .font(.footnote).foregroundColor(p.onSurfaceVariant)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("relay-waiting")
                }
            }
            .padding(.top, 2)
            Text(t.relayOr).font(.footnote.weight(.semibold)).foregroundColor(p.onSurfaceVariant).padding(.top, 8)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(p.surface))
    }

    private func field(_ title: String, text: Binding<String>, icon: String, kind: Field,
                       keyboard: UIKeyboardType = .default) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundColor(p.onSurfaceVariant).frame(width: 22)
            TextField(title, text: text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: kind)
                .submitLabel(kind == .m3u ? .go : .next)
                .onSubmit {
                    switch kind {
                    case .name: focus = type == .xtream ? .host : .m3u
                    case .host: focus = .user
                    case .user: focus = .password
                    case .password, .m3u: connect()
                    }
                }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(p.surface))
        .environment(\.layoutDirection, kind == .name ? (model.isRTL ? .rightToLeft : .leftToRight) : .leftToRight)
    }

    private func connect() {
        guard canConnect else { return }
        focus = nil
        error = nil
        busy = true
        var cfg = SourceConfig()
        cfg.type = type
        cfg.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if type == .xtream {
            var h = host.trimmingCharacters(in: .whitespacesAndNewlines)
            if !h.lowercased().hasPrefix("http://") && !h.lowercased().hasPrefix("https://") { h = "http://" + h }
            cfg.host = h
            cfg.username = user.trimmingCharacters(in: .whitespacesAndNewlines)
            cfg.password = password
            cfg.xtreamExt = editing?.xtreamExt ?? "m3u8"
        } else {
            cfg.m3uUrl = m3u.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        Task {
            let ok = await model.verifyAndAdd(cfg, replacing: editing)
            busy = false
            if ok {
                if !first { dismiss() }
            } else {
                error = model.s.badCreds
            }
        }
    }
}
