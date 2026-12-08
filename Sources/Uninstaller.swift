import Cocoa

/// Desinstala um app e os arquivos associados (nomes exatos por bundle id; nunca apaga, só move para o Lixo).
enum Uninstaller {
    static func related(bundleId: String, name: String) -> [URL] {
        let lib = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        var candidates: [URL] = [
            "Application Support/\(bundleId)", "Application Support/\(name)", "Caches/\(bundleId)", "Preferences/\(bundleId).plist",
            "Containers/\(bundleId)", "Saved Application State/\(bundleId).savedState", "WebKit/\(bundleId)",
            "HTTPStorages/\(bundleId)", "HTTPStorages/\(bundleId).binarycookies", "Logs/\(name)", "Application Scripts/\(bundleId)",
            "Cookies/\(bundleId).binarycookies",
        ].map { lib.appendingPathComponent($0) }
        let fm = FileManager.default
        for dir in ["Group Containers", "LaunchAgents"] {                    // nomes com prefixo/sufixo de time id
            for n in (try? fm.contentsOfDirectory(atPath: lib.appendingPathComponent(dir).path)) ?? [] where n.contains(bundleId) {
                candidates.append(lib.appendingPathComponent(dir).appendingPathComponent(n))
            }
        }
        return candidates.filter { fm.fileExists(atPath: $0.path) }
    }

    static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue { return (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0 }
        var total: Int64 = 0
        guard let en = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        for case let u as URL in en {
            total += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    /// Só apps em /Applications ou na home; apps do sistema ficam de fora.
    static func canUninstall(_ item: AppItem) -> Bool {
        !item.isFolder && (item.id.hasPrefix("/Applications") || item.id.hasPrefix(NSHomeDirectory()))
    }

    static func run(_ item: AppItem, done: @escaping () -> Void) {
        guard canUninstall(item) else { return }
        let extra = item.bundleId.hasPrefix("com.apple.") ? [] : related(bundleId: item.bundleId, name: item.name)
        let fmt = ByteCountFormatter(); fmt.countStyle = .file
        let total = ([item.url] + extra).reduce(Int64(0)) { $0 + size(of: $1) }
        let a = NSAlert()
        a.messageText = "Desinstalar \(item.name)?"
        let list = extra.prefix(10).map { "• " + $0.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }.joined(separator: "\n")
        a.informativeText = "O app e \(extra.count) item(ns) associado(s) irão para o Lixo (\(fmt.string(fromByteCount: total))). Dá para recuperar pelo Lixo.\n\n" + (list.isEmpty ? "Nenhum arquivo associado encontrado." : list) + (extra.count > 10 ? "\n…" : "")
        a.addButton(withTitle: "Mover para o Lixo"); a.addButton(withTitle: "Cancelar")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        NSWorkspace.shared.recycle([item.url] + extra) { trashed, error in
            DispatchQueue.main.async {
                if error != nil && trashed.isEmpty {
                    let e = NSAlert(); e.messageText = "Não foi possível mover para o Lixo"
                    e.informativeText = "Alguns itens podem estar protegidos. Remova-os manualmente no Finder."; e.runModal()
                }
                done()
            }
        }
    }
}
