import Foundation
import Security

enum Keychain {
    private static let service = "com.cell.XatuHelper.credential"

    static func savePassword(_ password: String, account: String) throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: Data(password.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        var status = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(base.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    static func loadPassword(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }

    static func deletePassword(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func casAccountKey(for account: String) -> String {
        "cas:\(account)"
    }

    static func saveCASPassword(_ password: String, account: String) throws {
        try savePassword(password, account: casAccountKey(for: account))
    }

    static func loadCASPassword(account: String) -> String? {
        loadPassword(account: casAccountKey(for: account))
    }

    static func deleteCASPassword(account: String) {
        deletePassword(account: casAccountKey(for: account))
    }

    static func chaoxingAccountKey(for account: String) -> String {
        "chaoxing:\(account)"
    }

    static func saveChaoxingCookie(_ cookieHeader: String, account: String) throws {
        try savePassword(cookieHeader, account: chaoxingAccountKey(for: account))
    }

    static func loadChaoxingCookie(account: String) -> String? {
        loadPassword(account: chaoxingAccountKey(for: account))
    }

    static func deleteChaoxingCookie(account: String) {
        deletePassword(account: chaoxingAccountKey(for: account))
    }

    static func effectiveCASPassword(account: String, identity: CampusIdentity = Preferences.campusIdentity) -> String? {
        switch identity {
        case .undergraduate:
            return loadPassword(account: account)
        case .graduate:
            return loadCASPassword(account: account)
        }
    }
}

enum Preferences {
    private static let studentKey = "xatu.studentID"
    private static let appModeKey = "xatu.appMode"
    private static let campusIdentityKey = "xatu.campusIdentity"
    private static let lastImportedSchoolIDKey = "xatu.lastImportedSchoolID"
    private static let dormKey = "xatu.dorm"
    private static let balanceKey = "xatu.electricityBalance"
    private static let checkedKey = "xatu.electricityCheckedAt"

    static var appMode: AppMode? {
        get {
            guard let raw = UserDefaults.standard.string(forKey: appModeKey) else { return nil }
            return AppMode(rawValue: raw)
        }
        set {
            if let newValue { UserDefaults.standard.set(newValue.rawValue, forKey: appModeKey) }
            else { UserDefaults.standard.removeObject(forKey: appModeKey) }
        }
    }

    static var campusIdentity: CampusIdentity {
        get {
            guard let raw = UserDefaults.standard.string(forKey: campusIdentityKey),
                  let identity = CampusIdentity(rawValue: raw) else {
                return .undergraduate
            }
            return identity
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: campusIdentityKey)
        }
    }

    static var studentID: String? {
        get { UserDefaults.standard.string(forKey: studentKey) }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: studentKey) }
            else { UserDefaults.standard.removeObject(forKey: studentKey) }
        }
    }

    static var lastImportedSchoolID: String? {
        get { UserDefaults.standard.string(forKey: lastImportedSchoolIDKey) }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: lastImportedSchoolIDKey) }
            else { UserDefaults.standard.removeObject(forKey: lastImportedSchoolIDKey) }
        }
    }

    /// 选好的宿舍：校区 + 楼栋 + 房间，存成 JSON 落 UserDefaults
    static var dorm: DormSelection? {
        get {
            guard let data = UserDefaults.standard.data(forKey: dormKey) else { return nil }
            return try? JSONDecoder().decode(DormSelection.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: dormKey)
            } else {
                UserDefaults.standard.removeObject(forKey: dormKey)
            }
        }
    }

    /// 上次查到的电费余额，存下来才能判断"今天已经查过了"
    static var electricityBalance: String? {
        get { UserDefaults.standard.string(forKey: balanceKey) }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: balanceKey) }
            else { UserDefaults.standard.removeObject(forKey: balanceKey) }
        }
    }

    static var electricityCheckedAt: Date? {
        get {
            let stamp = UserDefaults.standard.double(forKey: checkedKey)
            return stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
        }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: checkedKey)
            } else {
                UserDefaults.standard.removeObject(forKey: checkedKey)
            }
        }
    }
}
