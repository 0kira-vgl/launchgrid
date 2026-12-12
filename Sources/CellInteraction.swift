import Cocoa
import SwiftUI

extension NSPasteboard.PasteboardType {
    static let lgItem = NSPasteboard.PasteboardType("com.matheus.launchgrid.item")
}

/// Fonte única do arraste: sobrevive mesmo que a célula de origem saia da tela (troca de página).
final class DragSource: NSObject, NSDraggingSource {
    static let shared = DragSource()
    var ended: () -> Void = {}
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : [.move, .generic]     // Dock aceita; Lixo não
    }
    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) { ended() }
}

/// Camada AppKit sobre o ícone: clique, clique longo, arraste (inclusive para a Dock), soltar e menu.
final class CellView: NSView {
    var item: AppItem?
    var iconSize: CGFloat = 72
    var blocked: () -> Bool = { false }
    var onClick: (NSEvent.ModifierFlags) -> Void = { _ in }
    var onLongPress: () -> Void = {}
    var onBadge: (() -> Void)?                        // nil = sem botão de apagar
    var onDragStart: () -> Void = {}
    var onDragEnd: () -> Void = {}
    var onTarget: (Bool) -> Void = { _ in }
    var onDrop: (String) -> Void = { _ in }
    var makeMenu: () -> NSMenu? = { nil }

    private var down: NSPoint?
    private var holdTimer: Timer?
    private var held = false

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { blocked() ? nil : super.hitTest(point) }
    override func menu(for event: NSEvent) -> NSMenu? { holdTimer?.invalidate(); return makeMenu() }

    private var iconRect: NSRect { NSRect(x: (bounds.width - iconSize) / 2, y: 8, width: iconSize, height: iconSize) }

    override func mouseDown(with e: NSEvent) {
        down = convert(e.locationInWindow, from: nil); held = false
        let t = Timer(timeInterval: 0.5, repeats: false) { [weak self] _ in self?.held = true; self?.onLongPress() }
        RunLoop.main.add(t, forMode: .common)
        holdTimer = t
    }

    override func mouseDragged(with e: NSEvent) {
        guard let start = down, let item = item else { return }
        let p = convert(e.locationInWindow, from: nil)
        guard hypot(p.x - start.x, p.y - start.y) > 5 else { return }
        holdTimer?.invalidate(); down = nil

        let pb = NSPasteboardItem()
        pb.setString(item.bundleId, forType: .lgItem)
        if !item.isFolder { pb.setString(item.url.absoluteString, forType: .fileURL) }
        let drag = NSDraggingItem(pasteboardWriter: pb)
        let r = iconRect.offsetBy(dx: p.x - start.x, dy: p.y - start.y)
        drag.setDraggingFrame(r, contents: item.icon)
        DragSource.shared.ended = onDragEnd
        onDragStart()
        beginDraggingSession(with: [drag], event: e, source: DragSource.shared)
    }

    override func mouseUp(with e: NSEvent) {
        holdTimer?.invalidate()
        guard down != nil else { return }
        down = nil
        let p = convert(e.locationInWindow, from: nil)
        if let badge = onBadge, hypot(p.x - iconRect.minX - 4, p.y - iconRect.minY - 4) < 16 { badge(); return }
        if !held && bounds.contains(p) { onClick(e.modifierFlags) }
    }

    // MARK: destino
    private func dragged(_ s: NSDraggingInfo) -> String? {
        guard let id = s.draggingPasteboard.string(forType: .lgItem), id != item?.bundleId else { return nil }
        return id
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation {
        guard dragged(s) != nil else { return [] }
        onTarget(true); return .move
    }
    override func draggingExited(_ s: NSDraggingInfo?) { onTarget(false) }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        onTarget(false)
        guard let id = dragged(s) else { return false }
        onDrop(id); return true
    }
}

struct CellInteraction: NSViewRepresentable {
    let configure: (CellView) -> Void
    func makeNSView(context: Context) -> CellView {
        let v = CellView(); v.registerForDraggedTypes([.lgItem]); configure(v); return v
    }
    func updateNSView(_ v: CellView, context: Context) { configure(v) }
}

/// Área sem ícone: recebe o que for solto nela e, parada sobre ela, repete `onHover` (troca de página).
final class DropZoneView: NSView {
    var onClick: () -> Void = {}
    var onDrop: (String) -> Void = { _ in }
    var onHover: (() -> Void)?
    private var timer: Timer?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with e: NSEvent) {
        if bounds.contains(convert(e.locationInWindow, from: nil)) { onClick() }
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation {
        if onHover != nil {
            let t = Timer(timeInterval: 0.7, repeats: true) { [weak self] _ in self?.onHover?() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        return .move
    }
    private func stop() { timer?.invalidate(); timer = nil }
    override func draggingExited(_ s: NSDraggingInfo?) { stop() }
    override func draggingEnded(_ s: NSDraggingInfo) { stop() }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        stop()
        guard let id = s.draggingPasteboard.string(forType: .lgItem) else { return false }
        onDrop(id); return true
    }
}

struct DropZone: NSViewRepresentable {
    var onClick: () -> Void
    var onHover: (() -> Void)? = nil
    var onDrop: (String) -> Void = { _ in }
    func makeNSView(context: Context) -> DropZoneView {
        let v = DropZoneView(); v.registerForDraggedTypes([.lgItem]); update(v); return v
    }
    func updateNSView(_ v: DropZoneView, context: Context) { update(v) }
    private func update(_ v: DropZoneView) { v.onClick = onClick; v.onHover = onHover; v.onDrop = onDrop }
}
