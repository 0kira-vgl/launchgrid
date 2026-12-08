import Foundation

/// Layout persistente, identificado por bundle id (não pelo caminho, que muda ao mover o app).
/// Arquivo: ~/Library/Application Support/LaunchGrid/layout.json
final class LayoutStore {
    static let shared = LayoutStore()
    static let currentVersion = 1

    private struct Disk: Codable {
        var version = LayoutStore.currentVersion
        var customOrder: [String] = []
        var aliases: [String: String] = [:]
        var folders: [Folder] = []
        var exportDate: String?
    }
    struct Folder: Codable, Equatable { var id: String; var name: String; var apps: [String] }

    private var disk = Disk()
    private let url: URL

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LaunchGrid", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = ProcessInfo.processInfo.environment["LG_LAYOUT_PATH"].map { URL(fileURLWithPath: $0) } ?? dir.appendingPathComponent("layout.json")   // LG_LAYOUT_PATH: só para testes
        if let data = try? Data(contentsOf: url), let d = try? JSONDecoder().decode(Disk.self, from: data),
           d.version <= LayoutStore.currentVersion { disk = d }
    }

    struct BackupError: LocalizedError {
        let errorDescription: String?
    }
    func replace(order: [String], folders: [Folder]) { disk.customOrder = order; disk.folders = folders; save() }

    /// Backup em JSON versionado (aliases, ordem e pastas).
    func exportData() throws -> Data {
        var d = disk; d.exportDate = ISO8601DateFormatter().string(from: Date())
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(d)
    }
    func importData(_ data: Data) throws {
        guard let d = try? JSONDecoder().decode(Disk.self, from: data) else { throw BackupError(errorDescription: "O arquivo não é um backup do LaunchGrid.") }
        guard d.version <= LayoutStore.currentVersion else { throw BackupError(errorDescription: "Versão de backup não suportada (\(d.version)).") }
        disk = d; disk.exportDate = nil; save()
    }

    var customOrder: [String] { disk.customOrder }
    var folders: [Folder] { disk.folders }
    func folderId(containing bundleId: String) -> String? { disk.folders.first { $0.apps.contains(bundleId) }?.id }

    /// Cria uma pasta com o app (tirando-o de outra pasta, se houver) e a coloca na posição dele.
    @discardableResult func createFolder(with bundleId: String, name: String = "Nova Pasta") -> String {
        removeFromFolders(bundleId)
        let f = Folder(id: UUID().uuidString, name: name, apps: [bundleId])
        disk.folders.append(f)
        if let i = disk.customOrder.firstIndex(of: bundleId) { disk.customOrder[i] = "folder:" + f.id }
        else { disk.customOrder.append("folder:" + f.id) }
        save(); return f.id
    }
    func add(_ bundleId: String, toFolder id: String) {
        guard disk.folders.contains(where: { $0.id == id }) else { return }     // destino inexistente: não mexe em nada
        removeFromFolders(bundleId, keepEmpty: true)
        guard let i = disk.folders.firstIndex(where: { $0.id == id }) else { return }
        disk.folders[i].apps.append(bundleId)
        disk.customOrder.removeAll { $0 == bundleId }
        pruneEmpty(); save()
    }
    /// Tira o app da pasta e devolve ao fim da grade.
    func removeFromFolder(_ bundleId: String) {
        removeFromFolders(bundleId)
        disk.customOrder.removeAll { $0 == bundleId }; disk.customOrder.append(bundleId); save()
    }
    func renameFolder(_ id: String, to name: String) {
        guard let i = disk.folders.firstIndex(where: { $0.id == id }) else { return }
        let n = name.trimmingCharacters(in: .whitespaces)
        disk.folders[i].name = n.isEmpty ? "Pasta" : n; save()
    }
    func ungroup(_ id: String) {
        guard let f = disk.folders.first(where: { $0.id == id }) else { return }
        let key = "folder:" + id
        let at = disk.customOrder.firstIndex(of: key) ?? disk.customOrder.count
        disk.customOrder.removeAll { $0 == key }
        disk.customOrder.insert(contentsOf: f.apps, at: min(at, disk.customOrder.count))
        disk.folders.removeAll { $0.id == id }; save()
    }
    private func removeFromFolders(_ bundleId: String, keepEmpty: Bool = false) {
        for i in disk.folders.indices { disk.folders[i].apps.removeAll { $0 == bundleId } }
        if !keepEmpty { pruneEmpty() }
    }
    private func pruneEmpty() {
        let empty = disk.folders.filter { $0.apps.isEmpty }.map { "folder:" + $0.id }
        disk.folders.removeAll { $0.apps.isEmpty }
        disk.customOrder.removeAll { empty.contains($0) }
    }

    func alias(for key: String) -> String? { disk.aliases[key] }
    func setAlias(_ name: String?, for key: String) {
        if let n = name?.trimmingCharacters(in: .whitespaces), !n.isEmpty { disk.aliases[key] = n } else { disk.aliases[key] = nil }
        save()
    }

    func setCustomOrder(_ order: [String]) { disk.customOrder = order; save() }

    private func save() {
        guard let data = try? JSONEncoder().encode(disk) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
