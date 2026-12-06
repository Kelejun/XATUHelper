import Foundation

@main
struct CASDecouplingTests {
    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }
    }

    static func makeCookie(
        name: String,
        value: String,
        domain: String,
        expires: Date? = Date().addingTimeInterval(3600)
    ) -> HTTPCookie {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: "/"
        ]
        if let expires {
            properties[.expires] = expires
        }
        return HTTPCookie(properties: properties)!
    }

    static func main() {
        // 1. CAS 登录地址不再耦合本科教务 service
        let loginURL = CASService.loginURL().absoluteString
        expect(loginURL == "https://authserver.xatu.edu.cn/authserver/login", "loginURL 不应携带 jwgl2018 service：\(loginURL)")

        let eamsURL = CASService.eamsEntryURL().absoluteString
        expect(eamsURL.contains("service=http://jwgl2018.xatu.edu.cn/eams/homeExt.action"), "eamsEntryURL 应指向本科教务：\(eamsURL)")

        // 2. CAS Cookie 与落地页判定
        let validTGC = makeCookie(name: "CASTGC", value: "TGT-12345", domain: "authserver.xatu.edu.cn")
        let expiredTGC = makeCookie(name: "CASTGC", value: "TGT-old", domain: "authserver.xatu.edu.cn", expires: Date().addingTimeInterval(-60))
        let unrelated = makeCookie(name: "JSESSIONID", value: "abc", domain: "jwgl2018.xatu.edu.cn")

        expect(CASService.hasActiveSessionCookie(in: [validTGC]), "有效 CASTGC 应判定为活跃会话")
        expect(!CASService.hasActiveSessionCookie(in: [expiredTGC]), "过期 CASTGC 不应判定为活跃会话")
        expect(!CASService.hasActiveSessionCookie(in: [unrelated]), "非 CAS cookie 不应判定为活跃会话")

        expect(
            CASService.isAuthenticatedLanding(
                url: URL(string: "https://authserver.xatu.edu.cn/authserver/index.do"),
                html: "<html><body>个人中心</body></html>",
                cookies: [validTGC]
            ),
            "带有效 CASTGC 落到 /authserver/index.do 应判定为登录成功"
        )
        expect(
            !CASService.isAuthenticatedLanding(
                url: URL(string: "https://authserver.xatu.edu.cn/authserver/login"),
                html: "<input id=\"pwdEncryptSalt\" value=\"1234567890123456\" />",
                cookies: [validTGC]
            ),
            "仍停留在带 pwdEncryptSalt 的登录页不应判定为登录成功"
        )
        expect(
            CASService.isAuthenticatedLanding(
                url: URL(string: "https://ywtb.xatu.edu.cn/home"),
                html: "<html><body>一网通办</body></html>",
                cookies: []
            ),
            "已跳转到非 authserver 校园业务页且无登录表单应判定为登录成功"
        )

        // 3. 统一认证「无权限访问该应用」判定（研究生访问本科教务）
        expect(
            CASService.isApplicationAccessDenied(
                html: "<html><body><div>很抱歉，您无权限访问该应用</div></body></html>"
            ),
            "包含「无权限访问该应用」应识别为未适配"
        )
        expect(
            CASService.isApplicationAccessDenied(
                html: "<html><body><p>您没有访问该应用的权限，请联系管理员</p></body></html>"
            ),
            "包含「没有访问该应用的权限」应识别为未适配"
        )
        expect(
            CASService.isApplicationAccessDenied(
                html: "<html><body>当前账号未授权访问此服务</body></html>"
            ),
            "包含否定词+访问+服务应识别为未适配"
        )
        expect(
            !CASService.isApplicationAccessDenied(
                html: "<form action=\"loginExt.action\"><input name=\"password\"></form>"
            ),
            "树维本地登录页不应误判为无权限访问该应用"
        )
        expect(
            !CASService.isApplicationAccessDenied(
                html: "<html><body>树维教务系统首页 欢迎同学</body></html>"
            ),
            "正常本科教务主页不应误判为未适配"
        )

        print("CASDecouplingTests passed")
    }
}
