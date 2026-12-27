import Foundation
import Security
import SwiftUI

struct MemberProfile: Codable, Equatable {
    var userID: String
    var phone: String
    var nickname: String
    var memberUntil: Date?
    var plan: MemberPlan?
    var autoRenew = false
    var hasPassword = true
    var status = "active"

    private enum CodingKeys: String, CodingKey {
        case userID, phone, nickname, memberUntil, plan, autoRenew, hasPassword, status
    }

    init(userID: String, phone: String, nickname: String, memberUntil: Date?, plan: MemberPlan?, autoRenew: Bool = false, hasPassword: Bool = true, status: String = "active") {
        self.userID = userID
        self.phone = phone
        self.nickname = nickname
        self.memberUntil = memberUntil
        self.plan = plan
        self.autoRenew = autoRenew
        self.hasPassword = hasPassword
        self.status = status
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userID = try c.decode(String.self, forKey: .userID)
        phone = try c.decode(String.self, forKey: .phone)
        nickname = try c.decode(String.self, forKey: .nickname)
        memberUntil = try c.decodeIfPresent(Date.self, forKey: .memberUntil)
        plan = try c.decodeIfPresent(MemberPlan.self, forKey: .plan)
        autoRenew = try c.decodeIfPresent(Bool.self, forKey: .autoRenew) ?? false
        hasPassword = try c.decodeIfPresent(Bool.self, forKey: .hasPassword) ?? true
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "active"
    }
}

enum MemberPlan: String, Codable, CaseIterable, Identifiable {
    case monthly, quarterly, yearly
    var id: String { rawValue }
    var title: String { switch self { case .monthly: return "月度会员"; case .quarterly: return "季度会员"; case .yearly: return "年度会员" } }
    var price: String { switch self { case .monthly: return "¥30"; case .quarterly: return "¥78"; case .yearly: return "¥258" } }
    var note: String { switch self { case .monthly: return "按月付费"; case .quarterly: return "约 ¥26 / 月"; case .yearly: return "约 ¥21.5 / 月 · 最划算" } }
    var months: Int { switch self { case .monthly: return 1; case .quarterly: return 3; case .yearly: return 12 } }
    var productID: String { "app.yuguai.coach.member.\(rawValue)" }
}

enum MemberBenefit: String, CaseIterable, Identifiable {
    case speed, motion, stats
    var id: String { rawValue }
    var title: String { switch self { case .speed: return "球速"; case .motion: return "AI 动作分析"; case .stats: return "统计数据" } }
    var detail: String {
        switch self {
        case .speed: return "每一拍的球速、发球速度、平均和最高球速"
        case .motion: return "AI 教练慢动作讲解，垫步、侧身、击球点逐拍分析"
        case .stats: return "每个人的击球、正反手、发球成功率和跑动距离"
        }
    }
    var icon: String { switch self { case .speed: return "speedometer"; case .motion: return "figure.tennis"; case .stats: return "chart.bar.fill" } }
}

struct AccountError: LocalizedError {
    let code: String?
    let message: String
    init(code: String? = nil, message: String) {
        self.code = code
        self.message = message
    }
    var errorDescription: String? { message }
}

private enum TennisAPI {
    static let baseURL = URL(string: "https://tennis.yugusoft.com/api/v1")!

    static func message(for code: String, fallback: String?) -> String {
        switch code {
        case "INVALID_PARAMS": return "输入有误，请检查手机号、验证码或密码格式"
        case "SMS_CODE_INVALID": return "验证码错误或已失效，请重新获取"
        case "SMS_CODE_EXPIRED": return "验证码已过期，请重新获取"
        case "SMS_TOO_FREQUENT": return "发送太频繁，请稍后再试"
        case "SMS_SEND_FAILED": return "短信发送失败，请稍后重试"
        case "INVALID_CREDENTIALS": return "手机号或密码错误"
        case "PHONE_ALREADY_REGISTERED": return "该手机号已注册，请直接登录"
        case "PHONE_NOT_REGISTERED": return "该手机号未注册，请先注册"
        case "PASSWORD_NOT_SET": return "该账号未设置密码，请用短信验证码登录"
        case "PASSWORD_INVALID": return "密码需 8–32 位，包含字母和数字"
        case "PASSWORD_WEAK": return "密码过于简单，请换一个"
        case "PASSWORD_SAME_AS_OLD": return "新密码不能与原密码相同"
        case "OLD_PASSWORD_INCORRECT": return "原密码错误"
        case "LOGIN_LOCKED": return "登录失败次数过多，请 15 分钟后再试"
        case "ACCOUNT_FROZEN": return "账号已冻结，请联系客服"
        case "ACCOUNT_CLOSED": return "账号已注销，无法登录"
        case "UNAUTHORIZED": return "登录已过期，请重新登录"
        case "CAPTCHA_REQUIRED": return "需要完成人机校验，请稍后再试"
        case "TOO_MANY_REQUESTS": return "操作太频繁，请稍后再试"
        case "INTERNAL_ERROR", "STORAGE_SERVICE_ERROR", "UPLOAD_TICKET_FAILED": return "服务暂时不可用，请稍后重试"
        default:
            if let fallback, !fallback.isEmpty, fallback != "success" { return fallback }
            return "操作失败，请稍后重试（\(code)）"
        }
    }
}

private struct EnvelopeHeader: Decodable {
    let code: String
    let message: String?
}

private struct Envelope<T: Decodable>: Decodable {
    let code: String
    let message: String?
    let data: T?
}

private struct EmptyResult: Decodable {}

private struct ServerUser: Decodable {
    let user_id: String
    let phone_masked: String
    let has_password: Bool
    let status: String?
    let created_at: String?
    let last_login_at: String?
}

private struct ServerToken: Codable {
    let access_token: String
    let refresh_token: String
    let token_type: String?
    let expires_in: Int?
    let refresh_expires_in: Int?
}

private struct AuthPayload: Decodable {
    let user: ServerUser
    let token: ServerToken
    let is_new_user: Bool?
}

private struct PasswordChangePayload: Decodable {
    let token: ServerToken
}

private struct SMSPayload: Decodable {
    let expires_in: Int?
    let resend_after: Int?
}

private enum MembershipStore {
    private static func key(_ userID: String) -> String { "account.membership.\(userID)" }
    static func load(userID: String) -> MemberProfile? {
        guard let d = UserDefaults.standard.data(forKey: key(userID)) else { return nil }
        return try? JSONDecoder().decode(MemberProfile.self, from: d)
    }
    static func save(_ profile: MemberProfile) {
        guard let d = try? JSONEncoder().encode(profile) else { return }
        UserDefaults.standard.set(d, forKey: key(profile.userID))
    }
}

enum Keychain {
    static let service = "app.yuguai.coach.account"
    static func set(_ value: String?, for key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        guard let value, let d = value.data(using: .utf8) else { return }
        var a = q
        a[kSecValueData as String] = d
        a[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(a as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

@MainActor final class Account: ObservableObject {
    static let shared = Account()
    @Published private(set) var profile: MemberProfile?
    @Published private(set) var token: String?
    @Published private(set) var refreshToken: String?
    @Published var paywall: MemberBenefit?
    @Published var loginShown = false
    private static let profileKey = "account.profile"

    var loggedIn: Bool { token != nil && profile != nil }
    var isMember: Bool { guard loggedIn, let u = profile?.memberUntil else { return false }; return u > Date() }
    var hasPassword: Bool { profile?.hasPassword ?? true }

    init() {
        token = Keychain.get("access_token") ?? Keychain.get("token")
        refreshToken = Keychain.get("refresh_token")
        profile = token == nil ? nil : Self.storedProfile()
    }

    nonisolated static var memberNow: Bool {
        guard let u = storedProfile()?.memberUntil else { return false }
        return u > Date()
    }
    nonisolated static func storedProfile() -> MemberProfile? {
        guard let d = UserDefaults.standard.data(forKey: profileKey) else { return nil }
        return try? JSONDecoder().decode(MemberProfile.self, from: d)
    }

    // MARK: - 登录态同步

    func refresh() async {
        guard token != nil else { return }
        do {
            let u = try await send(ServerUser.self, "users/me")
            store(makeProfile(u))
        } catch {
            if (error as? AccountError)?.code == "UNAUTHORIZED" { clear() }
        }
    }

    // MARK: - 认证接口

    @discardableResult
    func sendCode(_ phone: String, scene: String) async throws -> Int {
        let normalized = Self.normalizePhone(phone)
        guard Self.validPhone(normalized) else { throw AccountError(message: "请输入正确的 11 位手机号") }
        let r = try await send(SMSPayload.self, "auth/sms/send", method: "POST", body: ["phone": normalized, "scene": scene])
        return r.resend_after ?? 60
    }

    func sendCode(_ phone: String) async throws {
        _ = try await sendCode(phone, scene: "login")
    }

    func loginSMS(phone: String, code: String) async throws {
        let normalized = Self.normalizePhone(phone)
        guard Self.validPhone(normalized) else { throw AccountError(message: "请输入正确的 11 位手机号") }
        guard code.count == 6, code.allSatisfy(\.isNumber) else { throw AccountError(message: "请输入 6 位短信验证码") }
        let r = try await send(AuthPayload.self, "auth/login/sms", method: "POST", body: ["phone": normalized, "code": code, "auto_register": true])
        applyAuth(r, phone: normalized)
    }

    func loginPassword(phone: String, password: String) async throws {
        let normalized = Self.normalizePhone(phone)
        guard Self.validPhone(normalized) else { throw AccountError(message: "请输入正确的 11 位手机号") }
        guard !password.isEmpty else { throw AccountError(message: "请输入登录密码") }
        let r = try await send(AuthPayload.self, "auth/login/password", method: "POST", body: ["phone": normalized, "password": password])
        applyAuth(r, phone: normalized)
    }

    func register(phone: String, code: String, password: String, confirmPassword: String? = nil) async throws {
        let normalized = Self.normalizePhone(phone)
        guard Self.validPhone(normalized) else { throw AccountError(message: "请输入正确的 11 位手机号") }
        guard code.count == 6, code.allSatisfy(\.isNumber) else { throw AccountError(message: "请输入 6 位短信验证码") }
        if let issue = Self.passwordIssue(password, phone: normalized) { throw AccountError(message: issue) }
        if let confirmPassword, confirmPassword != password { throw AccountError(message: "两次输入的密码不一致") }
        var body: [String: Any] = ["phone": normalized, "code": code, "password": password]
        if let confirmPassword { body["confirm_password"] = confirmPassword }
        let r = try await send(AuthPayload.self, "auth/register", method: "POST", body: body)
        applyAuth(r, phone: normalized)
    }

    func resetPassword(phone: String, code: String, newPassword: String, confirmPassword: String? = nil) async throws {
        let normalized = Self.normalizePhone(phone)
        guard Self.validPhone(normalized) else { throw AccountError(message: "请输入正确的 11 位手机号") }
        guard code.count == 6, code.allSatisfy(\.isNumber) else { throw AccountError(message: "请输入 6 位短信验证码") }
        if let issue = Self.passwordIssue(newPassword, phone: normalized) { throw AccountError(message: issue) }
        if let confirmPassword, confirmPassword != newPassword { throw AccountError(message: "两次输入的密码不一致") }
        var body: [String: Any] = ["phone": normalized, "code": code, "new_password": newPassword]
        if let confirmPassword { body["confirm_password"] = confirmPassword }
        _ = try await sendVoid("auth/password/reset", method: "POST", body: body)
        if let p = profile, p.phone == Self.masked(normalized) { clear() }
    }

    func changePassword(old: String?, new: String, confirm: String? = nil) async throws {
        guard token != nil else { throw AccountError(message: "请先登录") }
        if let issue = Self.passwordIssue(new, phone: profile?.phone ?? "") { throw AccountError(message: issue) }
        if let confirm, confirm != new { throw AccountError(message: "两次输入的密码不一致") }
        if hasPassword, (old ?? "").isEmpty { throw AccountError(message: "请输入原密码") }
        if let old, !old.isEmpty, old == new { throw AccountError(message: "新密码不能与原密码相同") }
        var body: [String: Any] = ["new_password": new]
        if hasPassword { body["old_password"] = old ?? "" }
        if let confirm { body["confirm_password"] = confirm }
        let r = try await send(PasswordChangePayload.self, "users/me/password", method: "POST", body: body, auth: true)
        saveTokens(r.token)
        if var p = profile { p.hasPassword = true; store(p) }
    }

    func logout() async {
        let rt = refreshToken
        let body = rt.map { ["refresh_token": $0] }
        _ = try? await sendVoid("auth/logout", method: "POST", body: body, auth: true)
        clear()
    }

    func deleteAccount() async throws {
        await logout()
    }

    // MARK: - 会员（本地状态，服务端尚无会员接口）

    func purchase(_ plan: MemberPlan) async throws {
        guard let t = token else { throw AccountError(message: "请先登录") }
        try await Task.sleep(nanoseconds: 700_000_000)
        guard var p = profile else { throw AccountError(message: "请先登录") }
        let base = max(p.memberUntil ?? Date(), Date())
        p.memberUntil = Calendar.current.date(byAdding: .month, value: plan.months, to: base)
        p.plan = plan
        store(p)
        _ = t
    }

    func restore() async throws {
        guard token != nil else { throw AccountError(message: "请先登录") }
        try await Task.sleep(nanoseconds: 500_000_000)
        guard let p = profile else { throw AccountError(message: "请先登录") }
        store(p)
    }

    func unlock(_ b: MemberBenefit) -> Bool {
        if isMember { return true }
        paywall = b
        return false
    }

    // MARK: - 本地存储与工具

    private func applyAuth(_ payload: AuthPayload, phone: String) {
        saveTokens(payload.token)
        store(makeProfile(payload.user, fullPhone: phone))
    }

    private func makeProfile(_ user: ServerUser, fullPhone: String? = nil) -> MemberProfile {
        let display = fullPhone.map { Self.masked(Self.normalizePhone($0)) } ?? user.phone_masked
        let saved = MembershipStore.load(userID: user.user_id)
        return MemberProfile(
            userID: user.user_id,
            phone: display,
            nickname: "球友" + display.suffix(4),
            memberUntil: saved?.memberUntil,
            plan: saved?.plan,
            autoRenew: saved?.autoRenew ?? false,
            hasPassword: user.has_password,
            status: user.status ?? "active"
        )
    }

    private func saveTokens(_ t: ServerToken) {
        token = t.access_token
        refreshToken = t.refresh_token
        Keychain.set(t.access_token, for: "access_token")
        Keychain.set(t.refresh_token, for: "refresh_token")
        Keychain.set(t.access_token, for: "token")
    }

    private func store(_ p: MemberProfile?) {
        profile = p
        if let p {
            MembershipStore.save(p)
            if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: Self.profileKey) }
        } else {
            UserDefaults.standard.removeObject(forKey: Self.profileKey)
        }
    }

    private func clear() {
        token = nil
        refreshToken = nil
        Keychain.set(nil, for: "access_token")
        Keychain.set(nil, for: "refresh_token")
        Keychain.set(nil, for: "token")
        store(nil)
    }

    // MARK: - HTTP

    private func send<T: Decodable>(_ type: T.Type, _ path: String, method: String = "GET", body: [String: Any]? = nil, auth: Bool = false) async throws -> T {
        let data = try await perform(path, method: method, body: body, auth: auth, allowRefresh: true)
        guard let env = try? JSONDecoder().decode(Envelope<T>.self, from: data), let value = env.data else {
            throw AccountError(message: "服务返回异常，请稍后重试")
        }
        return value
    }

    private func sendVoid(_ path: String, method: String = "GET", body: [String: Any]? = nil, auth: Bool = false) async throws {
        _ = try await perform(path, method: method, body: body, auth: auth, allowRefresh: true)
    }

    private func perform(_ path: String, method: String, body: [String: Any]?, auth: Bool, allowRefresh: Bool) async throws -> Data {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var req = URLRequest(url: TennisAPI.baseURL.appendingPathComponent(clean))
        req.httpMethod = method
        req.timeoutInterval = 25
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body { req.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        if auth, let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(for: req)
        } catch {
            throw AccountError(message: "网络连接失败，请检查网络后重试")
        }
        guard let header = try? JSONDecoder().decode(EnvelopeHeader.self, from: data) else {
            throw AccountError(message: "服务返回异常，请稍后重试")
        }
        if header.code != "OK" {
            if header.code == "UNAUTHORIZED", auth, allowRefresh, let rt = refreshToken {
                if let fresh = try? await send(ServerToken.self, "auth/refresh", method: "POST", body: ["refresh_token": rt]) {
                    saveTokens(fresh)
                    return try await perform(path, method: method, body: body, auth: true, allowRefresh: false)
                }
                clear()
            }
            throw AccountError(code: header.code, message: TennisAPI.message(for: header.code, fallback: header.message))
        }
        return data
    }

    static func normalizePhone(_ s: String) -> String {
        var v = s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
        if v.hasPrefix("+86") { v.removeFirst(3) }
        else if v.hasPrefix("86") && v.count == 13 { v.removeFirst(2) }
        return v
    }

    static func validPhone(_ s: String) -> Bool {
        let p = normalizePhone(s)
        guard p.count == 11, p.hasPrefix("1"), p.allSatisfy(\.isNumber) else { return false }
        let second = p[p.index(p.startIndex, offsetBy: 1)]
        return ("3"..."9").contains(second)
    }

    static func passwordIssue(_ s: String, phone: String = "") -> String? {
        if s.count < 8 || s.count > 32 { return "密码需 8–32 位" }
        if s.contains(where: { c in guard let v = c.unicodeScalars.first?.value else { return true }; return v < 0x21 || v > 0x7E }) {
            return "密码不能包含空格或特殊不可见字符"
        }
        let letters = s.contains(where: \.isLetter)
        let digits = s.contains(where: \.isNumber)
        guard letters && digits else { return "密码需同时包含字母和数字" }
        let weak = ["12345678", "123456789", "1234567890", "password", "password1", "qwerty123", "abc12345", "11111111", "00000000", "65432178", "iloveyou1"]
        if weak.contains(s.lowercased()) || Set(s).count <= 2 { return "密码过于简单，请换一个" }
        let p = normalizePhone(phone)
        if p.count == 11 && s.contains(p) { return "密码不能包含手机号" }
        return nil
    }

    static func masked(_ phone: String) -> String {
        let p = normalizePhone(phone)
        return p.count == 11 ? String(p.prefix(3)) + "****" + String(p.suffix(4)) : phone
    }
}
