import Cocoa

enum Corner: String, CaseIterable {
    case off, topLeft, topRight, bottomLeft, bottomRight
    var title: String {
        switch self {
        case .off: return "Desligado"
        case .topLeft: return "Superior esquerdo"
        case .topRight: return "Superior direito"
        case .bottomLeft: return "Inferior esquerdo"
        case .bottomRight: return "Inferior direito"
        }
    }

    /// Canto (em coordenadas Cocoa, origem embaixo à esquerda) em que o ponto está, considerando a tela que o contém.
    static func at(_ p: NSPoint, in frames: [NSRect], edge: CGFloat = 2) -> Corner? {
        guard let f = frames.first(where: { $0.insetBy(dx: -1, dy: -1).contains(p) }) else { return nil }
        let left = p.x <= f.minX + edge, right = p.x >= f.maxX - edge
        let bottom = p.y <= f.minY + edge, top = p.y >= f.maxY - edge
        let c: Corner?
        switch (left, right, top, bottom) {
        case (true, _, true, _): c = .topLeft
        case (_, true, true, _): c = .topRight
        case (true, _, _, true): c = .bottomLeft
        case (_, true, _, true): c = .bottomRight
        default: c = nil
        }
        guard let corner = c else { return nil }
        // Canto "de verdade" só se o lado de fora não encosta em outra tela (senão o cursor está só passando de uma tela para outra).
        let dx: CGFloat = left ? -3 : 3, dy: CGFloat = bottom ? -3 : 3
        let probes = [NSPoint(x: p.x + dx, y: p.y), NSPoint(x: p.x, y: p.y + dy), NSPoint(x: p.x + dx, y: p.y + dy)]
        if probes.contains(where: { q in frames.contains { $0 != f && $0.insetBy(dx: -1, dy: -1).contains(q) } }) { return nil }
        return corner
    }
}

enum CornerMod: Int, CaseIterable {
    case none, option, command, control, shift
    var title: String { ["Nenhum", "⌥ Option", "⌘ Command", "⌃ Control", "⇧ Shift"][rawValue] }
    var flags: NSEvent.ModifierFlags { [[], .option, .command, .control, .shift][rawValue] }
}

enum PinchFingers {
    static let options: [(Int, String)] = [(0, "Desligado"), (3, "3 dedos"), (4, "4 dedos"), (5, "5 dedos")]
}

/// Gatilhos extras para abrir/fechar: hot corner e pinça no trackpad.
final class Triggers {
    private let toggle: () -> Void
    private let show: () -> Void
    private let hide: () -> Void
    private let isVisible: () -> Bool
    private var timer: Timer?
    private var dwell = 0, armed = true
    private var tap: CFMachPort?
    private var fingers = 0, pinchAcc: CGFloat = 0

    init(toggle: @escaping () -> Void, show: @escaping () -> Void, hide: @escaping () -> Void, isVisible: @escaping () -> Bool) {
        self.toggle = toggle; self.show = show; self.hide = hide; self.isVisible = isVisible
        NotificationCenter.default.addObserver(forName: .lgApply, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        refresh()
    }

    func refresh() {
        let st = Settings.shared
        if st.hotCorner != .off, timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        } else if st.hotCorner == .off { timer?.invalidate(); timer = nil; dwell = 0; armed = true }
        if st.pinchFingers > 0 { startPinch() } else if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
    }

    // MARK: hot corner
    private func tick() {
        let st = Settings.shared
        let mods = NSEvent.modifierFlags.intersection([.option, .command, .control, .shift])
        guard mods == st.hotCornerMod.flags,
              Corner.at(NSEvent.mouseLocation, in: NSScreen.screens.map(\.frame)) == st.hotCorner else {
            dwell = 0; armed = true; return          // saiu do canto: rearma
        }
        dwell += 1
        if dwell >= 2 && armed { armed = false; toggle() }   // ~0,2 s encostado no canto
    }

    // MARK: pinça (gesto 29 = fingers, 30 = magnify). Tap só de escuta; precisa de Acessibilidade.
    private func startPinch() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: true); return }
        guard AXIsProcessTrusted() else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if Settings.shared.pinchFingers > 0 { self?.startPinch() } }
            return
        }
        let mask = CGEventMask((1 << 29) | (1 << 30))
        let cb: CGEventTapCallBack = { _, type, event, refcon in
            Unmanaged<Triggers>.fromOpaque(refcon!).takeUnretainedValue().gesture(type, event)
            return Unmanaged.passUnretained(event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                        eventsOfInterest: mask, callback: cb, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.startPinch() }
            return
        }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    private func gesture(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }; return }
        guard let ns = NSEvent(cgEvent: event) else { return }
        if type.rawValue == 29 {
            fingers = ns.touches(matching: .touching, in: nil).count
        } else if type.rawValue == 30 {
            if ns.phase == .began { pinchAcc = 0 }
            if fingers >= Settings.shared.pinchFingers { pinchAcc += ns.magnification }
            if ns.phase == .ended {
                let acc = pinchAcc; pinchAcc = 0
                DispatchQueue.main.async { [self] in
                    if acc < -0.25, !isVisible() { show() }          // pinça para dentro abre (como o Launchpad)
                    else if acc > 0.25, isVisible() { hide() }       // abrir os dedos fecha
                }
            }
        }
    }
}
