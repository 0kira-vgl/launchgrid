import Foundation
import SQLite3

/// Tempo de uso por app (últimos N dias) lido do knowledgeC.db do macOS. Exige Full Disk Access;
/// sem permissão devolve nil e quem chama cai para o contador do Spotlight.
enum UsageStats {
    static var dbPath: String { NSHomeDirectory() + "/Library/Application Support/Knowledge/knowledgeC.db" }

    /// bundleId → segundos de uso na janela.
    static func load(days: Int = 30) -> [String: Double]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return nil }
        defer { sqlite3_close(db) }
        let sql = """
        SELECT ZVALUESTRING, SUM(MAX(ZENDDATE - ZSTARTDATE, 0)) FROM ZOBJECT
        WHERE ZSTREAMNAME = '/app/usage' AND ZVALUESTRING IS NOT NULL AND ZSTARTDATE >= ? AND ZSTARTDATE < ?
        GROUP BY ZVALUESTRING
        """
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(st) }
        let now = Date().timeIntervalSinceReferenceDate      // ZSTARTDATE usa a época de 2001
        sqlite3_bind_double(st, 1, now - Double(days) * 86_400)
        sqlite3_bind_double(st, 2, now + 60)
        var out: [String: Double] = [:]
        while sqlite3_step(st) == SQLITE_ROW {
            guard let c = sqlite3_column_text(st, 0) else { continue }
            out[String(cString: c)] = sqlite3_column_double(st, 1)
        }
        return out
    }
}
