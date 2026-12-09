import CommonCrypto
import CryptoKit
import Foundation
import Security

enum DiaryBackupError: Error {
  case invalidBackup
  case encryptionFailed
}

enum DiaryBackup {
  // The marker specifies the format and PBKDF2-SHA256 parameters. A future
  // format can retain support for v1 backups if its parameters change.
  private static let marker = Data("YXDIARY1".utf8)
  private static let saltLength = 16
  private static let iterations: UInt32 = 600_000

  static func encrypt(_ plaintext: Data, password: String) throws -> Data {
    var salt = Data(count: saltLength)
    let status = salt.withUnsafeMutableBytes {
      SecRandomCopyBytes(kSecRandomDefault, saltLength, $0.baseAddress!)
    }
    guard status == errSecSuccess else { throw DiaryBackupError.encryptionFailed }
    let header = marker + salt
    let box = try AES.GCM.seal(
      plaintext, using: key(password: password, salt: salt), authenticating: header
    )
    guard let sealed = box.combined else { throw DiaryBackupError.encryptionFailed }
    return header + sealed
  }

  static func decrypt(_ file: Data, password: String) throws -> String {
    let headerLength = marker.count + saltLength
    guard file.count >= headerLength + 28, file.starts(with: marker) else {
      throw DiaryBackupError.invalidBackup
    }
    let header = Data(file.prefix(headerLength))
    let salt = Data(header.suffix(saltLength))
    do {
      let box = try AES.GCM.SealedBox(combined: Data(file.dropFirst(headerLength)))
      let data = try AES.GCM.open(
        box, using: key(password: password, salt: salt), authenticating: header
      )
      guard let json = String(data: data, encoding: .utf8) else {
        throw DiaryBackupError.invalidBackup
      }
      return json
    } catch {
      throw DiaryBackupError.invalidBackup
    }
  }

  private static func key(password: String, salt: Data) throws -> SymmetricKey {
    guard !password.isEmpty else { throw DiaryBackupError.encryptionFailed }
    var keyBytes = [UInt8](repeating: 0, count: 32)
    let keyLength = keyBytes.count
    let status = salt.withUnsafeBytes { saltBytes in
      CCKeyDerivationPBKDF(
        CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count,
        saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations, &keyBytes, keyLength
      )
    }
    guard status == kCCSuccess else { throw DiaryBackupError.encryptionFailed }
    return SymmetricKey(data: keyBytes)
  }
}
