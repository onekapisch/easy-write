import AppKit

/// Dev tool: `EasyWrite --screentest` checks Screen Translate end to end on synthetic screens:
/// text is drawn the way apps draw it (Retina, system font, subtitles, menus, columns), read
/// back with the real text recognition, and translated by the real on-device model.
///
/// Two scores per case: the recognized text against what was drawn (exact after whitespace
/// normalization, else the character error rate), and the translation against meaning checks
/// (each group needs one of its words). No screen capture and no permission is involved; the
/// images exist only in memory. Exits non-zero on any failure.
@MainActor
enum ScreenTest {
    struct Item {
        var text: String
        var rect: CGRect                       // points, top-left origin
        var size: CGFloat = 14
        var weight: NSFont.Weight = .regular
        var color: NSColor = .black
        var align: NSTextAlignment = .left
        var cjk = false
    }

    struct Case {
        let name: String
        var size = CGSize(width: 640, height: 220)
        var background: NSColor = .white
        let items: [Item]
        /// What the reading should produce. nil skips the exact comparison (layout-only cases).
        let expected: String
        /// Each inner list is one fact the translation must keep; any spelling in it counts.
        let meaning: [[String]]
        var home = "en"
    }

    static let cases: [Case] = [
        Case(name: "German paragraphs (email)",
             items: [
                Item(text: "Die Lieferung verzögert sich leider um zwei Tage, weil unser Lager in Hamburg wegen eines Stromausfalls geschlossen war.",
                     rect: CGRect(x: 24, y: 20, width: 560, height: 60)),
                Item(text: "Wir melden uns, sobald das Paket versendet wurde. Bei Fragen erreichen Sie unseren Kundenservice werktags zwischen 8 und 18 Uhr.",
                     rect: CGRect(x: 24, y: 100, width: 560, height: 60)),
             ],
             expected: "Die Lieferung verzögert sich leider um zwei Tage, weil unser Lager in Hamburg wegen eines Stromausfalls geschlossen war.\n\nWir melden uns, sobald das Paket versendet wurde. Bei Fragen erreichen Sie unseren Kundenservice werktags zwischen 8 und 18 Uhr.",
             meaning: [["two days"], ["Hamburg"], ["power"], ["warehouse", "storage", "depot"], ["8"], ["6 p", "6pm", "6:00", "18:00", "18.00"],
                       ["customer service", "customer support"]]),
        Case(name: "Video subtitle (white on dark, centered)",
             size: CGSize(width: 720, height: 140), background: NSColor(calibratedWhite: 0.1, alpha: 1),
             items: [
                Item(text: "Ich habe dir doch gesagt,\ndass wir zu spät kommen!", rect: CGRect(x: 60, y: 30, width: 600, height: 80),
                     size: 26, weight: .semibold, color: .white, align: .center),
             ],
             expected: "Ich habe dir doch gesagt, dass wir zu spät kommen!",
             meaning: [["told you"], ["late"]]),
        Case(name: "Settings menu (one item per line)",
             size: CGSize(width: 300, height: 200),
             items: [
                Item(text: "Einstellungen", rect: CGRect(x: 20, y: 20, width: 260, height: 20), size: 13),
                Item(text: "Datenschutz", rect: CGRect(x: 20, y: 56, width: 260, height: 20), size: 13),
                Item(text: "Konto löschen", rect: CGRect(x: 20, y: 92, width: 260, height: 20), size: 13),
                Item(text: "Abmelden", rect: CGRect(x: 20, y: 128, width: 260, height: 20), size: 13),
             ],
             expected: "Einstellungen\nDatenschutz\nKonto löschen\nAbmelden",
             meaning: [["Settings"], ["Privacy", "Data protection"], ["Delete account", "Delete Account", "Delete your account"],
                       ["Sign out", "Log out", "Logout", "Sign Out", "Log Out"]]),
        Case(name: "Japanese notice",
             size: CGSize(width: 520, height: 120),
             items: [
                Item(text: "申し訳ございませんが、配送が二日遅れます。発送され次第ご連絡いたします。",
                     rect: CGRect(x: 20, y: 20, width: 470, height: 80), size: 16, cjk: true),
             ],
             expected: "申し訳ございませんが、配送が二日遅れます。発送され次第ご連絡いたします。",
             meaning: [["two days"], ["deliver", "shipping", "shipment"], ["contact", "let you know", "notify", "inform"]]),
        Case(name: "French product page, heading and body",
             size: CGSize(width: 600, height: 200),
             items: [
                Item(text: "Retour gratuit", rect: CGRect(x: 24, y: 20, width: 540, height: 40), size: 24, weight: .bold),
                Item(text: "Vous pouvez retourner votre commande dans les 30 jours suivant la livraison, sans frais.",
                     rect: CGRect(x: 24, y: 76, width: 540, height: 60), size: 15),
             ],
             expected: "Retour gratuit\nVous pouvez retourner votre commande dans les 30 jours suivant la livraison, sans frais.",
             meaning: [["free"], ["return"], ["30 days"], ["order"], ["deliver"]]),
        Case(name: "Two columns (reading order)",
             size: CGSize(width: 680, height: 140),
             items: [
                Item(text: "Der Zug nach München fällt heute aus. Bitte nutzen Sie den Ersatzverkehr.",
                     rect: CGRect(x: 20, y: 20, width: 290, height: 100), size: 14),
                Item(text: "Der Zug nach Berlin fährt mit zehn Minuten Verspätung ab Gleis 7.",
                     rect: CGRect(x: 360, y: 20, width: 290, height: 100), size: 14),
             ],
             expected: "Der Zug nach München fällt heute aus. Bitte nutzen Sie den Ersatzverkehr.\n\nDer Zug nach Berlin fährt mit zehn Minuten Verspätung ab Gleis 7.",
             meaning: [["Munich", "München"], ["cancel"], ["Berlin"], ["ten minutes", "10 minutes", "ten-minute", "10-minute"], ["7"]]),
        Case(name: "English screenshot into German (home language German)",
             size: CGSize(width: 560, height: 110),
             items: [
                Item(text: "Your subscription renews on March 3. You can cancel anytime in Settings.",
                     rect: CGRect(x: 20, y: 20, width: 500, height: 70), size: 15),
             ],
             expected: "Your subscription renews on March 3. You can cancel anytime in Settings.",
             meaning: [["Abo", "Abonnement"], ["3. März", "3. Maerz", "3 März"], ["Einstellungen"], ["kündigen", "beenden"]],
             home: "de"),
    ]

    static func run() async -> Int32 {
        if CommandLine.arguments.contains("--live") { return await live() }
        var failures = 0
        let model = LLMTranslator.shared
        let translate = model.unavailableReason == nil
        if !translate { print("Apple Intelligence is not available: checking text recognition only.\n") }
        var cerTotal = 0.0
        for c in cases {
            print("▶ \(c.name)")
            guard let image = render(c) else { print("  ✗ could not render"); failures += 1; continue }
            let started = Date()
            let reading: ScreenText.Reading
            do { reading = try await ScreenText.read(image, pointScale: 2) } catch {
                print("  ✗ recognition failed: \(error)"); failures += 1; continue
            }
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            if ProcessInfo.processInfo.environment["EW_SCREENTEST_LINES"] != nil {
                for b in reading.blocks {
                    print("    block \(b.rect.integral):")
                    for l in b.lines { print("      \(l.rect.integral) \(l.text)") }
                }
            }
            let got = reading.text
            let cer = errorRate(normalize(got), normalize(c.expected))
            cerTotal += cer
            let exact = normalize(got) == normalize(c.expected)
            print("  read (\(ms) ms): \(got.replacingOccurrences(of: "\n", with: " ⏎ "))")
            if exact { print("  ✓ recognized exactly") }
            else if cer <= 0.02 { print(String(format: "  ✓ recognized, %.1f%% character errors", cer * 100)) }
            else { print(String(format: "  ✗ recognition: %.1f%% character errors", cer * 100)); failures += 1 }
            let paragraphs = normalize(c.expected).components(separatedBy: "\n").count
            let gotLines = normalize(got).components(separatedBy: "\n").count
            if gotLines != paragraphs {
                print("  ✗ layout: expected \(paragraphs) lines, got \(gotLines)")
                failures += 1
            }

            guard translate else { continue }
            let lang = Languages.named(c.home)
            do {
                let t0 = Date()
                let out = try await model.run(got, job: LLMTranslator.Job(kind: .translate(lang, .natural), fromScreen: true))
                let tms = Int(Date().timeIntervalSince(t0) * 1000)
                print("  \(lang.name) (\(tms) ms): \(out.replacingOccurrences(of: "\n", with: " ⏎ "))")
                let missing = c.meaning.filter { group in !group.contains { out.localizedCaseInsensitiveContains($0) } }
                if missing.isEmpty { print("  ✓ meaning kept (\(c.meaning.count) checks)") }
                else { print("  ✗ meaning: missing \(missing.map { $0[0] })"); failures += 1 }
                if c.expected.contains("\n") && !c.expected.contains("\n\n"),
                   normalize(out).components(separatedBy: "\n").count != paragraphs {
                    print("  ✗ line structure changed"); failures += 1
                }
            } catch {
                print("  ✗ translation failed: \(LLMTranslator.describe(error))"); failures += 1
            }
        }
        print(String(format: "\nMean character error rate: %.2f%%", cerTotal / Double(cases.count) * 100))
        print(failures == 0 ? "All screen checks passed" : "\(failures) screen check(s) failed")
        return failures == 0 ? 0 : 1
    }

    /// `EasyWrite --screentest --live`: freezes the real displays and reads them, printing only
    /// sizes, timings and counts. Never prints or saves what is on screen.
    static func live() async -> Int32 {
        guard ScreenCapture.hasPermission else { print("No Screen Recording permission."); return 1 }
        do {
            let t0 = Date()
            let frames = try await ScreenCapture.freezeDisplays()
            print("Froze \(frames.count) display(s) in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
            for f in frames {
                print("  \(Int(f.screen.frame.width))×\(Int(f.screen.frame.height)) pt → \(f.image.width)×\(f.image.height) px, scale \(f.scale)")
                if let crop = ScreenCapture.crop(f, to: CGRect(x: 0, y: 0, width: 600, height: 300)) {
                    let t = Date()
                    _ = try await ScreenText.read(crop, pointScale: f.scale)
                    print("  first read (600×300 pt) in \(Int(Date().timeIntervalSince(t) * 1000)) ms")
                }
                let t1 = Date()
                let r = try await ScreenText.read(f.image, pointScale: f.scale)
                let lines = r.blocks.reduce(0) { $0 + $1.lines.count }
                print("  whole display read in \(Int(Date().timeIntervalSince(t1) * 1000)) ms: \(r.blocks.count) blocks, \(lines) lines")
            }
            return 0
        } catch {
            print("Live check failed: \(error)")
            return 1
        }
    }

    // MARK: Rendering

    /// Draws a case at 2x, the way a Retina display shows it.
    static func render(_ c: Case) -> CGImage? {
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(c.size.width * scale),
                                         pixelsHigh: Int(c.size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = c.size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = ctx
        // Flip so item rects use the same top-left origin as the screen reading.
        ctx.cgContext.translateBy(x: 0, y: c.size.height)
        ctx.cgContext.scaleBy(x: 1, y: -1)
        c.background.setFill()
        NSRect(origin: .zero, size: c.size).fill()
        for item in c.items {
            let p = NSMutableParagraphStyle()
            p.alignment = item.align
            p.lineSpacing = item.size * 0.25
            let font = item.cjk ? (NSFont(name: "Hiragino Sans", size: item.size) ?? .systemFont(ofSize: item.size))
                                : .systemFont(ofSize: item.size, weight: item.weight)
            let s = NSAttributedString(string: item.text, attributes: [.font: font, .foregroundColor: item.color,
                                                                       .paragraphStyle: p])
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx.cgContext, flipped: true)
            s.draw(with: item.rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
        return rep.cgImage
    }

    // MARK: Scoring

    static func normalize(_ s: String) -> String {
        s.components(separatedBy: .newlines).map {
            $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Levenshtein distance over characters, divided by the expected length.
    static func errorRate(_ got: String, _ expected: String) -> Double {
        let a = Array(got), b = Array(expected)
        guard !b.isEmpty else { return a.isEmpty ? 0 : 1 }
        var prev = Array(0...b.count), cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...max(1, a.count) where !a.isEmpty {
            cur[0] = i
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return Double(a.isEmpty ? b.count : prev[b.count]) / Double(b.count)
    }
}
