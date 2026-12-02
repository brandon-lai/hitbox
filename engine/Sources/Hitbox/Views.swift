import AppKit
import HitboxCore
import SwiftUI

/// The SwiftUI side's view of the app. Read from the host and settings; every change goes through the controller.
final class AppModel: ObservableObject {
    struct AppRow: Identifiable, Hashable {
        var id: String
        var name: String
        var why: String
        var off: Bool
    }

    struct PresetRow: Identifiable {
        var id: String
        var gate: Gate
    }

    struct Comparison {
        var watchingBackspaces = 0.0, fixingBackspaces = 0.0
        var watchingWPM = 0.0, fixingWPM = 0.0
        var watchingWords = 0, fixingWords = 0
    }

    @Published var mode: Mode = Settings.shared.mode
    @Published var preset = Settings.shared.preset
    @Published var permitted = false
    @Published var flashOn = Settings.shared.flashActive
    @Published var flashAutomatic = Settings.shared.flash == nil
    @Published var launchAtLogin = LaunchAtLogin.enabled
    @Published var yourWords: [String] = []
    @Published var apps: [AppRow] = []
    @Published var presets: [PresetRow] = []
    @Published var comparison = Comparison()
    @Published var storePath = ""

    weak var controller: Controller?

    func reload() {
        guard let controller else { return }
        let host = controller.host
        host.persist()
        mode = host.snapshot().mode
        preset = Settings.shared.preset
        permitted = controller.permitted
        flashOn = Settings.shared.flashActive
        flashAutomatic = Settings.shared.flash == nil
        launchAtLogin = LaunchAtLogin.enabled
        yourWords = host.store?.yourWords() ?? []
        storePath = host.store?.url.path ?? ""
        presets = EngineHost.presetOrder.filter { host.presets[$0] != nil }.map { PresetRow(id: $0, gate: controller.gate(for: $0)) }
        var c = Comparison()
        var watching = EngineStats(), fixing = EngineStats()
        for (key, s) in host.store?.totals() ?? [:] {
            if key.hasPrefix("shadow/") { watching.add(s) }
            if key.hasPrefix("wordEnd/") || key.hasPrefix("keystroke/") { fixing.add(s) }
        }
        c.watchingBackspaces = watching.backspacesPer100Keys; c.fixingBackspaces = fixing.backspacesPer100Keys
        c.watchingWPM = watching.wordsPerMinute; c.fixingWPM = fixing.wordsPerMinute
        c.watchingWords = watching.words; c.fixingWords = fixing.words
        comparison = c
        reloadApps()
    }

    func reloadApps() {
        let s = Settings.shared
        var rows: [AppRow] = Settings.defaultOff.map { AppRow(id: $0.id, name: $0.name, why: $0.why, off: s.isOff($0.id, appURL: nil)) }
        for id in s.userOff.sorted() where !rows.contains(where: { $0.id == id }) {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            let name = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
            rows.append(AppRow(id: id, name: name, why: "Added by you", off: true))
        }
        apps = rows.sorted { ($0.why == "Added by you" ? 0 : 1, $0.name) < ($1.why == "Added by you" ? 0 : 1, $1.name) }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        TabView {
            GeneralTab(model: model).tabItem { Label("General", systemImage: "keyboard") }
            AppsTab(model: model).tabItem { Label("Apps", systemImage: "square.grid.2x2") }
            WordsTab(model: model).tabItem { Label("Your words", systemImage: "character.book.closed") }
            NumbersTab(model: model).tabItem { Label("Your numbers", systemImage: "chart.bar") }
            PrivacyTab(model: model).tabItem { Label("Privacy", systemImage: "lock") }
        }
        .frame(width: 580, height: 500)
    }
}

struct GeneralTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Picker("Mode", selection: Binding(get: { model.mode }, set: { model.controller?.choose(mode: $0) })) {
                    Text("Watch only (shadow mode)").tag(Mode.shadow)
                    Text("Fix at word end").tag(Mode.wordEnd)
                    Text("Fix as I type (experimental)").tag(Mode.keystroke)
                }
                .pickerStyle(.radioGroup)
                Text(modeNote).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section {
                Picker("How careful", selection: Binding(get: { model.preset }, set: { model.controller?.choose(preset: $0) })) {
                    ForEach(model.presets) { Text($0.id.capitalized).tag($0.id) }
                }
                .pickerStyle(.segmented)
                Text("On 75,000 words of real laptop typing, Careful caught 20% of slips and made 0.7 wrong fixes per 1,000 words. Balanced caught 28% for 1.4; Eager caught 32% for 2.0. macOS autocorrect caught 48% for 25.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section {
                Toggle("Underline a word for a moment when it's fixed", isOn: Binding(get: { model.flashOn }, set: { model.controller?.setFlash($0) }))
                Text(model.flashAutomatic ? "On for your first week so you can see what it does, then off." : "You chose this.")
                    .font(.callout).foregroundStyle(.secondary)
                Toggle("Open Hitbox at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.controller?.setLaunchAtLogin($0) }))
                LabeledContent("Pause or resume", value: "⌃⌥⌘K")
            }
        }
        .formStyle(.grouped)
    }

    var modeNote: String {
        switch model.mode {
        case .shadow: return "Changes nothing. Counts the slips it would have fixed, so you can see whether it's worth turning on for the way you type."
        case .wordEnd: return "When you finish a word, a slip is swapped for the word you meant. One backspace right after puts back what you typed."
        case .keystroke: return "Also swaps a key as you press it, in the clearest cases. On real typing this caught a few more slips but made twice the wrong fixes."
        }
    }
}

struct AppsTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hitbox stays off in these apps. It's also off in password fields and games, while you hold ⌘, ⌃ or ⌥, and after a click or arrow key until you start a new word.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List {
                ForEach(model.apps) { app in
                    Toggle(isOn: Binding(get: { app.off }, set: { model.controller?.setApp(app.id, off: $0) })) {
                        VStack(alignment: .leading) {
                            Text(app.name)
                            Text(app.why).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            HStack {
                Spacer()
                Button("Turn off in another app…") { model.controller?.chooseAppToTurnOff() }
            }
        }
        .padding(20)
    }
}

struct WordsTab: View {
    @ObservedObject var model: AppModel
    @State private var newWord = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hitbox never changes these. A word joins on its own once you've typed it three times, or undone a fix on it twice. Words you've taught macOS with Learn Spelling are left alone too.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Add a word to leave alone", text: $newWord).onSubmit(add)
                Button("Add", action: add).disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if model.yourWords.isEmpty {
                VStack(spacing: 6) {
                    Text("No words yet").font(.headline)
                    Text("Names, slang and jargon you use will show up here.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.yourWords, id: \.self) { word in
                        HStack {
                            Text(word)
                            Spacer()
                            Button("Remove") { model.controller?.forget(word: word) }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove \(word)")
                        }
                    }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
            }
        }
        .padding(20)
    }

    func add() {
        let w = newWord.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty else { return }
        model.controller?.adopt(word: w)
        newWord = ""
    }
}

struct NumbersTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section("While watching") {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        Text("Setting").bold()
                        Text("Words").bold().gridColumnAlignment(.trailing)
                        Text("Slips caught").bold().gridColumnAlignment(.trailing)
                        Text("Wrong / 1,000").bold().gridColumnAlignment(.trailing)
                        Text("Gate").bold()
                    }
                    ForEach(model.presets) { row in
                        GridRow {
                            Text(row.id.capitalized)
                            Text(row.gate.words.formatted()).monospacedDigit()
                            Text(row.gate.words > 0 ? "\(Int((row.gate.caught * 100).rounded()))%" : "–").monospacedDigit()
                            Text(row.gate.words > 0 ? String(format: "%.1f", row.gate.wrong) : "–").monospacedDigit()
                            Label(gateLabel(row.gate), systemImage: row.gate.passes ? "checkmark.circle" : "circle.dashed")
                                .foregroundStyle(row.gate.passes ? Color.accentColor : Color.secondary)
                        }
                    }
                }
                Text("The gate: \(Gate.words.formatted()) words watched, at least 40% of the slips you corrected caught, and under 1 wrong fix per 1,000 words. Would-be fixes on words you kept can't be checked either way, so they aren't counted as caught or wrong.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Before and after") {
                LabeledContent("Backspaces per 100 keys", value: pair(model.comparison.watchingBackspaces, model.comparison.fixingBackspaces, "%.1f"))
                LabeledContent("Words per minute while typing", value: pair(model.comparison.watchingWPM, model.comparison.fixingWPM, "%.0f"))
                Text("Watching on the left, fixing on the right. It takes a few thousand words of each before the difference means anything.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    func gateLabel(_ g: Gate) -> String {
        if !g.enoughTyping { return "Watching" }
        return g.passes ? "Passes" : "Not yet"
    }

    func pair(_ a: Double, _ b: Double, _ f: String) -> String {
        let l = model.comparison.watchingWords > 0 ? String(format: f, a) : "–"
        let r = model.comparison.fixingWords > 0 ? String(format: f, b) : "–"
        return "\(l)  →  \(r)"
    }
}

struct PrivacyTab: View {
    @ObservedObject var model: AppModel
    @State private var confirmErase = false

    var body: some View {
        Form {
            Section("What Hitbox keeps") {
                Text("Counts: how many words, slips, fixes and backspaces, per day.")
                Text("Your slip pattern as letter pairs, like “typed w, meant e”.")
                Text("Fixes you undid, and unfamiliar words you typed, kept as salted hashes rather than text.")
                Text("The words you made yours, so you can see and remove them.")
                Text("Never the text you type. Hitbox makes no network connections.").bold()
            }
            Section {
                LabeledContent("Stored in", value: model.storePath).truncationMode(.middle)
                HStack {
                    Button("Show in Finder") { model.controller?.revealStore() }
                    Button("Export…") { model.controller?.exportData() }
                    Spacer()
                    Button("Erase everything…", role: .destructive) { confirmErase = true }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Erase everything Hitbox has learned?", isPresented: $confirmErase) {
            Button("Erase everything", role: .destructive) { model.controller?.eraseEverything() }
        } message: {
            Text("Your numbers, your words and your slip pattern are deleted. Hitbox starts over in watch-only mode.")
        }
    }
}

// MARK: - Onboarding

struct OnboardingView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(nsImage: StatusIcon.image(.watching))
                .resizable().frame(width: 44, height: 44)
                .foregroundStyle(Color(nsColor: Brand.mark))
                .accessibilityHidden(true)
            Text("Hitbox needs to see your keys").font(.title2.bold())
            Text("To notice a slip, Hitbox reads each key as you press it. macOS calls this Accessibility access.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                Label("Nothing leaves this Mac. Hitbox makes no network connections.", systemImage: "lock")
                Label("It keeps counts, never the text you type.", systemImage: "number")
                Label("It stays out of password fields, terminals and code editors.", systemImage: "hand.raised")
            }
            .labelStyle(IconColumnLabelStyle())
            .fixedSize(horizontal: false, vertical: true)
            Text("It starts by watching only. For your first couple of weeks it changes nothing, and shows you what it would have fixed.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Label(model.permitted ? "Access granted" : "Not allowed yet", systemImage: model.permitted ? "checkmark.circle.fill" : "circle.dashed")
                    .labelStyle(IconColumnLabelStyle())
                    .foregroundStyle(model.permitted ? Color(nsColor: Brand.mark) : Color.secondary)
                Spacer()
                if !model.permitted {
                    Button("Open Accessibility Settings") { model.controller?.requestPermission() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Start watching") { model.controller?.finishOnboarding() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(28)
        .frame(width: 460)
    }
}

/// Icons of different widths share one column, so every line of text starts at the same x.
private struct IconColumnLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.frame(width: 16)
            configuration.title
        }
    }
}
