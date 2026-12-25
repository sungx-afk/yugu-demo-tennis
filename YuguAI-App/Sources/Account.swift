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
    let message: String
    var errorDescription: String? { message }
}

protocol AccountService {
    func sendCode(phone: String) async throws
    func login(phone: String, code: String) async throws -> (token: String, profile: MemberProfile)
    func profile(token: String) async throws -> MemberProfile
    func purchase(_ plan: MemberPlan, token: String) async throws -> MemberProfile
    func restore(token: String) async throws -> MemberProfile
    func logout(token: String) async
    func deleteAccount(token: String) async throws
}

struct LocalAccountService: AccountService {
    func sendCode(phone: String) async throws {
        try await Task.sleep(nanoseconds: 400_000_000)
    }
    func login(phone: String, code: String) async throws -> (token: String, profile: MemberProfile) {
        try await Task.sleep(nanoseconds: 600_000_000)
        guard code.count == 6, code.allSatisfy(\.isNumber) else { throw AccountError(message: "验证码是 6 位数字") }
        let until = Calendar.current.date(byAdding: .year, value: 1, to: Date())
        let p = MemberProfile(userID: "local-" + String(phone.suffix(4)), phone: phone, nickname: "球友" + String(phone.suffix(4)), memberUntil: until, plan: .yearly, autoRenew: false)
        return ("local-token-" + UUID().uuidString, p)
    }
    func profile(token: String) async throws -> MemberProfile {
        guard let p = Account.storedProfile() else { throw AccountError(message: "登录已过期，请重新登录") }
        return p
    }
    func purchase(_ plan: MemberPlan, token: String) async throws -> MemberProfile {
        try await Task.sleep(nanoseconds: 700_000_000)
        guard var p = Account.storedProfile() else { throw AccountError(message: "请先登录") }
        let base = max(p.memberUntil ?? Date(), Date())
        p.memberUntil = Calendar.current.date(byAdding: .month, value: plan.months, to: base)
        p.plan = plan
        return p
    }
    func restore(token: String) async throws -> MemberProfile {
        try await Task.sleep(nanoseconds: 500_000_000)
        guard let p = Account.storedProfile() else { throw AccountError(message: "请先登录") }
        return p
    }
    func logout(token: String) async {}
    func deleteAccount(token: String) async throws {
        try await Task.sleep(nanoseconds: 500_000_000)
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
    var service: AccountService = LocalAccountService()
    @Published private(set) var profile: MemberProfile?
    @Published private(set) var token: String?
    @Published var paywall: MemberBenefit?
    @Published var loginShown = false
    private static let profileKey = "account.profile"

    var loggedIn: Bool { token != nil && profile != nil }
    var isMember: Bool { guard loggedIn, let u = profile?.memberUntil else { return false }; return u > Date() }

    init() {
        token = Keychain.get("token")
        profile = token == nil ? nil : Self.storedProfile()
        if token != nil && profile == nil { token = nil; Keychain.set(nil, for: "token") }
    }

    nonisolated static var memberNow: Bool {
        guard let u = storedProfile()?.memberUntil else { return false }
        return u > Date()
    }
    nonisolated static func storedProfile() -> MemberProfile? {
        guard let d = UserDefaults.standard.data(forKey: profileKey) else { return nil }
        return try? JSONDecoder().decode(MemberProfile.self, from: d)
    }
    private func store(_ p: MemberProfile?) {
        profile = p
        if let p, let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: Self.profileKey) } else { UserDefaults.standard.removeObject(forKey: Self.profileKey) }
    }

    func sendCode(_ phone: String) async throws {
        guard Self.validPhone(phone) else { throw AccountError(message: "请输入 11 位手机号") }
        try await service.sendCode(phone: phone)
    }
    func login(_ phone: String, code: String) async throws {
        guard Self.validPhone(phone) else { throw AccountError(message: "请输入 11 位手机号") }
        let r = try await service.login(phone: phone, code: code)
        token = r.token
        Keychain.set(r.token, for: "token")
        store(r.profile)
    }
    func refresh() async {
        guard let t = token else { return }
        if let p = try? await service.profile(token: t) { store(p) }
    }
    func purchase(_ plan: MemberPlan) async throws {
        guard let t = token else { throw AccountError(message: "请先登录") }
        store(try await service.purchase(plan, token: t))
    }
    func restore() async throws {
        guard let t = token else { throw AccountError(message: "请先登录") }
        store(try await service.restore(token: t))
    }
    func logout() async {
        if let t = token { await service.logout(token: t) }
        clear()
    }
    func deleteAccount() async throws {
        guard let t = token else { return }
        try await service.deleteAccount(token: t)
        clear()
    }
    private func clear() {
        token = nil
        Keychain.set(nil, for: "token")
        store(nil)
    }
    func unlock(_ b: MemberBenefit) -> Bool {
        if isMember { return true }
        paywall = b
        return false
    }
    static func validPhone(_ s: String) -> Bool { s.count == 11 && s.hasPrefix("1") && s.allSatisfy(\.isNumber) }
    static func masked(_ phone: String) -> String { phone.count == 11 ? String(phone.prefix(3)) + "****" + String(phone.suffix(4)) : phone }
}
