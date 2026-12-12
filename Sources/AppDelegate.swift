import Cocoa
import SwiftUI
import ServiceManagement

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

func lgLog(_ m: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/LaunchGrid.log")
    let line = "\(Date()) \(m)\n"
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(to: url, atomically: true, encoding: .utf8) }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: OverlayWindow?
    private var statusItem: NSStatusItem?
    private var lastHide = Date.distantPast
    private var barWindow: NSWindow?
    private let model = LauncherModel()
    private var triggers: Triggers?
    private var tap: CFMachPort?
    private var scrollAcc: CGFloat = 0
    private var scrollFired = false
    private var lastFlip: TimeInterval = 0
    private var lastDelta: CGFloat = 0
    private var visible: Bool { window?.isVisible ?? false }
    static let debug = ProcessInfo.processInfo.environment["LG_DEBUG"] != nil

    func applicationDidFinishLaunching(_ n: Notification) {
        model.onLaunch = { [weak self] item in self?.launch(item) }
        model.onClose = { [weak self] in self?.hide() }
        model.onQuit = { NSApp.terminate(nil) }
        model.onRestart = {
            let p = Process(); p.launchPath = "/bin/sh"
            p.arguments = ["-c", "sleep 0.6; open /Applications/LaunchGrid.app"]
            try? p.run(); NSApp.terminate(nil)
        }
        model.onSettings = { [weak self] in self?.hide(); SettingsWindow.show(model: self!.model) }
        scanInBackground()
        installMonitors()
        applyAppearance()
        NotificationCenter.default.addObserver(forName: .lgApply, object: nil, queue: .main) { [weak self] _ in self?.applyAppearance() }
        NotificationCenter.default.addObserver(forName: .lgRescan, object: nil, queue: .main) { [weak self] _ in self?.scanInBackground() }
        startTap()
        triggers = Triggers(toggle: { [weak self] in self?.toggle() }, show: { [weak self] in self?.show() },
                            hide: { [weak self] in self?.hide() }, isVisible: { [weak self] in self?.visible ?? false })
        if SMAppService.mainApp.status == .notRegistered { try? SMAppService.mainApp.register() }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.hide()
        }
        if CommandLine.arguments.contains("--show") { show() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        toggle(); return false
    }

    // MARK: window
    private func scanInBackground() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let items = AppStore().scan(extra: Settings.shared.extraFolders)
            DispatchQueue.main.async {
                guard let self = self, items != self.model.apps else { return }
                self.model.apps = items
            }
        }
    }

    private func buildWindow(for screen: NSScreen) -> OverlayWindow {
        let w = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)   // Dock stays visible on top
        w.isOpaque = false
        w.backgroundColor = .clear                                  // BackgroundView paints it
        w.hasShadow = false
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: LauncherView(model: model))
        host.frame = NSRect(origin: .zero, size: screen.frame.size)
        host.autoresizingMask = [.width, .height]
        w.contentView = host
        // Covers the menu bar strip too; the Dock window sits between the two, so it stays visible.
        let bar = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        bar.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
        bar.isOpaque = false
        bar.backgroundColor = NSColor(white: 0.02, alpha: 0.985)
        bar.hasShadow = false
        bar.ignoresMouseEvents = true
        bar.isReleasedWhenClosed = false
        bar.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        barWindow = bar
        return w
    }

    func toggle() { visible ? hide() : show() }

    func show() {
        let st = Settings.shared
        let goHome = st.homeMinutes == 0 || (st.homeMinutes > 0 && Date().timeIntervalSince(lastHide) > Double(st.homeMinutes) * 60)
        model.reset(goHome: goHome)
        scanInBackground()
        let mouse = NSEvent.mouseLocation
        let screen = st.showOn == .main ? NSScreen.screens[0]
            : (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!)
        let w = window ?? buildWindow(for: screen)
        window = w
        let dock = Int(CGWindowLevelForKey(.dockWindow))
        w.level = NSWindow.Level(rawValue: st.hideDock ? dock + 1 : dock - 1)
        let windowed = st.displayMode == .window
        if windowed {
            let f = screen.visibleFrame
            let size = NSSize(width: f.width * 0.74, height: f.height * 0.78)
            w.setFrame(NSRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2, width: size.width, height: size.height), display: false)
        } else {
            w.setFrame(screen.frame, display: false)
        }
        w.hasShadow = windowed
        w.alphaValue = 0
        if let bar = barWindow {
            if !windowed && st.background == .dark {
                let h = max(screen.frame.maxY - screen.visibleFrame.maxY, 32)
                bar.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.maxY - h, width: screen.frame.width, height: h), display: false)
                bar.alphaValue = 0
                bar.orderFrontRegardless()
            } else { bar.orderOut(nil) }
        }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.16; w.animator().alphaValue = 1; barWindow?.animator().alphaValue = 1 }
    }

    func hide() {
        guard let w = window, w.isVisible else { return }
        lastHide = Date()
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.12; w.animator().alphaValue = 0; barWindow?.animator().alphaValue = 0 }) {
            w.orderOut(nil); self.barWindow?.orderOut(nil)
        }
    }

    func launch(_ item: AppItem) {
        hide()
        NSWorkspace.shared.openApplication(at: item.url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: input inside the overlay
    private func installMonitors() {
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in
            guard let self = self, self.visible else { return e }
            switch e.keyCode {
            case 53: if self.model.editing { self.model.editing = false } else { self.hide() }; return nil   // esc
            case 43 where e.modifierFlags.contains(.command): self.model.onSettings(); return nil   // ⌘,
            case 123 where self.model.query.isEmpty: self.model.go(-1); return nil
            case 124 where self.model.query.isEmpty: self.model.go(1); return nil
            default: return e
            }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] e in
            guard let self = self, self.visible else { return e }
            if !e.momentumPhase.isEmpty { return e }          // inertia must not count as a new gesture
            let raw = abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? e.scrollingDeltaX : e.scrollingDeltaY
            if !e.hasPreciseScrollingDeltas {                  // mouse wheel: one notch step with a cooldown
                if abs(raw) > 0 && e.timestamp - self.lastFlip > 0.35 { self.model.go(raw < 0 ? 1 : -1); self.lastFlip = e.timestamp }
                return e
            }
            let m = self.model
            if e.phase == .began || e.phase == .mayBegin { self.scrollAcc = 0; self.lastDelta = 0 }
            if e.phase == .changed || e.phase == .began {
                self.scrollAcc += raw; self.lastDelta = raw
                var off = self.scrollAcc * 1.4                   // finger distance -> page distance
                let limit = m.stride
                off = max(-limit, min(limit, off))
                // rubber-band at the first/last page
                if (off > 0 && m.page == 0) || (off < 0 && m.page >= m.pageCount - 1) { off *= 0.25 }
                m.dragOffset = off
            }
            if e.phase == .ended || e.phase == .cancelled {
                let off = m.dragOffset
                let frac: CGFloat = m.sensitivity == .gentle ? 0.30 : m.sensitivity == .normal ? 0.22 : 0.14
                let flick = abs(self.lastDelta) > (m.sensitivity == .gentle ? 14 : 9)
                let go = abs(off) > m.stride * frac || (flick && abs(off) > 50)
                m.endDrag(commit: go ? (off < 0 ? 1 : -1) : 0)
                self.scrollAcc = 0
            }
            return e
        }
    }

    // MARK: menu bar / Dock icon
    private func applyAppearance() {
        let st = Settings.shared
        NSApp.setActivationPolicy(st.dockIcon ? .regular : .accessory)
        if st.menuBarIcon {
            if statusItem == nil {
                let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                it.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "LaunchGrid")
                let m = NSMenu()
                m.addItem(MenuItemAction("Abrir LaunchGrid") { [weak self] in self?.show() })
                m.addItem(MenuItemAction("Ajustes…", key: ",") { [weak self] in self?.model.onSettings() })
                m.addItem(.separator())
                m.addItem(MenuItemAction("Sair do LaunchGrid", key: "q") { NSApp.terminate(nil) })
                it.menu = m
                statusItem = it
            }
        } else if let it = statusItem {
            NSStatusBar.system.removeStatusItem(it); statusItem = nil
        }
    }

    // MARK: system key (the Touch Bar / F4 launchpad button)
    private var askedForAccess = false
    private func startTap() {
        if !AXIsProcessTrusted() {
            lgLog("not trusted for accessibility yet")
            if !askedForAccess {                     // ask once; afterwards just retry silently
                askedForAccess = true
                let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(opts)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startTap() }
            return
        }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << 14)
        let cb: CGEventTapCallBack = { _, type, event, refcon in
            let me = Unmanaged<AppDelegate>.fromOpaque(refcon!).takeUnretainedValue()
            return me.handle(type: type, event: event)
        }
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: CGEventMask(mask), callback: cb,
                                userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap = tap else {
            // permission not granted yet: retry until it is
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.startTap() }
            return
        }
        lgLog("event tap active")
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if type == .keyDown {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code >= 96 || code == 63 { lgLog("keyDown code=\(code)") }   // function/media keys only
            let st = Settings.shared
            let flags = NSEvent.ModifierFlags(rawValue: UInt(event.flags.rawValue)).intersection([.command, .option, .control, .shift])
            if !st.recordingHotkey, st.hotkeyCode >= 0, Int(code) == st.hotkeyCode, Int(flags.rawValue) == st.hotkeyMods {
                DispatchQueue.main.async { self.toggle() }; return nil
            }
            if code == 131 && st.interceptF4 { DispatchQueue.main.async { self.toggle() }; return nil }   // F4 / Launchpad key
        } else if type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 {
            let key = (ns.data1 & 0xFFFF0000) >> 16
            let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
            lgLog("system key=\(key) down=\(down)")
            if (key == 160 || key == 131) && Settings.shared.interceptF4 {                                           // launch-panel keys
                if down { DispatchQueue.main.async { self.toggle() } }
                return nil
            }
        }
        return Unmanaged.passUnretained(event)
    }
}
