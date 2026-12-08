import Cocoa
import SwiftUI

extension Notification.Name {
    static let lgApply = Notification.Name("lgApply")      // menu bar icon / Dock icon changed
    static let lgRescan = Notification.Name("lgRescan")    // app sources changed
}

enum BackgroundKind: String, CaseIterable {
    case dark, image, glass
    var title: String { self == .dark ? "Escuro" : self == .image ? "Imagem de Fundo" : "Efeito de Vidro" }
}
enum DisplayMode: String, CaseIterable {
    case full, window
    var title: String { self == .full ? "Tela cheia" : "Janela" }
}
enum ShowOn: String, CaseIterable {
    case active, main
    var title: String { self == .active ? "Tela Ativa" : "Tela Principal" }
}

final class Settings: ObservableObject {
    static let shared = Settings()
    static let homeOptions: [(Int, String)] = [(0, "Sempre"), (1, "Após 1 minuto"), (5, "Após 5 minutos"), (30, "Após 30 minutos"), (-1, "Nunca")]
    static let exportKeys = ["cols", "rows", "hideNames", "hideDock", "displayMode", "background", "blur", "closeOnEmpty", "showOn",
                             "homeMinutes", "hotkeyCode", "hotkeyMods", "hotkeyLabel", "interceptF4", "menuBarIcon", "dockIcon",
                             "hotCorner", "hotCornerMod", "pinchFingers", "hidden", "showHiddenInSearch", "extraFolders", "sort", "sensitivity"]
    private static let ud = UserDefaults.standard
    private static func b(_ k: String, _ d: Bool) -> Bool { ud.object(forKey: k) as? Bool ?? d }
    private static func i(_ k: String, _ d: Int) -> Int { ud.object(forKey: k) as? Int ?? d }

    var recordingHotkey = false
    private let ud = Settings.ud

    @Published var cols: Int { didSet { ud.set(cols, forKey: "cols") } }
    @Published var rows: Int { didSet { ud.set(rows, forKey: "rows") } }
    @Published var hideNames: Bool { didSet { ud.set(hideNames, forKey: "hideNames") } }
    @Published var hideDock: Bool { didSet { ud.set(hideDock, forKey: "hideDock") } }
    @Published var displayMode: DisplayMode { didSet { ud.set(displayMode.rawValue, forKey: "displayMode") } }
    @Published var background: BackgroundKind { didSet { ud.set(background.rawValue, forKey: "background") } }
    @Published var blur: Double { didSet { ud.set(blur, forKey: "blur") } }
    @Published var closeOnEmpty: Bool { didSet { ud.set(closeOnEmpty, forKey: "closeOnEmpty") } }
    @Published var showOn: ShowOn { didSet { ud.set(showOn.rawValue, forKey: "showOn") } }
    @Published var homeMinutes: Int { didSet { ud.set(homeMinutes, forKey: "homeMinutes") } }
    @Published var hotkeyCode: Int { didSet { ud.set(hotkeyCode, forKey: "hotkeyCode") } }
    @Published var hotkeyMods: Int { didSet { ud.set(hotkeyMods, forKey: "hotkeyMods") } }
    @Published var hotkeyLabel: String { didSet { ud.set(hotkeyLabel, forKey: "hotkeyLabel") } }
    @Published var interceptF4: Bool { didSet { ud.set(interceptF4, forKey: "interceptF4") } }
    @Published var menuBarIcon: Bool { didSet { ud.set(menuBarIcon, forKey: "menuBarIcon"); NotificationCenter.default.post(name: .lgApply, object: nil) } }
    @Published var dockIcon: Bool { didSet { ud.set(dockIcon, forKey: "dockIcon"); NotificationCenter.default.post(name: .lgApply, object: nil) } }
    @Published var hotCorner: Corner { didSet { ud.set(hotCorner.rawValue, forKey: "hotCorner"); NotificationCenter.default.post(name: .lgApply, object: nil) } }
    @Published var hotCornerMod: CornerMod { didSet { ud.set(hotCornerMod.rawValue, forKey: "hotCornerMod") } }
    @Published var pinchFingers: Int { didSet { ud.set(pinchFingers, forKey: "pinchFingers"); NotificationCenter.default.post(name: .lgApply, object: nil) } }
    @Published var hidden: [String] { didSet { ud.set(hidden, forKey: "hidden") } }
    @Published var showHiddenInSearch: Bool { didSet { ud.set(showHiddenInSearch, forKey: "showHiddenInSearch") } }
    @Published var extraFolders: [String] {
        didSet { ud.set(extraFolders, forKey: "extraFolders"); NotificationCenter.default.post(name: .lgRescan, object: nil) }
    }

    private init() {
        let ud = Settings.ud
        cols = min(max(Settings.i("cols", 7), 3), 12)
        rows = min(max(Settings.i("rows", 5), 2), 8)
        hideNames = Settings.b("hideNames", false)
        hideDock = Settings.b("hideDock", false)
        displayMode = DisplayMode(rawValue: ud.string(forKey: "displayMode") ?? "") ?? .full
        background = BackgroundKind(rawValue: ud.string(forKey: "background") ?? "") ?? .dark
        blur = ud.object(forKey: "blur") as? Double ?? 0.7
        closeOnEmpty = Settings.b("closeOnEmpty", true)
        showOn = ShowOn(rawValue: ud.string(forKey: "showOn") ?? "") ?? .active
        homeMinutes = Settings.i("homeMinutes", 5)
        hotkeyCode = Settings.i("hotkeyCode", -1)
        hotkeyMods = Settings.i("hotkeyMods", 0)
        hotkeyLabel = ud.string(forKey: "hotkeyLabel") ?? ""
        interceptF4 = Settings.b("interceptF4", true)
        menuBarIcon = Settings.b("menuBarIcon", false)
        dockIcon = Settings.b("dockIcon", false)
        hotCorner = Corner(rawValue: ud.string(forKey: "hotCorner") ?? "") ?? .off
        hotCornerMod = CornerMod(rawValue: Settings.i("hotCornerMod", 0)) ?? .none
        pinchFingers = Settings.i("pinchFingers", 0)
        hidden = ud.stringArray(forKey: "hidden") ?? []
        showHiddenInSearch = Settings.b("showHiddenInSearch", false)
        extraFolders = ud.stringArray(forKey: "extraFolders") ?? []
    }

    func hide(_ path: String) { if !hidden.contains(path) { hidden.append(path) } }
    func unhide(_ path: String) { hidden.removeAll { $0 == path } }

    var hotkeyText: String {
        guard hotkeyCode >= 0 else { return "Gravar atalho" }
        let m = NSEvent.ModifierFlags(rawValue: UInt(hotkeyMods))
        return (m.contains(.control) ? "⌃" : "") + (m.contains(.option) ? "⌥" : "") + (m.contains(.shift) ? "⇧" : "")
            + (m.contains(.command) ? "⌘" : "") + hotkeyLabel
    }

    func exportData() -> Data? {
        var d: [String: Any] = [:]
        for k in Settings.exportKeys { if let v = ud.object(forKey: k) { d[k] = v } }
        return try? PropertyListSerialization.data(fromPropertyList: d, format: .xml, options: 0)
    }
    func importData(_ data: Data) -> Bool {
        guard let d = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else { return false }
        for k in Settings.exportKeys { if let v = d[k] { ud.set(v, forKey: k) } }
        return true
    }
    func resetAll() { for k in Settings.exportKeys { ud.removeObject(forKey: k) } }
}

// MARK: background

enum Wallpaper {
    private static var cache: (key: String, image: NSImage)?
    /// Desktop picture, downscaled and blurred once (cheap to draw afterwards).
    static func blurred(radius: Double, screen: NSScreen?) -> NSImage? {
        guard let screen = screen ?? NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let key = "\(url.path)|\(Int(radius * 20))"
        if let c = cache, c.key == key { return c.image }
        guard let src = NSImage(contentsOf: url),
              let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = 640, h = max(1, Int(640 * CGFloat(cg.height) / CGFloat(cg.width)))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let small = ctx.makeImage() else { return nil }
        var ci = CIImage(cgImage: small)
        let ext = ci.extent
        if radius > 0.01, let f = CIFilter(name: "CIGaussianBlur") {
            f.setValue(ci.clampedToExtent(), forKey: kCIInputImageKey)
            f.setValue(radius * 24, forKey: kCIInputRadiusKey)
            if let out = f.outputImage { ci = out.cropped(to: ext) }
        }
        let rep = NSCIImageRep(ciImage: ci)
        let img = NSImage(size: NSSize(width: w, height: h)); img.addRepresentation(rep)
        cache = (key, img)
        return img
    }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView(); v.material = .fullScreenUI; v.blendingMode = .behindWindow; v.state = .active; return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

struct BackgroundView: View {
    @ObservedObject var st = Settings.shared
    var body: some View {
        ZStack {
            switch st.background {
            case .dark:
                Color(white: 0.02).opacity(0.985)
            case .image:
                if let img = Wallpaper.blurred(radius: st.blur, screen: nil) {
                    Image(nsImage: img).resizable().scaledToFill().overlay(Color.black.opacity(0.45))
                } else { Color(white: 0.02) }
            case .glass:
                VisualEffect().overlay(Color.black.opacity(0.35))
            }
        }
    }
}
