import Cocoa

struct AppItem: Identifiable, Hashable {
    let id: String
    let bundleId: String      // chave estável do layout (cai para o caminho se o app não tiver bundle id)
    let name: String
    let url: URL
    let icon: NSImage
    var added: Date = .distantPast
    var lastOpened: Date = .distantPast
    var uses: Int = 0
    var category = ""
    var isFolder = false
    var children: [AppItem] = []
    static func == (a: AppItem, b: AppItem) -> Bool { a.id == b.id && a.name == b.name && a.children.map(\.id) == b.children.map(\.id) }
    func hash(into h: inout Hasher) { h.combine(id) }
}

final class AppStore {
    private let roots = [
        "/Applications",
        "/Applications/Utilities",
        "/System/Applications",
        "/System/Applications/Utilities",
        "/System/Cryptexes/App/System/Applications",
        NSHomeDirectory() + "/Applications",
    ]

    /// Heavy: call off the main thread. Icons are loaded here so the UI never does I/O while drawing.
    func scan(extra: [String] = []) -> [AppItem] {
        var seen = Set<String>()
        var items: [AppItem] = []
        let usage = UsageStats.load()      // nil sem Full Disk Access → mantém o contador do Spotlight
        let fm = FileManager.default
        for root in roots + extra {
            guard let names = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for n in names where n.hasSuffix(".app") {
                let path = root + "/" + n
                let url = URL(fileURLWithPath: path)
                let bundle = Bundle(url: url)
                if bundle?.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true { continue }
                if bundle?.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool == true { continue }
                let key = bundle?.bundleIdentifier ?? path
                if !seen.insert(key).inserted { continue }
                var name = fm.displayName(atPath: path)          // localized (pt-BR)
                if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
                if let a = LayoutStore.shared.alias(for: key) { name = a }
                let icon = NSWorkspace.shared.icon(forFile: path)
                icon.size = NSSize(width: 144, height: 144)
                var item = AppItem(id: path, bundleId: key, name: name, url: url, icon: icon)
                if let md = MDItemCreateWithURL(nil, url as CFURL) {
                    item.added = MDItemCopyAttribute(md, "kMDItemDateAdded" as CFString) as? Date
                        ?? (try? fm.attributesOfItem(atPath: path)[.creationDate] as? Date) ?? .distantPast
                    item.lastOpened = MDItemCopyAttribute(md, "kMDItemLastUsedDate" as CFString) as? Date ?? .distantPast
                    item.uses = MDItemCopyAttribute(md, "kMDItemUseCount" as CFString) as? Int ?? 0
                }
                if let u = usage?[key] { item.uses = Int(u) }
                item.category = (bundle?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String) ?? ""
                items.append(item)
            }
        }
        return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
