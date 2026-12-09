import Flutter
import LocalAuthentication
import Security
import UIKit
import UniformTypeIdentifiers
import UserNotifications

final class DiaryPlatform: NSObject, UIDocumentPickerDelegate {
  private let work = DispatchQueue(label: "yunxu_diary.storage", qos: .userInitiated)
  private let notifications = UNUserNotificationCenter.current()
  private let diaryReminder = "yunxu_diary.diary"
  private let actionReminder = "yunxu_diary.actions"
  private var documentResult: FlutterResult?
  private var importPassword: String?
  private var reminderTask: Task<Void, Never>?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "authenticate":
      authenticate(result)
    case "exportData":
      guard let arguments = call.arguments as? [String: Any],
            let json = arguments["json"] as? String
      else { return result(invalidArguments()) }
      share(json: json, password: arguments["password"] as? String, result: result)
    case "importBackup":
      guard let password = call.arguments as? String, !password.isEmpty
      else { return result(invalidArguments()) }
      importBackup(password: password, result: result)
    case "setReminders":
      guard let arguments = call.arguments as? [String: Any],
            Self.validMinute(arguments["diary"]),
            Self.validMinute(arguments["actions"])
      else { return result(invalidArguments()) }
      let diary = arguments["diary"] as? Int
      let actions = arguments["actions"] as? Int
      enqueueReminderChange {
        do {
          result(try await self.setReminders(diary: diary, actions: actions))
        } catch {
          result(self.error("notifications", "無法設定提醒，請稍後再試。"))
        }
      }
    case "wipe":
      enqueueReminderChange {
        _ = try? await self.setReminders(diary: nil, actions: nil)
        self.run(result) {
          try self.setApiKey("")
          try DiaryDatabase.open().wipe()
          return nil
        }
      }
    case "load", "saveEntry", "saveReport", "saveUpdate", "saveSettings",
         "deleteEntry", "deleteReport", "replaceData", "getApiKey", "setApiKey":
      run(result) { try self.storage(call) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func storage(_ call: FlutterMethodCall) throws -> Any? {
    switch call.method {
    case "getApiKey":
      return try getApiKey()
    case "setApiKey":
      guard let key = call.arguments as? String else { throw DiaryDatabaseError.invalidRecord }
      try setApiKey(key)
      return nil
    default:
      break
    }
    let database = try DiaryDatabase.open()
    switch call.method {
    case "load":
      return try database.load()
    case "replaceData":
      guard let data = call.arguments as? [String: Any] else {
        throw DiaryDatabaseError.invalidRecord
      }
      try database.replace(with: data)
    case "deleteEntry", "deleteReport":
      guard let id = call.arguments as? String else { throw DiaryDatabaseError.invalidRecord }
      try database.delete(id, from: call.method == "deleteEntry" ? .entries : .reports)
    default:
      let tables: [String: DiaryDatabase.Table] = [
        "saveEntry": .entries, "saveReport": .reports,
        "saveUpdate": .updates, "saveSettings": .settings,
      ]
      guard let table = tables[call.method], let json = call.arguments as? String else {
        throw DiaryDatabaseError.invalidRecord
      }
      try database.save(json, in: table)
    }
    return nil
  }

  private func run(_ result: @escaping FlutterResult, operation: @escaping () throws -> Any?) {
    work.async {
      let value: Any?
      do {
        value = try operation()
      } catch DiaryDatabaseError.invalidRecord {
        value = self.invalidArguments()
      } catch NativeError.keychain {
        value = self.error("keychain", "無法存取 iPhone 鑰匙圈。")
      } catch {
        value = self.error("storage", "無法存取日記資料，請確認 iPhone 已解鎖後再試。")
      }
      DispatchQueue.main.async { result(value) }
    }
  }

  private enum NativeError: Error {
    case keychain
  }

  private var keyIdentity: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Bundle.main.bundleIdentifier ?? "yunxu_diary",
      kSecAttrAccount as String: "openai_api_key",
    ]
  }

  private func getApiKey() throws -> String? {
    var query = keyIdentity
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var output: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &output)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess,
          let data = output as? Data,
          let key = String(data: data, encoding: .utf8)
    else { throw NativeError.keychain }
    return key
  }

  private func setApiKey(_ key: String) throws {
    let identity = keyIdentity
    if key.isEmpty {
      let status = SecItemDelete(identity as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound
      else { throw NativeError.keychain }
      return
    }

    let values: [String: Any] = [
      kSecValueData as String: Data(key.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    let status = SecItemUpdate(identity as CFDictionary, values as CFDictionary)
    if status == errSecItemNotFound {
      let attributes = identity.merging(values) { _, value in value }
      guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
      else { throw NativeError.keychain }
    } else if status != errSecSuccess {
      throw NativeError.keychain
    }
  }

  private func authenticate(_ result: @escaping FlutterResult) {
    let context = LAContext()
    let policy = LAPolicy.deviceOwnerAuthentication
    guard context.canEvaluatePolicy(policy, error: nil) else {
      return result(error("auth_unavailable", "請先在 iPhone 設定裝置密碼。"))
    }
    context.evaluatePolicy(policy, localizedReason: "解鎖成長日記") { success, _ in
      DispatchQueue.main.async { result(success) }
    }
  }

  private func enqueueReminderChange(_ operation: @escaping @MainActor () async -> Void) {
    let previous = reminderTask
    reminderTask = Task { @MainActor in
      await previous?.value
      await operation()
    }
  }

  private static func validMinute(_ value: Any?) -> Bool {
    if value == nil || value is NSNull { return true }
    if let minute = value as? Int { return (0..<1440).contains(minute) }
    return false
  }

  private func setReminders(diary: Int?, actions: Int?) async throws -> Bool {
    if diary == nil { clearReminder(diaryReminder) }
    if actions == nil { clearReminder(actionReminder) }
    if diary == nil && actions == nil { return true }
    let settings = await notifications.notificationSettings()
    switch settings.authorizationStatus {
    case .notDetermined:
      guard try await notifications.requestAuthorization(options: [.alert, .sound]) else {
        return false
      }
    case .denied:
      clearReminder(diaryReminder)
      clearReminder(actionReminder)
      return false
    default:
      break
    }
    if let diary {
      try await schedule(diaryReminder, title: "寫日記的時間到了", time: diary)
    }
    if let actions {
      try await schedule(actionReminder, title: "回顧進度的時間到了", time: actions)
    }
    return true
  }

  private func clearReminder(_ identifier: String) {
    notifications.removePendingNotificationRequests(withIdentifiers: [identifier])
    notifications.removeDeliveredNotifications(withIdentifiers: [identifier])
  }

  private func schedule(_ identifier: String, title: String, time: Int) async throws {
    let content = UNMutableNotificationContent()
    content.title = title
    content.sound = .default
    let trigger = UNCalendarNotificationTrigger(
      dateMatching: DateComponents(hour: time / 60, minute: time % 60), repeats: true
    )
    try await notifications.add(UNNotificationRequest(
      identifier: identifier, content: content, trigger: trigger
    ))
  }

  private static var exportDirectory: URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("DiaryExports", isDirectory: true)
  }

  static func clearPreviousExports() {
    try? FileManager.default.removeItem(at: exportDirectory)
  }

  private func share(json: String, password: String?, result: @escaping FlutterResult) {
    let directory = Self.exportDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    work.async {
      do {
        let plaintext = Data(json.utf8)
        let payload: Data
        let fileExtension: String
        if let password {
          payload = try DiaryBackup.encrypt(plaintext, password: password)
          fileExtension = "yunxudiary"
        } else {
          payload = plaintext
          fileExtension = "json"
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("成長日記.\(fileExtension)")
        try payload.write(to: file, options: [.atomic, .completeFileProtection])
        DispatchQueue.main.async { self.presentShare(file, cleanup: directory, result: result) }
      } catch {
        try? FileManager.default.removeItem(at: directory)
        DispatchQueue.main.async {
          result(self.error("export", "無法建立匯出檔案。"))
        }
      }
    }
  }

  private func presentShare(_ file: URL, cleanup: URL, result: @escaping FlutterResult) {
    guard let presenter = presenter() else {
      try? FileManager.default.removeItem(at: cleanup)
      return result(error("presentation", "無法開啟 iPhone 分享畫面。"))
    }
    let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = presenter.view
    sheet.popoverPresentationController?.sourceRect = CGRect(
      x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1
    )
    sheet.popoverPresentationController?.permittedArrowDirections = []
    sheet.completionWithItemsHandler = { _, completed, _, failure in
      try? FileManager.default.removeItem(at: cleanup)
      if failure != nil {
        result(self.error("export", "無法分享匯出檔案。"))
      } else {
        result(completed)
      }
    }
    presenter.present(sheet, animated: true)
  }

  private func importBackup(password: String, result: @escaping FlutterResult) {
    guard documentResult == nil, let presenter = presenter() else {
      return result(error("presentation", "無法開啟 iPhone 檔案選擇器。"))
    }
    documentResult = result
    importPassword = password
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    presenter.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let result = documentResult
    documentResult = nil
    importPassword = nil
    result?(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let result = documentResult, let password = importPassword else { return }
    documentResult = nil
    importPassword = nil
    guard let file = urls.first else { return result(nil) }
    work.async {
      defer {
        let temporaryDirectory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        let pickedFile = file.resolvingSymlinksInPath()
        if pickedFile.path.hasPrefix(temporaryDirectory.path + "/") {
          try? FileManager.default.removeItem(at: pickedFile)
        }
      }
      do {
        let json = try DiaryBackup.decrypt(Data(contentsOf: file), password: password)
        DispatchQueue.main.async { result(json) }
      } catch {
        DispatchQueue.main.async {
          result(self.error("backup", "無法開啟備份。請檢查密碼和檔案格式。"))
        }
      }
    }
  }

  private func presenter() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard var presenter = scenes
      .filter({ $0.activationState == .foregroundActive })
      .compactMap({ $0.keyWindow?.rootViewController })
      .first
    else { return nil }
    while let presented = presenter.presentedViewController {
      if presented.isBeingDismissed { return nil }
      presenter = presented
    }
    return presenter.isBeingDismissed ? nil : presenter
  }

  private func invalidArguments() -> FlutterError {
    error("invalid_data", "資料格式不正確。")
  }

  private func error(_ code: String, _ message: String) -> FlutterError {
    FlutterError(code: code, message: message, details: nil)
  }
}
