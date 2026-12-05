import SwiftUI

/// What the PIN pad is for.
enum PinPurpose: Identifiable {
    case unlock               // open the locked categories
    case create               // first lock: choose the PIN (twice)
    case change               // current PIN, then the new one twice
    var id: Int { switch self { case .unlock: return 0; case .create: return 1; case .change: return 2 } }
}

/// A 4-digit PIN pad (big keys, works the same in every language).
struct PinPadView: View {
    let purpose: PinPurpose
    let done: (Bool) -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var digits = ""
    @State private var step = 0            // change: 0 old, 1 new, 2 confirm ; create: 1 new, 2 confirm
    @State private var first = ""
    @State private var error: String?

    var body: some View {
        let t = model.t
        VStack(spacing: 22) {
            HStack {
                Spacer()
                Button(model.t.dlCancel) { done(false) }.accessibilityIdentifier("pin-cancel")
            }
            Image(systemName: "lock.fill").font(.system(size: 34)).foregroundColor(p.primary)
            Text(prompt(t)).font(.title3.bold()).foregroundColor(p.onSurface).multilineTextAlignment(.center)
            HStack(spacing: 18) {
                ForEach(0..<4, id: \.self) { i in
                    Circle().fill(i < digits.count ? p.primary : p.surfaceVariant).frame(width: 18, height: 18)
                }
            }
            .accessibilityElement()
            .accessibilityIdentifier("pin-dots")
            .accessibilityValue("\(digits.count)")
            Text(error ?? " ").font(.subheadline.bold()).foregroundColor(p.error)
            VStack(spacing: 14) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["", "0", "⌫"]], id: \.self) { row in
                    HStack(spacing: 22) {
                        ForEach(row, id: \.self) { k in key(k) }
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            Spacer()
        }
        .padding(24)
        .screenBackground(p)
        .onAppear { step = purpose == .change ? 0 : (purpose == .create ? 1 : 0) }
    }

    @ViewBuilder private func key(_ k: String) -> some View {
        if k.isEmpty {
            Color.clear.frame(width: 72, height: 72)
        } else {
            Button { press(k) } label: {
                Text(k).font(.title.weight(.semibold)).foregroundColor(p.onSurface)
                    .frame(width: 72, height: 72).background(Circle().fill(p.surfaceVariant))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pin-\(k == "⌫" ? "del" : k)")
        }
    }

    private func prompt(_ t: Tx) -> String {
        switch purpose {
        case .unlock: return t.pinEnter
        case .create, .change:
            if purpose == .change && step == 0 { return t.pinOld }
            return step == 2 ? t.pinConfirm : t.pinCreate
        }
    }

    private func press(_ k: String) {
        if k == "⌫" { if !digits.isEmpty { digits.removeLast() }; return }
        guard digits.count < 4 else { return }
        digits += k
        error = nil
        if digits.count == 4 { complete() }
    }

    private func complete() {
        let code = digits
        let t = model.t
        digits = ""
        switch purpose {
        case .unlock:
            if model.unlockCategories(code) { done(true) } else { error = t.pinWrong }
        case .create, .change:
            if purpose == .change && step == 0 {
                if model.checkPin(code) { step = 1 } else { error = t.pinWrong; AppLog.w("Catégories", "Code PIN actuel incorrect") }
            } else if step == 1 {
                first = code
                step = 2
            } else if code == first {
                model.setPin(code)
                done(true)
            } else {
                error = t.pinMismatch
                step = 1
                first = ""
            }
        }
    }
}

/// A locked category, before the PIN.
struct LockedCategoryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var asking = false

    var body: some View {
        let t = model.t
        VStack(spacing: 16) {
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundColor(p.primary)
            Text(t.lockedCategory).font(.title3.bold()).foregroundColor(p.onSurface)
            Button(t.pinEnter) { asking = true }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .accessibilityIdentifier("unlock-category")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $asking) { PinPadView(purpose: .unlock) { _ in asking = false }.environmentObject(model) }
        .onAppear {
            AppLog.i("Catégories", "Catégorie verrouillée affichée : code PIN demandé")
            if UserDefaults.standard.bool(forKey: "PTDemoPin") { asking = true }   // screenshot of the PIN pad
        }
    }
}

/// Réglages > Catégories: each category Visible / Masquée / Verrouillée, per section; PIN code.
struct CategoriesSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @State private var section = CatalogSection.live
    @State private var filter = ""
    @State private var pinFor: PinPurpose?
    @State private var pendingLock: [(String, String)] = []   // (id, name) to lock once the PIN exists

    var body: some View {
        let t = model.t
        let cats = categories
        let adults = cats.filter { AppModel.isAdult($0.name) && model.catMode(section, $0.id) != 2 }
        List {
            Section {
                Picker("", selection: $section) {
                    Text(model.s.live).tag(CatalogSection.live)
                    Text(model.s.movies).tag(CatalogSection.movies)
                    Text(model.s.series).tag(CatalogSection.series)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("cat-section")
            } footer: {
                Text(t.catHint)
            }
            if !adults.isEmpty {
                Section {
                    Text(t.adultFound(adults.count)).font(.subheadline)
                    Button(t.adultLock) { lock(adults.map { ($0.id, $0.name) }) }
                        .accessibilityIdentifier("adult-lock")
                }
                .listRowBackground(p.surface)
            }
            Section {
                if cats.count > 12 {
                    TextField(model.s.filterCategories, text: $filter)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                if cats.isEmpty { Text(model.s.loading).foregroundColor(p.onSurfaceVariant) }
                ForEach(shown(cats)) { c in
                    HStack {
                        Text(c.name).foregroundColor(p.onSurface).lineLimit(2)
                        Spacer()
                        Menu {
                            Button(t.catVisible) { set(c, 0) }
                            Button(t.catHidden) { set(c, 1) }
                            Button(t.catLocked) { set(c, 2) }
                        } label: {
                            let m = model.catMode(section, c.id)
                            Label([t.catVisible, t.catHidden, t.catLocked][m],
                                  systemImage: ["eye", "eye.slash", "lock.fill"][m])
                                .font(.subheadline)
                        }
                        .accessibilityIdentifier("cat-mode-\(c.id)")
                    }
                    .listRowBackground(p.surface)
                }
            }
            if model.hasPin {
                Section {
                    Button(t.pinChange) { pinFor = .change }.accessibilityIdentifier("pin-change")
                }
                .listRowBackground(p.surface)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(t.categoriesSettings)
        .screenBackground(p)
        .onAppear { model.ensure(.live); model.ensure(.movies); model.ensure(.series) }
        .sheet(item: $pinFor) { purpose in
            PinPadView(purpose: purpose) { ok in
                pinFor = nil
                if ok && purpose == .create {
                    for (id, name) in pendingLock { model.setCatMode(section, id, 2, name: name) }
                }
                pendingLock = []
            }
            .environmentObject(model)
        }
    }

    private var categories: [Category] {
        switch section {
        case .live, .movies: return model.state(section).value?.categories ?? []
        case .series: return model.series.value?.categories ?? []
        }
    }

    private func shown(_ cats: [Category]) -> [Category] {
        let q = Fold.fold(filter.trimmingCharacters(in: .whitespaces))
        return q.isEmpty ? cats : cats.filter { Fold.fold($0.name).contains(q) }
    }

    private func set(_ c: Category, _ mode: Int) {
        if mode == 2 { lock([(c.id, c.name)]) } else { model.setCatMode(section, c.id, mode, name: c.name) }
    }

    /// Locking needs a PIN: the first time, the PIN is created, then the categories are locked.
    private func lock(_ list: [(String, String)]) {
        if model.hasPin {
            for (id, name) in list { model.setCatMode(section, id, 2, name: name) }
        } else {
            pendingLock = list
            pinFor = .create
        }
    }
}
