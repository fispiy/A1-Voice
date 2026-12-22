import CryptoKit
import Foundation
import Security
import SQLite3

private let SQLITE_TRANSIENT_A1 = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class LocalHistoryStore {
    private var database: OpaquePointer?
    private let key: SymmetricKey?
    private let retentionLimit = 50
    private(set) var isAvailable = false

    private static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("A1Voice", isDirectory: true)
    }

    static var hasSavedDatabase: Bool {
        FileManager.default.fileExists(atPath: defaultRoot.appendingPathComponent("history-v2.sqlite3").path)
    }

    convenience init() {
        self.init(rootURL: Self.defaultRoot)
    }

    init(rootURL root: URL) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        let keyURL = root.appendingPathComponent("history-v2.key")
        let databaseURL = root.appendingPathComponent("history-v2.sqlite3")
        if FileManager.default.fileExists(atPath: databaseURL.path),
           !FileManager.default.fileExists(atPath: keyURL.path) {
            self.key = nil
            return
        }
        self.key = Self.loadOrCreateFileKey(at: keyURL)
        guard self.key != nil else { return }
        // Keep the older Keychain-encrypted database untouched. Development signatures
        // change on every local build, which made macOS repeatedly request the login
        // password. Version 2 uses a private, local file key and never queries Keychain.
        open(databaseURL)
    }

    init(databaseURL: URL, key: SymmetricKey) {
        self.key = key
        open(databaseURL)
    }

    private func open(_ url: URL) {
        guard sqlite3_open(url.path, &database) == SQLITE_OK,
              sqlite3_exec(database, "CREATE TABLE IF NOT EXISTS history (id TEXT PRIMARY KEY, created REAL NOT NULL, app TEXT NOT NULL, profile TEXT NOT NULL, words INTEGER NOT NULL, cipher TEXT NOT NULL)", nil, nil, nil) == SQLITE_OK else { return }
        guard Self.protectFile(url), key != nil else { return }
        isAvailable = prune()
    }

    deinit { sqlite3_close(database) }

    func load(limit: Int = 50) -> [TranscriptRecord] {
        guard isAvailable, let database, limit > 0 else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT id, created, app, profile, words, cipher FROM history ORDER BY created DESC LIMIT ?", -1, &statement, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_int(statement, 1, Int32(min(limit, retentionLimit)))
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
        guard isAvailable, let database, let cipher = encrypt(record.text),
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
    func clear() -> Bool {
        guard isAvailable, let database else { return false }
        return sqlite3_exec(database, "DELETE FROM history", nil, nil, nil) == SQLITE_OK
    }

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

    /// Reapply the file policy on reopen, including upgrades from 0.3.2.
    private static func protectFile(_ url: URL) -> Bool {
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var target = url
            try target.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }

    private static func loadOrCreateFileKey(at url: URL) -> SymmetricKey? {
        let files = FileManager.default
        if files.fileExists(atPath: url.path) {
            guard protectFile(url), let data = try? Data(contentsOf: url), data.count == 32 else { return nil }
            return SymmetricKey(data: data)
        }

        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return nil
        }
        let data = Data(bytes)
        do {
            try data.write(to: url, options: [.atomic])
            guard protectFile(url) else { return nil }
            return SymmetricKey(data: data)
        } catch {
            return nil
        }
    }
}
