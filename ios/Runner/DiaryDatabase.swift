import Foundation
import SQLite3

enum DiaryDatabaseError: Error {
  case invalidRecord
  case unavailable
}

final class DiaryDatabase {
  enum Table: String {
    case entries = "diary_entries"
    case reports = "ai_analysis_reports"
    case updates = "suggestion_updates"
    case settings
  }

  private let database: OpaquePointer
  // Copy string parameters before the Swift temporary buffers go out of scope.
  private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  init(at file: URL) throws {
    var handle: OpaquePointer?
    let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FILEPROTECTION_COMPLETE
    guard sqlite3_open_v2(file.path, &handle, flags, nil) == SQLITE_OK, let handle else {
      sqlite3_close(handle)
      throw DiaryDatabaseError.unavailable
    }
    let schema = """
        PRAGMA foreign_keys = ON;
        PRAGMA secure_delete = ON;
        CREATE TABLE IF NOT EXISTS diary_entries (
          id TEXT PRIMARY KEY NOT NULL,
          payload TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS ai_analysis_reports (
          id TEXT PRIMARY KEY NOT NULL,
          payload TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS suggestion_updates (
          id TEXT PRIMARY KEY NOT NULL,
          report_id TEXT NOT NULL REFERENCES ai_analysis_reports(id) ON DELETE CASCADE,
          payload TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS suggestion_updates_report ON suggestion_updates(report_id);
        CREATE TABLE IF NOT EXISTS settings (
          id TEXT PRIMARY KEY NOT NULL,
          payload TEXT NOT NULL
        );
        """
    guard sqlite3_exec(handle, schema, nil, nil, nil) == SQLITE_OK else {
      sqlite3_close(handle)
      throw DiaryDatabaseError.unavailable
    }
    database = handle
  }

  static func open() throws -> DiaryDatabase {
    let manager = FileManager.default
    var directory = try manager.url(
      for: .applicationSupportDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true
    ).appendingPathComponent("Diary", isDirectory: true)
    try manager.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.complete]
    )
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    return try DiaryDatabase(at: directory.appendingPathComponent("diary.sqlite3"))
  }

  deinit { sqlite3_close(database) }

  func load() throws -> [String: Any] {
    let settings = try records(in: .settings).first
    return [
      "entries": try records(in: .entries),
      "reports": try records(in: .reports),
      "updates": try records(in: .updates),
      "settings": settings.map { $0 as Any } ?? NSNull(),
    ]
  }

  func save(_ json: String, in table: Table) throws {
    guard let record = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    else { throw DiaryDatabaseError.invalidRecord }

    let id: String
    if table == .settings {
      id = "settings"
    } else {
      guard let value = record["id"] as? String, !value.isEmpty else {
        throw DiaryDatabaseError.invalidRecord
      }
      id = value
    }

    if table == .updates {
      guard let reportID = record["reportId"] as? String, !reportID.isEmpty else {
        throw DiaryDatabaseError.invalidRecord
      }
      try change(
        """
        INSERT INTO suggestion_updates(id, report_id, payload) VALUES (?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET report_id = excluded.report_id, payload = excluded.payload
        """,
        [id, reportID, json]
      )
    } else {
      try change(
        """
        INSERT INTO \(table.rawValue)(id, payload) VALUES (?, ?)
        ON CONFLICT(id) DO UPDATE SET payload = excluded.payload
        """,
        [id, json]
      )
    }
  }

  func delete(_ id: String, from table: Table) throws {
    try change("DELETE FROM \(table.rawValue) WHERE id = ?", [id])
  }

  func replace(with data: [String: Any]) throws {
    guard let entries = data["entries"] as? [String],
          let reports = data["reports"] as? [String],
          let updates = data["updates"] as? [String],
          data["settings"] == nil || data["settings"] is NSNull || data["settings"] is String
    else { throw DiaryDatabaseError.invalidRecord }

    try execute("BEGIN IMMEDIATE")
    do {
      try execute("""
        DELETE FROM suggestion_updates;
        DELETE FROM ai_analysis_reports;
        DELETE FROM diary_entries;
        DELETE FROM settings;
        """)
      for entry in entries { try save(entry, in: .entries) }
      for report in reports { try save(report, in: .reports) }
      for update in updates { try save(update, in: .updates) }
      if let settings = data["settings"] as? String { try save(settings, in: .settings) }
      try execute("COMMIT")
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }

  func wipe() throws {
    let empty: [String] = []
    try replace(with: ["entries": empty, "reports": empty, "updates": empty])
  }

  private func records(in table: Table) throws -> [String] {
    let statement = try prepare("SELECT payload FROM \(table.rawValue) ORDER BY rowid")
    defer { sqlite3_finalize(statement) }
    var payloads: [String] = []
    var status = sqlite3_step(statement)
    while status == SQLITE_ROW {
      guard let text = sqlite3_column_text(statement, 0) else {
        throw DiaryDatabaseError.unavailable
      }
      let bytes = UnsafeBufferPointer(start: text, count: Int(sqlite3_column_bytes(statement, 0)))
      payloads.append(String(decoding: bytes, as: UTF8.self))
      status = sqlite3_step(statement)
    }
    guard status == SQLITE_DONE else { throw DiaryDatabaseError.unavailable }
    return payloads
  }

  private func change(_ sql: String, _ values: [String]) throws {
    let statement = try prepare(sql)
    defer { sqlite3_finalize(statement) }
    for (index, value) in values.enumerated() {
      guard value.utf8.count <= Int(Int32.max) else { throw DiaryDatabaseError.invalidRecord }
      guard sqlite3_bind_text(
        statement, Int32(index + 1), value, Int32(value.utf8.count), transient
      ) == SQLITE_OK else { throw DiaryDatabaseError.unavailable }
    }
    guard sqlite3_step(statement) == SQLITE_DONE else { throw DiaryDatabaseError.unavailable }
  }

  private func execute(_ sql: String) throws {
    guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
      throw DiaryDatabaseError.unavailable
    }
  }

  private func prepare(_ sql: String) throws -> OpaquePointer {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
      throw DiaryDatabaseError.unavailable
    }
    return statement
  }
}
