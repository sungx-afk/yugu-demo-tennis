import SwiftUI
import Combine
import StoreKit

struct CrownIcon: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height, x = r.minX, y = r.minY
        p.move(to: CGPoint(x: x + w * 0.08, y: y + h * 0.82))
        p.addLine(to: CGPoint(x: x + w * 0.02, y: y + h * 0.28))
        p.addLine(to: CGPoint(x: x + w * 0.30, y: y + h * 0.52))
        p.addLine(to: CGPoint(x: x + w * 0.50, y: y + h * 0.12))
        p.addLine(to: CGPoint(x: x + w * 0.70, y: y + h * 0.52))
        p.addLine(to: CGPoint(x: x + w * 0.98, y: y + h * 0.28))
        p.addLine(to: CGPoint(x: x + w * 0.92, y: y + h * 0.82))
        p.closeSubpath()
        p.addRoundedRect(in: CGRect(x: x + w * 0.08, y: y + h * 0.87, width: w * 0.84, height: h * 0.11), cornerSize: CGSize(width: h * 0.04, height: h * 0.04))
        return p
    }
}

struct SelfieStickIcon: View {
    var color: Color = .lime
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            var phone = Path(roundedRect: CGRect(x: w * 0.22, y: h * 0.04, width: w * 0.56, height: h * 0.30), cornerRadius: w * 0.06)
            phone.addRect(CGRect(x: w * 0.44, y: h * 0.34, width: w * 0.12, height: h * 0.06))
            ctx.stroke(Path(roundedRect: CGRect(x: w * 0.22, y: h * 0.04, width: w * 0.56, height: h * 0.30), cornerRadius: w * 0.06), with: .color(color), lineWidth: max(1.5, w * 0.07))
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.60, y: h * 0.11, width: w * 0.10, height: w * 0.10)), with: .color(color))
            var pole = Path()
            pole.move(to: CGPoint(x: w * 0.5, y: h * 0.34))
            pole.addLine(to: CGPoint(x: w * 0.5, y: h * 0.74))
            ctx.stroke(pole, with: .color(color), style: StrokeStyle(lineWidth: max(1.5, w * 0.08), lineCap: .round))
            var legs = Path()
            legs.move(to: CGPoint(x: w * 0.5, y: h * 0.72)); legs.addLine(to: CGPoint(x: w * 0.18, y: h * 0.96))
            legs.move(to: CGPoint(x: w * 0.5, y: h * 0.72)); legs.addLine(to: CGPoint(x: w * 0.82, y: h * 0.96))
            legs.move(to: CGPoint(x: w * 0.5, y: h * 0.72)); legs.addLine(to: CGPoint(x: w * 0.5, y: h * 0.98))
            ctx.stroke(legs, with: .color(color), style: StrokeStyle(lineWidth: max(1.2, w * 0.06), lineCap: .round))
        }
    }
}

struct LandscapePhoneIcon: View {
    var color: Color = .lime
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let body = CGRect(x: w * 0.06, y: h * 0.26, width: w * 0.88, height: h * 0.48)
            ctx.stroke(Path(roundedRect: body, cornerRadius: h * 0.09), with: .color(color), lineWidth: max(1.5, w * 0.07))
            var court = Path()
            court.move(to: CGPoint(x: w * 0.30, y: h * 0.64)); court.addLine(to: CGPoint(x: w * 0.38, y: h * 0.38))
            court.addLine(to: CGPoint(x: w * 0.62, y: h * 0.38)); court.addLine(to: CGPoint(x: w * 0.70, y: h * 0.64)); court.closeSubpath()
            court.move(to: CGPoint(x: w * 0.34, y: h * 0.51)); court.addLine(to: CGPoint(x: w * 0.66, y: h * 0.51))
            ctx.stroke(court, with: .color(color), lineWidth: max(1, w * 0.045))
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.84, y: h * 0.46, width: w * 0.06, height: w * 0.06)), with: .color(color))
        }
    }
}

struct MemberBadge: View {
    var small = false
    var body: some View {
        HStack(spacing: 4) {
            CrownIcon().fill(Color.ink).frame(width: small ? 11 : 13, height: small ? 9 : 11)
            Text("会员").font(.system(size: small ? 11.5 : 13, weight: .bold)).foregroundStyle(Color.ink)
        }
        .padding(.horizontal, small ? 6 : 8).padding(.vertical, small ? 2 : 3)
        .background(Capsule().fill(Color.lime))
    }
}

struct LockedValue: View {
    var size: CGFloat = 20
    var tint: Color = .secondary
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "lock.fill").font(.system(size: size * 0.7, weight: .semibold))
            Text("会员").font(.system(size: size * 0.62, weight: .semibold))
        }
        .foregroundStyle(tint)
    }
}

struct SpeedLockCard: View {
    var body: some View {
        Button { _ = Account.shared.unlock(.speed) } label: {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.lime)
                Text("球速 · 开通会员可见").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white)
            }
            .padding(.horizontal, 14).padding(.vertical, 9).glass(18, dark: true)
        }
        .buttonStyle(.plain)
    }
}

struct MemberLockCover: View {
    let benefit: MemberBenefit
    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.lime.opacity(0.18)).frame(width: 64, height: 64)
                Image(systemName: "lock.fill").font(.system(size: 26, weight: .bold)).foregroundStyle(Color.okGreen)
            }
            Text("\(benefit.title)是会员功能").font(.system(size: 19, weight: .bold))
            Text(benefit.detail).font(.system(size: 15)).foregroundStyle(Color.sub).multilineTextAlignment(.center).padding(.horizontal, 30)
            Button { _ = Account.shared.unlock(benefit) } label: {
                HStack(spacing: 8) { CrownIcon().fill(Color.ink).frame(width: 16, height: 13); Text("开通会员查看").font(.system(size: 17, weight: .bold)) }
                    .foregroundStyle(Color.ink).padding(.horizontal, 28).frame(height: 50).background(Capsule().fill(Color.lime))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(.vertical, 28).frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.regularMaterial))
        .padding(16)
    }
}

extension View {
    func memberLocked(_ benefit: MemberBenefit, _ locked: Bool) -> some View {
        ZStack(alignment: .top) {
            self.blur(radius: locked ? 9 : 0).allowsHitTesting(!locked).accessibilityHidden(locked)
            if locked { MemberLockCover(benefit: benefit).padding(.top, 40) }
        }
    }
}

struct AgreementLine: View {
    @Binding var agreed: Bool
    @State private var doc: LegalDoc?
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { agreed.toggle() } label: {
                Image(systemName: agreed ? "checkmark.circle.fill" : "circle").font(.system(size: 18)).foregroundStyle(agreed ? Color.okGreen : Color.sub)
            }
            .buttonStyle(.plain)
            HStack(spacing: 0) {
                Text("我已阅读并同意").foregroundStyle(Color.sub)
                Button("《用户协议》") { doc = .terms }.foregroundStyle(Color.okGreen)
                Text("和").foregroundStyle(Color.sub)
                Button("《隐私政策》") { doc = .privacy }.foregroundStyle(Color.okGreen)
            }
            .font(.system(size: 13.5))
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
        .sheet(item: $doc) { d in LegalView(doc: d) }
    }
}

enum LegalDoc: String, Identifiable {
    case terms, privacy, member
    var id: String { rawValue }
    var title: String { switch self { case .terms: return "用户协议"; case .privacy: return "隐私政策"; case .member: return "会员服务协议" } }
    var body: String {
        switch self {
        case .terms: return "欢迎使用 极网球ai助理。\n\n一、服务内容\n极网球ai助理 在手机上分析你录制或上传的网球视频，给出击球、球速、落点和动作提示。\n\n二、账号\n你可以用手机号登录。请妥善保管账号，不要转借他人使用。\n\n三、使用规范\n请只上传你有权使用的视频，不要上传违法或侵犯他人权益的内容。\n\n四、免责\n球速、落点和动作分析是 AI 估算结果，仅供训练参考。\n\n五、协议变更\n协议更新时会在 App 内提示。"
        case .privacy: return "我们重视你的隐私。\n\n一、视频\n录制和上传的视频只保存在你的手机上，AI 分析在手机本地完成，不会上传到服务器。\n\n二、账号信息\n登录时我们会收到你的手机号，用于登录和会员服务。\n\n三、权限\n相机：录制训练视频；麦克风：录制现场声音；相册：选择和保存视频。\n\n四、删除\n你可以在“我”页面注销账号，账号信息会被删除；手机上的视频由你自己管理。\n\n五、联系我们\n如有问题请在 App 内反馈。"
        case .member: return "一、会员权益\n开通后可查看球速、AI 动作分析和统计数据。\n\n二、费用与续费\n会员提供月度、年度两种自动续期订阅，费用以 App Store 显示的价格为准。到期前 24 小时内会自动扣费，可随时在系统设置中取消；取消后已开通的权益持续到当期结束。\n\n三、恢复购买\n可在会员页面点击“恢复购买”，用原 Apple ID 找回已购订阅。\n\n四、退款\n按 App Store 规则处理。\n\n五、权益变更\n会员权益调整时会提前在 App 内通知。"
        }
    }
}

struct LegalView: View {
    let doc: LegalDoc
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            ScrollView { Text(doc.body).font(.system(size: 16)).lineSpacing(6).frame(maxWidth: .infinity, alignment: .leading).padding(20) }
                .navigationTitle(doc.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}

enum AuthMode: String, CaseIterable, Identifiable {
    case sms, password, register, reset
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sms: return "短信登录"
        case .password: return "密码登录"
        case .register: return "注册账号"
        case .reset: return "重置密码"
        }
    }
    var scene: String {
        switch self {
        case .register: return "register"
        case .reset: return "reset_password"
        default: return "login"
        }
    }
}

struct LoginSheet: View {
    @EnvironmentObject var account: Account
    @Environment(\.dismiss) var dismiss
    var onDone: (() -> Void)? = nil
    var initialMode: AuthMode = .sms
    @State private var mode: AuthMode = .sms
    @State private var phone = ""
    @State private var code = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var agreed = false
    @State private var busy = false
    @State private var sending = false
    @State private var showPassword = false
    @State private var countdown = 0
    @State private var error: String?
    @State private var notice: String?
    @FocusState private var focus: Int?
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    if mode == .reset {
                        Button { mode = .password; error = nil; notice = nil } label: {
                            Image(systemName: "chevron.left").font(.system(size: 16, weight: .bold)).foregroundStyle(Color.sub).frame(width: 34, height: 34).background(Circle().fill(Color.field))
                        }
                    }
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.sub).frame(width: 34, height: 34).background(Circle().fill(Color.field)) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 28, weight: .heavy))
                    Text(subtitle).font(.system(size: 15)).foregroundStyle(Color.sub)
                }
                if mode != .reset {
                    HStack(spacing: 6) {
                        ForEach([AuthMode.sms, .password, .register], id: \.self) { m in
                            Button { mode = m; error = nil; notice = nil } label: {
                                Text(m.title).font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(mode == m ? Color.ink : Color.sub)
                                    .frame(maxWidth: .infinity).frame(height: 38)
                                    .background(Capsule().fill(mode == m ? Color.lime : Color.field))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Text("+86").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.sub)
                        TextField("手机号", text: $phone).keyboardType(.numberPad).textContentType(.telephoneNumber).font(.system(size: 17)).focused($focus, equals: 0)
                            .onChange(of: phone) { _, v in phone = String(v.filter(\.isNumber).prefix(11)) }
                    }
                    .padding(.horizontal, 16).frame(height: 56)
                    Divider().padding(.leading, 16)
                    if needsCode {
                        HStack(spacing: 10) {
                            TextField("6 位验证码", text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode).font(.system(size: 17)).focused($focus, equals: 1)
                                .onChange(of: code) { _, v in code = String(v.filter(\.isNumber).prefix(6)) }
                            Button(countdown > 0 ? "\(countdown) 秒后重发" : "获取验证码") { sendCode() }
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(countdown > 0 || !Account.validPhone(phone) || sending ? Color.sub : Color.okGreen)
                                .disabled(countdown > 0 || !Account.validPhone(phone) || sending || busy)
                        }
                        .padding(.horizontal, 16).frame(height: 56)
                        Divider().padding(.leading, 16)
                    }
                    if needsPassword {
                        HStack(spacing: 10) {
                            passwordField(mode == .password ? "登录密码" : (mode == .reset ? "新密码" : "设置密码"), text: $password, placeholderTag: 2)
                            Button { showPassword.toggle() } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye").font(.system(size: 16)).foregroundStyle(Color.sub)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16).frame(height: 56)
                        if mode == .password {
                            HStack {
                                Spacer()
                                Button("忘记密码？") { mode = .reset; password = ""; confirm = ""; code = ""; error = nil; notice = nil }
                                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.okGreen)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 8)
                        } else {
                            Divider().padding(.leading, 16)
                            HStack(spacing: 10) {
                                passwordField("确认密码", text: $confirm, placeholderTag: 3)
                            }
                            .padding(.horizontal, 16).frame(height: 56)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.card))
                if needsPassword && mode != .password {
                    Text("密码 8–32 位，需同时包含字母和数字，不能包含手机号").font(.system(size: 12.5)).foregroundStyle(Color.sub)
                }
                if let error {
                    Text(error).font(.system(size: 14.5)).foregroundStyle(.red)
                } else if let notice {
                    Text(notice).font(.system(size: 14.5)).foregroundStyle(Color.okGreen)
                }
                Button { submit() } label: {
                    ZStack {
                        if busy { ProgressView().tint(Color.ink) } else { Text(actionTitle).font(.system(size: 18, weight: .bold)) }
                    }
                    .foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 56)
                    .background(Capsule().fill(canSubmit ? Color.lime : Color.lime.opacity(0.4)))
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit || busy)
                if mode != .reset {
                    AgreementLine(agreed: $agreed)
                }
                Text(footer).font(.system(size: 13)).foregroundStyle(.tertiary)
                Spacer(minLength: 0)
            }
            .padding(20)
        }
        .background(Color.group)
        .onReceive(timer) { _ in if countdown > 0 { countdown -= 1 } }
        .onAppear { mode = initialMode; focus = 0 }
    }

    private var title: String {
        switch mode {
        case .sms: return "登录 极网球ai助理"
        case .password: return "密码登录"
        case .register: return "注册 极网球ai助理"
        case .reset: return "重置登录密码"
        }
    }
    private var subtitle: String {
        switch mode {
        case .register: return "注册后自动登录，解锁球速、AI 动作分析和统计"
        case .reset: return "通过短信验证码设置新密码"
        default: return "登录后开通会员，查看球速、AI 动作分析和统计"
        }
    }
    private var actionTitle: String {
        switch mode {
        case .sms, .password: return "登录"
        case .register: return "注册并登录"
        case .reset: return "确认重置"
        }
    }
    private var footer: String {
        switch mode {
        case .sms: return "未注册的手机号验证后会自动创建账号"
        case .password: return "未设置密码的账号请使用短信验证码登录"
        case .register: return "注册成功后自动登录"
        case .reset: return "重置成功后请用新密码登录"
        }
    }
    private var needsCode: Bool { mode == .sms || mode == .register || mode == .reset }
    private var needsPassword: Bool { mode == .password || mode == .register || mode == .reset }
    private var canSubmit: Bool {
        guard Account.validPhone(phone), (mode == .reset || agreed) else { return false }
        switch mode {
        case .sms: return code.count == 6
        case .password: return !password.isEmpty
        case .register, .reset:
            return code.count == 6 && Account.passwordIssue(password, phone: phone) == nil && password == confirm
        }
    }
    private func passwordField(_ placeholder: String, text: Binding<String>, placeholderTag: Int) -> some View {
        Group {
            if showPassword {
                TextField(placeholder, text: text).textContentType(placeholderTag == 2 && (mode == .register || mode == .reset) ? .newPassword : .password)
            } else {
                SecureField(placeholder, text: text).textContentType(placeholderTag == 2 && (mode == .register || mode == .reset) ? .newPassword : .password)
            }
        }
        .font(.system(size: 17)).focused($focus, equals: placeholderTag)
    }

    func sendCode() {
        error = nil; sending = true
        let scene = mode.scene
        Task {
            do {
                countdown = try await account.sendCode(phone, scene: scene)
                focus = 1
            } catch { self.error = error.localizedDescription }
            sending = false
        }
    }
    func submit() {
        error = nil; notice = nil; busy = true
        Task {
            do {
                switch mode {
                case .sms: try await account.loginSMS(phone: phone, code: code)
                case .password: try await account.loginPassword(phone: phone, password: password)
                case .register: try await account.register(phone: phone, code: code, password: password, confirmPassword: confirm)
                case .reset: try await account.resetPassword(phone: phone, code: code, newPassword: password, confirmPassword: confirm)
                }
                busy = false
                if mode != .reset {
                    dismiss()
                    onDone?()
                } else {
                    mode = .password
                    password = ""
                    confirm = ""
                    notice = "密码已重置，请用新密码登录"
                }
            } catch { self.error = error.localizedDescription; busy = false }
        }
    }
}

struct ChangePasswordSheet: View {
    @EnvironmentObject var account: Account
    @Environment(\.dismiss) var dismiss
    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var confirm = ""
    @State private var busy = false
    @State private var error: String?
    @State private var done = false
    @FocusState private var focus: Int?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.sub).frame(width: 34, height: 34).background(Circle().fill(Color.field)) }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(account.hasPassword ? "修改登录密码" : "设置登录密码").font(.system(size: 26, weight: .heavy))
                Text(account.hasPassword ? "修改后其他设备需要重新登录" : "当前账号通过短信登录，设置密码后也可使用密码登录")
                    .font(.system(size: 14.5)).foregroundStyle(Color.sub)
            }
            VStack(spacing: 0) {
                if account.hasPassword {
                    SecureField("原密码", text: $oldPassword).textContentType(.password).font(.system(size: 17)).focused($focus, equals: 0)
                        .padding(.horizontal, 16).frame(height: 56)
                    Divider().padding(.leading, 16)
                }
                SecureField("新密码（8–32 位含字母数字）", text: $newPassword).textContentType(.newPassword).font(.system(size: 17)).focused($focus, equals: 1)
                    .padding(.horizontal, 16).frame(height: 56)
                Divider().padding(.leading, 16)
                SecureField("确认新密码", text: $confirm).textContentType(.newPassword).font(.system(size: 17)).focused($focus, equals: 2)
                    .padding(.horizontal, 16).frame(height: 56)
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.card))
            if let error { Text(error).font(.system(size: 14.5)).foregroundStyle(.red) }
            Button { save() } label: {
                ZStack {
                    if busy { ProgressView().tint(Color.ink) } else { Text("保存密码").font(.system(size: 18, weight: .bold)) }
                }
                .foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 56).background(Capsule().fill(canSave ? Color.lime : Color.lime.opacity(0.4)))
            }
            .buttonStyle(.plain).disabled(!canSave || busy)
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(Color.group)
        .alert("密码已更新", isPresented: $done) { Button("完成") { dismiss() } }
        .onAppear { focus = account.hasPassword ? 0 : 1 }
    }
    private var canSave: Bool {
        Account.passwordIssue(newPassword, phone: account.profile?.phone ?? "") == nil && newPassword == confirm && (!account.hasPassword || !oldPassword.isEmpty)
    }
    func save() {
        error = nil; busy = true
        Task {
            do {
                try await account.changePassword(old: account.hasPassword ? oldPassword : nil, new: newPassword, confirm: confirm)
                busy = false
                done = true
            } catch { self.error = error.localizedDescription; busy = false }
        }
    }
}

struct PaywallSheet: View {
    @EnvironmentObject var account: Account
    @Environment(\.dismiss) var dismiss
    @ObservedObject private var subs = SubscriptionManager.shared
    var focus: MemberBenefit? = nil
    @State private var selectedID = SubscriptionManager.productIDs[0]
    @State private var busy = false
    @State private var error: String?
    @State private var notice: String?
    @State private var login = false
    @State private var doc: LegalDoc?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white.opacity(0.8)).frame(width: 34, height: 34).background(Circle().fill(.white.opacity(0.12))) }
                }
                HStack(spacing: 10) {
                    CrownIcon().fill(Color.lime).frame(width: 30, height: 25)
                    Text("极网球ai助理 会员").font(.system(size: 28, weight: .heavy)).foregroundStyle(.white)
                }
                Text(focus.map { "开通会员即可查看\($0.title)" } ?? "解锁全部 AI 分析").font(.system(size: 16)).foregroundStyle(.white.opacity(0.7))
                VStack(spacing: 0) {
                    ForEach(MemberBenefit.allCases) { b in
                        HStack(spacing: 14) {
                            Image(systemName: b.icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.lime).frame(width: 40, height: 40).background(Circle().fill(.white.opacity(0.08)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.title).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(.white)
                                Text(b.detail).font(.system(size: 13.5)).foregroundStyle(.white.opacity(0.6))
                            }
                            Spacer(minLength: 0)
                            if b == focus { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.lime) }
                        }
                        .padding(.vertical, 10)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white.opacity(0.06)))
                VStack(spacing: 10) {
                    ForEach(subs.products, id: \.id) { p in
                        Button { selectedID = p.id } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(title(p)).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                                    Text(note(p)).font(.system(size: 13.5)).foregroundStyle(.white.opacity(0.6))
                                }
                                Spacer()
                                Text(p.displayPrice).font(.system(size: 24, weight: .heavy).monospacedDigit()).foregroundStyle(selectedID == p.id ? Color.lime : .white)
                            }
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(selectedID == p.id ? 0.12 : 0.05)))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(selectedID == p.id ? Color.lime : .white.opacity(0.12), lineWidth: selectedID == p.id ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("自动续期 · 可随时在系统设置中取消").font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
                if let e = subs.loadError {
                    HStack {
                        Text(e).font(.system(size: 13.5)).foregroundStyle(.red)
                        Button("重试") { Task { await reload() } }.font(.system(size: 13.5))
                    }
                }
                if let error { Text(error).font(.system(size: 14.5)).foregroundStyle(.red) }
                if let notice { Text(notice).font(.system(size: 14.5)).foregroundStyle(Color.okGreen) }
                Button { buy() } label: {
                    ZStack {
                        if busy { ProgressView().tint(Color.ink) } else { Text(buttonTitle).font(.system(size: 18, weight: .bold)) }
                    }
                    .foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 56).background(Capsule().fill(Color.lime))
                }
                .buttonStyle(.plain).disabled(busy || subs.product(selectedID) == nil)
                HStack(spacing: 16) {
                    Button("恢复购买") { restore() }
                    Button("会员服务协议") { doc = .member }
                    Button("隐私政策") { doc = .privacy }
                }
                .font(.system(size: 13.5)).foregroundStyle(.white.opacity(0.55)).frame(maxWidth: .infinity)
                .disabled(busy)
            }
            .padding(20)
        }
        .background(Color(red: 10 / 255, green: 14 / 255, blue: 19 / 255).ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $login) { LoginSheet { if account.isMember && focus != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { dismiss() } } }.environmentObject(account) }
        .sheet(item: $doc) { d in LegalView(doc: d) }
        .task { await reload() }
    }
    func reload() async {
        await subs.loadProducts()
        if subs.product(selectedID) == nil, let first = subs.products.first { selectedID = first.id }
    }
    func title(_ p: Product) -> String { p.id.hasSuffix(".year") ? "年度会员" : "月度会员" }
    func note(_ p: Product) -> String { p.id.hasSuffix(".year") ? "按年付费 · 自动续期" : "按月付费 · 自动续期" }
    var buttonTitle: String {
        guard account.loggedIn else { return "登录后开通" }
        guard let price = subs.product(selectedID)?.displayPrice else { return "订阅商品加载中" }
        return account.isMember ? "续费 \(price)" : "立即开通 \(price)"
    }
    func buy() {
        guard account.loggedIn else { login = true; return }
        error = nil; notice = nil; busy = true
        Task {
            do { try await account.purchaseSubscription(productID: selectedID); busy = false; dismiss() }
            catch let e as SubscriptionError {
                busy = false
                if case .userCancelled = e { return }
                self.error = e.localizedDescription
            }
            catch { self.error = error.localizedDescription; busy = false }
        }
    }
    func restore() {
        guard account.loggedIn else { login = true; return }
        error = nil; notice = nil; busy = true
        Task {
            do {
                try await account.restore()
                busy = false
                notice = account.isMember ? "已恢复购买" : "未找到有效的订阅"
            } catch { self.error = error.localizedDescription; busy = false }
        }
    }
}

struct MemberGateHost: ViewModifier {
    @ObservedObject var account = Account.shared
    func body(content: Content) -> some View {
        content
            .sheet(item: $account.paywall) { b in PaywallSheet(focus: b).environmentObject(account) }
            .sheet(isPresented: $account.loginShown) { LoginSheet().environmentObject(account) }
    }
}

extension View {
    func memberGateHost() -> some View { modifier(MemberGateHost()) }
}
