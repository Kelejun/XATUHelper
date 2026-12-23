import Foundation
import Security

/// 把校园域名的 cookie 存在本地，下次启动原样塞回去。
///
/// iOS 默认不会持久化「会话 cookie」（没有 Expires 的那些），杀掉 app 就没了。
/// 所以这里做两件事：
/// 1. `pin()`：把没有过期时间的会话 cookie 重新设一遍，补一个将来的 Expires，
///    这样系统自己就会把它写进磁盘；
/// 2. `save()`/`restore()`：再拿 Keychain 存一份兜底，冷启动时塞回 HTTPCookieStorage。
///
/// 真正失效（服务端那边过期了）还是会被踢回登录页，交给 withRelogin 重登。
enum CookieVault {
    private static let service = "com.cell.XatuHelper.cookies"
    private static let account = "xatu"
    private static let domainKeyword = "xatu.edu.cn"
    private static let plainHTTPDomains = ["jwgl2018.xatu.edu.cn", "yjsy.xatu.edu.cn", "222.25.2.89"]
    /// 给会话 cookie 补的过期时间，够长就行，服务端该失效还是会失效
    private static let pinLifetime: TimeInterval = 30 * 24 * 3600

    static func isPlainHTTPDomain(_ domain: String) -> Bool {
        let normalized = domain.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()
        return plainHTTPDomains.contains { host in
            normalized == host || normalized.hasSuffix("." + host)
        }
    }

    struct StoredCookie: Codable {
        var name: String
        var value: String
        var domain: String
        var path: String
        var expires: Date?
        var isSecure: Bool
        var isHTTPOnly: Bool
    }

    static func makeRestoredCookie(from stored: StoredCookie, now: Date = Date()) -> (cookie: HTTPCookie, sanitizedSecure: Bool)? {
        if let expires = stored.expires, expires <= now { return nil }
        let plainHTTP = isPlainHTTPDomain(stored.domain)
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: stored.name,
            .value: stored.value,
            .domain: stored.domain,
            .path: stored.path,
            .expires: stored.expires ?? now.addingTimeInterval(pinLifetime),
        ]
        // Apple Foundation 中 .secure 只要传了非 nil 值（包括 "FALSE"）都会变成 isSecure = true，
        // 明文 HTTP 域名绝不能设置 .secure，否则请求不带 Cookie 且 HTTP Set-Cookie 无法覆盖它。
        if stored.isSecure && !plainHTTP {
            properties[.secure] = "TRUE"
        }
        if stored.isHTTPOnly {
            properties[.init("HttpOnly")] = "TRUE"
        }
        guard let cookie = HTTPCookie(properties: properties) else { return nil }
        return (cookie, stored.isSecure && plainHTTP)
    }

    /// 清洗已被错误标成 Secure 的明文 HTTP 校园 Cookie，避免 HTTP 请求丢 Cookie 和重定向死循环。
    static func sanitizePlainHTTPCookies(in storage: HTTPCookieStorage = .shared) {
        let poisoned = (storage.cookies ?? []).filter { isPlainHTTPDomain($0.domain) && $0.isSecure }
        for cookie in poisoned {
            storage.deleteCookie(cookie)
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: cookie.name,
                .value: cookie.value,
                .domain: cookie.domain,
                .path: cookie.path,
            ]
            if let expires = cookie.expiresDate {
                properties[.expires] = expires
            }
            if cookie.isHTTPOnly {
                properties[.init("HttpOnly")] = "TRUE"
            }
            if let fixed = HTTPCookie(properties: properties) {
                storage.setCookie(fixed)
            }
        }
    }

    // MARK: - 对外

    /// 登录成功后调一次：补过期时间 + 落盘
    static func pinAndSave() {
        pin()
        save()
    }

    /// 冷启动时调一次，把上次存的 cookie 塞回去
    static func restore() {
        sanitizePlainHTTPCookies()
        guard let data = load(), let cookies = try? JSONDecoder().decode([StoredCookie].self, from: data) else {
            return
        }
        let now = Date()
        var migratedPoisonedCookie = false
        for stored in cookies {
            guard let restored = makeRestoredCookie(from: stored, now: now) else { continue }
            if restored.sanitizedSecure {
                migratedPoisonedCookie = true
            }
            HTTPCookieStorage.shared.setCookie(restored.cookie)
        }
        if migratedPoisonedCookie {
            save()
        }
    }

    static func save() {
        sanitizePlainHTTPCookies()
        let cookies = liveCookies()
        guard !cookies.isEmpty else { return }
        let stored = cookies.map { cookie in
            StoredCookie(
                name: cookie.name,
                value: cookie.value,
                domain: cookie.domain,
                path: cookie.path,
                expires: cookie.expiresDate ?? Date().addingTimeInterval(pinLifetime),
                isSecure: isPlainHTTPDomain(cookie.domain) ? false : cookie.isSecure,
                isHTTPOnly: cookie.isHTTPOnly
            )
        }
        guard let data = try? JSONEncoder().encode(stored) else { return }
        write(data)
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - 内部

    /// 把没有过期时间的会话 cookie 重设成有 Expires 的，系统才会持久化
    static func pin(in storage: HTTPCookieStorage = .shared) {
        sanitizePlainHTTPCookies(in: storage)
        let expiry = Date().addingTimeInterval(pinLifetime)
        for cookie in liveCookies(in: storage) where cookie.expiresDate == nil {
            var properties = cookie.properties ?? [:]
            // 必须移除 .discard，否则 HTTPCookie 会忽略 .expires 并保持 isSessionOnly = true
            properties.removeValue(forKey: .discard)
            if !cookie.isSecure || isPlainHTTPDomain(cookie.domain) {
                properties.removeValue(forKey: .secure)
            }
            properties[.expires] = expiry
            if let pinned = HTTPCookie(properties: properties) {
                storage.setCookie(pinned)
            }
        }
    }

    private static func liveCookies(in storage: HTTPCookieStorage = .shared) -> [HTTPCookie] {
        (storage.cookies ?? [])
            .filter { $0.domain.contains(domainKeyword) || $0.domain == "222.25.2.89" }
    }

    private static func write(_ data: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert.merge(attributes) { current, _ in current }
            SecItemAdd(insert as CFDictionary, nil)
        }
    }

    private static func load() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }
}
