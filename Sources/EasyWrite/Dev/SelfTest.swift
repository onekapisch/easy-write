import Foundation
import AppKit
import ApplicationServices
import SwiftUI

/// Dev tool: `EasyWrite --selftest` checks the logic that would fail silently if it broke:
/// long-text splitting, shared-link validation, settings migration, and Bar search.
/// No model, no UI, no real settings. Exits non-zero on any failure (release.sh relies on it).
@MainActor
enum SelfTest {
    private static var failures = 0
    private static var passes = 0

    static func run() async -> Int32 {
        pieces()
        actionLinks()
        migration()
        barSearch()
        screenLayout()
        screenPlacement()
        screenShortcut()
        studio()
        privacyDefaults()
        clipboardOwnership()
        selectionSafety()
        webKitSelectionCapture()
        historyPrivacy()
        await requestSafety()
        contextBudget()
        appearanceReadability()
        let evaluationDirectory = URL(fileURLWithPath: "/private/tmp/easywrite-evaluation-test")
        check(Eval.outputURL(environment: ["EW_EVAL_OUTPUT_DIRECTORY": evaluationDirectory.path])
              == evaluationDirectory.appendingPathComponent("easywrite-eval-results.csv"),
              "evaluation honors an explicit absolute candidate directory")
        check(Eval.outputURL(environment: ["EW_EVAL_OUTPUT_DIRECTORY": "relative"], temporaryDirectory: evaluationDirectory)
              == evaluationDirectory.appendingPathComponent("easywrite-eval-results.csv"),
              "evaluation rejects a relative override and retains the temporary-directory fallback")
        print("\n\(passes) passed, \(failures) failed")
        return failures == 0 ? 0 : 1
    }

    private static func check(_ ok: Bool, _ name: String) {
        if ok { passes += 1; print("  ✓ \(name)") } else { failures += 1; print("  ✗ \(name)") }
    }

    private static func appearanceReadability() {
        func resolved(_ color: Color, _ name: NSAppearance.Name) -> NSColor {
            var result = NSColor.black
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                result = NSColor(color).usingColorSpace(.sRGB)!
            }
            return result
        }
        func luminance(_ color: NSColor) -> Double {
            func linear(_ c: CGFloat) -> Double {
                let v = Double(c)
                return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent)
                + 0.0722 * linear(color.blueComponent)
        }
        for name in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua,
                     .accessibilityHighContrastDarkAqua] {
            let card = resolved(EW.cardFill, name)
            check(card.alphaComponent == 1, "\(name.rawValue): cards are opaque")
            check(resolved(EW.panelFill, name).alphaComponent == 1, "\(name.rawValue): panel foundation is opaque")
            for (label, color) in [("primary", EW.text), ("secondary", EW.dim), ("tertiary", EW.faint)] {
                let a = luminance(resolved(color, name)), b = luminance(card)
                let ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                check(ratio >= 4.5, "\(name.rawValue): \(label) text contrast >= 4.5:1")
                let control = luminance(resolved(EW.controlFill, name))
                check((max(a, control) + 0.05) / (min(a, control) + 0.05) >= 4.5,
                      "\(name.rawValue): \(label) control text contrast >= 4.5:1")
            }
            let fill = luminance(resolved(EW.accentFill, name))
            check(1.05 / (fill + 0.05) >= 4.5, "\(name.rawValue): selected control text contrast >= 4.5:1")
        }
        check(resolved(EW.text, .aqua) != resolved(EW.text, .darkAqua),
              "menu text distinguishes light and dark appearance")
    }

    private static func privacyDefaults() {
        let suite = "com.onekapisch.easywrite.selftest.privacy"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        check(!Store(defaults: defaults, legacy: nil).historyEnabled, "history needs explicit opt-in")
        defaults.set(true, forKey: "historyEnabled")
        check(!Store(defaults: defaults, legacy: nil).historyEnabled, "old implicit history setting is not consent")
    }

    private static func clipboardOwnership() {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        pb.setString("before", forType: .string)
        // A private pasteboard and injected keyboard sender never touch the real clipboard.
        var restores: [() -> Void] = []
        let element = AXUIElementCreateApplication(100)
        let target = Replacer.SelectionTarget(pid: 100, element: element, window: element,
                                              range: .characters(CFRange(location: 0, length: 4)), text: "text")
        var sent = 0
        var valid = true
        let replacer = Replacer(pasteboard: pb, command: { _ in sent += 1 },
                                schedule: { restores.append($0) }, targetIsCurrent: { _ in valid })
        check(replacer.replaceSelection(with: "selection", target: target), "verified target sends paste")
        pb.clearContents(); pb.setString("new user copy", forType: .string)
        replacer.restoreClipboard()
        check(pb.string(forType: .string) == "new user copy", "restore preserves a newer user copy")
        _ = replacer.replaceSelection(with: "result", target: target)
        pb.clearContents(); pb.setString("copy during paste", forType: .string)
        restores.forEach { $0() }
        check(pb.string(forType: .string) == "copy during paste", "delayed restore preserves external clipboard changes")
        _ = replacer.replaceSelection(with: "last", target: target)
        replacer.restoreClipboard()
        check(pb.string(forType: .string) == "copy during paste", "unchanged clipboard restores original formats")
        valid = false
        let previous = sent
        check(!replacer.replaceSelection(with: "unsafe", target: target) && sent == previous,
              "invalid target sends no paste")
        check(pb.string(forType: .string) == "copy during paste", "invalid target leaves clipboard unchanged")
        var validations = 0
        let racing = Replacer(pasteboard: pb, command: { _ in sent += 1 }, schedule: { restores.append($0) },
                              targetIsCurrent: { _ in validations += 1; return validations == 1 })
        check(!racing.replaceSelection(with: "unsafe", target: target) && sent == previous,
              "target change during clipboard preparation sends no paste")
        check(pb.string(forType: .string) == "copy during paste", "aborted paste restores owned temporary data")
    }

    private static func selectionSafety() {
        let element = AXUIElementCreateApplication(100)
        let other = AXUIElementCreateApplication(101)
        let target = Replacer.SelectionTarget(pid: 100, element: element, window: element,
                                              range: .characters(CFRange(location: 2, length: 4)), text: "text")
        check(Replacer.sameSelection(target, target), "same field and selection are eligible")
        var changed = target
        changed.element = other
        check(!Replacer.sameSelection(target, changed), "different field blocks replacement")
        changed = target; changed.window = other
        check(!Replacer.sameSelection(target, changed), "different window blocks replacement")
        changed = target; changed.range = .characters(CFRange(location: 3, length: 4))
        check(!Replacer.sameSelection(target, changed), "moved selection blocks replacement")
        changed = target; changed.text = "edit"
        check(!Replacer.sameSelection(target, changed), "edited text blocks replacement")
        changed = target; changed.pid = 101
        check(!Replacer.sameSelection(target, changed), "different process blocks replacement")
        check(!Replacer.sameSelection(nil, target) && !Replacer.sameSelection(target, nil),
              "unverifiable targets never auto-paste")
    }

    private static func webKitSelectionCapture() {
        let element = AXUIElementCreateApplication(100)
        // Synthetic opaque identities stand in for OS-owned WebKit marker objects.
        var marker = Data([1, 2, 3]) as CFData
        var selected = "Synthetic selection"
        var hasWindow = true
        var changeDuringRead = false
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        pb.setString("clipboard must stay untouched", forType: .string)
        let before = pb.changeCount
        let access = Replacer.Accessibility(focused: { element }, attribute: { _, name in
            switch name as String {
            case kAXWindowAttribute: return hasWindow ? element : nil
            case "AXSelectedTextMarkerRange": return marker
            default: return nil // Mail's AXWebArea has neither ordinary selected-text attribute.
            }
        }, parameter: { _, name, value in
            if name as String == "AXBoundsForTextMarkerRange", CFEqual(value, marker) {
                var rect = CGRect(x: 10, y: 20, width: 320, height: 24)
                return AXValueCreate(.cgRect, &rect)
            }
            guard name as String == "AXStringForTextMarkerRange", CFEqual(value, marker) else { return nil }
            if changeDuringRead { marker = Data([9]) as CFData }
            return selected as CFString
        })
        let replacer = Replacer(pasteboard: pb, accessibility: access)
        check(replacer.selectedText() == "Synthetic selection", "WebKit marker selection reads without Copy")
        check(replacer.selectionTarget()?.text == "Synthetic selection", "WebKit marker selection has a verifiable target")
        let original = replacer.selectionTarget()
        check(Replacer.sameSelection(original, replacer.selectionTarget()), "unchanged WebKit markers match")
        check(replacer.selectionBounds()?.width == 320 && replacer.selectionBounds()?.height == 24,
              "WebKit marker bounds position the Bar")
        marker = Data([1, 2, 4]) as CFData
        check(!Replacer.sameSelection(original, replacer.selectionTarget()), "moved WebKit markers block replacement of identical text")
        marker = Data([1, 2, 3]) as CFData
        selected = "Changed selection"
        check(!Replacer.sameSelection(original, replacer.selectionTarget()), "edited WebKit text blocks replacement")
        selected = ""
        check(replacer.selectedText() == nil && replacer.selectionTarget() == nil,
              "collapsed WebKit selection is not captured")
        selected = "Synthetic selection"
        hasWindow = false
        check(replacer.selectedText() == selected && replacer.selectionTarget() == nil,
              "WebKit text without a verified window is review only")
        hasWindow = true
        changeDuringRead = true
        check(replacer.selectionTarget() == nil, "WebKit range changing during capture is rejected")
        check(!Replacer.SelectionRange.characters(CFRange(location: 0, length: 19))
            .matches(.textMarker(marker)), "character and WebKit range identities cannot be confused")
        check(pb.changeCount == before && pb.string(forType: .string) == "clipboard must stay untouched",
              "WebKit capture never writes to the clipboard")
    }

    private static func historyPrivacy() {
        let suite = "com.onekapisch.easywrite.selftest.history"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ew-history-\(UUID())")
        defer { d.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: directory) }
        let store = Store(defaults: d, legacy: nil)
        var now = Date()
        let history = HistoryStore(directory: directory, store: store, clock: { now }, monitor: false)
        let entry = HistoryEntry(kind: .translate, label: "Test", appName: "Test", source: "sample", result: "example")
        history.add(entry, bundleID: "test")
        check(history.entries.isEmpty, "disabled history never records text")
        store.historyEnabled = true
        history.add(entry, bundleID: "test")
        check(history.entries.count == 1, "explicit consent enables history")
        let historyFile = directory.appendingPathComponent("history.json")
        let mode = (try? FileManager.default.attributesOfItem(atPath: historyFile.path)[.posixPermissions]) as? NSNumber
        check(mode?.intValue == 0o600, "history file is owner-readable and writable only")
        let dirMode = (try? FileManager.default.attributesOfItem(atPath: directory.path)[.posixPermissions]) as? NSNumber
        check(dirMode?.intValue == 0o700, "history directory is restricted to its owner")
        check(Store(defaults: d, legacy: nil).historyEnabled, "explicit consent persists across launches")
        history.add(entry, bundleID: "com.apple.Passwords")
        check(history.entries.count == 1, "excluded apps never enter history")
        now = now.addingTimeInterval(8 * 86_400)
        history.prune()
        check(history.entries.isEmpty, "retention removes expired entries")
        history.add(HistoryEntry(kind: .read, label: "Test", appName: "Test", source: "new", result: "new"), bundleID: "test")
        store.historyEnabled = false
        check(history.entries.isEmpty, "disabling history immediately removes stored text")
        let file = directory.appendingPathComponent("history.json")
        check(!FileManager.default.fileExists(atPath: file.path), "disabled history removes the history file")
    }

    private static func requestSafety() async {
        let start = Date()
        do {
            let _: String = try await RequestDeadline.value(seconds: 0.03) {
                // This continuation ignores cancellation, like an uncooperative framework call.
                await withCheckedContinuation { c in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 1) { c.resume(returning: "too late") }
                }
            }
            check(false, "stalled requests time out")
        } catch is RequestDeadline.Expired {
            check(Date().timeIntervalSince(start) < 0.5, "deadline does not wait for a stalled producer")
        } catch { check(false, "deadline reports a timeout, not an unrelated error") }
        do {
            let result = try await RequestDeadline.value(seconds: 1) { "ready" }
            check(result == "ready", "completed requests beat the deadline")
        } catch { check(false, "completed request should succeed") }
        let cancelled = Task {
            try await RequestDeadline.value(seconds: 5) {
                try await Task.sleep(nanoseconds: 5_000_000_000)
                return "late"
            }
        }
        await Task.yield()
        cancelled.cancel()
        do { _ = try await cancelled.value; check(false, "cancelled requests do not return text") }
        catch is CancellationError { check(true, "cancelled requests stop promptly") }
        catch { check(false, "cancelled request reports cancellation") }
    }

    private static func contextBudget() {
        check(!LLMTranslator.outputFits(tokenCount: 1536), "token-capped responses are rejected")
        check(!LLMTranslator.outputFits(tokenCount: 1504), "near-cap output is rejected conservatively")
        check(LLMTranslator.outputFits(tokenCount: 100), "short completed output is accepted")
        do {
            let allowance = try LLMTranslator.inputAllowance(instructionTokens: 800)
            check(allowance + 800 + LLMTranslator.responseReserve + 256 == 4096,
                  "context budget reserves instructions, output and framing")
        } catch { check(false, "ordinary instructions fit") }
        do {
            _ = try LLMTranslator.inputAllowance(instructionTokens: 4_000)
            check(false, "oversized glossary and style notes must be rejected")
        } catch { check(true, "oversized glossary and style notes are rejected before generation") }
    }

    // MARK: Long text

    private static func pieces() {
        print("Long text")
        let short = "Hello there.\n\nSecond line."
        check(LLMTranslator.pieces(short) == [.init(text: short, separator: "")], "short text is one piece")

        // Paragraphs separated by blank lines, long enough to need several pieces.
        let para = String(repeating: "Lorem ipsum dolor sit amet. ", count: 20)         // ~560 chars
        let text = [para, "", para, "", "", para, para].joined(separator: "\n")
        let ps = LLMTranslator.pieces(text, limit: 1_200)
        check(ps.count > 1, "long text splits into \(ps.count) pieces")
        check(ps.allSatisfy { $0.text.count <= 1_200 }, "every piece fits the limit")
        check(ps.map { $0.text + $0.separator }.joined() == text, "pieces rebuild the exact original, blank lines included")

        // One paragraph longer than the limit splits by sentence.
        let long = String(repeating: "This is one sentence of many. ", count: 80)        // ~2,400 chars, no newlines
        let lp = LLMTranslator.pieces(long, limit: 1_000)
        check(lp.count >= 3 && lp.allSatisfy { $0.text.count <= 1_000 }, "a single long paragraph splits by sentence")
        check(lp.dropLast().allSatisfy { $0.separator == " " } && lp.last?.separator == "", "sentence pieces rejoin with spaces")

        let (lead, body, trail) = LLMTranslator.splitWhitespace("\n\nHallo Welt\n")
        check(lead == "\n\n" && body == "Hallo Welt" && trail == "\n", "leading and trailing blank lines are kept around a piece")
        check(LLMTranslator.splitWhitespace("\n \n").1.isEmpty, "a whitespace-only piece has no body to translate")
    }

    // MARK: Shared actions

    private static func actionLinks() {
        print("Shared action links")
        let a = WriteAction(name: "Reply politely", instruction: "Antworte kurz, “herzlich”. Ü ß 日本語",
                            output: .replace, shortcut: .init(keyCode: 15, modifiers: 6144))
        guard let share = ActionLink.shareURL(for: a), let app = ActionLink.appURL(for: a) else {
            check(false, "links can be built"); return
        }
        check(share.absoluteString.hasPrefix(ActionLink.pageBase + "#reply-politely."), "share link has a readable slug")
        let back = ActionLink.decode(share)
        check(back?.name == a.name && back?.instruction == a.instruction, "share link round-trips, Unicode included")
        check(back?.output == .popup && back?.shortcut == nil, "imported actions start in popup mode with no shortcut")
        check(ActionLink.decode(app)?.name == a.name, "easywrite:// link round-trips")

        func link(_ json: String) -> URL {
            let b = Data(json.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            return URL(string: "easywrite://action?d=" + b)!
        }
        check(ActionLink.decode(link(#"{"v":1,"n":"Fine","i":"Do it","o":"popup"}"#)) != nil, "a valid hand-made link is accepted")
        check(ActionLink.decode(link(#"{"v":2,"n":"Fine","i":"Do it","o":"popup"}"#)) == nil, "unknown versions are rejected")
        check(ActionLink.decode(link(#"{"v":1,"n":"","i":"Do it","o":"popup"}"#)) == nil, "empty names are rejected")
        check(ActionLink.decode(link(#"{"v":1,"n":"Two\nlines","i":"Do it","o":"popup"}"#)) == nil, "names with line breaks are rejected")
        check(ActionLink.decode(link("{\"v\":1,\"n\":\"Safe\u{202E}evil\",\"i\":\"Do it\",\"o\":\"popup\"}")) == nil,
              "bidirectional overrides are rejected")
        let zalgo = "a" + String(repeating: "\u{0301}", count: 1_200)                     // one visible character
        check(ActionLink.decode(link("{\"v\":1,\"n\":\"Z\",\"i\":\"\(zalgo)\",\"o\":\"popup\"}")) == nil,
              "limits count Unicode scalars, so stacked accents can't hide a huge instruction")
        check(ActionLink.decode(URL(string: "easywrite://action?d=%%%")!) == nil, "garbage doesn't crash and is rejected")
        check(ActionLink.decode(URL(string: "https://evil.example/products/easy-write/action/#x." + "eyJ2IjoxfQ")!) == nil,
              "links from other sites are ignored")
    }

    // MARK: Migration from 1.x

    private static func migration() {
        print("Settings migration from 1.x")
        // Throwaway domains on both sides: a real 1.x install's settings are never read or written.
        let oldSuite = "com.onekapisch.easywrite.selftest.v1"
        let newSuite = "com.onekapisch.easywrite.selftest"
        UserDefaults.standard.removePersistentDomain(forName: oldSuite)
        let old = UserDefaults(suiteName: oldSuite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: oldSuite)
                UserDefaults.standard.removePersistentDomain(forName: newSuite) }
        UserDefaults.standard.removePersistentDomain(forName: newSuite)

        let enc = { (m: [String: Store.Shortcut]) in try! JSONEncoder().encode(m) }
        old.set("fr", forKey: "targetLanguageCode")
        old.set(true, forKey: "previewBeforeReplace")
        old.set("Use Mail, not E-Mail.", forKey: "styleGuide")
        old.set(enc([
            "formal":   .init(keyCode: 17, modifiers: 2304),     // v1 default ⌥⌘T: dropped
            "informal": .init(keyCode: 34, modifiers: 2304),     // v1 default ⌥⌘I: dropped
            "plain":    .init(keyCode: 3, modifiers: 6144),      // custom ⌃⌥F: kept as Natural
            "english":  .init(keyCode: 40, modifiers: 2304),     // custom ⌥⌘K: clashes with the Bar, dropped
        ]), forKey: "shortcuts")

        let s = Store(defaults: UserDefaults(suiteName: newSuite)!, legacy: old)
        check(s.targetCode == "fr" && s.previewBeforeReplace, "language and preview carry over")
        check(s.toneNotes == "Use Mail, not E-Mail.", "the 1.x style guide becomes style notes")
        check(s.shortcut(for: .translate)?.keyCode == 17, "⌥⌘T is the two-way translate key")
        check(s.shortcut(for: .formal) == nil && s.shortcut(for: .informal) == nil, "old default shortcuts are not carried over")
        check(s.shortcut(for: .natural) == .init(keyCode: 3, modifiers: 6144), "a custom shortcut is kept in its new slot")
        check(s.shortcut(for: .bar)?.keyCode == 40 && s.shortcut(for: .read)?.keyCode == 14,
              "a migrated shortcut that clashes with a 2.0 default is dropped")
        check(s.duplicateLabels().isEmpty, "no shortcut is assigned twice after migration")
    }

    // MARK: Studio block (ported from Mac 4 Breakfast's StudioDay tests)

    private static func studio() {
        print("Studio")
        let stops = StudioDay.stops
        check(stops.map(\.id) == ["handlefree", "tokens-4-breakfast", "mac-4-breakfast", "lumel", "skylocation",
                                  "anonymax", "clip-4-breakfast", "easy-write"], "roster order matches the site")
        let minutes = stops.map { s -> Int in
            let p = s.time.split(separator: ":").compactMap { Int($0) }
            return p.count == 2 ? p[0] * 60 + p[1] : -1
        }
        check(!minutes.contains(-1) && zip(minutes, minutes.dropFirst()).allSatisfy { $0 < $1 },
              "times parse and ascend through the day")
        check(StudioDay.currentStop?.name == "Easy Write", "the glow sits on Easy Write")
        check(Set(stops.map(\.imageName)).count == stops.count, "every stop has its own tile")
        let missing = (stops.map(\.imageName) + ["studio_icon_onekapisch"]).filter { StudioDay.image($0) == nil }
        check(missing.isEmpty, "every tile ships" + (missing.isEmpty ? "" : " (missing: \(missing.joined(separator: ", ")))"))

        let fractions = (0..<StudioDay.slotCount).map { StudioDay.fraction(forSlot: $0) }
        let gaps = zip(fractions, fractions.dropFirst()).map { $1 - $0 }
        check(StudioDay.slotCount == stops.count + 1 && fractions.allSatisfy { $0 > 0 && $0 < 1 },
              "a slot for each app plus “much more”, all inside the strip")
        check(gaps.allSatisfy { abs($0 - gaps[0]) < 0.0001 }, "slots are evenly spaced, not clock-proportional")

        guard let url = StudioDay.url(for: "lumel", site: "https://getlumel.app"),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            check(false, "outbound link builds"); return
        }
        let q = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        check(q == ["source_product": "easy-write", "surface": "about-day-strip", "target_product": "lumel",
                    "campaign": "studio-network", "placement_version": "1"],
              "outbound links carry exactly the studio's five attribution parameters")
        check(stops.allSatisfy { StudioDay.url(for: $0.id, site: $0.site)?.host != nil }
              && StudioDay.studioURL?.host?.contains("onekapisch") == true, "every link resolves")
        check(stops.allSatisfy { $0.tagline.hasSuffix(".") }, "taglines are all present")
        let words = ["Six", "Seven", "Eight", "Nine", "Ten"]
        check(stops.count >= 6 && stops.count <= 10
              && StudioDay.defaultSubline.hasPrefix(words[stops.count - 6] + " apps"),
              "the strip's sub-line counts the apps on it")
        check(!(stops.map(\.tagline) + [StudioDay.defaultSubline, StudioDay.moreSubline]).contains { $0.contains("—") },
              "no em dashes in studio copy")
    }

    // MARK: Bar search

    private static func screenLayout() {
        print("Screen Translate layout")
        typealias L = ScreenText.Line
        func line(_ t: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat = 16) -> L {
            L(text: t, rect: CGRect(x: x, y: y, width: w, height: h))
        }
        func text(_ lines: [L]) -> String { ScreenText.Reading(blocks: ScreenText.blocks(from: lines)).text }

        check(text([line("Die Lieferung verzögert sich leider um zwei Tage, weil", 20, 20, 360),
                    line("unser Lager geschlossen war.", 20, 40, 200)])
              == "Die Lieferung verzögert sich leider um zwei Tage, weil unser Lager geschlossen war.",
              "wrapped lines become one sentence")
        check(text([line("Die Lieferung ver-", 20, 20, 300), line("zögert sich leider.", 20, 40, 300)])
              == "Die Lieferung verzögert sich leider.", "a word split with a hyphen is joined")
        check(text([line("Unser Kunden-", 20, 20, 300), line("Service hilft.", 20, 40, 300)])
              == "Unser Kunden-Service hilft.", "a hyphenated compound keeps its hyphen")
        check(text([line("Ich habe dir doch gesagt,", 300, 500, 240, 26), line("dass wir zu spät kommen!", 296, 530, 250, 26)])
              == "Ich habe dir doch gesagt, dass wir zu spät kommen!", "a two-line subtitle is one sentence")
        check(text([line("Erster Absatz endet hier.", 20, 20, 300), line("Zweiter Absatz.", 20, 56, 200)])
              == "Erster Absatz endet hier.\n\nZweiter Absatz.", "a blank line separates paragraphs")
        check(text([line("Einstellungen", 20, 20, 110), line("Datenschutz", 20, 50, 100),
                    line("Konto löschen", 20, 80, 115), line("Abmelden", 20, 110, 80)])
              == "Einstellungen\nDatenschutz\nKonto löschen\nAbmelden", "menu items stay one per line")
        check(text([line("Datei", 20, 10, 40), line("Bearbeiten", 90, 10, 80), line("Ansicht", 200, 10, 60)])
              == "Datei\nBearbeiten\nAnsicht", "toolbar labels read left to right")
        check(text([line("Linke Spalte, erste Zeile", 20, 20, 250), line("rechte Spalte, erste Zeile", 320, 20, 250),
                    line("und zweite Zeile links.", 20, 40, 230), line("und zweite Zeile rechts.", 320, 40, 240)])
              == "Linke Spalte, erste Zeile und zweite Zeile links.\n\nrechte Spalte, erste Zeile und zweite Zeile rechts.",
              "two columns are read one after the other")
        check(text([line("Links oben, erster Absatz endet.", 20, 100, 250), line("Rechts steht ein langer Absatz,", 320, 100, 250),
                    line("der über mehrere Zeilen geht,", 320, 120, 240), line("bis ganz nach unten reicht", 320, 140, 230),
                    line("und hier endet.", 320, 160, 120), line("Links unten, zweiter Absatz.", 20, 160, 230)])
              == "Links oben, erster Absatz endet.\n\nLinks unten, zweiter Absatz.\n\nRechts steht ein langer Absatz, der über mehrere Zeilen geht, bis ganz nach unten reicht und hier endet.",
              "a tall column beside two paragraphs is read after both")
        check(text([line("Lieferstatus", 20, 20, 200, 30), line("Ihr Paket ist unterwegs.", 20, 56, 220)])
              == "Lieferstatus\nIhr Paket ist unterwegs.", "a heading is not merged into its body")
        check(text([line("申し訳ございませんが、配送が二日遅れます。発", 20, 20, 300), line("送され次第ご連絡いたします。", 20, 40, 200)])
              == "申し訳ございませんが、配送が二日遅れます。発送され次第ご連絡いたします。",
              "Japanese lines join without a space")
        check(text([line("Bitte beachten Sie:", 20, 20, 160), line("• Rückgabe in 30 Tagen", 20, 40, 200),
                    line("• Versand kostenlos", 20, 60, 180)])
              == "Bitte beachten Sie:\n• Rückgabe in 30 Tagen\n• Versand kostenlos", "list items keep their lines")
        check(text([line("Der Zug nach Berlin fährt mit zehn Minuten", 359, 23, 278, 14),
                    line("Verspätung ab Gleis 7.", 356, 38, 149, 24)])
              == "Der Zug nach Berlin fährt mit zehn Minuten Verspätung ab Gleis 7.",
              "a line made taller by umlauts still continues its paragraph")
        check(ScreenText.clean("Einstellungen \u{FFFE} Datenschutz") == "Einstellungen  Datenschutz",
              "unreadable-glyph markers are removed")
        let blocks = ScreenText.blocks(from: [line("Absatz eins.", 20, 20, 200), line("Absatz zwei.", 20, 80, 200)])
        check(ScreenText.block(at: CGPoint(x: 60, y: 88), in: blocks)?.text == "Absatz zwei.",
              "a click picks the paragraph under the pointer")
        check(ScreenText.block(at: CGPoint(x: 600, y: 88), in: blocks) == nil, "a click beside text picks nothing")
    }

    private static func screenPlacement() {
        print("Screen Translate card placement")
        let vf = NSRect(x: 0, y: 0, width: 1440, height: 875)
        let size = NSSize(width: 384 + ReaderPanel.margin * 2, height: 160 + ReaderPanel.margin * 2)
        func card(_ o: NSPoint) -> NSRect {
            NSRect(x: o.x + ReaderPanel.margin, y: o.y + ReaderPanel.margin, width: 384, height: 160)
        }
        let middle = NSRect(x: 300, y: 400, width: 500, height: 80)
        check(!card(ReaderPanel.origin(for: size, avoiding: middle, in: vf)).intersects(middle)
              && card(ReaderPanel.origin(for: size, avoiding: middle, in: vf)).maxY <= middle.minY,
              "the card goes under the picked text when there is room")
        let low = NSRect(x: 300, y: 40, width: 500, height: 80)
        check(card(ReaderPanel.origin(for: size, avoiding: low, in: vf)).minY >= low.maxY,
              "near the bottom edge the card goes above the picked text")
        let tall = NSRect(x: 100, y: 20, width: 500, height: 840)
        let side = card(ReaderPanel.origin(for: size, avoiding: tall, in: vf))
        check(!side.intersects(tall) && vf.contains(side), "next to a tall area the card goes beside it, on screen")
    }

    private static func screenShortcut() {
        print("Screen Translate shortcut")
        let suite = "com.onekapisch.easywrite.selftest.screenshortcut"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        let d = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let screen = Store.defaultShortcuts[.screen]!
        var map: [String: Store.Shortcut] = ["bar": Store.defaultShortcuts[.bar]!]
        check(Store.addScreenShortcut(to: &map, actions: [], defaults: d) && map["screen"] == screen,
              "an existing install gets the screen shortcut once")
        map["screen"] = nil
        check(!Store.addScreenShortcut(to: &map, actions: [], defaults: d) && map["screen"] == nil,
              "a cleared screen shortcut stays cleared")
        UserDefaults.standard.removePersistentDomain(forName: suite)
        let d2 = UserDefaults(suiteName: suite)!
        var taken: [String: Store.Shortcut] = [:]
        let action = WriteAction(name: "Mine", instruction: "x", output: .popup, shortcut: screen)
        check(!Store.addScreenShortcut(to: &taken, actions: [action], defaults: d2) && taken["screen"] == nil,
              "the screen shortcut never takes a key an action already uses")
        check(screen.label == "⌥⇧⌘T", "the screen shortcut is ⌥⇧⌘T")

        UserDefaults.standard.removePersistentDomain(forName: suite)
        let fresh = UserDefaults(suiteName: suite)!
        check(!Store(defaults: fresh, legacy: nil).whatsNewPending, "a new install sees no What's New card")
        UserDefaults.standard.removePersistentDomain(forName: suite)
        let updated = UserDefaults(suiteName: suite)!
        updated.set(true, forKey: "migratedFromV1")       // set by every 2.0 and 2.1 launch
        let s = Store(defaults: updated, legacy: nil)
        check(s.whatsNewPending, "someone updating from 2.1 sees the What's New card")
        s.dismissWhatsNew()
        check(!Store(defaults: updated, legacy: nil).whatsNewPending, "a closed What's New card stays closed")
    }

    private static func barSearch() {
        print("Bar search")
        check(BarModel.matches(["ger", "inf"], "German de Informal du"), "\"ger inf\" finds German · Informal")
        check(BarModel.matches(["du"], "German de Informal du"), "a pronoun finds its tone")
        check(!BarModel.matches(["ger", "for"], "German de Informal du"), "every typed word has to match")
        check(BarModel.matches(["fix"], "Fix grammar"), "actions are found by name")
    }
}
