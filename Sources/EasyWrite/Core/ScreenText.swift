import CoreGraphics
import CoreText
import Foundation
import Vision

/// Reads text from a piece of the screen with Apple's on-device text recognition (Vision),
/// then rebuilds paragraphs from the line layout so the model gets whole sentences.
///
/// Measured on synthetic renders (see `--screentest`): Vision's line recognizer is fast and
/// exact at native Retina resolution, while its document request splits paragraphs in odd
/// places and takes tens of seconds to load the first time. Upscaling small text was tested
/// too: it fixed some punctuation but turned "i" into "l", so images are read as captured. A
/// second pass with the detected language's dictionary gave no gain on accented text at
/// 11–14 pt, so there is one pass. The model is told to see past the rare slip instead.
/// Nothing here stores or logs the image or the text.
enum ScreenText {
    /// One recognized line, in image points with the origin at the top left.
    struct Line: Equatable {
        var text: String
        var rect: CGRect
    }

    /// Lines that belong together: a paragraph, a subtitle, a button label, a menu item.
    struct Block: Equatable {
        var lines: [Line]
        var text: String
        var rect: CGRect
    }

    struct Reading: Equatable {
        let blocks: [Block]
        var text: String { ScreenText.join(blocks) }
        var isEmpty: Bool { blocks.isEmpty }
    }

    // MARK: Recognition

    /// Recognizes text in `image`. `pointScale` is pixels per point, so layout rules work in
    /// the same units the user sees, on any display.
    static func read(_ image: CGImage, pointScale: CGFloat) async throws -> Reading {
        Reading(blocks: blocks(from: try await lines(in: image, pointScale: pointScale)))
    }

    private static func lines(in image: CGImage, pointScale: CGFloat) async throws -> [Line] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        // The default ignores text smaller than a fraction of the image height, which drops
        // 11-point UI text on a full display. Six pixels is below any readable screen text.
        request.minimumTextHeightFraction = Float(min(0.02, 6 / max(1, Double(image.height))))
        let observations = try await request.perform(on: image, orientation: nil)
        let w = CGFloat(image.width) / pointScale, h = CGFloat(image.height) / pointScale
        return observations.compactMap { o in
            let text = clean(o.transcript)
            guard !text.isEmpty else { return nil }
            return Line(text: text, rect: o.boundingBox.toImageCoordinates(CGSize(width: w, height: h), origin: .upperLeft))
        }
    }

    /// Loads the recognizer once in the background after launch. Its first load can take many
    /// seconds after a system update or cache rebuild (measured: up to 30 s), which should never
    /// land on the user's first Screen Translate. Reads a tiny synthetic word; nothing on screen.
    static func prewarm() async {
        let w = 240, h = 60
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Easy Write", attributes: [
            .font: CTFontCreateWithName("Helvetica" as CFString, 28, nil),
            .foregroundColor: CGColor(gray: 0, alpha: 1)]))
        ctx.textPosition = CGPoint(x: 12, y: 18)
        CTLineDraw(line, ctx)
        guard let image = ctx.makeImage() else { return }
        _ = try? await read(image, pointScale: 1)
    }

    /// Drops characters Vision uses for unreadable glyphs, and stray control characters.
    static func clean(_ s: String) -> String {
        let scalars = s.unicodeScalars.filter { u in
            !(u.value == 0xFFFE || u.value == 0xFFFF || u.value == 0xFFFD)
                && !(CharacterSet.controlCharacters.contains(u) && u != "\t")
        }
        return String(String.UnicodeScalarView(scalars))
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: Layout

    /// Groups lines into blocks in reading order: top to bottom, and left to right for blocks
    /// side by side (columns, toolbar buttons).
    static func blocks(from input: [Line]) -> [Block] {
        let lines = input.sorted { $0.rect.minY == $1.rect.minY ? $0.rect.minX < $1.rect.minX : $0.rect.minY < $1.rect.minY }
        var groups: [[Line]] = []
        for line in lines {
            var best: (index: Int, gap: CGFloat)?
            for (i, group) in groups.enumerated() {
                guard let gap = continues(group, with: line) else { continue }
                if best == nil || gap < best!.gap { best = (i, gap) }
            }
            if let best { groups[best.index].append(line) } else { groups.append([line]) }
        }
        let blocks = groups.map { group -> Block in
            let rect = group.dropFirst().reduce(group[0].rect) { $0.union($1.rect) }
            return Block(lines: group, text: joinLines(group, width: rect.width), rect: rect)
        }
        return readingOrder(blocks)
    }

    /// The vertical gap if `line` continues `group` (the next line of the same paragraph or
    /// subtitle), otherwise nil.
    private static func continues(_ group: [Line], with line: Line) -> CGFloat? {
        guard let last = group.last else { return nil }
        let h = max(1, min(last.rect.height, line.rect.height))
        guard sameSize(last, line) else { return nil }                   // a heading is not its body
        let gap = line.rect.minY - last.rect.maxY
        guard gap > -0.35 * h, gap < 0.95 * h else { return nil }       // same row, or a blank line
        let left = group.map(\.rect.minX).min()!, right = group.map(\.rect.maxX).max()!
        let overlap = min(right, line.rect.maxX) - max(left, line.rect.minX)
        guard overlap > 0 else { return nil }
        let aligned = abs(line.rect.minX - last.rect.minX) < 1.6 * h       // left aligned text
            || abs(line.rect.midX - last.rect.midX) < 1.6 * h               // centered (subtitles)
            || abs(line.rect.maxX - last.rect.maxX) < 1.6 * h               // right aligned
        return aligned ? gap : nil
    }

    /// Box heights are noisy (accents and descenders make a line's box taller), so a line also
    /// counts as the same size when its average character width matches: that tracks the font.
    private static func sameSize(_ a: Line, _ b: Line) -> Bool {
        let heights = b.rect.height / max(1, a.rect.height)
        if heights > 0.62 && heights < 1.6 { return true }
        guard a.text.count >= 4, b.text.count >= 4 else { return false }
        let advance = (b.rect.width / CGFloat(b.text.count)) / max(0.1, a.rect.width / CGFloat(a.text.count))
        return advance > 0.75 && advance < 1.33
    }

    /// Top to bottom; blocks that share a band of rows are read left to right.
    private static func readingOrder(_ blocks: [Block]) -> [Block] {
        var rest = blocks.sorted { $0.rect.minY < $1.rect.minY }
        var out: [Block] = []
        func shareRows(_ a: Block, _ b: Block) -> Bool {
            let overlap = min(a.rect.maxY, b.rect.maxY) - max(a.rect.minY, b.rect.minY)
            return overlap > 0.5 * min(a.rect.height, b.rect.height)
        }
        while let first = rest.first {
            // Grow the band until it is closed: a tall right-hand paragraph pulls in every
            // left-hand paragraph beside it, so columns are read one after the other.
            var band = [first]
            var grew = true
            while grew {
                grew = false
                for b in rest where !band.contains(b) && band.contains(where: { shareRows($0, b) }) {
                    band.append(b)
                    grew = true
                }
            }
            out += band.sorted { a, b in
                abs(a.rect.minX - b.rect.minX) < 8 ? a.rect.minY < b.rect.minY : a.rect.minX < b.rect.minX
            }
            rest.removeAll { b in band.contains(b) }
        }
        return out
    }

    /// Joins the lines of one block. Wrapped lines become one sentence again; a short line that
    /// ends a sentence, and list items, start a new line.
    static func joinLines(_ lines: [Line], width: CGFloat) -> String {
        var out = ""
        for (i, line) in lines.enumerated() {
            guard i > 0 else { out = line.text; continue }
            let prev = lines[i - 1]
            let cur = line.text
            let fill = width > 0 ? prev.rect.width / width : 1
            if startsListItem(cur)
                || (endsSentence(prev.text) && fill < 0.72)          // a paragraph's last line
                || fill < 0.55                                       // ended early: not wrapped
                || (isItem(prev.text) && isItem(cur)) {              // menu entries, labels
                out += "\n" + cur
            } else if let last = out.last, last == "-" || last == "\u{00AD}",
                      out.dropLast().last?.isLetter == true, let next = cur.first, next.isLetter {
                // "Liefe-" + "rung" → "Lieferung"; "Kunden-" + "Service" keeps its hyphen.
                if next.isLowercase { out.removeLast() }
                out += cur
            } else if let last = out.last, let next = cur.first, isUnspaced(last) || isUnspaced(next) {
                out += cur
            } else {
                out += " " + cur
            }
        }
        return out
    }

    /// One-line blocks close together (a heading over its line, toolbar labels) stay on
    /// consecutive lines; real paragraphs and columns are set off by a blank line.
    static func join(_ blocks: [Block]) -> String {
        var out = ""
        for (i, b) in blocks.enumerated() {
            if i > 0 {
                let a = blocks[i - 1]
                let h = min(a.lines[0].rect.height, b.lines[0].rect.height)
                let gap = b.rect.minY - a.rect.maxY
                out += a.lines.count == 1 && b.lines.count == 1 && gap < h ? "\n" : "\n\n"
            }
            out += b.text
        }
        return out
    }

    /// A line too short to be a wrapped sentence: up to three words, or six characters in
    /// scripts without spaces. Lines that end in a comma or hyphen are still mid-sentence.
    private static func isItem(_ s: String) -> Bool {
        guard let last = s.last, !",;-–".contains(last) else { return false }
        if s.contains(where: isUnspaced) { return s.count <= 6 }
        return s.split(whereSeparator: \.isWhitespace).count <= 3
    }

    private static func endsSentence(_ s: String) -> Bool {
        guard let c = s.last else { return false }
        return ".!?:。！？：…".contains(c)
    }

    private static func startsListItem(_ s: String) -> Bool {
        if let c = s.first, "•●▪◦‣·–—*".contains(c) { return true }
        if s.hasPrefix("- ") { return true }
        // "1. ", "2) ", "a) "
        let head = s.prefix(4)
        if let dot = head.firstIndex(where: { $0 == "." || $0 == ")" }), dot > head.startIndex,
           head[..<dot].allSatisfy({ $0.isNumber }) || (head.distance(from: head.startIndex, to: dot) == 1 && head.first!.isLetter),
           s.index(after: dot) < s.endIndex, s[s.index(after: dot)] == " " {
            return true
        }
        return false
    }

    /// Scripts written without spaces between words: Chinese, Japanese, Thai.
    private static func isUnspaced(_ c: Character) -> Bool {
        guard let u = c.unicodeScalars.first?.value else { return false }
        return (0x3000...0x30FF).contains(u) || (0x3400...0x9FFF).contains(u) || (0xF900...0xFAFF).contains(u)
            || (0xFF00...0xFFEF).contains(u) || (0x0E00...0x0E7F).contains(u)
    }

    /// The block under a point, for click-to-pick. Slightly forgiving at the edges.
    static func block(at point: CGPoint, in blocks: [Block]) -> Block? {
        blocks.first { $0.rect.insetBy(dx: -6, dy: -5).contains(point) }
    }
}
