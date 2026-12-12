import AppKit
import SwiftUI

/// The Screen Translate overlay: each display shows its frozen frame, dimmed, with a crosshair.
/// Drag over any text, or click a paragraph that lights up under the pointer. Esc cancels.
///
/// Hit testing is AppKit (exact, no gesture delays); drawing is SwiftUI so it matches the rest
/// of Easy Write. The panels never activate Easy Write, so the app you were in stays in front.
@MainActor
final class ScreenSelector {
    static let shared = ScreenSelector()

    struct Pick {
        let frame: ScreenCapture.Frame
        /// Points, top-left origin, within `frame.screen`.
        let rect: CGRect
        /// The same area in global screen coordinates (bottom-left origin), for placing the card.
        var globalRect: NSRect {
            let f = frame.screen.frame
            return NSRect(x: f.minX + rect.minX, y: f.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
    }

    private(set) var isActive = false
    private var overlays: [Overlay] = []
    private var completion: ((Pick?) -> Void)?
    private var pending: Task<Void, Never>?

    func begin(_ frames: [ScreenCapture.Frame], targetName: String, completion: @escaping (Pick?) -> Void) {
        finish(nil)
        isActive = true
        self.completion = completion
        let mouse = NSEvent.mouseLocation
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for frame in frames {
            let overlay = Overlay(frame: frame, targetName: targetName, selector: self)
            overlays.append(overlay)
            let isMouseScreen = NSMouseInRect(mouse, frame.screen.frame, false)
            overlay.model.showHint = isMouseScreen || frames.count == 1
            overlay.panel.alphaValue = reduceMotion ? 1 : 0
            overlay.panel.orderFrontRegardless()
            if isMouseScreen { overlay.panel.makeKey() }
            if !reduceMotion {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.14
                    overlay.panel.animator().alphaValue = 1
                }
            }
            overlay.startReading()
        }
        if !overlays.contains(where: { $0.panel.isKeyWindow }) { overlays.first?.panel.makeKey() }
    }

    func cancel() { finish(nil) }

    /// A short beat so the chosen area visibly locks in before the overlay goes. The task
    /// belongs to this session: closing or restarting the overlay cancels it.
    fileprivate func choose(_ pick: Pick) {
        pending?.cancel()
        let delay: UInt64 = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 110_000_000
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            self?.finish(pick)
        }
    }

    fileprivate func finish(_ pick: Pick?) {
        pending?.cancel()
        pending = nil
        for o in overlays { o.close() }
        overlays.removeAll()
        isActive = false
        let done = completion
        completion = nil
        done?(pick)
    }

    /// Only one display carries the hint at a time: the one the pointer is on.
    fileprivate func pointerEntered(_ overlay: Overlay) {
        for o in overlays where o !== overlay { o.model.showHint = false }
        overlay.model.showHint = true
        if !overlay.panel.isKeyWindow { overlay.panel.makeKey() }
    }
}

// MARK: - One display

@MainActor
private final class Overlay {
    let frame: ScreenCapture.Frame
    let model: SelectorModel
    let panel: SelectorPanel
    private weak var selector: ScreenSelector?
    private var reading: Task<Void, Never>?

    init(frame: ScreenCapture.Frame, targetName: String, selector: ScreenSelector) {
        self.frame = frame
        self.selector = selector
        model = SelectorModel(image: frame.image, scale: frame.scale, targetName: targetName)
        panel = SelectorPanel(contentRect: frame.screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = true
        panel.backgroundColor = .black
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.setFrame(frame.screen.frame, display: false)

        let input = SelectorInputView(frame: NSRect(origin: .zero, size: frame.screen.frame.size))
        input.model = model
        input.onPick = { [weak self] rect in self?.pick(rect) }
        input.onCancel = { [weak selector] in selector?.cancel() }
        input.onEnter = { [weak self] in if let self { self.selector?.pointerEntered(self) } }
        let host = PassthroughHostingView(rootView: SelectorCanvas(model: model))
        host.frame = input.bounds
        host.autoresizingMask = [.width, .height]
        input.addSubview(host)
        panel.contentView = input
        panel.makeFirstResponder(input)
    }

    /// Reads the whole frozen display in the background so paragraphs can light up on hover.
    func startReading() {
        let image = frame.image, scale = frame.scale
        reading = Task { [model] in
            guard let r = try? await ScreenText.read(image, pointScale: scale), !Task.isCancelled else { return }
            model.blocks = r.blocks
            model.refreshHover()
        }
    }

    private func pick(_ rect: CGRect) {
        selector?.choose(ScreenSelector.Pick(frame: frame, rect: rect))
    }

    func close() {
        reading?.cancel()
        panel.orderOut(nil)
        panel.contentView = nil
    }
}

private final class SelectorPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// SwiftUI draws; the AppKit view underneath gets every mouse and key event.
private final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - State

@MainActor
final class SelectorModel: ObservableObject {
    let image: CGImage
    let scale: CGFloat
    let targetName: String

    /// The area being dragged, or the one that was picked (points, top-left origin).
    @Published var selection: CGRect?
    @Published var locked = false
    /// The paragraph under the pointer, when no drag is in progress.
    @Published var hover: CGRect?
    @Published var showHint = true
    var blocks: [ScreenText.Block] = []
    var pointer: CGPoint?

    init(image: CGImage, scale: CGFloat, targetName: String) {
        self.image = image
        self.scale = scale
        self.targetName = targetName
    }

    func refreshHover() {
        guard selection == nil, let p = pointer, let b = ScreenText.block(at: p, in: blocks) else {
            if hover != nil { hover = nil }
            return
        }
        let r = Self.padded(b.rect)
        if hover != r { hover = r }
    }

    static func padded(_ r: CGRect) -> CGRect { r.insetBy(dx: -6, dy: -4).integral }
}

// MARK: - Input

private final class SelectorInputView: NSView {
    weak var model: SelectorModel?
    var onPick: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    var onEnter: (() -> Void)?
    private var start: CGPoint?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways,
                                                                .inVisibleRect, .cursorUpdate],
                                       owner: self, userInfo: nil))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    override func mouseEntered(with event: NSEvent) { onEnter?(); NSCursor.crosshair.set() }

    override func mouseExited(with event: NSEvent) {
        guard let model, !model.locked else { return }
        model.pointer = nil
        model.refreshHover()
    }

    override func mouseMoved(with event: NSEvent) {
        NSCursor.crosshair.set()      // Easy Write stays inactive, so cursor rects alone can't be trusted
        guard let model, !model.locked else { return }
        model.pointer = convert(event.locationInWindow, from: nil)
        model.refreshHover()
    }

    override func mouseDown(with event: NSEvent) {
        guard let model, !model.locked else { return }
        start = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        NSCursor.crosshair.set()
        guard let model, !model.locked, let start else { return }
        let p = convert(event.locationInWindow, from: nil)
        let q = CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
        let r = CGRect(x: min(start.x, q.x), y: min(start.y, q.y), width: abs(q.x - start.x), height: abs(q.y - start.y))
        guard r.width >= 3 || r.height >= 3 || model.selection != nil else { return }
        model.hover = nil
        model.selection = r
    }

    override func mouseUp(with event: NSEvent) {
        guard let model, !model.locked else { return }
        defer { start = nil }
        if let r = model.selection, r.width >= 8, r.height >= 8 {
            lock(r)
        } else if model.selection == nil || (model.selection!.width < 8 && model.selection!.height < 8) {
            // A click: take the paragraph under the pointer, if there is one.
            model.selection = nil
            let p = convert(event.locationInWindow, from: nil)
            if let b = ScreenText.block(at: p, in: model.blocks) { lock(SelectorModel.padded(b.rect)) }
        } else {
            model.selection = nil                    // a thin sliver: nothing to read
            model.refreshHover()
        }
    }

    private func lock(_ area: CGRect) {
        guard let model else { return }
        let r = area.intersection(bounds)              // a padded paragraph can poke past the edge
        guard !r.isNull, r.width >= 4, r.height >= 4 else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.1)) {
            model.hover = nil
            model.selection = r
            model.locked = true
        }
        onPick?(r)
    }

    override func rightMouseDown(with event: NSEvent) { onCancel?() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onCancel?() } else { super.keyDown(with: event) }   // Esc
    }

    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

// MARK: - Drawing

struct SelectorCanvas: View {
    @ObservedObject var model: SelectorModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Image(decorative: model.image, scale: model.scale)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: geo.size.width, height: geo.size.height)
                Dim(hole: model.selection ?? model.hover)
                    .fill(Color.black.opacity(0.46), style: FillStyle(eoFill: true))
                if let r = model.selection {
                    SelectionOutline(rect: r, strong: true)
                    if r.width >= 8, r.height >= 8 {
                        targetPill.position(pillPosition(for: r, in: geo.size))
                    }
                } else if let r = model.hover {
                    SelectionOutline(rect: r, strong: false)
                    clickPill.position(sidePillPosition(for: r, in: geo.size))
                }
                if model.showHint && model.selection == nil {
                    hint
                        .frame(maxWidth: .infinity)
                        .padding(.top, max(48, NSStatusBar.system.thickness + 26))
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.hover)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.showHint)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Screen Translate. Drag over text to translate it into \(model.targetName), or press Escape to cancel.")
    }

    private var hint: some View {
        HStack(spacing: 10) {
            AppGlyph(size: 22)
            Text("Drag over text, or click a paragraph")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(EW.text)
            Rectangle().fill(Color.white.opacity(0.14)).frame(width: 1, height: 16)
            HStack(spacing: 5) {
                Text("Into").foregroundStyle(EW.dim)
                Text(model.targetName).foregroundStyle(EW.accentText).fontWeight(.semibold)
            }
            .font(.system(size: 12.5))
            Rectangle().fill(Color.white.opacity(0.14)).frame(width: 1, height: 16)
            HStack(spacing: 5) {
                Keycap(text: "esc", size: 10)
                Text("to cancel").font(.system(size: 12)).foregroundStyle(EW.dim)
            }
        }
        .padding(.leading, 8).padding(.trailing, 14).padding(.vertical, 8)
        .background(Capsule().fill(Color(hex: 0x1A1921, opacity: 0.94)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1)))
        .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
        .fixedSize()
    }

    private var targetPill: some View {
        Pill {
            Image(systemName: "text.viewfinder").font(.system(size: 10.5, weight: .bold))
            Text(model.targetName)
        }
    }

    private var clickPill: some View {
        Pill {
            Image(systemName: "cursorarrow.click").font(.system(size: 10.5, weight: .bold))
            Text("Click to translate")
        }
    }

    /// Beside a highlighted paragraph, level with its first line, so it never covers the text
    /// below. Falls back to the under/above placement when both sides are full.
    private func sidePillPosition(for r: CGRect, in size: CGSize) -> CGPoint {
        let half: CGFloat = 70, y = min(max(r.minY + 14, 16), size.height - 16)
        if r.maxX + 10 + half * 2 < size.width { return CGPoint(x: r.maxX + 10 + half, y: y) }
        if r.minX - 10 - half * 2 > 0 { return CGPoint(x: r.minX - 10 - half, y: y) }
        return pillPosition(for: r, in: size)
    }

    /// Under the area when there is room, otherwise above it, otherwise inside its bottom edge.
    private func pillPosition(for r: CGRect, in size: CGSize) -> CGPoint {
        let x = min(max(r.midX, 90), size.width - 90)
        if r.maxY + 30 < size.height { return CGPoint(x: x, y: r.maxY + 18) }
        if r.minY - 30 > 0 { return CGPoint(x: x, y: r.minY - 18) }
        return CGPoint(x: x, y: r.maxY - 18)
    }
}

private struct Pill<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 5) { content }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9).padding(.vertical, 4.5)
            .background(Capsule().fill(LinearGradient(colors: [Color(hex: 0x8A6BFF), EW.accentDeep],
                                                      startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22)))
            .shadow(color: EW.accent.opacity(0.45), radius: 8, y: 3)
            .fixedSize()
    }
}

/// The selection outline: a crisp accent line with a soft glow. Hover uses a lighter version.
private struct SelectionOutline: View {
    let rect: CGRect
    let strong: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(EW.accent.opacity(strong ? 0 : 0.08))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color(hex: 0xA48BFF), EW.accent, Color(hex: 0xFF94CC)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: strong ? 2 : 1.5)
            )
            .shadow(color: EW.accent.opacity(strong ? 0.55 : 0.35), radius: strong ? 10 : 6)
            .frame(width: max(rect.width, 1), height: max(rect.height, 1))
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
    }
}

/// The whole screen, with a rounded hole where the text is.
private struct Dim: Shape {
    var hole: CGRect?

    func path(in r: CGRect) -> Path {
        var p = Path(r)
        if let hole, hole.width > 0, hole.height > 0 {
            p.addRoundedRect(in: hole, cornerSize: CGSize(width: 5, height: 5), style: .continuous)
        }
        return p
    }
}
