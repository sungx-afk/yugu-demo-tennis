import AVFoundation
import SwiftUI
import YuguAIKit

struct VideoDetailView: View {
    @EnvironmentObject var lib: Library
    let id: UUID
    @Binding var path: [VRoute]
    @Environment(\.dismiss) var dismiss
    @State var playing: VideoItem?
    @State var clip: URL?
    @State var renaming = false
    @State var newName = ""
    @State var deleting = false
    @State var cutting: String?
    @State var live: VideoItem?
    @State var exporting: VideoItem?
    @State var pickMode = false
    @State var pendingMode: Int?
    var body: some View {
        ScrollView {
            if let v = lib.item(id) {
                VStack(alignment: .leading, spacing: 22) {
                    Button { if !v.file.isEmpty { playing = v } } label: {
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
                        row("play.rectangle.fill", .blue, "录制的视频", v.analyzed && !v.players.isEmpty ? "完整原视频 · 带球速和回合进度" : "完整原视频") { playing = v }
                        row("square.3.layers.3d", .pink, "AI 实时播放", {
                            switch OverlayTimeline.status(v, rightHanded: lib.rightHanded) {
                            case true?: return "已分析好，打开即播 · 球场、落点、垫 / 侧等图层随时开关"
                            case false?: return "持拍手或双打站位改了，这次边播边分析 · 可在右上角重新分析"
                            case nil: return "边播边分析，球场、落点、计分板、垫 / 侧等图层随时开关"
                            }
                        }()) { live = v }
                        row("square.and.arrow.down.on.square", .cyan, "导出带图层的视频", "选好图层，生成一段新视频存进相册") { exporting = v }
                        if let k = v.keptFile {
                            row("scissors", .orange, "有效部分合集 · 带球速", "去掉捡球和空档 · \(v.rallies.count) 个回合") { clip = Library.url(k) }
                        } else if v.analyzed && !v.rallies.isEmpty {
                            row("scissors", .orange, cutting == "kept" ? "正在合成…" : "合成有效部分", "去掉捡球和空档，合成一个完整视频") { cutKept(v) }
                        }
                        if v.rallies.contains(where: { $0.file != nil }) {
                            row("rectangle.split.2x1.fill", .purple, "回合片段 · 带球速", "每个回合单独一段 · \(v.rallies.filter { $0.file != nil }.count) 段") { path.append(.clips(v.id)) }
                        } else if v.analyzed && !v.rallies.isEmpty {
                            row("rectangle.split.2x1.fill", .purple, cutting == "rallies" ? "正在剪辑…" : "剪成回合片段", "每个有效回合一段") { cutRallies(v) }
                        }
                    }
                    if !(v.analyzed && v.players.isEmpty) {
                        section("AI", 0.12) {
                            MadeRow(id: v.id, kind: .reel, path: $path)
                            if v.doubles { row("figure.tennis", .gray, "AI 教练讲解", "目前只支持单打视频") {} .disabled(true).opacity(0.6) }
                            else {
                                ForEach(MadeKind.coachKinds, id: \.self) { k in MadeRow(id: v.id, kind: k, path: $path) }
                            }
                        }
                    }
                    section("数据", 0.16) {
                        if v.analyzed && !v.players.isEmpty {
                            row("chart.bar.fill", Color.okGreen, "统计", "每个人的击球、正反手、发球、成功率、球速、跑动") { path.append(.stats(v.id)) }
                            row("checklist", .orange, "核对击球人", v.shotsChecked == true ? "已核对过 · 可以继续改" : "逐拍查看、修改击球人") { path.append(.verify(v.id)) }
                            row("person.2.fill", .teal, "每位球员", (v.doubles ? "双打" : "单打") + " · \(v.players.count) 人 · 教练报告、改名") { path.append(.tag(v.id)) }
                        } else {
                            row("wand.and.stars", .indigo, "分析这个视频", "找出回合、每个人的击球和球速") { Analyzer.start(v.id, lib: lib) }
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
            guard let v0 = lib.item(id), let n = v0.overlayFile, v0.overlayMeta == nil else { return }
            guard let meta = await Task.detached(priority: .utility, operation: { OverlayTimeline.read(n)?.meta }).value, var v = lib.item(id) else { return }
            v.overlayMeta = meta; lib.upsert(v)
        }
        .navigationTitle("视频详情").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { newName = lib.item(id)?.title ?? ""; renaming = true } label: { Label("重命名", systemImage: "pencil") }
                    if let v = lib.item(id), !v.file.isEmpty {
                        Button { path.append(.reanalyze(v.id)) } label: { Label("重新分析", systemImage: "arrow.clockwise") }
                    }
                    if let v = lib.item(id), !v.file.isEmpty {
                        ShareLink(item: Library.url(v.file)) { Label("分享原视频", systemImage: "square.and.arrow.up") }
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
        .fullScreenCover(item: $playing) { v in LandscapePlayer(item: v) }
        .fullScreenCover(item: $live) { v in LivePlayView(item: v) }
        .sheet(item: $exporting) { v in LayerExportSheet(item: v).presentationDetents([.height(560)]) }
        .fullScreenCover(item: Binding(get: { clip.map { IdentURL(url: $0) } }, set: { clip = $0?.url })) { u in ClipPlayer(url: u.url, item: lib.item(id), segments: (lib.item(id)?.rallies ?? []).map { ($0.start, $0.end) }) }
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
    func row(_ icon: String, _ tint: Color, _ a: String, _ b: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 44, height: 44).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.14)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(a).font(.system(size: 17.5, weight: .semibold)).foregroundStyle(.primary)
                    Text(b).font(.system(size: 15)).foregroundStyle(Color.sub).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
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
    init(id: UUID, kind: MadeKind, path: Binding<[VRoute]>) { self.id = id; self.kind = kind; _path = path; job = MadeJob.job(kind, id) }
    var body: some View {
        let v = lib.item(id)
        let file = v.flatMap { MadeJob.file(kind, $0) }
        let name = kind.label
        let near = v.map { it in it.shots.filter { $0.nearHitter && $0.category == kind.cat }.count } ?? 0
        let n = kind.cat.flatMap { c in v?.coachUsable?[c] } ?? near
        let none = kind.isCoach && kind != .coach && file == nil && !job.active && n == 0 && (v?.analyzed ?? false)
        let cn = kind == .coachServe ? "发球" : kind == .coachFH ? "正手" : "反手"
        let sub: String = {
            if file != nil { return kind.isCoach ? "竖屏 · 近端球员慢动作纠正 · 男声讲解" : "精彩的球和回合 · 配乐" }
            if none { return near == 0 ? "这段视频里没有近端球员的\(cn)" : "近端球员的\(cn)都没拍完整，讲不了" }
            if let f = job.failed { return f }
            if job.active { return job.stage + " \(Int(job.progress * 100))%" }
            switch kind {
            case .coachServe: return (n > 0 ? "可讲解 \(n) 个发球 · " : "") + "球速 · 落点 · 发球后回位 · 动力链"
            case .coachFH, .coachBH: return (n > 0 ? "可讲解 \(n) 拍 · " : "") + "垫步 · 侧身 · 击球点 · 动力链 · 收拍跟上"
            case .coach: return "AI 挑出近端球员最清楚的几拍，慢动作讲解哪里要改"
            case .reel: return "AI 挑出最快的球和最长的回合，剪成一段带音乐的视频"
            }
        }()
        Button { path.append(kind == .reel ? .reel(id) : kind == .coach ? .coach(id) : .made(id, kind)) } label: {
            HStack(spacing: 14) {
                ZStack {
                    if let f = file { Thumb(file: f.lastPathComponent) } else { LinearGradient(colors: [Color.okGreen.opacity(0.55), Color.okGreen.opacity(0.15)], startPoint: .top, endPoint: .bottom) }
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
