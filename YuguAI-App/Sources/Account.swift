import Foundation
import Security
import SwiftUI

struct MemberProfile: Codable, Equatable {
    var userID: String
    var phone: String
    var nickname: String
    var memberUntil: Date?
    var isVip: Bool?
    var plan: MemberPlan?
    var autoRenew = false
    var hasPassword = true
    var status = "active"

    private enum CodingKeys: String, CodingKey {
        case userID, phone, nickname, memberUntil, isVip, plan, autoRenew, hasPassword, status
    }

    init(userID: String, phone: String, nickname: String, memberUntil: Date?, isVip: Bool? = nil, plan: MemberPlan?, autoRenew: Bool = false, hasPassword: Bool = true, status: String = "active") {
        self.userID = userID
        self.phone = phone
        self.nickname = nickname
        self.memberUntil = memberUntil
        self.isVip = isVip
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
        isVip = try c.decodeIfPresent(Bool.self, forKey: .isVip)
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
        case "VIDEO_FILE_INVALID": return "仅支持 mp4、mov、webm 视频"
        case "VIDEO_TOO_LARGE": return "视频超过 500MB 上限"
        case "VIDEO_QUOTA_EXCEEDED": return "云端存储空间已满"
        case "VIDEO_NOT_FOUND": return "云端视频不存在或已删除"
        case "VIDEO_FORBIDDEN": return "无权操作该视频"
        case "VIDEO_NOT_READY": return "视频尚未上传完成，请稍后再试"
        case "COMMENT_CONTENT_INVALID": return "请输入评论内容或添加图片"
        case "COMMENT_CONTENT_TOO_LONG": return "评论不能超过 1000 字"
        case "COMMENT_IMAGES_TOO_MANY": return "最多添加 9 张图片"
        case "IMAGE_FILE_INVALID": return "图片仅支持 jpg、jpeg、png、webp"
        case "IMAGE_TOO_LARGE": return "单张图片不能超过 10MB"
        case "IMAGE_NOT_READY": return "图片还在处理中，请稍后再试"
        case "COMMENT_NOT_FOUND": return "评论不存在或已删除"
        case "COMMENT_FORBIDDEN": return "只能删除自己的评论"
        case "COMMENT_TOO_FREQUENT": return "评论太频繁，请稍后再试"
        case "SHARE_NOT_FOUND", "SHARE_EXPIRED", "SHARE_REVOKED": return "分享链接已失效"
        case "SHARE_PASSWORD_REQUIRED": return "该分享需要访问密码"
        case "SHARE_PASSWORD_INVALID": return "分享访问密码错误"
        case "SHARE_ACCESS_DENIED": return "无权访问该分享"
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
    let is_vip: Bool?
    let vip_expire_at: String?

    var vipExpireDate: Date? { parseISODate(vip_expire_at) }
}

private func parseISODate(_ raw: String?) -> Date? {
    guard let raw, !raw.isEmpty else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: raw) { return d }
    f.formatOptions = [.withInternetDateTime]
    if let d = f.date(from: raw) { return d }
    f.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
    return f.date(from: raw)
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
    nonisolated private static let profileKey = "account.profile"

    var hasStoredToken: Bool { token != nil }
    var loggedIn: Bool { token != nil && profile != nil }
    var isMember: Bool { guard loggedIn, let p = profile else { return false }; return Self.vipActive(p) }
    var hasPassword: Bool { profile?.hasPassword ?? true }

    init() {
        token = Keychain.get("access_token") ?? Keychain.get("token")
        refreshToken = Keychain.get("refresh_token")
        profile = token == nil ? nil : Self.storedProfile()
    }

    nonisolated static var memberNow: Bool {
        guard let p = storedProfile() else { return false }
        return vipActive(p)
    }
    /// 服务端 is_vip 为权威开关，vip_expire_at 控制到期；老数据无 is_vip 时回退到期时间判断。
    nonisolated static func vipActive(_ p: MemberProfile) -> Bool {
        if let isVip = p.isVip, !isVip { return false }
        if let u = p.memberUntil { return u > Date() }
        return p.isVip ?? false
    }
    nonisolated static func storedProfile() -> MemberProfile? {
        guard let d = UserDefaults.standard.data(forKey: profileKey) else { return nil }
        return try? JSONDecoder().decode(MemberProfile.self, from: d)
    }

    // MARK: - 登录态同步

    /// 从 Keychain / UserDefaults 恢复登录态；若 access_token 已过期则尝试用 refresh_token 续期。
    func restoreSession() async {
        if token == nil {
            token = Keychain.get("access_token") ?? Keychain.get("token")
            refreshToken = Keychain.get("refresh_token")
        }
        guard token != nil else { return }
        if profile == nil { profile = Self.storedProfile() }
        await refresh()
    }

    func refresh() async {
        guard token != nil else { return }
        do {
            let u = try await send(ServerUser.self, "users/me", auth: true)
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

    // MARK: - 会员（服务端 is_vip / vip_expire_at 为权威状态）

    func purchase(_ plan: MemberPlan) async throws {
        guard token != nil else { throw AccountError(message: "请先登录") }
        try await Task.sleep(nanoseconds: 700_000_000)
        guard var p = profile else { throw AccountError(message: "请先登录") }
        let base = max(p.memberUntil ?? Date(), Date())
        p.memberUntil = Calendar.current.date(byAdding: .month, value: plan.months, to: base)
        p.isVip = true
        p.plan = plan
        store(p)
    }

    /// 从服务端重新拉取会员状态（is_vip / vip_expire_at）。
    func restore() async throws {
        guard token != nil else { throw AccountError(message: "请先登录") }
        let u = try await send(ServerUser.self, "users/me", auth: true)
        store(makeProfile(u))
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
        let serverExpire = user.vipExpireDate
        let hasServerVip = user.is_vip != nil || user.vip_expire_at != nil
        // 服务端下发了会员字段时以服务端为准（含撤销本地缓存）；旧接口未下发才回退本地记录。
        let isVip = user.is_vip ?? (serverExpire.map { $0 > Date() } ?? (hasServerVip ? false : saved?.isVip))
        let memberUntil = serverExpire ?? (hasServerVip ? nil : saved?.memberUntil)
        let active = isVip == true
        return MemberProfile(
            userID: user.user_id,
            phone: display,
            nickname: "球友" + display.suffix(4),
            memberUntil: memberUntil,
            isVip: isVip,
            plan: active ? saved?.plan : nil,
            autoRenew: active ? (saved?.autoRenew ?? false) : false,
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

    private func send<T: Decodable>(_ type: T.Type, _ path: String, method: String = "GET", body: [String: Any]? = nil, query: [String: String]? = nil, auth: Bool = false) async throws -> T {
        let data = try await perform(path, method: method, body: body, query: query, auth: auth, allowRefresh: true)
        if let env = try? JSONDecoder().decode(Envelope<T>.self, from: data), let value = env.data {
            return value
        }
        if let header = try? JSONDecoder().decode(EnvelopeHeader.self, from: data), header.code != "OK" {
            throw AccountError(code: header.code, message: TennisAPI.message(for: header.code, fallback: header.message))
        }
        throw AccountError(message: "服务返回异常，请稍后重试")
    }

    private func sendVoid(_ path: String, method: String = "GET", body: [String: Any]? = nil, query: [String: String]? = nil, auth: Bool = false) async throws {
        _ = try await perform(path, method: method, body: body, query: query, auth: auth, allowRefresh: true)
    }

    private func perform(_ path: String, method: String, body: [String: Any]?, query: [String: String]?, auth: Bool, allowRefresh: Bool) async throws -> Data {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var url = TennisAPI.baseURL.appendingPathComponent(clean)
        if let query, !query.isEmpty, var comp = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            comp.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            if let built = comp.url { url = built }
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 25
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body { req.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        if auth, let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let data: Data
        let statusCode: Int
        do {
            let result = try await URLSession.shared.data(for: req)
            data = result.0
            statusCode = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        } catch {
            throw AccountError(message: "网络连接失败，请检查网络后重试")
        }
        guard let header = try? JSONDecoder().decode(EnvelopeHeader.self, from: data) else {
            if statusCode == 401, auth {
                if allowRefresh, let rt = refreshToken,
                   let fresh = try? await send(ServerToken.self, "auth/refresh", method: "POST", body: ["refresh_token": rt]) {
                    saveTokens(fresh)
                    return try await perform(path, method: method, body: body, query: query, auth: true, allowRefresh: false)
                }
                clear()
                throw AccountError(code: "UNAUTHORIZED", message: TennisAPI.message(for: "UNAUTHORIZED", fallback: nil))
            }
            throw AccountError(message: "服务返回异常，请稍后重试")
        }
        if header.code != "OK" {
            if (header.code == "UNAUTHORIZED" || statusCode == 401), auth {
                if allowRefresh, let rt = refreshToken,
                   let fresh = try? await send(ServerToken.self, "auth/refresh", method: "POST", body: ["refresh_token": rt]) {
                    saveTokens(fresh)
                    return try await perform(path, method: method, body: body, query: query, auth: true, allowRefresh: false)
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

// MARK: - 云端视频、分享与评论（FR-10 / FR-11）

struct CloudVideo: Decodable {
    let video_id: String
    let filename: String
    let size: Int?
    let ext: String?
    let content_type: String?
    let status: String
    let duration: Int?
    let cover_url: String?
    let share_count: Int?
    let created_at: String?
    let uploaded_at: String?
}

struct CloudVideoList: Decodable {
    let items: [CloudVideo]
    let page: Int?
    let page_size: Int?
    let total: Int?
}

struct UploadTicket: Decodable {
    let video_id: String
    let upload_url: String
    let token: String
    let save_key: String?
    let expires_in: Int?
    let callback_url: String?
}

struct ImageUploadTicket: Decodable {
    let image_id: String
    let upload_url: String
    let token: String
    let save_key: String?
    let expires_in: Int?
    let callback_url: String?
}

struct CloudPlayURL: Decodable {
    let play_url: String
    let download_url: String?
    let expires_in: Int?
    let cover_url: String?
}

struct CloudShare: Decodable, Identifiable {
    var id: String { share_id }
    let share_id: String
    let share_token: String?
    let share_url: String?
    let video_id: String?
    let status: String?
    let expires_at: String?
    let need_password: Bool?
    let allow_download: Bool?
    let require_login: Bool?
    let max_views: Int?
    let view_count: Int?
    let remark: String?
    let created_at: String?
    let revoked_at: String?
}

struct CloudCommentAuthor: Decodable {
    let user_id: String
    let phone_masked: String?
    let nickname: String?
}

struct CloudCommentImage: Decodable {
    let image_id: String
    let url: String?
}

struct CloudComment: Decodable, Identifiable {
    var id: String { comment_id }
    let comment_id: String
    let video_id: String?
    let root_id: String?
    let parent_id: String?
    let reply_to_user_id: String?
    let author: CloudCommentAuthor?
    let content: String?
    let images: [CloudCommentImage]?
    var like_count: Int?
    var reply_count: Int?
    var liked: Bool?
    let status: String?
    let created_at: String?
    let preview_replies: [CloudComment]?
}

struct CloudCommentList: Decodable {
    let items: [CloudComment]
    let page: Int?
    let page_size: Int?
    let total: Int?
}

struct CloudLikeResult: Decodable {
    let video_id: String?
    let comment_id: String?
    let liked: Bool?
    let like_count: Int?
}

extension Account {
    // FR-10 视频存储与分享

    /// 仅保留 ASCII 文件名：服务端会把 filename 拼进七牛 saveKey，中文/空格/特殊字符会导致七牛回调 JSON 与验签异常。
    private static func safeUploadFilename(_ raw: String, ext: String, fallback: String = "video") -> String {
        let lowerExt = ext.lowercased()
        let stem = (raw as NSString).deletingPathExtension
        var out = ""
        var lastSep = false
        for c in stem.unicodeScalars {
            let v = c.value
            let ok = (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) || (v >= 0x30 && v <= 0x39) || c == "-" || c == "_"
            if ok {
                out.unicodeScalars.append(c)
                lastSep = false
            } else if !lastSep {
                out.append("_")
                lastSep = true
            }
            if out.count >= 80 { break }
        }
        let clean = out.trimmingCharacters(in: CharacterSet(charactersIn: "_-"))
        return "\(clean.isEmpty ? fallback : clean).\(lowerExt)"
    }

    /// 从 saveKey（如 `video/u_8f3c2a1b/2026/.../trip.mp4`）解析 user_id，用于七牛回调自定义变量。
    private static func userID(fromSaveKey key: String?) -> String? {
        guard let key else { return nil }
        let parts = key.split(separator: "/")
        guard parts.count >= 2 else { return nil }
        let id = String(parts[1])
        return id.hasPrefix("u_") ? id : nil
    }

    func uploadLocalVideo(url: URL, displayName: String? = nil) async throws -> String {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size > 0 else { throw AccountError(message: "视频文件为空或无法读取") }
        let ext = url.pathExtension.lowercased()
        guard ["mp4", "mov", "webm"].contains(ext) else { throw AccountError(message: "仅支持 mp4、mov、webm 视频") }
        let rawName = displayName ?? url.lastPathComponent
        let filename = Self.safeUploadFilename(rawName, ext: ext)
        let mime = ext == "mov" ? "video/quicktime" : "video/\(ext)"
        let ticket = try await send(UploadTicket.self, "videos/upload-ticket", method: "POST", body: [
            "filename": filename, "size": size, "ext": ext, "content_type": mime
        ], auth: true)
        var vars = ["x:video_id": ticket.video_id]
        if let uid = Self.userID(fromSaveKey: ticket.save_key) ?? profile?.userID { vars["x:user_id"] = uid }
        try await uploadToQiniu(uploadURL: ticket.upload_url, token: ticket.token, key: ticket.save_key, filePath: url.path, fileData: nil, filename: filename, contentType: mime, customVars: vars)
        try await waitForVideoReady(ticket.video_id)
        return ticket.video_id
    }

    func cloudVideos(page: Int = 1, pageSize: Int = 20) async throws -> CloudVideoList {
        try await send(CloudVideoList.self, "videos", query: ["page": "\(page)", "page_size": "\(pageSize)"], auth: true)
    }

    func cloudVideo(_ videoID: String) async throws -> CloudVideo {
        try await send(CloudVideo.self, "videos/\(videoID)", auth: true)
    }

    func cloudPlayURL(_ videoID: String) async throws -> CloudPlayURL {
        try await send(CloudPlayURL.self, "videos/\(videoID)/play-url", query: ["expires_in": "3600"], auth: true)
    }

    func deleteCloudVideo(_ videoID: String) async throws {
        _ = try await sendVoid("videos/\(videoID)", method: "DELETE", auth: true)
    }

    func createShare(videoID: String, expiresIn: Int = 604800, needPassword: Bool = false, password: String? = nil, allowDownload: Bool = false, requireLogin: Bool = false, maxViews: Int = 0, remark: String? = nil) async throws -> CloudShare {
        var body: [String: Any] = ["expires_in": expiresIn, "need_password": needPassword, "allow_download": allowDownload, "require_login": requireLogin, "max_views": maxViews]
        if needPassword { body["password"] = password ?? "" }
        if let remark, !remark.isEmpty { body["remark"] = remark }
        return try await send(CloudShare.self, "videos/\(videoID)/shares", method: "POST", body: body, auth: true)
    }

    func cloudShares(videoID: String) async throws -> [CloudShare] {
        let data = try await send(CloudShareList.self, "videos/\(videoID)/shares", auth: true)
        return data.items
    }

    func revokeShare(shareID: String) async throws {
        _ = try await sendVoid("shares/\(shareID)", method: "DELETE", auth: true)
    }

    // FR-11 评论、回复、点赞与评论图片

    func uploadCommentImage(data: Data, filename: String, ext: String, contentType: String) async throws -> String {
        let safeFilename = Self.safeUploadFilename(filename, ext: ext, fallback: "image")
        let ticket = try await send(ImageUploadTicket.self, "comments/images/upload-ticket", method: "POST", body: [
            "filename": safeFilename, "size": data.count, "ext": ext, "content_type": contentType
        ], auth: true)
        var vars = ["x:image_id": ticket.image_id]
        if let uid = Self.userID(fromSaveKey: ticket.save_key) ?? profile?.userID { vars["x:user_id"] = uid }
        try await uploadToQiniu(uploadURL: ticket.upload_url, token: ticket.token, key: ticket.save_key, filePath: nil, fileData: data, filename: safeFilename, contentType: contentType, customVars: vars)
        try await Task.sleep(nanoseconds: 400_000_000)
        return ticket.image_id
    }

    func cloudComments(videoID: String, page: Int = 1, sort: String = "latest") async throws -> CloudCommentList {
        try await send(CloudCommentList.self, "videos/\(videoID)/comments", query: ["page": "\(page)", "page_size": "20", "sort": sort], auth: true)
    }

    func cloudReplies(commentID: String, page: Int = 1) async throws -> CloudCommentList {
        try await send(CloudCommentList.self, "comments/\(commentID)/replies", query: ["page": "\(page)", "page_size": "20"], auth: true)
    }

    func postComment(videoID: String, content: String, imageIDs: [String] = []) async throws -> CloudComment {
        try await send(CloudComment.self, "videos/\(videoID)/comments", method: "POST", body: [
            "content": content, "image_ids": imageIDs
        ], auth: true)
    }

    func postReply(commentID: String, content: String, imageIDs: [String] = []) async throws -> CloudComment {
        try await send(CloudComment.self, "comments/\(commentID)/replies", method: "POST", body: [
            "content": content, "image_ids": imageIDs
        ], auth: true)
    }

    func deleteComment(commentID: String) async throws {
        _ = try await sendVoid("comments/\(commentID)", method: "DELETE", auth: true)
    }

    func likeVideo(videoID: String, liked: Bool) async throws -> CloudLikeResult {
        try await send(CloudLikeResult.self, "videos/\(videoID)/like", method: liked ? "POST" : "DELETE", auth: true)
    }

    func likeComment(commentID: String, liked: Bool) async throws -> CloudLikeResult {
        try await send(CloudLikeResult.self, "comments/\(commentID)/like", method: liked ? "POST" : "DELETE", auth: true)
    }

    // MARK: 七牛直传

    private func waitForVideoReady(_ videoID: String) async throws {
        for _ in 0..<40 {
            let v = try await cloudVideo(videoID)
            if v.status == "ready" { return }
            if v.status == "expired" { throw AccountError(message: "上传已过期，请重试") }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw AccountError(message: "视频还在处理中，请稍后在云端视频列表查看")
    }

    /// 按服务端接口文档直传七牛：`POST upload_url`，表单含 `token`、回调自定义变量（`x:video_id` / `x:user_id` 等）与 `file`。
    /// 服务端 putPolicy 已绑定固定 saveKey，客户端不传 key；自定义变量供七牛填充 callbackBody。
    private func uploadToQiniu(
        uploadURL: String,
        token: String,
        key: String?,
        filePath: String?,
        fileData: Data?,
        filename: String,
        contentType: String,
        customVars: [String: String] = [:]
    ) async throws {
        guard filePath != nil || fileData != nil else { throw AccountError(message: "上传文件为空") }
        guard let url = URL(string: uploadURL), url.scheme == "https" else {
            throw AccountError(message: "七牛上传地址无效")
        }
        let fileSize: Int
        if let filePath {
            fileSize = (try? FileManager.default.attributesOfItem(atPath: filePath)[.size] as? Int) ?? 0
        } else {
            fileSize = fileData?.count ?? 0
        }
        guard fileSize > 0 else { throw AccountError(message: "上传文件为空或无法读取") }

        let baseName = key?.split(separator: "/").last.map(String.init) ?? filename
        let safeName = baseName.filter {
            guard let v = $0.unicodeScalars.first?.value else { return false }
            return v >= 0x20 && v < 0x7F && $0 != "\"" && $0 != "\\"
        }
        let uploadName = safeName.isEmpty ? "upload.bin" : safeName

        let boundary = "Boundary-\(UUID().uuidString)"
        var prefix = Data()
        func formField(_ name: String, _ value: String) {
            prefix.append("--\(boundary)\r\n".data(using: .utf8)!)
            prefix.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            prefix.append(value.data(using: .utf8)!)
            prefix.append("\r\n".data(using: .utf8)!)
        }
        formField("token", token)
        for (name, value) in customVars.sorted(by: { $0.key < $1.key }) {
            formField(name, value)
        }
        prefix.append("--\(boundary)\r\n".data(using: .utf8)!)
        prefix.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(uploadName)\"\r\n".data(using: .utf8)!)
        prefix.append("Content-Type: \(contentType)\r\n\r\n".data(using: .utf8)!)
        let footer = "\r\n--\(boundary)--\r\n".data(using: .utf8)!

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let data: Data
        let status: Int
        let reqID: String?
        do {
            let result: (Data, URLResponse)
            if let fileData {
                var body = prefix
                body.append(fileData)
                body.append(footer)
                result = try await URLSession.shared.upload(for: req, from: body)
            } else if let filePath {
                // 视频可达 500MB：流式拼成临时 multipart 文件，再用 upload(for:fromFile:) 上传，避免整段读入内存或 httpBodyStream 兼容问题。
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("qiniu-upload-\(UUID().uuidString).bin")
                FileManager.default.createFile(atPath: tmp.path, contents: nil)
                defer { try? FileManager.default.removeItem(at: tmp) }
                let out = try FileHandle(forWritingTo: tmp)
                try out.write(contentsOf: prefix)
                let input = try FileHandle(forReadingFrom: URL(fileURLWithPath: filePath))
                defer { try? input.close() }
                while true {
                    guard let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty else { break }
                    try out.write(contentsOf: chunk)
                }
                try out.write(contentsOf: footer)
                try out.close()
                result = try await URLSession.shared.upload(for: req, fromFile: tmp)
            } else {
                throw AccountError(message: "上传文件为空")
            }
            data = result.0
            let resp = result.1 as? HTTPURLResponse
            status = resp?.statusCode ?? 0
            reqID = resp?.value(forHTTPHeaderField: "X-Reqid")
        } catch let e as AccountError {
            throw e
        } catch {
            throw AccountError(message: "上传失败，请检查网络后重试（\(error.localizedDescription)）")
        }
        guard (200..<300).contains(status) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AccountError(
                code: "QINIU_HTTP_\(status)",
                message: Self.qiniuMessage(status: status, body: body, reqID: reqID)
            )
        }
    }

    private nonisolated static func qiniuMessage(status: Int, body: String, reqID: String? = nil) -> String {
        var err = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if let obj = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] {
            // 七牛 579 回调失败：外层 error 是转义的 JSON 字符串，内含 err_code 与业务服务器响应 error。
            if let detail = obj["error"] as? String,
               let inner = try? JSONSerialization.jsonObject(with: Data(detail.utf8)) as? [String: Any] {
                let code = inner["err_code"].map { "\($0)" } ?? ""
                let serverErr = (inner["error"] as? String) ?? (inner["msg"] as? String) ?? ""
                let cb = inner["callback_body"] as? String ?? ""
                err = "err_code=\(code)，服务端响应：\(serverErr)，回调体：\(cb)"
            } else if let msg = (obj["error"] as? String) ?? (obj["msg"] as? String) ?? (obj["message"] as? String), !msg.isEmpty {
                err = msg
            }
        }
        if err.count > 700 { err = String(err.prefix(700)) }
        let lower = err.lowercased()
        let suffix = reqID.map { "（X-Reqid: \($0)）" } ?? ""
        if lower.contains("bad token") || lower.contains("expired") || lower.contains("token") {
            return "上传凭证已过期或无效，请重新上传（HTTP \(status)）：\(err)\(suffix)"
        }
        if lower.contains("incorrect region") {
            return "上传域名与空间区域不符（HTTP \(status)）：\(err)\(suffix)"
        }
        if status == 579 || lower.contains("callback") { return "服务端回调失败（HTTP \(status)）：\(err)\(suffix)" }
        return err.isEmpty ? "上传失败（HTTP \(status)），请稍后重试\(suffix)" : "上传失败（HTTP \(status)）：\(err)\(suffix)"
    }
}

private struct CloudShareList: Decodable {
    let items: [CloudShare]
}
