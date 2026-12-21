import CryptoKit
import Foundation
import Security
import SQLite3

private let SQLITE_TRANSIENT_A1 = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class LocalHistoryStore {
    private var database: OpaquePointer?
    private let key: SymmetricKey?
    private let retentionLimit = 50

    init() {
        self.key = Self.loadOrCreateKey()
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("A1Voice", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        open(root.appendingPathComponent("history.sqlite3"))
    }

    init(databaseURL: URL, key: SymmetricKey) {
        self.key = key
        open(databaseURL)
    }

    private func open(_ url: URL) {
        guard sqlite3_open(url.path, &database) == SQLITE_OK,
              sqlite3_exec(database, "CREATE TABLE IF NOT EXISTS history (id TEXT PRIMARY KEY, created REAL NOT NULL, app TEXT NOT NULL, profile TEXT NOT NULL, words INTEGER NOT NULL, cipher TEXT NOT NULL)", nil, nil, nil) == SQLITE_OK else { return }
        _ = prune()
    }

    deinit { sqlite3_close(database) }

    func load(limit: Int = 50) -> [TranscriptRecord] {
        var statement: OpaquePointer?
        sqlite3_prepare_v2(database, "SELECT id, created, app, profile, words, cipher FROM history ORDER BY created DESC LIMIT ?", -1, &statement, nil)
        sqlite3_bind_int(statement, 1, Int32(limit))
        defer { sqlite3_finalize(statement) }
        var result: [TranscriptRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let idText = sqlite3_column_text(statement, 0),
                  let appText = sqlite3_column_text(statement, 2),
                  let profileText = sqlite3_column_text(statement, 3),
                  let cipherText = sqlite3_column_text(statement, 5),
                  let id = UUID(uuidString: String(cString: idText)),
                  let text = decrypt(String(cString: cipherText)) else { continue }
            result.append(TranscriptRecord(
                id: id, text: text,
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                application: String(cString: appText),
                profile: String(cString: profileText)))
        }
        return result
    }

    @discardableResult
    func save(_ record: TranscriptRecord) -> Bool {
        guard let database, let cipher = encrypt(record.text),
              sqlite3_exec(database, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { return false }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "INSERT OR REPLACE INTO history VALUES (?, ?, ?, ?, ?, ?)", -1, &statement, nil) == SQLITE_OK else {
            sqlite3_exec(database, "ROLLBACK", nil, nil, nil)
            return false
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, record.id.uuidString, -1, SQLITE_TRANSIENT_A1)
        sqlite3_bind_double(statement, 2, record.createdAt.timeIntervalSince1970)
        sqlite3_bind_text(statement, 3, record.application, -1, SQLITE_TRANSIENT_A1)
        sqlite3_bind_text(statement, 4, record.profile, -1, SQLITE_TRANSIENT_A1)
        sqlite3_bind_int(statement, 5, Int32(record.text.split(separator: " ").count))
        sqlite3_bind_text(statement, 6, cipher, -1, SQLITE_TRANSIENT_A1)
        guard sqlite3_step(statement) == SQLITE_DONE, prune(),
              sqlite3_exec(database, "COMMIT", nil, nil, nil) == SQLITE_OK else {
            sqlite3_exec(database, "ROLLBACK", nil, nil, nil)
            return false
        }
        return true
    }

    @discardableResult
    func clear() -> Bool { sqlite3_exec(database, "DELETE FROM history", nil, nil, nil) == SQLITE_OK }

    private func prune() -> Bool {
        guard let database else { return false }
        let sql = "DELETE FROM history WHERE id NOT IN (SELECT id FROM history ORDER BY created DESC LIMIT \(retentionLimit))"
        return sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK
    }

    private func encrypt(_ text: String) -> String? {
        guard let key else { return nil }
        guard let sealed = try? AES.GCM.seal(Data(text.utf8), using: key), let combined = sealed.combined else { return nil }
        return combined.base64EncodedString()
    }

    private func decrypt(_ text: String) -> String? {
        guard let key else { return nil }
        guard let data = Data(base64Encoded: text), let box = try? AES.GCM.SealedBox(combined: data),
              let clear = try? AES.GCM.open(box, using: key) else { return nil }
        return String(data: clear, encoding: .utf8)
    }

    private static func loadOrCreateKey() -> SymmetricKey? {
        let service = "org.fispiy.a1voice.history"
        let account = "local-history-v1"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecAttrSynchronizable as String: false
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        // A locked, denied, or corrupt existing item must never be replaced.
        guard status == errSecItemNotFound else { return nil }
        let legacyQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecAttrSynchronizable as String: false
        ]
        item = nil
        let legacyStatus = SecItemCopyMatching(legacyQuery as CFDictionary, &item)
        if legacyStatus == errSecSuccess, let data = item as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        guard legacyStatus == errSecItemNotFound else { return nil }
        let data = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data
        ]
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { return nil }
        return SymmetricKey(data: data)
    }
}
