import SwiftUI
import YuguAIKit

struct MeTab: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var account: Account
    @State var tutorial = false
    @State var login = false
    @State var center = false
    @State var confirmLogout = false
    @State var confirmDelete = false
    @State var changePassword = false
    @State var doc: LegalDoc?
    @State var deleteError: String?
    var body: some View {
        NavigationStack {
            List {
                Section { accountCard.listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
                Section("会员") {
                    Button { center = true } label: {
                        HStack(spacing: 12) {
                            CrownIcon().fill(Color.okGreen).frame(width: 20, height: 17).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("会员中心").foregroundStyle(.primary)
                                Text(memberLine).font(.system(size: 13.5)).foregroundStyle(Color.sub)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    ForEach(MemberBenefit.allCases) { b in
                        HStack(spacing: 12) {
                            Image(systemName: b.icon).foregroundStyle(Color.okGreen).frame(width: 28)
                            Text(b.title)
                            Spacer()
                            if account.isMember { Image(systemName: "checkmark").foregroundStyle(Color.okGreen) } else { LockedValue(size: 18) }
                        }
                    }
                }
                Section("打法") {
                    Picker("持拍手", selection: $lib.rightHanded) { Text("右手").tag(true); Text("左手").tag(false) }
                    Picker("球速单位", selection: $lib.mph) { Text("公里/时").tag(false); Text("英里/时").tag(true) }
                }
                Section {
                    Picker("我站在", selection: $lib.youSide) { Text("左边").tag(0); Text("右边").tag(1); Text("不设").tag(-1) }
                } header: { Text("双打") } footer: { Text("从镜头看，近端两人里你站哪边。只有设了才会标出“你”，语音提示也按这边给；不设时语音默认按右边。") }
                Section("训练") {
                    Toggle("训练时同时录制视频", isOn: $lib.recordTraining).tint(Color.okGreen)
                    Button("看教程") { tutorial = true }
                }
                Section("画面图层") {
                    ForEach(LayerInfo.all) { l in
                        Toggle(isOn: Binding(get: { lib.layerShown(l.layer) }, set: { if $0 != lib.layerShown(l.layer) { lib.toggleLayer(l.layer) } })) { Label(l.layer == .path ? "侧身路线（在球场图上）" : l.name, systemImage: l.icon) }.tint(Color.okGreen)
                    }
                }
                Section("本地视频") {
                    LabeledContent("视频", value: "\(lib.items.count)")
                    LabeledContent("已分析", value: "\(lib.items.filter { $0.analyzed }.count)")
                }
                Section {
                    Button("用户协议") { doc = .terms }.foregroundStyle(.primary)
                    Button("隐私政策") { doc = .privacy }.foregroundStyle(.primary)
                    LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                }
                if account.loggedIn {
                    Section("账号安全") {
                        Button(account.hasPassword ? "修改登录密码" : "设置登录密码") { changePassword = true }
                            .foregroundStyle(.primary)
                    }
                    Section {
                        Button("退出登录") { confirmLogout = true }.frame(maxWidth: .infinity).foregroundStyle(.red)
                    }
                    Section {
                        Button("清除本机登录状态") { confirmDelete = true }.frame(maxWidth: .infinity).foregroundStyle(Color.sub)
                    } footer: { if let deleteError { Text(deleteError).foregroundStyle(.red) } }
                }
            }
            .navigationTitle("我")
            .fullScreenCover(isPresented: $tutorial) { IntroView { tutorial = false } }
            .sheet(isPresented: $login) { LoginSheet().environmentObject(account) }
            .sheet(isPresented: $center) { PaywallSheet().environmentObject(account) }
            .sheet(isPresented: $changePassword) { ChangePasswordSheet().environmentObject(account) }
            .sheet(item: $doc) { d in LegalView(doc: d) }
            .confirmationDialog("退出登录？", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("退出登录", role: .destructive) { Task { await account.logout() } }
            } message: { Text("退出后球速、AI 动作分析和统计会锁上，视频仍保留在手机上。") }
            .confirmationDialog("清除本机登录状态？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("清除登录状态", role: .destructive) { Task { do { try await account.deleteAccount(); deleteError = nil } catch { deleteError = error.localizedDescription } } }
            } message: { Text("服务端暂未提供注销账号接口，此处会退出登录并清除本机账号信息；手机上的视频不受影响。") }
        }
    }
    var memberLine: String {
        guard account.loggedIn else { return "登录后开通，解锁球速、AI 动作分析和统计" }
        guard account.isMember else { return "未开通 · 点此开通" }
        let title = account.profile?.plan?.title ?? "会员"
        guard let u = account.profile?.memberUntil else { return "\(title) · 长期有效" }
        return "\(title) · \(u.formatted(date: .numeric, time: .omitted)) 到期"
    }
    var accountCard: some View {
        Button { if account.loggedIn { center = true } else { login = true } } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(account.loggedIn ? Color.lime : Color.field)
                    if let p = account.profile, account.loggedIn { Text(String(p.nickname.prefix(1))).font(.system(size: 24, weight: .heavy)).foregroundStyle(Color.ink) }
                    else { Image(systemName: "person.fill").font(.system(size: 26)).foregroundStyle(Color.sub) }
                }
                .frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 5) {
                    if let p = account.profile, account.loggedIn {
                        HStack(spacing: 8) {
                            Text(p.nickname).font(.system(size: 20, weight: .bold)).foregroundStyle(.primary)
                            if account.isMember { MemberBadge() }
                        }
                        Text(Account.masked(p.phone)).font(.system(size: 15)).foregroundStyle(Color.sub)
                    } else {
                        Text("未登录").font(.system(size: 20, weight: .bold)).foregroundStyle(.primary)
                        Text("登录后开通会员").font(.system(size: 15)).foregroundStyle(Color.sub)
                    }
                }
                Spacer()
                Text(account.loggedIn ? (account.isMember ? "会员中心" : "开通会员") : "登录").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.ink)
                    .padding(.horizontal, 14).frame(height: 36).background(Capsule().fill(Color.lime))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
        }
        .buttonStyle(.plain)
    }
}
