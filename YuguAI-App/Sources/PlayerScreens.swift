import AVFoundation
import AVKit
import SwiftUI
import YuguAIKit


private let accent = Color(red: 217 / 255, green: 249 / 255, blue: 157 / 255)
private let bg = Color(red: 10 / 255, green: 14 / 255, blue: 19 / 255)
private let t2 = Color(red: 140 / 255, green: 152 / 255, blue: 164 / 255)
private let t3 = Color(red: 94 / 255, green: 106 / 255, blue: 117 / 255)
private let cardBG = Color(red: 20 / 255, green: 23 / 255, blue: 28 / 255)
private let hairline = Color(red: 34 / 255, green: 38 / 255, blue: 45 / 255)
private enum TS {
    static let name = Font.system(size: 32, weight: .semibold), title = Font.system(size: 24, weight: .semibold)
    static let headline = Font.system(size: 17, weight: .semibold), body = Font.system(size: 15), label = Font.system(size: 13, weight: .semibold)
    static let hero = Font.system(size: 46, weight: .semibold, design: .rounded).monospacedDigit()
    static let numS = Font.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit()
    static let numM = Font.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit()
}

extension VideoItem {
    func shots(of pid: Int) -> [ShotRecord] {
        let mine = shotsShown(shots.indices.filter { $0 < shotPlayer.count && shotPlayer[$0] == pid }.map { shots[$0] }, from: unit)
        return Account.memberNow ? mine : mine.map { var x = $0; x.speed = nil; return x }
    }
    func report(of pid: Int) -> CoachReport { CoachReport.make(shots(of: pid)) }
    func checks(of pid: Int) -> [ShotChecks] {
        guard let c = checks, c.count == shots.count else { return [] }
        return shots.indices.filter { $0 < shotPlayer.count && shotPlayer[$0] == pid }.compactMap { c[$0] }
    }
    func isNear(_ pid: Int) -> Bool {
        if let n = players.first(where: { $0.id == pid })?.near { return n }
        let m = shots(of: pid)
        return !m.isEmpty && m.filter(\.nearHitter).count * 2 >= m.count
    }
}

struct PlayerAvatar: View {
    let file: String?, letter: String, size: CGFloat
    var body: some View {
        Group {
            if let f = file, let ui = UIImage(contentsOfFile: Library.url(f).path) { Color.clear.overlay { Image(uiImage: ui).resizable().scaledToFill() } }
            else { Text(letter).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(accent).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.17)) }
        }.frame(width: size, height: size).clipShape(Circle())
    }
}

struct PlayersView: View {
    @EnvironmentObject var lib: Library
    let id: UUID
    @Binding var path: [VRoute]
    @State private var renaming: Int?
    var body: some View {
        let v = lib.item(id)
        let ps = (v?.players ?? []).sorted { (v!.isNear($0.id) ? 0 : 1, $0.id) < (v!.isNear($1.id) ? 0 : 1, $1.id) }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("每位球员").font(TS.name)
                Text("\(v?.doubles == true ? "双打" : "单打") · \(v?.shotPlayer.filter { $0 >= 0 }.count ?? 0) 拍 · 点球员看报告，长按改名").font(TS.label).foregroundStyle(t2)
                ForEach([true, false], id: \.self) { near in
                    let team = ps.filter { v!.isNear($0.id) == near }
                    if !team.isEmpty, let v {
                        Text(near ? "近端" : "远端").font(TS.label).foregroundStyle(t3).padding(.top, 18)
                        ForEach(team) { p in
                            let r = v.report(of: p.id)
                            Button { path.append(.player(id, p.id)) } label: {
                                HStack(spacing: 14) {
                                    PlayerAvatar(file: p.cropFile, letter: String(p.name.prefix(1)), size: 56)
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            Text(p.name).font(TS.headline).foregroundStyle(.white)
                                            if lib.isMe(p) { Text("我").font(TS.label).foregroundStyle(.black).padding(.horizontal, 6).padding(.vertical, 1).background(accent, in: Capsule()) }
                                        }
                                        Text("\(r.shots) 拍" + (Account.memberNow ? (r.avgSpeed.map { " · 均速 \($0) \(showMph() ? "mph" : "km/h")" } ?? "") : "")).font(TS.label).foregroundStyle(t3)
                                        Text(r.verdict).font(TS.body).foregroundStyle(t2).lineLimit(1)
                                        if let u = p.suggest, let cand = lib.roster.first(where: { $0.id.uuidString == u }) {
                                            Text("可能是「\(cand.name)」· 点开确认").font(TS.label).foregroundStyle(accent)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(t3)
                                }.padding(.vertical, 14)
                                .overlay(alignment: .bottom) { Rectangle().fill(hairline).frame(height: 1) }
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            .contextMenu { Button("改名 / 设为我") { renaming = p.id } }
                        }
                    }
                }
                if v?.players.isEmpty ?? true { Text("没有找到球员：请确认手机放在底线后方，能看到整片球场。").font(TS.body).foregroundStyle(t2).padding(.top, 20) }
            }.padding(24)
        }
        .background(bg).environment(\.colorScheme, .dark)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .sheet(item: Binding(get: { renaming.map { PlayerPick(pid: $0) } }, set: { renaming = $0?.pid })) { t in RenamePlayerSheet(id: id, pid: t.pid).presentationDetents([.medium]) }
    }
}
struct PlayerPick: Identifiable { let pid: Int; var id: Int { pid } }

struct PlayerReportView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var account: Account
    let id: UUID, pid: Int
    @State private var renaming = false
    @State private var playing: Double?
    var body: some View {
        if let s = lib.item(id), let p = s.players.first(where: { $0.id == pid }) {
            let mine = s.shots(of: pid), r = CoachReport.make(mine)
            let judged = mine.compactMap(\.bounceIn), inPct = judged.isEmpty ? nil : Int((100 * Double(judged.filter { $0 }.count) / Double(judged.count)).rounded())
            let video = s.file.isEmpty ? nil : Library.url(s.file).path
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .bottomLeading) {
                        if let v = video, let h = mine.filter({ ($0.hitBox?.count ?? 0) == 4 && abs($0.hitBox![0] + $0.hitBox![2] / 2 - 0.5) < 0.2 }).max(by: { $0.hitBox![3] < $1.hitBox![3] }) ?? mine.first(where: { $0.hitBox != nil }) {
                            ShotThumb(path: v, time: h.time, box: h.hitBox, scale: 1.5, floor: 0.22).frame(height: 300).clipped()
                        } else { Color(white: 0.12).frame(height: 300) }
                        LinearGradient(colors: [.clear, bg], startPoint: .center, endPoint: .bottom).frame(height: 300)
                        HStack(alignment: .lastTextBaseline) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text(p.name).font(TS.name)
                                    if lib.isMe(p) { Text("我").font(TS.label).foregroundStyle(.black).padding(.horizontal, 7).padding(.vertical, 2).background(accent, in: Capsule()) }
                                }
                                Text("\(s.doubles ? "双打" : "单打") · \(r.near ? "近端" : "远端") · \(r.shots) 拍 · \(s.date.formatted(.dateTime.month().day()))").font(TS.label).foregroundStyle(t2)
                            }
                            Spacer()
                            Button("改名") { renaming = true }.font(TS.label).foregroundStyle(accent)
                        }.padding(.horizontal, 24).padding(.bottom, 8)
                    }
                    if let u = p.suggest, let cand = lib.roster.first(where: { $0.id.uuidString == u }) {
                        HStack(spacing: 12) {
                            Text("是「\(cand.name)」吗？").font(TS.body)
                            Spacer()
                            Button("是") { lib.confirmSuggestion(id, pid: pid) }.font(TS.headline).foregroundStyle(accent)
                            Button("不是") { lib.rejectSuggestion(id, pid: pid) }.font(TS.body).foregroundStyle(t2)
                        }.padding(14).background(cardBG, in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 24).padding(.top, 12)
                    }
                    HStack(alignment: .firstTextBaseline) {
                        hero("\(r.shots)", "", "击球"); hero(inPct.map { "\($0)" } ?? "–", "%", "进界率"); hero(account.isMember ? (r.avgSpeed.map { "\($0)" } ?? "–") : "–", account.isMember ? (showMph() ? "mph" : "km/h") : "会员可见", "平均球速")
                    }.padding(.horizontal, 24).padding(.top, 20)
                    rule
                    VStack(alignment: .leading, spacing: 8) {
                        Text("教练点评").font(TS.label).foregroundStyle(accent)
                        Text(r.verdict).font(TS.title).fixedSize(horizontal: false, vertical: true)
                    }.padding(.horizontal, 24)
                    rule
                    let good = r.findings.filter { $0.kind == .strength }, work = r.findings.filter { $0.kind == .weakness }
                    if !good.isEmpty { findings("强项", good, mine, video); rule }
                    if !work.isEmpty { findings("待提高", work, mine, video); rule }
                    VStack(alignment: .leading, spacing: 18) {
                        Text("下次练什么").font(TS.label).foregroundStyle(t3)
                        ForEach(Array(r.plan.enumerated()), id: \.offset) { k, st in
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text(String(format: "%02d", k + 1)).font(TS.numM).foregroundStyle(accent)
                                VStack(alignment: .leading, spacing: 6) { Text(st.title).font(TS.headline); Text(st.text).font(TS.body).foregroundStyle(t2).lineSpacing(4).fixedSize(horizontal: false, vertical: true) }
                            }
                        }
                    }.padding(.horizontal, 24)
                    rule
                    VStack(alignment: .leading, spacing: 16) {
                        Text("各项技术").font(TS.label).foregroundStyle(t3)
                        ForEach(r.strokes) { st in
                            HStack(spacing: 12) {
                                Text(st.name).font(TS.headline).frame(width: 40, alignment: .leading)
                                Text("\(st.count) 拍").font(TS.label).foregroundStyle(t3).frame(width: 46, alignment: .leading)
                                GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(hairline); Capsule().fill(accent).frame(width: g.size.width * CGFloat(st.pct ?? 0) / 100) } }.frame(height: 6)
                                Text(st.pct.map { "\($0)%" } ?? "–").font(TS.numS).frame(width: 52, alignment: .trailing)
                                Text(account.isMember ? (st.speed.map { "\($0)" } ?? "") : "").font(TS.label).foregroundStyle(t3).frame(width: 30, alignment: .trailing)
                            }
                        }
                        Text(account.isMember ? "右列：平均球速 \(showMph() ? "mph" : "km/h")" : "球速：开通会员可见").font(.system(size: 13)).foregroundStyle(t3)
                    }.padding(.horizontal, 24)
                    rule
                    let ck = s.checks(of: pid)
                    if !ck.isEmpty && !account.isMember {
                        Button { _ = account.unlock(.motion) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "lock.fill").foregroundStyle(accent)
                                VStack(alignment: .leading, spacing: 3) { Text("动作统计 · AI 动作分析").font(TS.headline).foregroundStyle(.white); Text("垫步、侧身、击球点等逐拍分析，开通会员可见").font(TS.body).foregroundStyle(t2) }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(t3)
                            }.padding(16).background(cardBG, in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain).padding(.horizontal, 24)
                        rule
                    } else if !ck.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("动作统计").font(TS.label).foregroundStyle(t3)
                            checkRow("垫步", ck.compactMap(\.split))
                            checkRow("侧身", ck.compactMap(\.turn))
                            checkRow("击球点在前", ck.compactMap(\.front))
                            checkRow("蹲得够低", ck.compactMap(\.low))
                            checkRow("扶拍侧身", ck.compactMap(\.hold))
                            checkRow("肩转过髋", ck.compactMap(\.coil))
                            checkRow("正手收手到腰间", ck.compactMap(\.tuck))
                            checkRow("击球后重心前移", ck.compactMap(\.follow))
                            checkRow("发球后回到底线", ck.compactMap(\.recover))
                            let st = ck.compactMap(\.stance)
                            if !st.isEmpty {
                                HStack {
                                    Text("站位").font(TS.headline)
                                    Spacer()
                                    Text(["开放", "半开放", "关闭"].enumerated().compactMap { i, n in let c = st.filter { $0 == i }.count; return c > 0 ? "\(n) \(c)" : nil }.joined(separator: " · ")).font(TS.numS)
                                }
                            }
                            let sw = ck.compactMap(\.swing)
                            if !sw.isEmpty {
                                HStack {
                                    Text("平均挥拍时间").font(TS.headline)
                                    Spacer()
                                    Text(String(format: "%.2f 秒", sw.reduce(0, +) / Double(sw.count))).font(TS.numS)
                                }
                            }
                            Text("挥拍时间 = 从向前挥拍开始到收拍结束").font(.system(size: 13)).foregroundStyle(t3)
                        }.padding(.horizontal, 24)
                        rule
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("落点与站位").font(TS.label).foregroundStyle(t3)
                        if let pos = r.findings.first(where: { $0.kind == .position }) {
                            Text(pos.title).font(TS.headline)
                            Text(pos.text).font(TS.body).foregroundStyle(t2)
                        }
                        PlayerCourtMap(landings: r.landings, hits: r.hits).frame(height: 190).clipShape(RoundedRectangle(cornerRadius: 10))
                        Text("● 落点（灰 = 出界）   ○ 击球位置   左侧 = \(r.near ? "近端" : "远端")").font(.system(size: 13)).foregroundStyle(t3)
                    }.padding(.horizontal, 24)
                    Color.clear.frame(height: 40)
                }
            }
            .ignoresSafeArea(edges: .top)
            .background(bg).environment(\.colorScheme, .dark)
            .sheet(isPresented: $renaming) { RenamePlayerSheet(id: id, pid: pid).presentationDetents([.medium]) }
            .sheet(item: Binding(get: { playing.map { ShotPick(t: $0) } }, set: { playing = $0?.t })) { c in
                if let v = video { ShotPlayer(path: v, time: c.t) }
            }
        }
    }
    @ViewBuilder func checkRow(_ name: String, _ v: [Bool]) -> some View {
        if !v.isEmpty {
            let n = v.filter { $0 }.count
            HStack(spacing: 12) {
                Text(name).font(TS.headline).frame(width: 138, alignment: .leading)
                GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(hairline); Capsule().fill(accent).frame(width: g.size.width * CGFloat(n) / CGFloat(v.count)) } }.frame(height: 6)
                Text("\(n) / \(v.count)").font(TS.numS).frame(width: 64, alignment: .trailing)
            }
        }
    }
    var rule: some View { Rectangle().fill(hairline).frame(height: 1).padding(.horizontal, 24).padding(.vertical, 26) }
    func hero(_ v: String, _ u: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) { Text(v).font(TS.hero); if !u.isEmpty { Text(u).font(TS.label).foregroundStyle(t2) } }
            Text(l).font(TS.label).foregroundStyle(t3)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    func findings(_ title: String, _ F: [CoachReport.Finding], _ mine: [ShotRecord], _ video: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(TS.label).foregroundStyle(t3)
            ForEach(F) { f in
                VStack(alignment: .leading, spacing: 6) {
                    Text(f.title).font(TS.headline)
                    Text(f.text).font(TS.body).foregroundStyle(t2).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                }
            }
            let clips = Array(F.flatMap(\.clips).prefix(2))
            if let v = video, !clips.isEmpty {
                HStack(spacing: 12) {
                    ForEach(clips, id: \.self) { t in
                        let shot = mine.first { abs($0.time - t) < 0.01 }
                        Button { playing = t } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                ShotThumb(path: v, time: t, box: shot?.hitBox).frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(alignment: .bottomLeading) { Image(systemName: "play.circle.fill").font(.system(size: 28)).foregroundStyle(.white, .black.opacity(0.75)).padding(8) }
                                Text([CoachReport.names[shot?.category ?? ""], Account.memberNow ? shot?.speed.map { "\($0) \(showMph() ? "mph" : "km/h")" } : nil, shot?.bounceIn == true ? "界内" : shot?.bounceIn == false ? "出界" : nil].compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 13)).foregroundStyle(t2)
                            }
                        }.buttonStyle(.plain).frame(maxWidth: .infinity)
                    }
                }
            }
        }.padding(.horizontal, 24)
    }
}
struct ShotPick: Identifiable { let t: Double; var id: Double { t } }

struct ShotThumb: View {
    let path: String, time: Double
    var box: [Double]? = nil
    var scale = 1.7, floor = 0.16
    @State private var img: UIImage?
    var body: some View {
        Color(white: 0.15).overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } }.clipped()
            .task(id: time) {
                let g = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
                g.appliesPreferredTrackTransform = true; g.maximumSize = .zero
                if let cg = try? await g.image(at: CMTime(seconds: max(0, time - 0.3), preferredTimescale: 600)).image {
                    var out = cg
                    if let b = box, b.count == 4 {
                        let W = Double(cg.width), H = Double(cg.height), ch = min(H, max(b[3] * H * scale, H * floor)), cw = min(W, ch * 1.6)
                        let x0 = min(max(0, (b[0] + b[2] / 2) * W - cw / 2), W - cw), y0 = min(max(0, (b[1] + b[3] / 2) * H - ch / 2), H - ch)
                        if let c = cg.cropping(to: CGRect(x: x0, y: y0, width: cw, height: ch)) { out = c }
                    }
                    img = UIImage(cgImage: out)
                }
            }
    }
}

struct ShotPlayer: View {
    let path: String, time: Double
    @State private var player: AVPlayer?
    var body: some View {
        VideoPlayer(player: player).ignoresSafeArea().onAppear {
            let p = AVPlayer(url: URL(fileURLWithPath: path)); p.seek(to: CMTime(seconds: max(0, time - 1.5), preferredTimescale: 600)); p.play(); player = p
        }.onDisappear { player?.pause() }
    }
}

struct PlayerCourtMap: View {
    let landings: [(x: Double, y: Double, inside: Bool?)], hits: [(x: Double, y: Double)]
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8), with: .color(Color(red: 0.14, green: 0.25, blue: 0.22)))
            let sx = size.width / 25.77, sy = size.height / 12.97
            func p(_ cx: Double, _ cy: Double) -> CGPoint { CGPoint(x: (cy + 1) * sx, y: size.height / 2 - cx * sy) }
            let L: [((Double, Double), (Double, Double))] = [((-5.485, 0), (5.485, 0)), ((-5.485, 23.77), (5.485, 23.77)), ((-5.485, 0), (-5.485, 23.77)), ((5.485, 0), (5.485, 23.77)),
                ((-4.115, 0), (-4.115, 23.77)), ((4.115, 0), (4.115, 23.77)), ((-4.115, 5.485), (4.115, 5.485)), ((-4.115, 18.285), (4.115, 18.285)), ((0, 5.485), (0, 18.285))]
            for (a, b) in L { var q = Path(); q.move(to: p(a.0, a.1)); q.addLine(to: p(b.0, b.1)); ctx.stroke(q, with: .color(.white.opacity(0.8)), lineWidth: 1) }
            var net = Path(); net.move(to: p(-6.2, 11.885)); net.addLine(to: p(6.2, 11.885)); ctx.stroke(net, with: .color(.white), lineWidth: 2.5)
            for h in hits { let q = p(h.x, h.y); ctx.stroke(Path(ellipseIn: CGRect(x: q.x - 4, y: q.y - 4, width: 8, height: 8)), with: .color(.white.opacity(0.85)), lineWidth: 1) }
            for d in landings { let q = p(d.x, d.y); ctx.fill(Path(ellipseIn: CGRect(x: q.x - 3.5, y: q.y - 3.5, width: 7, height: 7)), with: .color(d.inside == false ? Color(white: 0.55) : accent)) }
        }
    }
}

struct RenamePlayerSheet: View {
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) var dismiss
    let id: UUID, pid: Int
    @State private var name = ""
    @State private var isMe = false
    @State private var taken = false
    var body: some View {
        VStack(spacing: 16) {
            Text("这位球员是谁？").font(TS.title).padding(.top, 24)
            TextField("名字", text: $name).font(TS.headline).padding(14).background(Color(white: 0.18), in: RoundedRectangle(cornerRadius: 12))
            Toggle("这是我", isOn: $isMe).padding(14).background(Color(white: 0.18), in: RoundedRectangle(cornerRadius: 12))
            Text(taken ? "这个名字已经有别的球员在用了" : "名字保存在这台手机上；下次认出同一个人时自动使用").font(.system(size: 13)).foregroundStyle(taken ? Color.orange : t3)
            Button {
                if lib.renamePlayer(id, pid: pid, name: name, isMe: isMe) { dismiss() } else { taken = true }
            } label: { Text("保存").font(TS.headline).foregroundStyle(.black).frame(maxWidth: .infinity).padding(14).background(Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255), in: Capsule()) }
            Spacer()
        }.padding(20).background(bg).environment(\.colorScheme, .dark)
        .onAppear { if let p = lib.item(id)?.players.first(where: { $0.id == pid }) { name = p.name; isMe = lib.isMe(p) } }
    }
}
