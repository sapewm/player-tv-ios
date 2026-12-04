import SwiftUI

/// Connexion: an Xtream server (address, user, password) or an M3U playlist, checked before it is saved.
struct OnboardingView: View {
    let first: Bool
    var editing: SourceConfig?
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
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

    init(first: Bool, editing: SourceConfig? = nil) {
        self.first = first
        self.editing = editing
        if let e = editing {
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
        }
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
        AppLog.i("Connexion", "Vérification d'un profil \(type == .xtream ? "Xtream" : "M3U")")
        Task {
            let ok = await AppModel.verify(cfg)
            busy = false
            if ok {
                if let e = editing, let i = model.profiles.firstIndex(of: e), !e.sameSource(as: cfg) {
                    model.removeProfile(i)
                }
                model.addProfile(cfg)
                AppLog.i("Connexion", "Profil accepté")
                if !first { dismiss() }
            } else {
                error = model.s.badCreds
                AppLog.w("Connexion", "Profil refusé")
            }
        }
    }
}
