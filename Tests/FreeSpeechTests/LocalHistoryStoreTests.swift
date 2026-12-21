import CryptoKit
import Foundation
import XCTest
@testable import A1Voice

final class LocalHistoryStoreTests: XCTestCase {
    func testFileKeyHistorySurvivesRelaunchWithoutKeychain() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("a1-history-file-key-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = TranscriptRecord(text: "local encrypted history", createdAt: Date())

        do {
            let store = LocalHistoryStore(rootURL: directory)
            XCTAssertTrue(store.save(record))
        }
        let keyURL = directory.appendingPathComponent("history-v2.key")
        XCTAssertEqual(try Data(contentsOf: keyURL).count, 32)
        let permissions = try FileManager.default.attributesOfItem(atPath: keyURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(permissions?.intValue, 0o600)

        let reopened = LocalHistoryStore(rootURL: directory)
        XCTAssertEqual(reopened.load().first?.text, record.text)
    }

    func testRetentionAndClearSurviveRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("a1-history-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = directory.appendingPathComponent("history.sqlite3")
        let key = SymmetricKey(data: Data(repeating: 7, count: 32))

        do {
            let store = LocalHistoryStore(databaseURL: database, key: key)
            for index in 0..<55 {
                XCTAssertTrue(store.save(TranscriptRecord(
                    text: "dictation \(index)",
                    createdAt: Date(timeIntervalSince1970: TimeInterval(index)))))
            }
            XCTAssertEqual(store.load(limit: 100).count, 50)
            XCTAssertEqual(store.load(limit: 1).first?.text, "dictation 54")
        }

        do {
            let reopened = LocalHistoryStore(databaseURL: database, key: key)
            XCTAssertEqual(reopened.load(limit: 100).count, 50)
            XCTAssertTrue(reopened.clear())
        }

        let afterClear = LocalHistoryStore(databaseURL: database, key: key)
        XCTAssertTrue(afterClear.load(limit: 100).isEmpty)
    }
}
