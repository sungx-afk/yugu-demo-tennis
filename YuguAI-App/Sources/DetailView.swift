import AVFoundation
import PhotosUI
import SwiftUI
import YuguAIKit

struct VideoDetailView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var account: Account
    let id: UUID
    @Binding var path: [VRoute]
    @Environment(\.dismiss) var dismiss
    @State var play: PlayRequest?
    @State var renaming = false
    @State var newName = ""
    @State var deleting = false
    @State var cutting: String?
    @State var pickMode = false
    @State var pendingMode: Int?
    @State var cloudID: String?
    @State var cloudSheet = false
    @State var commentSheet = false
    var body: some View {
        ScrollView {
            if let v = lib.item(id) {
                VStack(alignment: .leading, spacing: 22) {
                    Button { if !v.file.isEmpty { play = PlayRequest(item: v, source: v.keptFile != nil ? .kept : .original) } } label: {
                        ZStack {
                            if v.file.isEmpty { Color.statDark } else { Thumb(file: v.file).frame(height: 210).clipped() }
                            Image(systemName: "play.fill").font(.system(size: 24)).foregroundStyle(.white).frame(width: 60, height: 60).background(Circle().fill(.black.opacity(0.45)))
                        }
                        .frame(maxWidth: .infinity).frame(height: 210)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .buttonStyle(.plain).appear(0)
                    VStack(alignment: .leading, spacing: 4) {
                        if v.analyzed && !v.players.isEmpty && !v.file.isEmpty {
                            HStack(spacing: 8) {
                                Text(baseTitle(v)).font(.system(size: 24, weight: .bold)).lineLimit(1)
                                Button { pickMode = true } label: {
                                    HStack(spacing: 4) {
                                        Text(v.doubles ? "双打" : "单打")
                                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                                    }
                                    .font(.system(size: 17, weight: .bold)).foregroundStyle(Color.ink)
                                    .padding(.horizontal, 12).frame(height: 32).background(Capsule().fill(Color.lime))
                                }
                                .buttonStyle(.plain)
                                .disabled(Analyzer.running[v.id]?.active == true)
                            }
                        } else {
                            Text(v.title).font(.system(size: 24, weight: .bold))
                        }
                        Text(meta(v)).font(.system(size: 15.5)).foregroundStyle(Color.sub)
                    }
                    .appear(0.04)
                    AnalysisStrip(id: v.id)
                    if let s = v.liveSummary { training(v, s).appear(0.06) }
                    if v.analyzed && v.players.isEmpty {
                        Label("没有识别到球场和球员。请使用从底线后方横拍、拍到整片球场的视频。", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.orange)
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.orange.opacity(0.12)))
                            .appear(0.06)
                    }
                    if v.file.isEmpty {
                        Label("这次训练没有录视频，只保存了训练数据。", systemImage: "video.slash").font(.system(size: 15.5)).foregroundStyle(Color.sub).appear(0.08)
                    } else {
                    section("观看", 0.08) {
                        row("play.rectangle.fill", .blue, "录制的视频", "完整原视频") { play = PlayRequest(item: v, source: .original) }
                        if v.keptFile != nil {
                            row("scissors", .orange, "有效部分合集 · 带球速", "去掉捡球和空档 · \(v.rallies.count) 个回合 · 图层随时开关，可导出", lock: !account.isMember) { play = PlayRequest(item: v, source: .kept) }
                        } else if v.analyzed && !v.rallies.isEmpty {
                            row("scissors", .orange, cutting == "kept" ? "正在合成…" : "合成有效部分", "去掉捡球和空档，合成一个完整视频") { cutKept(v) }
                        }
                        if v.rallies.contains(where: { $0.file != nil }) {
                            row("rectangle.split.2x1.fill", .purple, "回合片段 · 带球速", "每个回合单独一段 · \(v.rallies.filter { $0.file != nil }.count) 段", lock: !account.isMember) { path.append(.clips(v.id)) }
                        } else if v.analyzed && !v.rallies.isEmpty {
                            row("rectangle.split.2x1.fill", .purple, cutting == "rallies" ? "正在剪辑…" : "剪成回合片段", "每个有效回合一段") { cutRallies(v) }
                        }
                    }
                    if !(v.analyzed && v.players.isEmpty) {
                        section("AI", 0.12) {
                            MadeRow(id: v.id, kind: .reel, path: $path, locked: !account.isMember)
                            if v.doubles {
                                let pids = v.players.map(\.id).filter { pid in v.shots.indices.contains { $0 < v.shotPlayer.count && v.shotPlayer[$0] == pid && v.shots[$0].nearHitter } }
                                if pids.isEmpty { row("figure.tennis", .gray, "AI 教练讲解", "这段视频里没有近端球员的击球") {} .disabled(true).opacity(0.6) }
                                ForEach(pids, id: \.self) { pid in
                                    Text("\(v.players.first { $0.id == pid }?.name ?? "球员") · 近端").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.sub).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4).padding(.top, 4)
                                    ForEach(MadeKind.coachKinds, id: \.self) { k in MadeRow(id: v.id, kind: k, path: $path, locked: !account.isMember, pid: pid) }
                                }
                            } else {
                                ForEach(MadeKind.coachKinds, id: \.self) { k in MadeRow(id: v.id, kind: k, path: $path, locked: !account.isMember) }
                            }
                        }
                    }
                    section("数据", 0.16) {
                        if v.analyzed && !v.players.isEmpty {
                            row("chart.bar.fill", Color.okGreen, "统计", "每个人的击球、正反手、发球、成功率、球速、跑动", lock: !account.isMember) { path.append(.stats(v.id)) }
                            row("checklist", .orange, "核对击球人", v.shotsChecked == true ? "已核对过 · 可以继续改" : "逐拍查看、修改击球人") { path.append(.verify(v.id)) }
                            row("person.2.fill", .teal, "每位球员", (v.doubles ? "双打" : "单打") + " · \(v.players.count) 人 · 教练报告、改名") { path.append(.tag(v.id)) }
                        } else {
                            row("wand.and.stars", .indigo, "分析这个视频", "找出回合、每个人的击球和球速") { Analyzer.start(v.id, lib: lib) }
                        }
                    }
                    section("云端与互动", 0.2) {
                        row("icloud.and.arrow.up", .blue, cloudID == nil ? "上传到云端" : "云端视频与分享", cloudID == nil ? "保留本地视频，生成链接分享给球友" : "已上传 · 管理分享链接和播放") {
                            if account.loggedIn { cloudSheet = true } else { account.loginShown = true }
                        }
                        row("bubble.left.and.bubble.right", .orange, "评论与点赞", cloudID == nil ? "上传云端后可参与互动" : "发表评论、回复与点赞") {
                            if !account.loggedIn { account.loginShown = true }
                            else if cloudID == nil { cloudSheet = true }
                            else { commentSheet = true }
                        }
                    }
                    }
                }
                .padding(16)
            }
        }
        .contentMargins(.bottom, 60, for: .scrollContent)
        .background(Color.group)
        .task(id: id) {
            cloudID = lib.item(id)?.cloudVideoID
            guard let v0 = lib.item(id), let n = v0.overlayFile, v0.overlayMeta == nil else { return }
            guard let meta = await Task.detached(priority: .utility, operation: { OverlayTimeline.read(n)?.meta }).value, var v = lib.item(id) else { return }
            v.overlayMeta = meta; lib.upsert(v)
        }
        .navigationTitle("视频详情").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { newName = lib.item(id)?.title ?? ""; renaming = true } label: { Label("重命名", systemImage: "pencil") }
                    if let v = lib.item(id), !v.file.isEmpty {
                        Button { path.append(.reanalyze(v.id)) } label: { Label("重新分析", systemImage: "arrow.clockwise") }
                    }
                    if let v = lib.item(id), !v.file.isEmpty {
                        ShareLink(item: Library.url(v.file)) { Label("分享原视频", systemImage: "square.and.arrow.up") }
                        Button { Task { _ = await LayerRender.saveToPhotos(Library.url(v.file)) } } label: { Label("原视频存入相册", systemImage: "arrow.down.to.line") }
                        Button {
                            if account.loggedIn { cloudID = v.cloudVideoID; cloudSheet = true } else { account.loginShown = true }
                        } label: { Label("上传到云端 / 分享", systemImage: "icloud.and.arrow.up") }
                    }
                    if cloudID != nil {
                        Button { commentSheet = true } label: { Label("评论与点赞", systemImage: "bubble.left.and.bubble.right") }
                    }
                    Button(role: .destructive) { deleting = true } label: { Label("删除视频", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)) }
            }
        }
        .alert("重命名", isPresented: $renaming) {
            TextField("名字", text: $newName)
            Button("取消", role: .cancel) {}
            Button("好") { lib.rename(id, newName) }
        }
        .confirmationDialog("这个视频是单打还是双打？", isPresented: $pickMode, titleVisibility: .visible) {
            Button("单打") { setMode(1) }
            Button("双打") { setMode(2) }
            Button("让 AI 自动判断") { setMode(0) }
            Button("取消", role: .cancel) {}
        } message: { Text("改了之后会按新设定重新分析这个视频。") }
        .confirmationDialog("重新分析会重新识别每一拍", isPresented: Binding(get: { pendingMode != nil }, set: { if !$0 { pendingMode = nil } }), titleVisibility: .visible) {
            Button("继续重新分析", role: .destructive) { if let m = pendingMode { pendingMode = nil; applyMode(m) } }
            Button("取消", role: .cancel) { pendingMode = nil }
        } message: { Text("核对过的击球人会重置；球员名字会按外貌重新对上（认不准的会给新名字）。") }
        .confirmationDialog("删除这个视频？", isPresented: $deleting, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                guard let v = lib.item(id) else { return }
                path.removeAll()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { withAnimation { lib.remove(v) } }
            }
        } message: { Text("视频、片段、高光时刻和 AI 讲解都会从 App 里删除，相册里的不受影响。") }
        .fullScreenCover(item: $play) { r in UnifiedPlayer(req: r).environmentObject(lib).environmentObject(account) }
        .sheet(isPresented: $cloudSheet) {
            CloudVideoSheet(
                videoID: $cloudID,
                localFile: Library.url(lib.item(id)?.file ?? ""),
                title: lib.item(id)?.title ?? "视频"
            ) { newID in
                cloudID = newID
                if var v = lib.item(id) { v.cloudVideoID = newID; lib.upsert(v) }
            }
            .environmentObject(account)
        }
        .sheet(isPresented: $commentSheet) {
            if let cid = cloudID { CommentsSheet(videoID: cid).environmentObject(account) }
        }
    }
    func baseTitle(_ v: VideoItem) -> String {
        guard v.manualTitle != true else { return v.title }
        for k in [" · 单打", " · 双打"] where v.title.hasSuffix(k) { return String(v.title.dropLast(k.count)) + " ·" }
        return v.title
    }
    func setMode(_ m: Int) {
        guard let v = lib.item(id) else { return }
        if m == (v.playMode ?? 0) { return }
        if m != 0 && (v.playMode ?? 0) == 0 && v.doubles == (m == 2) {
            var w = v; w.playMode = m; lib.upsert(w); return
        }
        if v.shotsChecked == true { pendingMode = m } else { applyMode(m) }
    }
    func applyMode(_ m: Int) {
        guard var v = lib.item(id) else { return }
        v.playMode = m
        lib.upsert(v)
        Analyzer.restart(id, lib: lib)
    }
    func meta(_ v: VideoItem) -> String {
        let d = v.date.formatted(date: .abbreviated, time: .shortened)
        return d + " · " + timeText(v.duration) + (v.analyzed ? " · \(v.rallies.count) 个回合 · \(v.shots.count) 次击球" : "")
    }
    func training(_ v: VideoItem, _ s: SessionSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本次训练").font(.system(size: 15.5, weight: .semibold)).foregroundStyle(Color.sub).padding(.leading, 4)
            HStack(spacing: 10) {
                mini("AI 提示", "\(v.cues)")
                mini("击球", "\(v.shots.count)")
                mini("正手", "\(v.analyzed ? v.shots.filter { $0.category == "forehand" }.count : s.forehand.count)")
                mini("反手", "\(v.analyzed ? v.shots.filter { $0.category == "backhand" }.count : s.backhand.count)")
            }
        }
    }
    func mini(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(a).font(.system(size: 14.5)).foregroundStyle(Color.sub)
            Text(b).font(.system(size: 24, weight: .heavy).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
    }
    func section<C: View>(_ t: String, _ d: Double, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(Color.sub).padding(.leading, 4)
            VStack(spacing: 10) { c() }
        }
        .appear(d)
    }
    func row(_ icon: String, _ tint: Color, _ a: String, _ b: String, lock: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.14)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(a).font(.system(size: 17.5, weight: .semibold)).foregroundStyle(.primary)
                    Text(b).font(.system(size: 15)).foregroundStyle(Color.sub).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if lock { LockedValue(size: 18) }
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(cutting != nil && (a.hasPrefix("正在")))
    }
    func cutKept(_ v: VideoItem) {
        guard cutting == nil else { return }
        cutting = "kept"
        Task {
            let n = "\(v.id.uuidString)_kept.mp4"
            try? FileManager.default.removeItem(at: Library.url(n))
            if (try? await HighlightReel.build(from: Library.url(v.file), segments: v.rallies.map { ($0.start, $0.end) }, out: Library.url(n))) != nil, var it = lib.item(v.id) {
                it.keptFile = n; it.keepValid = true; lib.upsert(it)
            }
            cutting = nil
        }
    }
    func cutRallies(_ v: VideoItem) {
        guard cutting == nil else { return }
        cutting = "rallies"
        Task {
            var it = v
            for k in it.rallies.indices {
                let n = "\(v.id.uuidString)_r\(it.rallies[k].id).mp4"
                try? FileManager.default.removeItem(at: Library.url(n))
                if (try? await HighlightReel.build(from: Library.url(v.file), segments: [(it.rallies[k].start, it.rallies[k].end)], out: Library.url(n))) != nil { it.rallies[k].file = n }
            }
            if var cur = lib.item(v.id) { cur.rallies = it.rallies; cur.cutRallies = true; lib.upsert(cur) }
            cutting = nil
        }
    }
}

struct MadeRow: View {
    @EnvironmentObject var lib: Library
    let id: UUID
    let kind: MadeKind
    @Binding var path: [VRoute]
    @ObservedObject var job: MadeJob
    var locked = false
    let pid: Int
    init(id: UUID, kind: MadeKind, path: Binding<[VRoute]>, locked: Bool = false, pid: Int = -1) { self.id = id; self.kind = kind; _path = path; self.locked = locked; self.pid = pid; job = MadeJob.job(kind, id, pid: pid) }
    var body: some View {
        let v = lib.item(id)
        let file = v.flatMap { MadeJob.file(kind, $0, pid: pid) }
        let name = kind.label
        let near = v.map { it in it.shots.indices.filter { i in it.shots[i].nearHitter && it.shots[i].category == kind.cat && (pid < 0 || (i < it.shotPlayer.count && it.shotPlayer[i] == pid)) }.count } ?? 0
        let n = pid >= 0 ? near : kind.cat.flatMap { c in v?.coachUsable?[c] } ?? near
        let who = pid >= 0 ? (v?.players.first { $0.id == pid }?.name ?? "这位球员") : "近端球员"
        let none = kind.isCoach && kind != .coach && file == nil && !job.active && n == 0 && (v?.analyzed ?? false)
        let cn = kind == .coachServe ? "发球" : kind == .coachFH ? "正手" : "反手"
        let sub: String = {
            if file != nil { return kind.isCoach ? "竖屏 · \(who)慢动作纠正 · 男声讲解" : "精彩的球和回合 · 配乐" }
            if none { return near == 0 ? "这段视频里没有\(who)的\(cn)" : "\(who)的\(cn)都没拍完整，讲不了" }
            if let f = job.failed { return f }
            if job.active { return job.stage + " \(Int(job.progress * 100))%" }
            switch kind {
            case .coachServe: return (n > 0 ? (pid >= 0 ? "近端 \(n) 个发球 · " : "可讲解 \(n) 个发球 · ") : "") + "球速 · 落点 · 发球后回位 · 动力链"
            case .coachFH, .coachBH: return (n > 0 ? (pid >= 0 ? "近端 \(n) 拍 · " : "可讲解 \(n) 拍 · ") : "") + "垫步 · 侧身 · 击球点 · 动力链 · 收拍跟上"
            case .coach: return "AI 挑出近端球员最清楚的几拍，慢动作讲解哪里要改"
            case .reel: return "AI 挑出最快的球和最长的回合，剪成一段带音乐的视频"
            }
        }()
        Button {
            if locked { _ = Account.shared.unlock(kind.isCoach ? .motion : .speed); return }
            path.append(kind == .reel ? .reel(id) : kind == .coach ? .coach(id) : pid >= 0 ? .madeFor(id, kind, pid) : .made(id, kind))
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    if let f = file { Thumb(file: f.lastPathComponent).blur(radius: locked ? 8 : 0) } else { LinearGradient(colors: [Color.okGreen.opacity(0.55), Color.okGreen.opacity(0.15)], startPoint: .top, endPoint: .bottom) }
                    if job.active && file == nil {
                        Circle().trim(from: 0, to: max(0.02, job.progress)).stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)).frame(width: 34, height: 34)
                            .animation(.easeOut, value: job.progress)
                    } else {
                        if file == nil && !kind.letter.isEmpty { Text(kind.letter).font(.system(size: 26, weight: .heavy)).foregroundStyle(.white) }
                        else { Image(systemName: file != nil ? "play.fill" : (kind.isCoach ? "figure.tennis" : "sparkles")).font(.system(size: 18, weight: .bold)).foregroundStyle(.white) }
                    }
                }
                .frame(width: 66, height: 96).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text(file != nil || none ? name : (job.active ? "正在生成\(name)" : "生成\(name)")).font(.system(size: 17.5, weight: .semibold)).foregroundStyle(.primary)
                    Text(sub).font(.system(size: 15)).foregroundStyle(job.failed != nil && file == nil ? Color.orange : Color.sub).multilineTextAlignment(.leading)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                if locked && !none { LockedValue(size: 18) }
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(none)
        .opacity(none ? 0.6 : 1)
    }
}

struct AnalysisStrip: View {
    @EnvironmentObject var lib: Library
    let id: UUID
    @ObservedObject var job: Analyzer
    init(id: UUID) { self.id = id; job = Analyzer.job(id) }
    var body: some View {
        if job.active {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(Color.okGreen.opacity(0.2), lineWidth: 4)
                    Circle().trim(from: 0, to: max(0.02, job.progress)).stroke(Color.okGreen, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                        .animation(.easeOut, value: job.progress)
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("正在分析 \(Int(job.progress * 100))%").font(.system(size: 16, weight: .semibold)).contentTransition(.numericText())
                    Text(job.status).font(.system(size: 14)).foregroundStyle(Color.sub).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
            .transition(.opacity)
        } else if job.isPaused {
            HStack(spacing: 12) {
                Image(systemName: "pause.circle").font(.system(size: 22)).foregroundStyle(Color.sub)
                Text("分析已暂停，回到 App 后会从头重新分析").font(.system(size: 15.5, weight: .semibold)).foregroundStyle(Color.sub)
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
        } else if let f = job.failed, f != "已取消", lib.item(id)?.analyzed == false {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                Text("分析没有完成：\(f)").font(.system(size: 15)).foregroundStyle(Color.sub).lineLimit(2)
                Spacer(minLength: 0)
                Button("重试") { Analyzer.start(id, lib: lib) }.font(.system(size: 15, weight: .semibold))
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
        }
    }
}

struct AnalysisBadge: View {
    let id: UUID
    @ObservedObject var job: Analyzer
    init(id: UUID) { self.id = id; job = Analyzer.job(id) }
    var body: some View {
        if job.active {
            Label("正在分析 \(Int(job.progress * 100))%", systemImage: "waveform").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.okGreen)
                .contentTransition(.numericText())
        } else if job.isPaused {
            Label("分析已暂停", systemImage: "pause.circle").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.sub)
        }
    }
}

// MARK: - 云端视频与分享

struct CloudVideoSheet: View {
    @EnvironmentObject var account: Account
    @Environment(\.dismiss) var dismiss
    @Binding var videoID: String?
    let localFile: URL
    let title: String
    let onUploaded: (String) -> Void
    @State private var shares: [CloudShare] = []
    @State private var uploading = false
    @State private var busy = false
    @State private var error: String?
    @State private var notice: String?
    @State private var expiresDays = 7
    @State private var needPassword = false
    @State private var password = ""
    @State private var allowDownload = false
    @State private var requireLogin = false
    @State private var remark = ""
    @State private var playItem: IdentURL?
    @State private var confirmDelete = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("云端视频与分享").font(.system(size: 26, weight: .heavy))
                        Text("本地视频和 AI 分析仍保留在手机上；上传后可通过链接分享，并在详情页使用评论与点赞。").font(.system(size: 14)).foregroundStyle(Color.sub)
                    }
                    if videoID == nil {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("尚未上传到云端", systemImage: "icloud.and.arrow.up").font(.system(size: 17, weight: .bold))
                            Text("\(title) · 仅上传原视频，不上传分析结果").font(.system(size: 14)).foregroundStyle(Color.sub)
                            Button { upload() } label: {
                                ZStack {
                                    if uploading { ProgressView().tint(Color.ink) } else { Text("上传并开启分享").font(.system(size: 17, weight: .bold)) }
                                }
                                .foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 50).background(Capsule().fill(Color.lime))
                            }
                            .buttonStyle(.plain).disabled(uploading)
                        }
                        .padding(16).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.card))
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("已上传", systemImage: "checkmark.circle.fill").foregroundStyle(Color.okGreen).font(.system(size: 16, weight: .bold))
                                Spacer()
                                Button("播放") { play() }.font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.okGreen)
                            }
                            Text("视频 ID：\(videoID ?? "")").font(.system(size: 12.5)).foregroundStyle(Color.sub).textSelection(.enabled)
                        }
                        .padding(14).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
                        VStack(alignment: .leading, spacing: 12) {
                            Text("新建分享链接").font(.system(size: 18, weight: .bold))
                            Picker("有效期", selection: $expiresDays) {
                                Text("1 天").tag(1); Text("7 天").tag(7); Text("30 天").tag(30)
                            }
                            .pickerStyle(.segmented)
                            Toggle("需要访问密码（4–6 位数字）", isOn: $needPassword).tint(Color.okGreen)
                            if needPassword {
                                TextField("访问密码", text: $password).keyboardType(.numberPad)
                                    .onChange(of: password) { _, v in password = String(v.filter(\.isNumber).prefix(6)) }
                                    .padding(.horizontal, 12).frame(height: 44).background(RoundedRectangle(cornerRadius: 12).fill(Color.field))
                            }
                            Toggle("允许访客下载", isOn: $allowDownload).tint(Color.okGreen)
                            Toggle("仅登录用户可访问", isOn: $requireLogin).tint(Color.okGreen)
                            TextField("备注（可选）", text: $remark).padding(.horizontal, 12).frame(height: 44).background(RoundedRectangle(cornerRadius: 12).fill(Color.field))
                            Button { createShare() } label: {
                                ZStack {
                                    if busy { ProgressView().tint(Color.ink) } else { Text("生成链接").font(.system(size: 16, weight: .bold)) }
                                }
                                .foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 48).background(Capsule().fill(Color.lime))
                            }
                            .buttonStyle(.plain).disabled(busy || (needPassword && (password.count < 4 || !password.allSatisfy(\.isNumber))))
                        }
                        .padding(16).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.card))
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("分享记录（\(shares.count)）").font(.system(size: 18, weight: .bold))
                                Spacer()
                                Button("刷新") { Task { await loadShares() } }.font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.okGreen)
                            }
                            if shares.isEmpty {
                                Text("还没有分享链接").font(.system(size: 14)).foregroundStyle(Color.sub)
                            } else {
                                ForEach(shares) { s in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(s.status == "active" ? "生效中" : (s.status ?? "已失效")).font(.system(size: 14, weight: .semibold)).foregroundStyle(s.status == "active" ? Color.okGreen : Color.sub)
                                            Spacer()
                                            Text("访问 \(s.view_count ?? 0)\(((s.max_views ?? 0) > 0) ? " / \(s.max_views ?? 0)" : "") 次").font(.system(size: 12.5)).foregroundStyle(Color.sub)
                                        }
                                        if let url = s.share_url {
                                            Text(url).font(.system(size: 12)).foregroundStyle(Color.sub).lineLimit(1).truncationMode(.middle)
                                            HStack(spacing: 14) {
                                                Button("复制链接") { UIPasteboard.general.string = url; notice = "分享链接已复制" }.foregroundStyle(Color.okGreen)
                                                ShareLink(item: url) { Text("发送") }.foregroundStyle(Color.okGreen)
                                                if s.status == "active" {
                                                    Button("撤销", role: .destructive) { revoke(s.share_id) }.foregroundStyle(.red)
                                                }
                                            }
                                            .font(.system(size: 14, weight: .semibold))
                                        }
                                    }
                                    .padding(12).background(RoundedRectangle(cornerRadius: 14).fill(Color.field))
                                }
                            }
                        }
                        .padding(16).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.card))
                        Button("删除云端视频", role: .destructive) { confirmDelete = true }.frame(maxWidth: .infinity)
                            .font(.system(size: 15, weight: .semibold)).padding(.vertical, 8)
                    }
                    if let error { Text(error).font(.system(size: 14.5)).foregroundStyle(.red) }
                    else if let notice { Text(notice).font(.system(size: 14.5)).foregroundStyle(Color.okGreen) }
                }
                .padding(20)
            }
            .background(Color.group)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .fullScreenCover(item: $playItem) { item in CloudVideoPlayer(url: item.url) { playItem = nil } }
            .confirmationDialog("删除云端视频？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除", role: .destructive) { deleteCloud() }
                Button("取消", role: .cancel) {}
            } message: { Text("同时会撤销该视频的所有分享链接；手机本地视频不受影响。") }
            .task { if videoID != nil { await loadShares() } }
        }
    }
    func upload() {
        error = nil; notice = nil; uploading = true
        Task {
            do {
                let id = try await account.uploadLocalVideo(url: localFile, displayName: title)
                uploading = false
                onUploaded(id)
                await loadShares()
            } catch { self.error = error.localizedDescription; uploading = false }
        }
    }
    func loadShares() async {
        guard let id = videoID else { return }
        do { shares = try await account.cloudShares(videoID: id) }
        catch { self.error = error.localizedDescription }
    }
    func createShare() {
        guard let id = videoID else { return }
        error = nil; notice = nil; busy = true
        Task {
            do {
                let s = try await account.createShare(
                    videoID: id,
                    expiresIn: expiresDays * 86400,
                    needPassword: needPassword,
                    password: needPassword ? password : nil,
                    allowDownload: allowDownload,
                    requireLogin: requireLogin,
                    remark: remark
                )
                busy = false
                if let url = s.share_url { UIPasteboard.general.string = url }
                notice = "分享链接已生成并复制"
                await loadShares()
            } catch { self.error = error.localizedDescription; busy = false }
        }
    }
    func revoke(_ shareID: String) {
        error = nil
        Task {
            do { try await account.revokeShare(shareID: shareID); await loadShares() }
            catch { self.error = error.localizedDescription }
        }
    }
    func play() {
        guard let id = videoID else { return }
        error = nil
        Task {
            do {
                let r = try await account.cloudPlayURL(id)
                if let u = URL(string: r.play_url) { playItem = IdentURL(url: u) }
            } catch { self.error = error.localizedDescription }
        }
    }
    func deleteCloud() {
        guard let id = videoID else { return }
        error = nil
        Task {
            do {
                try await account.deleteCloudVideo(id)
                videoID = nil
                shares = []
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}

// MARK: - 视频评论与点赞

struct CommentsSheet: View {
    @EnvironmentObject var account: Account
    @Environment(\.dismiss) var dismiss
    let videoID: String
    @State private var comments: [CloudComment] = []
    @State private var total = 0
    @State private var sort = "latest"
    @State private var text = ""
    @State private var busy = false
    @State private var error: String?
    @State private var replyTo: CloudComment?
    @State private var showReplies: CloudComment?
    @State private var replies: [CloudComment] = []
    @State private var videoLiked = false
    @State private var videoLikeCount = 0
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var imageIDs: [String] = []
    @State private var thumbs: [UIImage] = []
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button { toggleVideoLike() } label: {
                        Label("\(videoLikeCount)", systemImage: videoLiked ? "heart.fill" : "heart")
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(videoLiked ? .red : Color.sub)
                            .padding(.horizontal, 12).frame(height: 36).background(Capsule().fill(Color.field))
                    }
                    .buttonStyle(.plain)
                    Picker("", selection: $sort) {
                        Text("最新").tag("latest"); Text("热门").tag("hot")
                    }
                    .pickerStyle(.segmented).frame(maxWidth: 180)
                    Spacer()
                    Text("\(total) 条评论").font(.system(size: 13)).foregroundStyle(Color.sub)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                if let error { Text(error).font(.system(size: 13.5)).foregroundStyle(.red).padding(.horizontal, 16) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if comments.isEmpty {
                            Text("还没有评论，来说两句吧").font(.system(size: 15)).foregroundStyle(Color.sub)
                                .frame(maxWidth: .infinity).padding(.vertical, 40)
                        } else {
                            ForEach(comments) { c in
                                commentRow(c)
                            }
                        }
                    }
                    .padding(16)
                }
                Divider()
                if let r = replyTo {
                    HStack {
                        Text("回复 \(r.author?.phone_masked ?? "球友")：\(r.content ?? "")").font(.system(size: 13)).foregroundStyle(Color.sub).lineLimit(1)
                        Spacer()
                        Button("取消") { replyTo = nil }.font(.system(size: 13)).foregroundStyle(Color.okGreen)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6).background(Color.field)
                }
                if !thumbs.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(thumbs.enumerated()), id: \.offset) { i, img in
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: img).resizable().scaledToFill().frame(width: 58, height: 58).clipped().cornerRadius(10)
                                    Button { thumbs.remove(at: i); imageIDs.remove(at: i) } label: {
                                        Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(.white).background(Circle().fill(.black.opacity(0.6)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .padding(.vertical, 6)
                }
                HStack(spacing: 10) {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 9, matching: .images) {
                        Image(systemName: "photo").font(.system(size: 19)).foregroundStyle(Color.sub)
                    }
                    .onChange(of: pickerItems) { _, items in Task { await handlePhotos(items) } }
                    TextField(replyTo == nil ? "发表评论…" : "写回复…", text: $text)
                        .padding(.horizontal, 12).frame(height: 40).background(RoundedRectangle(cornerRadius: 12).fill(Color.field))
                    Button { post() } label: {
                        Text("发送").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.ink)
                            .padding(.horizontal, 16).frame(height: 40).background(Capsule().fill(canPost ? Color.lime : Color.lime.opacity(0.4)))
                    }
                    .buttonStyle(.plain).disabled(!canPost || busy)
                }
                .padding(12)
            }
            .background(Color.group)
            .navigationTitle("评论与点赞").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .sheet(item: $showReplies) { c in RepliesSheet(comment: c).environmentObject(account) }
            .task { await load() }
            .onChange(of: sort) { _, _ in Task { await load() } }
        }
    }
    private var canPost: Bool { (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !imageIDs.isEmpty) && !busy }
    private func commentRow(_ c: CloudComment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(c.author?.nickname ?? c.author?.phone_masked ?? "球友").font(.system(size: 14.5, weight: .semibold))
                Spacer()
                Text(c.created_at ?? "").font(.system(size: 11.5)).foregroundStyle(.tertiary)
            }
            if let content = c.content, !content.isEmpty {
                Text(content).font(.system(size: 15)).foregroundStyle(.primary)
            }
            if let imgs = c.images, !imgs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(imgs, id: \.image_id) { img in
                            if let u = img.url, let url = URL(string: u) {
                                AsyncImage(url: url) { phase in
                                    if let image = phase.image { image.resizable().scaledToFill() }
                                    else { Color.field }
                                }
                                .frame(width: 90, height: 90).clipped().cornerRadius(10)
                            }
                        }
                    }
                }
            }
            HStack(spacing: 18) {
                Button { toggleLike(c) } label: {
                    Label("\(c.like_count ?? 0)", systemImage: c.liked == true ? "heart.fill" : "heart")
                        .font(.system(size: 13.5)).foregroundStyle(c.liked == true ? .red : Color.sub)
                }
                .buttonStyle(.plain)
                Button("回复") { replyTo = c; text = "" }.font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.sub)
                if (c.reply_count ?? 0) > 0 {
                    Button("查看 \(c.reply_count ?? 0) 条回复") { showReplies = c }.font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.okGreen)
                }
                if c.author?.user_id == account.profile?.userID {
                    Button("删除", role: .destructive) { delete(c) }.font(.system(size: 13.5)).foregroundStyle(.red)
                }
            }
        }
        .padding(12).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
    }
    func load() async {
        do {
            let r = try await account.cloudComments(videoID: videoID, sort: sort)
            comments = r.items
            total = r.total ?? r.items.count
            error = nil
        } catch { self.error = error.localizedDescription }
    }
    func toggleVideoLike() {
        let next = !videoLiked
        videoLiked = next
        videoLikeCount += next ? 1 : -1
        Task {
            do { let r = try await account.likeVideo(videoID: videoID, liked: next); videoLikeCount = r.like_count ?? videoLikeCount }
            catch { videoLiked = !next; videoLikeCount = max(0, videoLikeCount + (next ? -1 : 1)); self.error = error.localizedDescription }
        }
    }
    func toggleLike(_ c: CloudComment) {
        let next = c.liked != true
        if let i = comments.firstIndex(where: { $0.comment_id == c.comment_id }) {
            comments[i].liked = next
            comments[i].like_count = max(0, (c.like_count ?? 0) + (next ? 1 : -1))
        }
        Task {
            do {
                let r = try await account.likeComment(commentID: c.comment_id, liked: next)
                if let i = comments.firstIndex(where: { $0.comment_id == c.comment_id }) { comments[i].like_count = r.like_count ?? comments[i].like_count }
            } catch {
                if let i = comments.firstIndex(where: { $0.comment_id == c.comment_id }) {
                    comments[i].liked = !next
                    comments[i].like_count = max(0, (c.like_count ?? 0) + (next ? -1 : 1))
                }
                self.error = error.localizedDescription
            }
        }
    }
    func post() {
        error = nil; busy = true
        Task {
            do {
                let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if let target = replyTo {
                    _ = try await account.postReply(commentID: target.comment_id, content: content, imageIDs: imageIDs)
                } else {
                    _ = try await account.postComment(videoID: videoID, content: content, imageIDs: imageIDs)
                }
                text = ""; imageIDs = []; thumbs = []; pickerItems = []; replyTo = nil
                busy = false
                await load()
            } catch { self.error = error.localizedDescription; busy = false }
        }
    }
    func delete(_ c: CloudComment) {
        Task {
            do { try await account.deleteComment(commentID: c.comment_id); await load() }
            catch { self.error = error.localizedDescription }
        }
    }
    func handlePhotos(_ items: [PhotosPickerItem]) async {
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let img = UIImage(data: data) else { continue }
            var ext = item.itemIdentifier?.split(separator: ".").last.map(String.init)?.lowercased()
            if ext == nil { ext = item.supportedContentTypes.first?.preferredMIMEType?.split(separator: "/").last.map(String.init)?.lowercased() }
            guard let ext, ["jpg", "jpeg", "png", "webp"].contains(ext) else { continue }
            do {
                let id = try await account.uploadCommentImage(data: data, filename: "comment.\(ext)", ext: ext, contentType: "image/\(ext)")
                imageIDs.append(id); thumbs.append(img)
            } catch { self.error = error.localizedDescription }
        }
        pickerItems = []
    }
}

struct RepliesSheet: View {
    @EnvironmentObject var account: Account
    @Environment(\.dismiss) var dismiss
    let comment: CloudComment
    @State private var replies: [CloudComment] = []
    @State private var text = ""
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let error { Text(error).font(.system(size: 13.5)).foregroundStyle(.red).padding(.horizontal, 16) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if replies.isEmpty { Text("还没有回复").font(.system(size: 14)).foregroundStyle(Color.sub).padding(.vertical, 30) }
                        ForEach(replies) { r in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(r.author?.nickname ?? r.author?.phone_masked ?? "球友").font(.system(size: 14, weight: .semibold))
                                    Spacer()
                                    if let content = r.content { Text(content).font(.system(size: 13)).foregroundStyle(Color.sub).lineLimit(1) }
                                }
                                if let content = r.content, !content.isEmpty { Text(content).font(.system(size: 15)) }
                                HStack(spacing: 16) {
                                    Button { toggle(r) } label: {
                                        Label("\(r.like_count ?? 0)", systemImage: r.liked == true ? "heart.fill" : "heart")
                                            .font(.system(size: 13)).foregroundStyle(r.liked == true ? .red : Color.sub)
                                    }.buttonStyle(.plain)
                                    if r.author?.user_id == account.profile?.userID {
                                        Button("删除", role: .destructive) { delete(r) }.font(.system(size: 13)).foregroundStyle(.red)
                                    }
                                }
                            }
                            .padding(12).background(RoundedRectangle(cornerRadius: 14).fill(Color.card))
                        }
                    }
                    .padding(16)
                }
                HStack(spacing: 10) {
                    TextField("回复…", text: $text).padding(.horizontal, 12).frame(height: 40).background(RoundedRectangle(cornerRadius: 12).fill(Color.field))
                    Button { send() } label: {
                        Text("发送").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.ink)
                            .padding(.horizontal, 16).frame(height: 40).background(Capsule().fill(!text.isEmpty && !busy ? Color.lime : Color.lime.opacity(0.4)))
                    }.buttonStyle(.plain).disabled(text.isEmpty || busy)
                }.padding(12)
            }
            .background(Color.group)
            .navigationTitle("回复").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .task { await load() }
        }
    }
    func load() async {
        do { replies = try await account.cloudReplies(commentID: comment.comment_id).items; error = nil }
        catch { self.error = error.localizedDescription }
    }
    func send() {
        error = nil; busy = true
        Task {
            do {
                _ = try await account.postReply(commentID: comment.comment_id, content: text.trimmingCharacters(in: .whitespacesAndNewlines))
                text = ""; busy = false; await load()
            } catch { self.error = error.localizedDescription; busy = false }
        }
    }
    func toggle(_ r: CloudComment) {
        let next = r.liked != true
        if let i = replies.firstIndex(where: { $0.comment_id == r.comment_id }) { replies[i].liked = next }
        Task {
            do { let res = try await account.likeComment(commentID: r.comment_id, liked: next); if let i = replies.firstIndex(where: { $0.comment_id == r.comment_id }) { replies[i].like_count = res.like_count ?? replies[i].like_count } }
            catch { if let i = replies.firstIndex(where: { $0.comment_id == r.comment_id }) { replies[i].liked = !next }; self.error = error.localizedDescription }
        }
    }
    func delete(_ r: CloudComment) {
        Task { do { try await account.deleteComment(commentID: r.comment_id); await load() } catch { self.error = error.localizedDescription } }
    }
}
