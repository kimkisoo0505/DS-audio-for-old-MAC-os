import Foundation
import Security

struct SavedConnectionProfile: Codable {
    var host: String
    var port: String
    var useHTTPS: Bool
    var trustSelfSigned: Bool
    var account: String
    var rememberPassword: Bool
    var autoLogin: Bool
}

final class KeychainHelper {
    private static let service = "com.synology.dsaudio.macos"
    private static let profileKey = "DSAudioSavedProfile"
    private static let qualityKey = "DSAudioTranscodeQuality"
    private static let libraryScopeKey = "DSAudioLibraryScope"

    static func saveProfile(_ profile: SavedConnectionProfile, password: String?) {
        if let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: profileKey)
        }
        if profile.rememberPassword, let pw = password {
            savePassword(pw, account: profile.account.isEmpty ? "default" : profile.account)
        } else {
            deletePassword(account: profile.account.isEmpty ? "default" : profile.account)
        }
    }

    static func loadProfile() -> (profile: SavedConnectionProfile, password: String?)? {
        guard let data = UserDefaults.standard.data(forKey: profileKey),
              let profile = try? JSONDecoder().decode(SavedConnectionProfile.self, from: data) else {
            return nil
        }
        let pw = profile.rememberPassword ? loadPassword(account: profile.account.isEmpty ? "default" : profile.account) : nil
        return (profile, pw)
    }

    static func saveTranscodeQuality(_ quality: TranscodeQuality) {
        UserDefaults.standard.set(quality.rawValue, forKey: qualityKey)
    }

    static func loadTranscodeQuality() -> TranscodeQuality {
        guard let raw = UserDefaults.standard.string(forKey: qualityKey),
              let q = TranscodeQuality(rawValue: raw) else {
            return .original
        }
        return q
    }

    static func saveLibraryScope(_ scope: LibraryScope) {
        UserDefaults.standard.set(scope.rawValue, forKey: libraryScopeKey)
    }

    static func loadLibraryScope() -> LibraryScope {
        guard let raw = UserDefaults.standard.string(forKey: libraryScopeKey),
              let s = LibraryScope(rawValue: raw) else {
            return .all
        }
        return s
    }

    private static func savePassword(_ password: String, account: String) {
        guard let data = password.data(using: .utf8) else { return }
        deletePassword(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    private static func loadPassword(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func deletePassword(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
