import Foundation

enum PayService {
    static let casService = "https://jfpay.xatu.edu.cn/casLogin/"
}

@main
struct CookieAndAuthTests {
    static func main() {
        var passed = 0
        func check(_ condition: Bool, _ label: String) {
            precondition(condition, "FAILED: \(label)")
            passed += 1
        }

        // Use an isolated HTTP cookie storage so neither real HTTPCookieStorage.shared nor Keychain is touched.
        let storage = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: "xatu.tests.\(UUID().uuidString)")
        func clear(_ s: HTTPCookieStorage) {
            for cookie in s.cookies ?? [] { s.deleteCookie(cookie) }
        }
        func makeCookie(name: String, value: String, domain: String, path: String = "/", secure: Bool = false, expires: Date? = nil, httpOnly: Bool = false) -> HTTPCookie {
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: name,
                .value: value,
                .domain: domain,
                .path: path,
            ]
            if secure { props[.secure] = "TRUE" }
            if let expires { props[.expires] = expires }
            if httpOnly { props[.init("HttpOnly")] = "TRUE" }
            return HTTPCookie(properties: props)!
        }

        // 1. makeRestoredCookie never sets isSecure=true for plain-HTTP campus domains, and preserves it for HTTPS.
        let storedPlain = CookieVault.StoredCookie(
            name: "JSESSIONID",
            value: "POISONED",
            domain: "jwgl2018.xatu.edu.cn",
            path: "/eams",
            expires: Date().addingTimeInterval(3600),
            isSecure: true,
            isHTTPOnly: true
        )
        let restoredPlain = CookieVault.makeRestoredCookie(from: storedPlain)!
        check(!restoredPlain.cookie.isSecure, "restored jwgl2018 cookie is not Secure")
        check(restoredPlain.sanitizedSecure, "restored jwgl2018 cookie flags migration needed")

        let storedAuth = CookieVault.StoredCookie(
            name: "CASTGC",
            value: "TGT-123",
            domain: "authserver.xatu.edu.cn",
            path: "/authserver",
            expires: Date().addingTimeInterval(3600),
            isSecure: true,
            isHTTPOnly: true
        )
        let restoredAuth = CookieVault.makeRestoredCookie(from: storedAuth)!
        check(restoredAuth.cookie.isSecure, "restored authserver cookie stays Secure")
        check(!restoredAuth.sanitizedSecure, "restored authserver cookie does not flag migration")

        let storedAuthNonSecure = CookieVault.StoredCookie(
            name: "LOCALE",
            value: "zh",
            domain: "authserver.xatu.edu.cn",
            path: "/",
            expires: Date().addingTimeInterval(3600),
            isSecure: false,
            isHTTPOnly: false
        )
        let restoredLocale = CookieVault.makeRestoredCookie(from: storedAuthNonSecure)!
        check(!restoredLocale.cookie.isSecure, "restored non-secure cookie is not promoted to Secure")

        // 2. sanitizePlainHTTPCookies repairs poisoned Secure cookies so HTTP requests send them & Set-Cookie can overwrite them.
        clear(storage)
        let eamsURL = URL(string: "http://jwgl2018.xatu.edu.cn/eams/homeExt.action")!
        storage.setCookie(makeCookie(name: "JSESSIONID", value: "OLD", domain: "jwgl2018.xatu.edu.cn", path: "/eams", secure: true, expires: Date().addingTimeInterval(3600), httpOnly: true))
        check((storage.cookies(for: eamsURL) ?? []).isEmpty, "precondition: poisoned Secure cookie is withheld on HTTP")

        CookieVault.sanitizePlainHTTPCookies(in: storage)
        let fixedCookies = storage.cookies(for: eamsURL) ?? []
        check(fixedCookies.count == 1 && !fixedCookies[0].isSecure && fixedCookies[0].value == "OLD" && fixedCookies[0].isHTTPOnly,
              "sanitizePlainHTTPCookies repairs Secure flag while keeping value/HttpOnly")

        let resp = HTTPURLResponse(url: eamsURL, statusCode: 200, httpVersion: nil, headerFields: ["Set-Cookie": "JSESSIONID=NEW; Path=/eams; HttpOnly"])!
        let parsedSetCookie = HTTPCookie.cookies(withResponseHeaderFields: resp.allHeaderFields as! [String: String], for: eamsURL)
        storage.setCookies(parsedSetCookie, for: eamsURL, mainDocumentURL: eamsURL)
        let afterSet = storage.cookies(for: eamsURL) ?? []
        check(afterSet.count == 1 && afterSet[0].value == "NEW", "HTTP Set-Cookie overwrites sanitized cookie")

        // 3. pin() removes .discard so session cookies become persistent without setting Secure on HTTP domains.
        clear(storage)
        let sessionCookie = HTTPCookie.cookies(
            withResponseHeaderFields: ["Set-Cookie": "JSESSIONID=SESS1; Path=/eams; HttpOnly"],
            for: eamsURL
        )[0]
        storage.setCookie(sessionCookie)
        CookieVault.pin(in: storage)
        let pinned = (storage.cookies ?? []).first { $0.name == "JSESSIONID" }!
        check(!pinned.isSessionOnly && pinned.expiresDate != nil, "pin() clears discard and sets expiry")
        check(!pinned.isSecure, "pin() keeps plain-HTTP cookie non-Secure")

        // 4. clearTargetServiceSessionCookies removes target service session cookies while preserving CASTGC, fingerprint, and semester.id.
        clear(storage)
        storage.setCookie(makeCookie(name: "CASTGC", value: "TGT", domain: "authserver.xatu.edu.cn", path: "/authserver", secure: true))
        storage.setCookie(makeCookie(name: "MULTIFACTOR_BROWSER_FINGERPRINT", value: "FP", domain: "authserver.xatu.edu.cn", path: "/authserver", secure: true))
        storage.setCookie(makeCookie(name: "org.springframework.web.servlet.i18n.CookieLocaleResolver.LOCALE", value: "zh_CN", domain: "authserver.xatu.edu.cn", path: "/"))
        storage.setCookie(makeCookie(name: "JSESSIONID", value: "EAMS_J", domain: "jwgl2018.xatu.edu.cn", path: "/eams"))
        storage.setCookie(makeCookie(name: "GSESSIONID", value: "EAMS_G", domain: "jwgl2018.xatu.edu.cn", path: "/eams"))
        storage.setCookie(makeCookie(name: "SERVERNAME", value: "S1", domain: "jwgl2018.xatu.edu.cn", path: "/eams"))
        storage.setCookie(makeCookie(name: "semester.id", value: "102", domain: "jwgl2018.xatu.edu.cn", path: "/eams"))

        CASService.clearTargetServiceSessionCookies(for: CASService.service, in: storage)
        let namesAfterTargetClear = Set((storage.cookies ?? []).map(\.name))
        check(!namesAfterTargetClear.contains("JSESSIONID"), "silentRenew clears jwgl2018 JSESSIONID")
        check(!namesAfterTargetClear.contains("GSESSIONID"), "silentRenew clears jwgl2018 GSESSIONID")
        check(!namesAfterTargetClear.contains("SERVERNAME"), "silentRenew clears jwgl2018 SERVERNAME")
        check(namesAfterTargetClear.contains("CASTGC"), "silentRenew preserves CASTGC")
        check(namesAfterTargetClear.contains("MULTIFACTOR_BROWSER_FINGERPRINT"), "silentRenew preserves device fingerprint")
        check(namesAfterTargetClear.contains("semester.id"), "silentRenew preserves semester.id")

        // 5. clearAuthSessionCookies clears CASTGC, authserver JSESSIONID, and EAMS session cookies, while preserving device trust, locale, semester.id, and graduate session when requested.
        clear(storage)
        storage.setCookie(makeCookie(name: "CASTGC", value: "TGT", domain: "authserver.xatu.edu.cn", path: "/authserver", secure: true))
        storage.setCookie(makeCookie(name: "JSESSIONID", value: "AUTH_J", domain: "authserver.xatu.edu.cn", path: "/authserver", secure: true))
        storage.setCookie(makeCookie(name: "happyVoyage", value: "HV", domain: "authserver.xatu.edu.cn", path: "/"))
        storage.setCookie(makeCookie(name: "MULTIFACTOR_BROWSER_FINGERPRINT", value: "FP", domain: "authserver.xatu.edu.cn", path: "/authserver", secure: true))
        storage.setCookie(makeCookie(name: "org.springframework.web.servlet.i18n.CookieLocaleResolver.LOCALE", value: "zh_CN", domain: "authserver.xatu.edu.cn", path: "/"))
        storage.setCookie(makeCookie(name: "JSESSIONID", value: "EAMS_J", domain: "jwgl2018.xatu.edu.cn", path: "/eams"))
        storage.setCookie(makeCookie(name: "GSESSIONID", value: "EAMS_G", domain: "jwgl2018.xatu.edu.cn", path: "/eams"))
        storage.setCookie(makeCookie(name: "semester.id", value: "102", domain: "jwgl2018.xatu.edu.cn", path: "/eams"))
        storage.setCookie(makeCookie(name: "ASP.NET_SessionId", value: "GRAD", domain: "yjsy.xatu.edu.cn", path: "/"))

        CASService.clearAuthSessionCookies(service: CASService.graduateService, preserveGraduateCookies: true, in: storage)
        let afterGradAuthClear = (storage.cookies ?? []).map { "\($0.domain):\($0.name)" }
        check(!afterGradAuthClear.contains("authserver.xatu.edu.cn:CASTGC"), "clearAuthSessionCookies clears CASTGC")
        check(!afterGradAuthClear.contains("authserver.xatu.edu.cn:JSESSIONID"), "clearAuthSessionCookies clears authserver JSESSIONID")
        check(!afterGradAuthClear.contains("authserver.xatu.edu.cn:happyVoyage"), "clearAuthSessionCookies clears happyVoyage")
        check(afterGradAuthClear.contains("authserver.xatu.edu.cn:MULTIFACTOR_BROWSER_FINGERPRINT"), "clearAuthSessionCookies preserves fingerprint")
        check(afterGradAuthClear.contains("authserver.xatu.edu.cn:org.springframework.web.servlet.i18n.CookieLocaleResolver.LOCALE"), "clearAuthSessionCookies preserves locale")
        check(afterGradAuthClear.contains("yjsy.xatu.edu.cn:ASP.NET_SessionId"), "clearAuthSessionCookies preserves graduate cookies when requested")
        check(afterGradAuthClear.contains("jwgl2018.xatu.edu.cn:semester.id"), "clearAuthSessionCookies preserves semester.id")

        CASService.clearAuthSessionCookies(service: CASService.service, preserveGraduateCookies: false, in: storage)
        let afterUndergradClear = (storage.cookies ?? []).map { "\($0.domain):\($0.name)" }
        check(!afterUndergradClear.contains("jwgl2018.xatu.edu.cn:JSESSIONID"), "undergrad clear removes EAMS JSESSIONID")
        check(!afterUndergradClear.contains("jwgl2018.xatu.edu.cn:GSESSIONID"), "undergrad clear removes EAMS GSESSIONID")
        check(afterUndergradClear.contains("authserver.xatu.edu.cn:MULTIFACTOR_BROWSER_FINGERPRINT"), "undergrad clear preserves fingerprint")

        // 6. Net.isNetworkFailure classifies offline/transport errors separately from cancellations, redirect loops, and auth failures.
        check(Net.isNetworkFailure(AppError.network("offline")), "AppError.network is network failure")
        check(Net.isNetworkFailure(URLError(.notConnectedToInternet)), "notConnectedToInternet is network failure")
        check(Net.isNetworkFailure(URLError(.cannotFindHost)), "cannotFindHost is network failure")
        check(Net.isNetworkFailure(URLError(.cannotConnectToHost)), "cannotConnectToHost is network failure")
        check(Net.isNetworkFailure(URLError(.timedOut)), "timedOut is network failure")
        check(Net.isNetworkFailure(URLError(.networkConnectionLost)), "networkConnectionLost is network failure")
        check(Net.isNetworkFailure(URLError(.dataNotAllowed)), "dataNotAllowed is network failure")
        check(!Net.isNetworkFailure(URLError(.cancelled)), "URLError.cancelled is not network failure")
        check(!Net.isNetworkFailure(URLError(.httpTooManyRedirects)), "httpTooManyRedirects is not network failure")
        check(!Net.isNetworkFailure(CancellationError()), "CancellationError is not network failure")
        check(!Net.isNetworkFailure(AppError.sessionExpired), "sessionExpired is not network failure")
        check(!Net.isNetworkFailure(AppError.reloginFailed("fail")), "reloginFailed is not network failure")
        check(!Net.isNetworkFailure(AppError.needCaptcha), "needCaptcha is not network failure")

        clear(storage)
        print("CookieAndAuthTests passed: \(passed)")
    }
}
