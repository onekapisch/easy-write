import AppKit
import ApplicationServices

/// Every way of using Easy Write (hot-keys, panel tiles, the Bar, the reader card, the welcome
/// practice field) goes through here, so permission checks, the HUD, history and stats behave
/// the same everywhere.
@MainActor
final class Runner {
    static let shared = Runner()
    static let didReplace = Notification.Name("EasyWriteDidReplace")

    let replacer = Replacer()
    private let llm = LLMTranslator.shared
    private let hud = NotchHUD.shared
    private var store: Store { Store.shared }

    /// The last app that was frontmost before Easy Write, kept by AppDelegate.
    weak var lastApp: NSRunningApplication?

    private var currentJob: Task<Void, Never>?

    /// Text the user selected, and where it came from.
    struct Captured {
        let text: String
        let app: NSRunningApplication?
        let appName: String
        let bundleID: String?
        let words: Int
        let detected: LanguageDetector.Guess?
        let anchor: NSRect?
        let mouse: NSPoint
        var target: Replacer.SelectionTarget? = nil

        var isOwnApp: Bool { bundleID == Bundle.main.bundleIdentifier && bundleID != nil }
    }

    /// Where ⌥⌘T goes for a given selection.
    struct Plan {
        let lang: Lang
        let tone: Tone
        let reversed: Bool
        var label: String { reversed ? String(localized: "\(lang.displayName) · translated back") : "\(lang.displayName) · \(tone.title)" }
    }

    enum Delivery {
        case replace
        case reader(ReaderPanel.Header, speech: String, editable: Bool)
    }

    // MARK: Entry points

    /// ⌥⌘T. Into the target language, or back into your own when the text is already in it.
    func translateSmart() {
        guard let c = capture() else { return }
        let plan = plan(for: c)
        if store.previewBeforeReplace {
            BarController.shared.show(c, preselect: .translate(code: plan.lang.code, tone: plan.tone))
            return
        }
        perform(.translate(plan.lang, plan.tone), c, label: plan.label, kind: .translate,
                language: plan.lang.code, memory: nil, delivery: .replace)
    }

    /// Optional direct shortcuts for one tone. Remembered for the app it was used in.
    func translate(tone: Tone) {
        guard let c = capture() else { return }
        let lang = Languages.named(store.preference(for: c.bundleID)?.code ?? store.targetCode)
        if store.previewBeforeReplace {
            BarController.shared.show(c, preselect: .translate(code: lang.code, tone: tone))
            return
        }
        perform(.translate(lang, tone), c, label: "\(lang.displayName) · \(tone.title)", kind: .translate,
                language: lang.code, memory: (lang.code, tone), delivery: .replace)
    }

    /// ⌥⌘E. Into your own language, shown in the reader card.
    func read() {
        guard let c = capture() else { return }
        let home = Languages.named(store.homeCode)
        var target = home
        if let g = c.detected, g.code == home.code, LanguageDetector.isReliable(g, for: c.text) {
            // Already in your language: show it in the language you write to instead.
            let t = Languages.named(store.targetCode)
            target = t.code == home.code ? Languages.named("en") : t
        }
        let from = c.detected.flatMap { $0.confidence >= 0.5 ? Languages.named($0.code).displayName : nil }
        let header = ReaderPanel.Header.translation(from: from == target.displayName ? nil : from, to: target.displayName)
        perform(.translate(target, .natural), c, label: target.displayName, kind: .read, language: target.code,
                memory: nil, delivery: .reader(header, speech: target.code, editable: replacer.focusedIsEditable()))
    }

    /// ⌥⇧⌘T. Freeze the screen, let the user pick an area or a paragraph, read it with on-device
    /// text recognition and show it in your language. Needs Screen Recording, not Accessibility.
    func translateScreen() {
        if AppState.shared.busy {
            currentJob?.cancel()
            hud.problem(String(localized: "Stopped"))
            return
        }
        if ScreenSelector.shared.isActive { ScreenSelector.shared.cancel(); return }
        guard !BarController.shared.isOpen else { return }
        if let reason = llm.unavailableReason { hud.problem(reason.short); return }
        guard ScreenCapture.hasPermission else {
            hud.problem(String(localized: "Allow Screen Recording for Easy Write, then try again"))
            ScreenCapture.requestPermission()
            return
        }
        let home = Languages.named(store.homeCode)
        Task { @MainActor in
            let frames: [ScreenCapture.Frame]
            do { frames = try await ScreenCapture.freezeDisplays() } catch {
                hud.problem(String(localized: "Easy Write couldn’t capture the screen. Check Screen Recording in System Settings."))
                return
            }
            ReaderPanel.shared.close()
            store.dismissWhatsNew()        // they found it
            ScreenSelector.shared.begin(frames, targetName: home.displayName) { pick in
                guard let pick, !AppState.shared.busy else { return }
                let area = pick.globalRect
                self.translate(pick, from: ScreenCapture.app(at: NSPoint(x: area.midX, y: area.midY)))
            }
        }
    }

    private func translate(_ pick: ScreenSelector.Pick, from app: NSRunningApplication?) {
        guard let image = ScreenCapture.crop(pick.frame, to: pick.rect) else { return }
        let scale = pick.frame.scale
        let area = pick.globalRect
        AppState.shared.busy = true
        hud.working(String(localized: "Reading the screen"))
        currentJob = Task { @MainActor in
            defer { AppState.shared.busy = false; currentJob = nil }
            do {
                let reading = try await ScreenText.read(image, pointScale: scale)
                try Task.checkCancellation()
                let text = reading.text
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    hud.problem(String(localized: "No text found there. Try a larger area."))
                    return
                }
                let detected = LanguageDetector.detect(text)
                let home = Languages.named(store.homeCode)
                var target = home
                if let g = detected, g.code == home.code, LanguageDetector.isReliable(g, for: text) {
                    // Already in your language: show it in the language you write to instead.
                    let t = Languages.named(store.targetCode)
                    target = t.code == home.code ? Languages.named("en") : t
                }
                let from = detected.flatMap { $0.confidence >= 0.5 ? Languages.named($0.code).displayName : nil }
                hud.working(target.displayName, detail: String(localized: "from the screen"))
                let result = try await llm.run(text, job: .screen(target)) { i, n in
                    self.hud.working(target.displayName, detail: String(localized: "part \(i) of \(n)"))
                }
                try Task.checkCancellation()
                hud.hide()
                let header = ReaderPanel.Header.translation(from: from == target.displayName ? nil : from,
                                                            to: target.displayName)
                ReaderPanel.shared.show(result, original: text, header: header, speechCode: target.code,
                                        canReplace: false, at: NSPoint(x: area.minX, y: area.minY),
                                        fromScreen: true, avoiding: area, on: pick.frame.screen) {}
                let c = Captured(text: text, app: app, appName: app?.localizedName ?? String(localized: "this app"),
                                 bundleID: app?.bundleIdentifier, words: LanguageDetector.wordCount(text),
                                 detected: detected, anchor: area, mouse: NSPoint(x: area.minX, y: area.minY))
                // Only with a known source app, so History's exclusions can apply.
                if app != nil {
                    record(result, c, label: target.displayName, kind: .read, language: target.code, replaced: false)
                }
            } catch is CancellationError {
                // the HUD already says "Stopped"
            } catch {
                hud.problem(LLMTranslator.describe(error))
            }
        }
    }

    func run(_ action: WriteAction) {
        guard let c = capture() else { return }
        let delivery: Delivery = action.output == .replace && !store.previewBeforeReplace
            ? .replace
            : .reader(.action(action.name), speech: c.detected?.code ?? store.homeCode,
                      editable: replacer.focusedIsEditable())
        perform(.transform(action.instruction), c, label: action.name, kind: .action,
                language: nil, memory: nil, delivery: delivery)
    }

    /// ⌥⌘K.
    func openBar() {
        guard let c = capture() else { return }
        BarController.shared.show(c, preselect: nil)
    }

    func plan(for c: Captured) -> Plan {
        let pref = store.preference(for: c.bundleID)
        let target = Languages.named(pref?.code ?? store.targetCode)
        let tone = pref?.tone ?? store.defaultTone
        if store.twoWay, let g = c.detected, g.code == target.code, LanguageDetector.isReliable(g, for: c.text) {
            var home = Languages.named(store.homeCode)
            if home.code == target.code { home = Languages.named("en") }
            if home.code != target.code { return Plan(lang: home, tone: .natural, reversed: true) }
        }
        return Plan(lang: target, tone: tone, reversed: false)
    }

    // MARK: Finishing (also used by the Bar and the reader card)

    /// Pastes over the selection. Only into the app the text came from: if the user switched
    /// away while the model was working, the result goes on the clipboard instead of into
    /// whatever window happens to be in front now.
    func deliverReplace(_ result: String, _ c: Captured, label: String, kind: HistoryEntry.Kind,
                        language: String?, memory: (String, Tone)?, recordHistory: Bool = true) {
        let front = NSWorkspace.shared.frontmostApplication
        guard let app = c.app, front?.processIdentifier == app.processIdentifier,
              let target = c.target, replacer.replaceSelection(with: result, target: target) else {
            replacer.restoreClipboard()
            hud.problem(String(localized: "Selection changed or cannot be verified. Result shown instead."))
            ReaderPanel.shared.show(result, original: c.text, header: .action(label),
                                    speechCode: language ?? store.homeCode, canReplace: false,
                                    at: c.mouse, onReplace: {})
            return
        }
        // Posting a key is not an acknowledgement from the destination app.
        hud.done(String(localized: "Paste sent"), detail: String(localized: "\(c.words) words"), keycap: "⌘Z",
                 hint: String(localized: "to undo"))
        if let m = memory { store.remember(code: m.0, tone: m.1, for: c.bundleID, appName: c.appName) }
        if recordHistory {
            record(result, c, label: label, kind: kind, language: language, replaced: true)
        } else {
            store.recordUse(words: 0, language: nil, app: nil, replaced: true)
        }
        NotificationCenter.default.post(name: Self.didReplace, object: nil)
    }

    func deliverCopy(_ result: String, _ c: Captured, label: String, kind: HistoryEntry.Kind,
                     language: String?, memory: (String, Tone)?) {
        replacer.copyForUser(result)
        hud.done(String(localized: "Copied"), detail: label)
        if let m = memory { store.remember(code: m.0, tone: m.1, for: c.bundleID, appName: c.appName) }
        record(result, c, label: label, kind: kind, language: language, replaced: false)
    }

    func record(_ result: String, _ c: Captured, label: String, kind: HistoryEntry.Kind,
                language: String?, replaced: Bool) {
        guard !c.isOwnApp else { return }                // the welcome practice doesn't count
        store.recordUse(words: c.words, language: language, app: c.bundleID, replaced: replaced)
        HistoryStore.shared.add(HistoryEntry(kind: kind, label: label, appName: c.appName,
                                             source: c.text, result: result), bundleID: c.bundleID)
    }

    // MARK: Private

    /// Checks prerequisites, then copies the selection from the right app. Every early exit
    /// says why in the HUD, so a shortcut never silently does nothing.
    private func capture() -> Captured? {
        // Any Easy Write shortcut pressed while a job runs stops it. Long text can take a
        // while, and there should always be a way out.
        if AppState.shared.busy {
            currentJob?.cancel()
            hud.problem(String(localized: "Stopped"))
            return nil
        }
        // Another Easy Write shortcut while the screen overlay is up closes the overlay.
        if ScreenSelector.shared.isActive { ScreenSelector.shared.cancel(); return nil }
        guard !BarController.shared.isOpen else { return nil }
        guard AXIsProcessTrusted() else {
            hud.problem(String(localized: "Easy Write needs Accessibility"))
            WelcomeController.shared.show()
            return nil
        }
        if let reason = llm.unavailableReason { hud.problem(reason.short); return nil }

        // Our own welcome window holds a practice field; anywhere else in Easy Write, the user
        // means the app they were in before.
        let ownTarget = NSApp.isActive && NSApp.keyWindow?.identifier == WelcomeController.windowID
        var reactivated: NSRunningApplication?
        if NSApp.isActive && !ownTarget, let prev = lastApp {
            prev.activate()
            usleep(150_000)
            reactivated = prev
        }
        // frontmostApplication updates through the run loop, which the sleep above blocks, so
        // right after reactivating it can still report Easy Write. Use the app we activated.
        let app = ownTarget ? NSRunningApplication.current : (reactivated ?? NSWorkspace.shared.frontmostApplication)
        let mouse = NSEvent.mouseLocation
        let target = replacer.selectionTarget()
        guard let text = target?.text ?? replacer.selectedText(),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            replacer.restoreClipboard()
            hud.problem(String(localized: "Select text in an app that exposes its selection to Accessibility"))
            return nil
        }
        replacer.restoreClipboard()
        return Captured(text: text, app: app, appName: app?.localizedName ?? String(localized: "this app"),
                        bundleID: app?.bundleIdentifier, words: LanguageDetector.wordCount(text),
                        detected: LanguageDetector.detect(text), anchor: replacer.selectionBounds(), mouse: mouse,
                        target: target?.text == text ? target : nil)
    }

    private func perform(_ job: LLMTranslator.Job.Kind, _ c: Captured, label: String, kind: HistoryEntry.Kind,
                         language: String?, memory: (String, Tone)?, delivery: Delivery) {
        let job: LLMTranslator.Job = switch job {
        case .translate(let lang, let tone): .translate(lang, tone)
        case .transform(let instruction):    .transform(instruction)
        }
        AppState.shared.busy = true
        hud.working(label)
        currentJob = Task { @MainActor in
            defer { AppState.shared.busy = false; currentJob = nil }
            do {
                let result = try await llm.run(c.text, job: job) { i, n in
                    self.hud.working(label, detail: String(localized: "part \(i) of \(n)"))
                }
                try Task.checkCancellation()           // stopped while the last piece finished
                switch delivery {
                case .replace:
                    deliverReplace(result, c, label: label, kind: kind, language: language, memory: memory)
                case .reader(let header, let speech, let editable):
                    replacer.restoreClipboard()
                    hud.hide()
                    ReaderPanel.shared.show(result, original: c.text, header: header, speechCode: speech,
                                            canReplace: editable, at: c.mouse) {
                        self.deliverReplace(result, c, label: label, kind: kind, language: language,
                                            memory: memory, recordHistory: false)
                    }
                    record(result, c, label: label, kind: kind, language: language, replaced: false)
                }
            } catch is CancellationError {
                replacer.restoreClipboard()            // the HUD already says "Stopped"
            } catch {
                replacer.restoreClipboard()
                hud.problem(LLMTranslator.describe(error))
            }
        }
    }
}
