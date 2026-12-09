import Foundation
import Testing
@testable import Runner

struct RunnerTests {
  @Test func databaseReopensAndInvalidRestoreRollsBack() throws {
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let entry = #"{"id":"entry-1","text":"原始日記"}"#
    let report = #"{"id":"report-1","title":"分析"}"#
    let update = #"{"id":"update-1","reportId":"report-1","note":"實踐心得"}"#
    do {
      let database = try DiaryDatabase(at: file)
      try database.save(entry, in: .entries)
      try database.save(report, in: .reports)
      try database.save(update, in: .updates)
    }

    let reopened = try DiaryDatabase(at: file)
    #expect(try reopened.load()["entries"] as? [String] == [entry])
    #expect(try reopened.load()["updates"] as? [String] == [update])

    #expect(throws: DiaryDatabaseError.self) {
      try reopened.replace(with: ["entries": [String](), "reports": [String](), "updates": [update]])
    }
    #expect(try reopened.load()["entries"] as? [String] == [entry])
    #expect(try reopened.load()["reports"] as? [String] == [report])

    try reopened.delete("report-1", from: .reports)
    #expect(try reopened.load()["updates"] as? [String] == [])
    try reopened.wipe()
    #expect(try reopened.load()["entries"] as? [String] == [])
  }

  @Test func backupRequiresPasswordAndRejectsTampering() throws {
    let json = #"{"text":"成長日記備份"}"#
    let password = "長一點的密碼123"
    let encrypted = try DiaryBackup.encrypt(Data(json.utf8), password: password)
    #expect(try DiaryBackup.decrypt(encrypted, password: password) == json)
    #expect(throws: DiaryBackupError.self) {
      try DiaryBackup.decrypt(encrypted, password: "錯誤密碼")
    }

    var tampered = encrypted
    tampered[tampered.index(before: tampered.endIndex)] ^= 1
    #expect(throws: DiaryBackupError.self) {
      try DiaryBackup.decrypt(tampered, password: password)
    }
  }
}
