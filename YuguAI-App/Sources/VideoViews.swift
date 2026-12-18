import Combine
import AVFoundation
import AVKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import YuguAIKit

struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { r in
            let name = "upload_\(Int(Date().timeIntervalSince1970))_\(Int.random(in: 100...999)).\(r.file.pathExtension.isEmpty ? "mov" : r.file.pathExtension)"
            let dst = Library.url(name)
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.copyItem(at: r.file, to: dst)
            return PickedMovie(url: dst)
        }
    }
}

enum VRoute: Hashable { case detail(UUID), reanalyze(UUID), tag(UUID), clips(UUID), stats(UUID), coach(UUID), reel(UUID), verify(UUID), player(UUID, Int), made(UUID, MadeKind) }

struct VideosTab: View {
    @EnvironmentObject var lib: Library
    @State var seg = 0
    @State var adding = false
    @State var path: [VRoute] = []
    @State var playing: VideoItem?
    @State var confirmDelete: VideoItem?
    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("", selection: $seg) { Text("我的").tag(0); Text("社区").tag(1) }.pickerStyle(.segmented)
                    if seg == 1 {
                        VStack(spacing: 10) {
                            Image(systemName: "person.3").font(.system(size: 34)).foregroundStyle(Color.sub)
                            Text("还没有内容").font(.headline)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 80)
                    } else if lib.items.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "video.badge.plus").font(.system(size: 34)).foregroundStyle(Color.sub)
                            Text("还没有视频").font(.headline)
                            Text("点右上角 + 录制或上传一段网球视频").font(.subheadline).foregroundStyle(Color.sub)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 80)
                    } else {
                        let wk = Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
                        let groups = [("本周", lib.items.filter { $0.date >= wk }), ("更早", lib.items.filter { $0.date < wk })].filter { !$0.1.isEmpty }
                        ForEach(groups, id: \.0) { g in
                            Text(g.0).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(Color.sub).padding(.leading, 4).padding(.top, 4)
                            ForEach(Array(g.1.enumerated()), id: \.element.id) { k, v in card(v).appear(Double(k) * 0.06) }
                        }
                    }
                }
                .padding(16)
            }
            .contentMargins(.bottom, 100, for: .scrollContent)
            .background(Color.group)
            .navigationTitle("视频")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus").font(.system(size: 17, weight: .semibold)) } } }
            .sheet(isPresented: $adding) { AddVideoSheet { id in adding = false; Analyzer.start(id, lib: lib); path.append(.detail(id)) }.presentationDetents([.height(380)]) }
            .navigationDestination(for: VRoute.self) { r in
                switch r {
                case .detail(let id): VideoDetailView(id: id, path: $path)
                case .reanalyze(let id): UploadOptionsView(id: id, path: $path)
                case .tag(let id): PlayersView(id: id, path: $path)
                case .player(let id, let pid): PlayerReportView(id: id, pid: pid)
                case .clips(let id): ClipsView(id: id)
                case .stats(let id): StatsView(id: id)
                case .coach(let id): MadeVideoView(id: id, kind: .coach)
                case .reel(let id): MadeVideoView(id: id, kind: .reel)
                case .made(let id, let k): MadeVideoView(id: id, kind: k)
                case .verify(let id): VerifyView(id: id)
                }
            }
            .fullScreenCover(item: $playing) { v in LandscapePlayer(item: v) }
            .confirmationDialog("删除这个视频？", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible, presenting: confirmDelete) { v in
                Button("删除", role: .destructive) { withAnimation { lib.remove(v) } }
            } message: { _ in Text("视频、片段、高光时刻和 AI 讲解都会从 App 里删除，相册里的不受影响。") }
            .onChange(of: lib.openVideo) { _, id in
                guard let id else { return }
                lib.openVideo = nil
                Analyzer.start(id, lib: lib)
                path = [.detail(id)]
            }
        }
    }
    func card(_ v: VideoItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if v.file.isEmpty {
                    ZStack { Color.statDark; Image(systemName: "figure.tennis").font(.system(size: 40, weight: .semibold)).foregroundStyle(Color.lime.opacity(0.8)) }.frame(height: 190)
                } else { Thumb(file: v.keptFile ?? v.file).frame(height: 190).clipped() }
                HStack {
                    Text(timeText(v.duration)).font(.system(size: 15.5, weight: .semibold).monospacedDigit()).foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 6).glass(14, dark: true)
                    Spacer()
                    if v.analyzed {
                        HStack(spacing: 8) {
                            NavigationLink(value: VRoute.clips(v.id)) { pill("rectangle.split.2x1", "片段") }
                            NavigationLink(value: VRoute.stats(v.id)) { pill("chart.bar.fill", "统计") }
                        }
                    }
                }
                .padding(12)
                Image(systemName: "play.fill").font(.system(size: 22)).foregroundStyle(.white).frame(width: 52, height: 52).background(Circle().fill(.black.opacity(0.4)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 190)
            .contentShape(Rectangle())
            .onTapGesture { path.append(.detail(v.id)) }
            VStack(alignment: .leading, spacing: 4) {
                Text(v.title).font(.system(size: 17, weight: .bold))
                Text(meta(v)).font(.system(size: 15)).foregroundStyle(Color.sub)
                HStack(spacing: 14) {
                    if v.reelFile != nil { Label("高光时刻", systemImage: "sparkles") }
                    if v.coachFile != nil || !(v.coachFiles ?? [:]).isEmpty { Label("AI 教练讲解", systemImage: "figure.tennis") }
                }
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.okGreen).padding(.top, 2)
                AnalysisBadge(id: v.id).padding(.top, 2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { path.append(.detail(v.id)) }
        }
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.card))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contextMenu {
            Button { path.append(.detail(v.id)) } label: { Label("打开", systemImage: "arrow.up.right") }
            Button(role: .destructive) { confirmDelete = v } label: { Label("删除", systemImage: "trash") }
        }
    }
    func meta(_ v: VideoItem) -> String {
        let d = v.date.formatted(date: .abbreviated, time: .omitted)
        guard v.analyzed else { return d + (v.shots.isEmpty ? "" : " · 训练 \(v.shots.count) 次击球") }
        return "\(d) · \(v.rallies.count) 个回合 · \(v.shots.count) 次击球"
    }
    func pill(_ icon: String, _ t: String) -> some View {
        HStack(spacing: 5) { Image(systemName: icon); Text(t) }.font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 8).glass(18, dark: true)
    }
}

struct Thumb: View {
    let file: String
    @State var img: UIImage?
    var body: some View {
        Color(white: 0.15)
            .overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } }
            .clipped()
            .task(id: file) {
                let g = AVAssetImageGenerator(asset: AVURLAsset(url: Library.url(file)))
                g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 800, height: 800)
                if let cg = try? await g.image(at: CMTime(seconds: 2, preferredTimescale: 600)).image { img = UIImage(cgImage: cg) }
            }
    }
}

struct AddVideoSheet: View {
    @EnvironmentObject var lib: Library
    var live: (() -> Void)? = nil
    let added: (UUID) -> Void
    @State var pick: PhotosPickerItem?
    @State var recording = false
    @State var loading = false
    @State var stage = ""
    @State var frac = 0.0
    @State var failed: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(live == nil ? "添加视频" : "开始训练").font(.system(size: 17, weight: .bold)).frame(maxWidth: .infinity).padding(.top, 22)
            if let live {
                Button(action: live) {
                    HStack(spacing: 14) {
                        Image(systemName: "waveform").font(.system(size: 20, weight: .bold)).foregroundStyle(Color.ink).frame(width: 48, height: 48).background(Circle().fill(Color.lime))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("实时步伐训练").font(.system(size: 17, weight: .bold)).foregroundStyle(.primary)
                            Text("AI 实时看对手，耳机里提示 垫 / 侧，可以同时录像").font(.system(size: 15)).foregroundStyle(Color.sub).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(16).background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.group))
                }
                .buttonStyle(.plain)
                Text("或者添加一段视频来分析").font(.system(size: 15)).foregroundStyle(Color.sub).padding(.leading, 4)
            }
            HStack(spacing: 12) {
                Button { recording = true } label: { tile("video.fill", .okGreen, "只录像", "不做实时提示，录下整场，之后再让 AI 分析") }
                PhotosPicker(selection: $pick, matching: .videos) { tile("arrow.up", .blue, "上传已有视频", "从相册选一段网球视频") }
            }
            if loading {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(stage).foregroundStyle(Color.sub)
                        Spacer()
                        Text("\(Int((frac * 100).rounded()))%").font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundStyle(Color.sub)
                    }
                    ProgressView(value: frac).tint(.blue)
                }
                .font(.system(size: 15))
            } else if let failed {
                Text(failed).font(.system(size: 15)).foregroundStyle(.red)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .interactiveDismissDisabled(loading)
        .onChange(of: pick) { _, p in
            guard let p else { return }
            loading = true; frac = 0; failed = nil; stage = "正在从相册读取视频…"
            pick = nil
            Task {
                let bg = UIApplication.shared.beginBackgroundTask(withName: "import")
                defer { UIApplication.shared.endBackgroundTask(bg) }
                let m = await Self.load(p, { f in frac = max(frac, f) })
                let tracks = m == nil ? [] : ((try? await AVURLAsset(url: m!.url).loadTracks(withMediaType: .video)) ?? [])
                if let m, tracks.isEmpty {
                    try? FileManager.default.removeItem(at: m.url)
                    loading = false; failed = "这个视频读不出画面，换一段试试（相机录的视频最稳）"
                    return
                }
                if let m {
                    frac = 1
                    var v = VideoItem(title: "", file: m.url.lastPathComponent)
                    v.needsPrep = true
                    if let d = await videoDate(m.url) { v.date = d }
                    if let d = try? await AVURLAsset(url: m.url).load(.duration) { v.duration = CMTimeGetSeconds(d) }
                    v.title = autoTitle(v.date, "上传")
                    lib.upsert(v); loading = false; added(v.id)
                } else { loading = false; failed = "没能从相册读出这段视频，请再选一次（iCloud 里的视频要先下载到手机）" }
            }
        }
        .fullScreenCover(isPresented: $recording) { RecordView { id in recording = false; if let id { added(id) } } }
    }
    static func load(_ p: PhotosPickerItem, _ report: @escaping @MainActor (Double) -> Void) async -> PickedMovie? {
        await withCheckedContinuation { c in
            var obs: NSKeyValueObservation?
            let pr = p.loadTransferable(type: PickedMovie.self) { r in
                obs?.invalidate()
                c.resume(returning: try? r.get())
            }
            obs = pr.observe(\.fractionCompleted, options: [.initial, .new]) { pr, _ in
                let f = pr.fractionCompleted
                Task { @MainActor in report(f) }
            }
        }
    }
    func tile(_ icon: String, _ c: Color, _ a: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon).font(.system(size: 20, weight: .bold)).foregroundStyle(.white).frame(width: 48, height: 48).background(Circle().fill(c))
            Text(a).font(.system(size: 17, weight: .bold)).foregroundStyle(.primary)
            Text(d).font(.system(size: 15)).foregroundStyle(Color.sub).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(16).frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.group))
    }
}

struct RecordView: View {
    @EnvironmentObject var lib: Library
    let done: (UUID?) -> Void
    @State var cam = CameraSource()
    @State var started = Date()
    @State var tick = 0.0
    @State var stopping = false
    @State var begun = false
    let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: cam.session).ignoresSafeArea()
            if begun {
                VStack {
                    HStack {
                        HStack(spacing: 6) { Circle().fill(.red).frame(width: 10, height: 10); Text(timeText(tick)).monospacedDigit() }
                            .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).glass(18, dark: true)
                        Spacer()
                    }
                    Spacer()
                    Button { stop() } label: {
                        RoundedRectangle(cornerRadius: 8).fill(.red).frame(width: 30, height: 30).frame(width: 74, height: 74).overlay(Circle().stroke(.white, lineWidth: 4))
                    }
                }
                .padding(24)
            } else {
                StartGate(cam: cam) { guard !stopping else { return }; cam.record = true; started = Date(); tick = 0; begun = true }
                VStack {
                    HStack { ChromeButton(icon: "xmark") { stop() }; Spacer() }
                    Spacer()
                }
                .padding(24)
            }
        }
        .onAppear { setLandscape(true); cam.record = false; cam.start(); Awake.hold() }
        .onDisappear { Awake.release() }
        .onReceive(timer) { _ in if begun { tick = Date().timeIntervalSince(started) } }
        .statusBarHidden()
    }
    func stop() {
        guard !stopping else { return }
        stopping = true
        Task {
            let u = await cam.stop()
            setLandscape(false)
            guard begun, let u else { done(nil); return }
            let name = "rec_\(Int(Date().timeIntervalSince1970)).mp4"
            try? FileManager.default.moveItem(at: u, to: Library.url(name))
            var v = VideoItem(title: autoTitle(Date(), "录制"), file: name)
            v.duration = (try? await AVURLAsset(url: Library.url(name)).load(.duration)).map { CMTimeGetSeconds($0) } ?? tick
            lib.upsert(v)
            done(v.id)
        }
    }
}

struct UploadOptionsView: View {
    @EnvironmentObject var lib: Library
    let id: UUID
    @Binding var path: [VRoute]
    @State var keep = true
    @State var cut = true
    @State var mode = 0
    @State var portrait = false
    @State var confirmReset = false
    var title = "重新分析"
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let v = lib.item(id) {
                    Thumb(file: v.file).frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                Text("AI 会去掉捡球、休息等空档，只留下真实击球的回合。").font(.system(size: 15.5)).foregroundStyle(Color.sub)
                if portrait {
                    Label("建议横拍，从底线后方拍到整片球场。", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.orange)
                        .padding(12).background(RoundedRectangle(cornerRadius: 14).fill(Color.orange.opacity(0.12)))
                }
                VStack(spacing: 0) {
                    row("text.alignleft", .okGreen, "保留有效部分", "合成一个完整视频", $keep)
                    Divider().padding(.leading, 62)
                    row("scissors", .orange, "剪成回合片段", "每个有效回合一段", $cut)
                    Divider().padding(.leading, 62)
                    HStack(spacing: 14) {
                        Image(systemName: "person.2.fill").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 9).fill(.blue))
                        Text("单打 / 双打").font(.system(size: 17.5, weight: .semibold))
                        Spacer()
                        Picker("", selection: $mode) { Text("自动").tag(0); Text("单打").tag(1); Text("双打").tag(2) }.pickerStyle(.segmented).frame(width: 180)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                }
                .background(RoundedRectangle(cornerRadius: 20).fill(Color.card))
                Button {
                    guard let v = lib.item(id) else { return }
                    if v.shotsChecked == true { confirmReset = true } else { go() }
                } label: {
                    Text("开始分析").font(.system(size: 17, weight: .bold)).foregroundStyle(Color(.systemBackground)).frame(maxWidth: .infinity).frame(height: 56).background(Capsule().fill(Color.primary))
                }
            }
            .padding(16)
        }
        .contentMargins(.bottom, 100, for: .scrollContent)
        .background(Color.group)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .task {
            if let v = lib.item(id) { mode = v.playMode ?? 0; keep = v.keepValid; cut = v.cutRallies }
            guard let v = lib.item(id), let t = try? await AVURLAsset(url: Library.url(v.file)).loadTracks(withMediaType: .video).first,
                  let n = try? await t.load(.naturalSize), let tf = try? await t.load(.preferredTransform) else { return }
            let r = CGRect(origin: .zero, size: n).applying(tf)
            portrait = abs(r.height) > abs(r.width)
        }
        .toolbar(.hidden, for: .tabBar)
        .confirmationDialog("重新分析会重新识别每一拍", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("继续重新分析", role: .destructive) { go() }
            Button("取消", role: .cancel) {}
        } message: { Text("核对过的击球人会重置；球员名字会按外貌重新对上（认不准的会给新名字）。") }
    }
    func go() {
        guard var v = lib.item(id) else { return }
        v.keepValid = keep; v.cutRallies = cut; v.playMode = mode
        lib.upsert(v)
        Analyzer.restart(id, lib: lib)
        path.removeLast()
    }
    func row(_ icon: String, _ c: Color, _ a: String, _ d: String, _ b: Binding<Bool>) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 9).fill(c))
            VStack(alignment: .leading, spacing: 2) { Text(a).font(.system(size: 17.5, weight: .semibold)); Text(d).font(.system(size: 15)).foregroundStyle(Color.sub) }
            Spacer()
            Toggle("", isOn: b).labelsHidden().tint(Color.okGreen)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

struct StatsView: View {
    @EnvironmentObject var lib: Library
    let id: UUID
    @State var sel = 0
    var body: some View {
        ScrollView {
            if let v = lib.item(id) {
                VStack(alignment: .leading, spacing: 14) {
                    if v.players.count > 1 {
                        Picker("", selection: $sel) { ForEach(v.players.indices, id: \.self) { k in Text(v.players[k].name).tag(k) } }.pickerStyle(.segmented)
                    }
                    if v.players.indices.contains(sel) {
                        let p = v.players[sel]
                        HStack(spacing: 12) {
                            tile("击球次数", "\(p.stats.hits)", "", dark: true)
                            tile("总计运动距离", p.stats.distanceM < 1000 ? "\(Int(p.stats.distanceM.rounded()))" : String(format: "%.1f", p.stats.distanceM / 1000), p.stats.distanceM < 1000 ? "米" : "公里", dark: false)
                        }
                        Text("击球").font(.system(size: 20, weight: .heavy)).padding(.top, 4)
                        shot("正手", p.stats.forehand, v.unit).appear(0.1)
                        shot("反手", p.stats.backhand, v.unit).appear(0.18)
                        shot("发球", p.stats.serve, v.unit).appear(0.26)
                        Text("成功率 = 落在界内的球 / 能判断落点的球。球速只在能看到整片球场时给出。").font(.system(size: 14.5)).foregroundStyle(Color.sub)
                        NavigationLink(value: VRoute.verify(id)) {
                            HStack(spacing: 10) {
                                Image(systemName: "checklist").font(.system(size: 17, weight: .semibold)).foregroundStyle(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(v.shotsChecked == true ? "已核对击球人" : "击球算错人了？").font(.system(size: 16.5, weight: .semibold)).foregroundStyle(.primary)
                                    Text("逐拍查看、修改击球人").font(.system(size: 14.5)).foregroundStyle(Color.sub)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                            .padding(14).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.card))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("这个视频没有找到球员。").foregroundStyle(Color.sub)
                    }
                }
                .padding(16)
            }
        }
        .contentMargins(.bottom, 100, for: .scrollContent)
        .background(Color.group)
        .navigationTitle(lib.item(id)?.title ?? "统计").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
    func tile(_ a: String, _ v: String, _ u: String, dark: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(a).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(dark ? .white.opacity(0.6) : Color.sub)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                CountUp(text: v).font(.system(size: 44, weight: .heavy).monospacedDigit()).foregroundStyle(dark ? Color.lime : Color.primary)
                Text(u).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.sub)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(dark ? Color.statDark : Color.card))
    }
    func shot(_ name: String, _ g: ShotGroup, _ unit: String) -> some View {
        let u = unitName()
        return HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.okGreen.opacity(0.18), lineWidth: 9)
                RingFill(target: Double(g.successPct ?? 0) / 100)
                Text(g.successPct.map { "\($0)%" } ?? "—").font(.system(size: 17, weight: .bold).monospacedDigit())
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(name).font(.system(size: 18, weight: .bold))
                    Text("\(g.count) 次").font(.system(size: 15.5)).foregroundStyle(Color.sub)
                    Spacer()
                    Text("成功率").font(.system(size: 14.5)).foregroundStyle(Color.sub)
                }
                Divider()
                HStack {
                    stat("平均球速", speedShown(g.avgSpeed, from: unit), u)
                    Spacer()
                    stat("最高球速", speedShown(g.topSpeed, from: unit), u)
                }
            }
        }
        .padding(16).background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
    }
    func stat(_ a: String, _ v: Int?, _ u: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(a).font(.system(size: 14.5)).foregroundStyle(Color.sub)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(v.map(String.init) ?? "—").font(.system(size: 24, weight: .bold).monospacedDigit())
                Text(u).font(.system(size: 13.5)).foregroundStyle(Color.sub)
            }
        }
    }
}

struct ClipsView: View {
    @EnvironmentObject var lib: Library
    let id: UUID
    @State var playing: URL?
    @State var segs: [(Double, Double)] = []
    var body: some View {
        ScrollView {
            if let v = lib.item(id) {
                VStack(alignment: .leading, spacing: 12) {
                    if let k = v.keptFile {
                        Button { playing = Library.url(k); segs = v.rallies.map { ($0.start, $0.end) } } label: { row("有效部分合集", "\(v.rallies.count) 个回合", k) }.buttonStyle(.plain)
                            .contextMenu { clipMenu(Library.url(k)) }
                    }
                    ForEach(Array(v.rallies.enumerated()), id: \.element.id) { k, r in
                        if let f = r.file {
                            Button { playing = Library.url(f); segs = [(r.start, r.end)] } label: { row("回合 \(k + 1)", "\(r.shots) 拍 · \(timeText(r.end - r.start))", f) }.buttonStyle(.plain).appear(Double(k) * 0.05)
                                .contextMenu { clipMenu(Library.url(f)) }
                        }
                    }
                    if v.keptFile == nil && v.rallies.allSatisfy({ $0.file == nil }) { Text("这个视频没有剪出片段。").foregroundStyle(Color.sub) }
                }
                .padding(16)
            }
        }
        .contentMargins(.bottom, 100, for: .scrollContent)
        .background(Color.group)
        .navigationTitle("片段").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .fullScreenCover(item: Binding(get: { playing.map { IdentURL(url: $0) } }, set: { playing = $0?.url })) { u in
            ClipPlayer(url: u.url, item: lib.item(id), segments: segs)
        }
    }
    @ViewBuilder func clipMenu(_ u: URL) -> some View {
        Button { Task { _ = await LayerRender.saveToPhotos(u) } } label: { Label("保存到相册", systemImage: "arrow.down.to.line") }
        ShareLink(item: u) { Label("分享", systemImage: "square.and.arrow.up") }
    }
    func row(_ a: String, _ b: String, _ f: String) -> some View {
        HStack(spacing: 12) {
            Thumb(file: f).frame(width: 120, height: 68).clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) { Text(a).font(.system(size: 17.5, weight: .semibold)).foregroundStyle(.primary); Text(b).font(.system(size: 15)).foregroundStyle(Color.sub) }
            Spacer()
            Image(systemName: "play.circle.fill").font(.system(size: 26)).foregroundStyle(Color.okGreen)
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 18).fill(Color.card))
    }
}

struct IdentURL: Identifiable { let url: URL; var id: String { url.path } }

struct AVPlayerViewControllerRep: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> AVPlayerViewController { let c = AVPlayerViewController(); c.player = AVPlayer(url: url); c.player?.play(); return c }
    func updateUIViewController(_ c: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ c: AVPlayerViewController, coordinator: ()) { c.player?.pause(); c.player = nil }
}

struct LandscapePlayer: View {
    let item: VideoItem
    @Environment(\.dismiss) var dismiss
    @State var player: AVPlayer
    @StateObject var c: PlaybackControl
    @State var now = 0.0
    @State var exporting: Double?
    @State var exportMsg: String?
    @State var exported: URL?
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    init(item: VideoItem) {
        self.item = item
        let p = AVPlayer(url: Library.url(item.file))
        _player = State(initialValue: p)
        _c = StateObject(wrappedValue: PlaybackControl(player: p, duration: item.duration))
    }
    var current: ShotRecord? { shotOnScreen(item.shots, at: now) }
    var rallyIndex: Int? { item.rallies.firstIndex { now >= $0.start && now <= $0.end } }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerLayerView(player: player).ignoresSafeArea()
            GestureSurface(onTap: { c.tap() }, onDoubleTap: { c.doubleTap($0) }, onDrag: { c.drag($0) }, onHold: { c.hold($0) }).ignoresSafeArea()
            PlaybackHUD(c: c) { t in item.rallies.firstIndex { t >= $0.start && t <= $0.end }.map { "回合 \($0 + 1)" } }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if c.controls {
                        Button { player.pause(); setLandscape(false); dismiss() } label: { Image(systemName: "chevron.left").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 40, height: 40).glass(20, dark: true) }
                            .transition(.opacity)
                    }
                    Spacer()
                    if let p = exporting {
                        Text("导出中 \(Int(p * 100))%").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8).glass(18, dark: true)
                    }
                }
                Spacer()
                HStack { Spacer(); if let s = current { SpeedCard(shot: s, unit: item.unit).transition(.opacity) } }
                if let m = exportMsg {
                    HStack(spacing: 10) {
                        Text(m).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        if let u = exported, FileManager.default.fileExists(atPath: u.path) {
                            ShareLink(item: u) { Label("分享", systemImage: "square.and.arrow.up").font(.system(size: 15.5, weight: .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(Color.lime)) }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10).glass(20, dark: true)
                }
                if c.controls {
                    ThinBar(c: c, now: now, marks: item.rallies.map { ($0.start, $0.end) }) { menu }
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .onAppear { preferLandscape(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { preferLandscape() }; player.play(); c.scheduleHide() }
        .onDisappear { player.pause() }
        .onReceive(timer) { _ in now = c.now }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }
    var menu: some View {
        Menu {
            if !item.rallies.isEmpty {
                Section(rallyIndex.map { "回合 \($0 + 1) / \(item.rallies.count)" } ?? "\(item.rallies.count) 个回合") {
                    Button { jump(-1) } label: { Label("上一个回合", systemImage: "backward.fill") }
                    Button { jump(1) } label: { Label("下一个回合", systemImage: "forward.fill") }
                }
            }
            if item.analyzed {
                Button { export() } label: { Label("导出带球速视频", systemImage: "square.and.arrow.down") }.disabled(exporting != nil)
            }
        } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).foregroundStyle(.white).frame(width: 30, height: 26) }
    }
    func export() {
        exporting = 0; exportMsg = nil
        Task {
            do {
                _ = try await SpeedExport.run(item) { p in Task { @MainActor in if exporting != nil { exporting = p } } }
                exportMsg = "已保存到相册"; exported = Library.url("\(item.id.uuidString)_speed.mp4")
            } catch { exportMsg = error.localizedDescription }
            exporting = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { exportMsg = nil }
        }
    }
    func jump(_ dir: Int) {
        guard !item.rallies.isEmpty else { return }
        let k: Int
        if let cur = rallyIndex { k = max(0, min(item.rallies.count - 1, cur + dir)) }
        else { k = dir > 0 ? (item.rallies.firstIndex { $0.start > now } ?? item.rallies.count - 1) : (item.rallies.lastIndex { $0.end < now } ?? 0) }
        c.seek(item.rallies[k].start)
        c.showControls()
    }
}


struct RingFill: View {
    let target: Double
    @State private var v = 0.0
    var body: some View {
        Circle().trim(from: 0, to: v).stroke(Color.okGreen, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90))
            .onAppear { withAnimation(.easeOut(duration: 0.9).delay(0.15)) { v = target } }
            .onChange(of: target) { _, t in withAnimation(.easeOut(duration: 0.6)) { v = t } }
    }
}

struct CountUp: View {
    let text: String
    @State private var shown = "0"
    var body: some View {
        Text(shown).contentTransition(.numericText())
            .onAppear {
                guard let n = Double(text) else { shown = text; return }
                let steps = 12
                for k in 1...steps {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(k)) {
                        withAnimation(.easeOut(duration: 0.08)) { shown = k == steps ? text : (text.contains(".") ? String(format: "%.1f", n * Double(k) / Double(steps)) : "\(Int(n * Double(k) / Double(steps)))") }
                    }
                }
            }
            .onChange(of: text) { _, t in withAnimation { shown = t } }
    }
}

struct FullPlayer: View {
    let url: URL
    @Environment(\.dismiss) var dismiss
    @State var saved: String?
    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            AVPlayerViewControllerRep(url: url).ignoresSafeArea()
            HStack(spacing: 10) {
                Button { setLandscape(false); dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 44, height: 44).glass(22, dark: true)
                }
                Spacer()
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 44, height: 44).glass(22, dark: true)
                }
                Button { Task { saved = await LayerRender.saveToPhotos(url) ? "已保存到相册" : "保存失败" } } label: {
                    HStack(spacing: 6) { Image(systemName: saved == "已保存到相册" ? "checkmark" : "arrow.down.to.line"); Text(saved ?? "保存到相册") }
                        .font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 44).glass(22, dark: true)
                }
            }
            .padding(.horizontal, 16).padding(.top, 8)
        }
        .onAppear { preferLandscape(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { preferLandscape() } }
    }
}


func cropBars(_ url: URL, progress: @escaping @MainActor (Double) -> Void = { _ in }) async {
    let asset = AVURLAsset(url: url)
    guard let t = try? await asset.loadTracks(withMediaType: .video).first, let dur = try? await asset.load(.duration), dur.seconds > 1,
          let size = try? await t.load(.naturalSize), let tf = try? await t.load(.preferredTransform), tf.isIdentity else { return }
    let g = AVAssetImageGenerator(asset: asset)
    g.maximumSize = CGSize(width: 480, height: 480)
    g.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
    g.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
    var ref: [Int] = [], bad: [Int] = [], tot: [Int] = [], W = 0, H = 0
    for k in 0..<10 {
        guard let cg = try? await g.image(at: CMTime(seconds: dur.seconds * (Double(k) + 0.5) / 10, preferredTimescale: 600)).image else { continue }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { continue }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        if W == 0 {
            W = w; H = h; bad = [Int](repeating: 0, count: w + h); tot = bad
            ref = (0..<w).map { x in (0..<h).map { Int(px[$0 * w + x]) }.sorted()[h / 2] } + (0..<h).map { y in (0..<w).map { Int(px[y * w + $0]) }.sorted()[w / 2] }
        }
        guard w == W, h == H else { continue }
        for y in 0..<h { for x in 0..<w {
            let v = Int(px[y * w + x])
            tot[x] += 1; tot[w + y] += 1
            if abs(v - ref[x]) > 12 { bad[x] += 1 }
            if abs(v - ref[w + y]) > 12 { bad[w + y] += 1 }
        } }
    }
    guard W > 0 else { return }
    func flat(_ i: Int) -> Bool { tot[i] > 0 && ref[i] < 70 && bad[i] * 100 <= tot[i] * 15 }
    var x0 = 0, x1 = W, y0 = 0, y1 = H
    while x0 < W / 3, flat(x0) { x0 += 1 }
    while x1 > W * 2 / 3, flat(x1 - 1) { x1 -= 1 }
    while y0 < H / 3, flat(W + y0) { y0 += 1 }
    while y1 > H * 2 / 3, flat(W + y1 - 1) { y1 -= 1 }
    let fx = Double(x0 + W - x1) / Double(W), fy = Double(y0 + H - y1) / Double(H)
    guard fx >= 0.03 || fy >= 0.03 else { return }
    let sx = size.width / CGFloat(W), sy = size.height / CGFloat(H)
    let r = CGRect(x: (CGFloat(x0) * sx).rounded(.up), y: (CGFloat(y0) * sy).rounded(.up), width: (CGFloat(x1 - x0) * sx).rounded(.down), height: (CGFloat(y1 - y0) * sy).rounded(.down))
    let rect = CGRect(x: r.minX, y: r.minY, width: CGFloat(Int(r.width) / 2 * 2), height: CGFloat(Int(r.height) / 2 * 2))
    let fd = await steadyFrame(t)
    let comp = AVMutableComposition(), range = CMTimeRange(start: .zero, duration: dur)
    guard let ct = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid), (try? ct.insertTimeRange(range, of: t, at: .zero)) != nil else { return }
    for at in (try? await asset.loadTracks(withMediaType: .audio)) ?? [] {
        if let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) { try? ca.insertTimeRange(range, of: at, at: .zero) }
    }
    let m = AVMutableVideoComposition()
    m.renderSize = rect.size
    m.frameDuration = fd
    let ins = AVMutableVideoCompositionInstruction(); ins.timeRange = range
    let li = AVMutableVideoCompositionLayerInstruction(assetTrack: ct); li.setTransform(CGAffineTransform(translationX: -rect.minX, y: -rect.minY), at: .zero)
    ins.layerInstructions = [li]; m.instructions = [ins]
    guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else { return }
    let tmp = url.deletingLastPathComponent().appendingPathComponent("crop_\(url.lastPathComponent).mp4")
    try? FileManager.default.removeItem(at: tmp)
    ex.videoComposition = m
    do {
        try await exportShowing(ex, to: tmp, progress)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
    } catch { try? FileManager.default.removeItem(at: tmp) }
}

func steadyFrame(_ t: AVAssetTrack) async -> CMTime {
    let nf = Double((try? await t.load(.nominalFrameRate)) ?? 0)
    guard nf >= 1, nf <= 480 else { return CMTime(value: 1, timescale: 30) }
    return CMTime(value: 1000, timescale: CMTimeScale((nf * 1000).rounded()))
}

func exportShowing(_ ex: AVAssetExportSession, to url: URL, _ progress: @escaping @MainActor (Double) -> Void) async throws {
    let watch = Task {
        for await st in ex.states(updateInterval: 0.25) {
            if case .exporting(let p) = st { let f = p.fractionCompleted; await progress(f) }
        }
    }
    defer { watch.cancel() }
    try await ex.export(to: url, as: .mp4)
}

func uprightCopy(_ url: URL, progress: @escaping @MainActor (Double) -> Void = { _ in }) async {
    let asset = AVURLAsset(url: url)
    guard let t = try? await asset.loadTracks(withMediaType: .video).first, let tf = try? await t.load(.preferredTransform) else { return }
    var src: AVAsset = asset
    var vc: AVVideoComposition?
    if tf.isIdentity {
        guard let engine = try? await Engine(modelsDir: EnginePaths.models) else { return }
        let a = await Upright.detect(asset: asset, track: t, engine: engine)
        guard a != 0, let size = try? await t.load(.naturalSize), let dur = try? await asset.load(.duration) else { return }
        let fd = await steadyFrame(t)
        let comp = AVMutableComposition(), range = CMTimeRange(start: .zero, duration: dur)
        guard let ct = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid), (try? ct.insertTimeRange(range, of: t, at: .zero)) != nil else { return }
        for at in (try? await asset.loadTracks(withMediaType: .audio)) ?? [] {
            if let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) { try? ca.insertTimeRange(range, of: at, at: .zero) }
        }
        let w = size.width, h = size.height
        let rot = a == 90 ? CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: h, ty: 0) : a == 180 ? CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: w, ty: h) : CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: w)
        let m = AVMutableVideoComposition()
        m.renderSize = a == 180 ? size : CGSize(width: h, height: w)
        m.frameDuration = fd
        let ins = AVMutableVideoCompositionInstruction(); ins.timeRange = range
        let li = AVMutableVideoCompositionLayerInstruction(assetTrack: ct); li.setTransform(rot, at: .zero)
        ins.layerInstructions = [li]; m.instructions = [ins]
        src = comp; vc = m
    } else {
        let m = try? await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
        m?.frameDuration = await steadyFrame(t)
        vc = m
    }
    guard let vc, let ex = AVAssetExportSession(asset: src, presetName: AVAssetExportPresetHighestQuality) else { return }
    let tmp = url.deletingLastPathComponent().appendingPathComponent("upright_\(url.lastPathComponent).mp4")
    try? FileManager.default.removeItem(at: tmp)
    ex.videoComposition = vc
    do {
        try await exportShowing(ex, to: tmp, progress)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
    } catch { try? FileManager.default.removeItem(at: tmp) }
}
