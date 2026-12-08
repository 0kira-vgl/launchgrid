import Cocoa
import SQLite3

/// Importa o layout do Launchpad do sistema e exporta/importa backups do layout do LaunchGrid.
enum LaunchpadImport {
    struct Result { var order: [String]; var folders: [LayoutStore.Folder] }

    static var dbPath: String {
        var buf = [Int8](repeating: 0, count: 1024)
        let n = confstr(_CS_DARWIN_USER_DIR, &buf, buf.count)
        let dir = n > 0 ? String(cString: buf) : NSTemporaryDirectory()
        return dir + "com.apple.dock.launchpad/db/db"
    }

    /// Modelo do banco (confirmado num banco real): items.type 1=raiz, 2=grupo(pasta), 3=página, 4=app.
    /// raiz → páginas (ignora HOLDINGPAGE) → apps | grupo → página → apps. Títulos em `groups`, bundle id em `apps`.
    static func read(path: String = dbPath) -> Result? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return nil }
        defer { sqlite3_close(db) }
        func rows(_ sql: String, _ cols: Int32) -> [[String?]] {
            var st: OpaquePointer?; var out: [[String?]] = []
            guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(st) }
            while sqlite3_step(st) == SQLITE_ROW {
                out.append((0..<cols).map { i in sqlite3_column_text(st, i).map { String(cString: $0) } })
            }
            return out
        }
        guard let rootStr = rows("SELECT value FROM dbinfo WHERE key='launchpad_root'", 1).first?.first ?? nil, let root = Int(rootStr) else { return nil }
        let items = rows("SELECT rowid, uuid, type, parent_id, ordering FROM items", 5).compactMap { r -> (id: Int, uuid: String, type: Int, parent: Int, ord: Int)? in
            guard let a = r[0].flatMap(Int.init), let t = r[2].flatMap(Int.init), let p = r[3].flatMap(Int.init) else { return nil }
            return (a, r[1] ?? "", t, p, r[4].flatMap(Int.init) ?? 0)
        }
        var bundle: [Int: String] = [:]
        for r in rows("SELECT item_id, bundleid FROM apps", 2) { if let i = r[0].flatMap(Int.init), let b = r[1], !b.isEmpty { bundle[i] = b } }
        var title: [Int: String] = [:]
        for r in rows("SELECT item_id, title FROM groups", 2) { if let i = r[0].flatMap(Int.init), let t = r[1], !t.isEmpty { title[i] = t } }
        let kids = Dictionary(grouping: items, by: \.parent).mapValues { $0.sorted { $0.ord < $1.ord } }

        var order: [String] = [], folders: [LayoutStore.Folder] = []
        var seen = Set<String>()
        func apps(under id: Int) -> [String] {      // apps de uma página (ou página dentro de um grupo)
            var out: [String] = []
            for c in kids[id] ?? [] {
                if c.type == 4, let b = bundle[c.id] { out.append(b) }
                else if c.type == 3 { out += apps(under: c.id) }
            }
            return out
        }
        for page in kids[root] ?? [] where page.type == 3 && !page.uuid.contains("HOLDINGPAGE") {
            for c in kids[page.id] ?? [] {
                if c.type == 4, let b = bundle[c.id], seen.insert(b).inserted { order.append(b) }
                else if c.type == 2 {
                    let members = apps(under: c.id).filter { seen.insert($0).inserted }
                    guard !members.isEmpty else { continue }
                    let f = LayoutStore.Folder(id: UUID().uuidString, name: title[c.id] ?? "Pasta", apps: members)
                    folders.append(f); order.append("folder:" + f.id)
                }
            }
        }
        return order.isEmpty ? nil : Result(order: order, folders: folders)
    }
}

enum LayoutTransfer {
    private static func confirm(_ title: String, _ text: String) -> Bool {
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        a.addButton(withTitle: "Substituir"); a.addButton(withTitle: "Cancelar")
        return a.runModal() == .alertFirstButtonReturn
    }
    private static func info(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }

    static func importLaunchpad(_ model: LauncherModel) {
        guard let r = LaunchpadImport.read() else { info("Launchpad não encontrado", "Não achei dados do Launchpad do sistema neste Mac."); return }
        guard confirm("Substituir o layout atual?", "O layout e as pastas atuais serão trocados pelo do Launchpad do sistema (\(r.folders.count) pastas). Isso não pode ser desfeito.") else { return }
        LayoutStore.shared.replace(order: r.order, folders: r.folders)
        model.sort = .custom; model.reorder()
    }

    static func organize(_ model: LauncherModel) {
        guard confirm("Organizar por categoria?", "Os apps serão agrupados em pastas pela categoria de cada app (2 ou mais por categoria). O layout e as pastas atuais serão substituídos.") else { return }
        model.organizeByCategory()
    }

    static func exportBackup() {
        let p = NSSavePanel(); p.nameFieldStringValue = "LaunchGrid.lgbackup"; p.message = "Salvar backup do layout"
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try LayoutStore.shared.exportData().write(to: url, options: .atomic); info("Backup exportado", url.path) }
        catch { info("Falha ao exportar", error.localizedDescription) }
    }

    static func importBackup(_ model: LauncherModel) {
        let p = NSOpenPanel(); p.message = "Escolha um backup do LaunchGrid"; p.allowsMultipleSelection = false
        guard p.runModal() == .OK, let url = p.url, let data = try? Data(contentsOf: url) else { return }
        guard confirm("Substituir o layout atual?", "O layout e as pastas atuais serão sobrescritos pelo backup. Isso não pode ser desfeito.") else { return }
        do { try LayoutStore.shared.importData(data); model.sort = .custom; model.reorder() }
        catch { info("Backup inválido", error.localizedDescription) }
    }
}
