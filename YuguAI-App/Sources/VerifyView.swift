import SwiftUI
import YuguAIKit

struct VerifyView: View {
    @EnvironmentObject var lib: Library
    let id: UUID
    @State var flash: String?
    static let cols: [Color] = [Color(red: 0.43, green: 0.78, blue: 1), Color(red: 1, green: 0.65, blue: 0.35), Color(red: 0.2, green: 0.78, blue: 0.35), Color(red: 0.88, green: 0.25, blue: 0.98)]
    var body: some View {
        ScrollView {
            if let v = lib.item(id) {
                LazyVStack(alignment: .leading, spacing: 14, pinnedViews: []) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("每一拍是谁打的").font(.system(size: 24, weight: .heavy))
                        Text("看小图核对每一拍，点名字修改；也可以从某个回合起交换两人。统计会同步更新。").font(.system(size: 15.5)).foregroundStyle(Color.sub)
                        HStack(spacing: 8) {
                            ForEach(v.players) { p in
                                HStack(spacing: 6) { Circle().fill(color(p.id)).frame(width: 10, height: 10); Text(p.name).font(.system(size: 15, weight: .semibold)) }
                                    .padding(.horizontal, 10).padding(.vertical, 6).background(Capsule().fill(Color.card))
                            }
                        }
                    }
                    .padding(.bottom, 4)
                    let rallies = Dictionary(grouping: v.shots.indices, by: { v.shots[$0].rally }).sorted { $0.key < $1.key }
                    ForEach(rallies, id: \.key) { g in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("第 \(g.key) 回合").font(.system(size: 17, weight: .bold))
                                Text("\(g.value.count) 拍").font(.system(size: 15)).foregroundStyle(Color.sub)
                                Spacer()
                                if v.players.count >= 2 { swapMenu(v, rally: g.key) }
                            }
                            ForEach(g.value, id: \.self) { i in shotRow(v, i) }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.card))
                    }
                    if v.shots.isEmpty { Text("这个视频没有找到击球。").foregroundStyle(Color.sub) }
                }
                .padding(16)
            }
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .background(Color.group)
        .navigationTitle("核对击球人").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .overlay(alignment: .bottom) {
            if let f = flash {
                Text(f).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10).background(Capsule().fill(Color.black.opacity(0.8)))
                    .padding(.bottom, 30).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
    func color(_ pid: Int) -> Color { pid >= 0 ? Self.cols[pid % 4] : Color.gray }
    func name(_ v: VideoItem, _ pid: Int) -> String { v.players.first { $0.id == pid }?.name ?? "没认出" }
    func shotRow(_ v: VideoItem, _ i: Int) -> some View {
        let s = v.shots[i]
        let pid = i < v.shotPlayer.count ? v.shotPlayer[i] : -1
        let crop = v.shotCrops.flatMap { i < $0.count ? $0[i] : nil }
        return HStack(spacing: 12) {
            ZStack {
                Color.field
                if let c = crop, let img = UIImage(contentsOfFile: Library.url(c).path) { Image(uiImage: img).resizable().scaledToFill() }
                else { Image(systemName: "person.fill.questionmark").foregroundStyle(Color.sub) }
            }
            .frame(width: 54, height: 72).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(color(pid), lineWidth: 2.5))
            VStack(alignment: .leading, spacing: 3) {
                Text(shotName(s.category) + (speedShown(s.speed, from: v.unit).map { " · \($0) \(unitName())" } ?? "")).font(.system(size: 16.5, weight: .semibold))
                Text(timeText(s.time) + " · " + (s.nearHitter ? "近端" : "远端")).font(.system(size: 14.5)).foregroundStyle(Color.sub)
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(v.players) { p in
                    Button { set(i, p.id) } label: { if p.id == pid { Label(p.name, systemImage: "checkmark") } else { Text(p.name) } }
                }
                Button(role: .destructive) { set(i, -1) } label: { Label("不算任何人", systemImage: "xmark") }
            } label: {
                HStack(spacing: 6) {
                    Circle().fill(color(pid)).frame(width: 10, height: 10)
                    Text(name(v, pid)).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.primary)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.sub)
                }
                .padding(.horizontal, 12).padding(.vertical, 8).background(Capsule().fill(Color.field))
            }
        }
    }
    func swapMenu(_ v: VideoItem, rally: Int) -> some View {
        let pairs: [(Int, Int)] = v.players.count == 2 ? [(v.players[0].id, v.players[1].id)] :
            v.players.indices.flatMap { a in v.players.indices.filter { $0 > a }.map { (v.players[a].id, v.players[$0].id) } }
        return Menu {
            ForEach(Array(pairs.enumerated()), id: \.offset) { _, p in
                Button("从这回合起交换 \(name(v, p.0)) 和 \(name(v, p.1))") { swap(p.0, p.1, rally) }
            }
        } label: {
            Label("从这回合起交换", systemImage: "arrow.left.arrow.right").font(.system(size: 14.5, weight: .semibold))
        }
    }
    func set(_ i: Int, _ pid: Int) {
        guard var v = lib.item(id), i < v.shotPlayer.count else { return }
        v.shotPlayer[i] = pid
        v.shotsChecked = true
        v.recomputeStats()
        lib.upsert(v)
        show("已改，统计已更新")
    }
    func swap(_ a: Int, _ b: Int, _ r: Int) {
        guard var v = lib.item(id) else { return }
        v.swapPlayers(a, b, fromRally: r)
        v.shotsChecked = true
        lib.upsert(v)
        show(v.distLog == nil ? "已交换，击球统计已更新" : "已交换，统计和跑动距离已更新")
    }
    func show(_ s: String) {
        withAnimation(.spring(duration: 0.3)) { flash = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { withAnimation { if flash == s { flash = nil } } }
    }
}
