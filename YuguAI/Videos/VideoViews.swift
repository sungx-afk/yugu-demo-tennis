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

enum VRoute: Hashable { case detail(UUID), reanalyze(UUID), tag(UUID), clips(UUID), stats(UUID), coach(UUID), reel(UUID), verify(UUID) }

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
                case .tag(let id): TagPlayersView(id: id, path: $path)
                case .clips(let id): ClipsView(id: id)
                case .stats(let id): StatsView(id: id)
                case .coach(let id): MadeVideoView(id: id, kind: .coach)
                case .reel(let id): MadeVideoView(id: id, kind: .reel)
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
                Thumb(file: v.keptFile ?? v.file).frame(height: 190).clipped()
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
                    if v.coachFile != nil { Label("AI 教练讲解", systemImage: "figure.tennis") }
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
        ZStack { Color(white: 0.15); if let img { Image(uiImage: img).resizable().scaledToFill() } }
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
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(live == nil ? "添加视频" : "开始训练").font(.system(size: 17, weight: .bold)).frame(maxWidth: .infinity).padding(.top, 22)
            if let live {
                Button(action: live) {
                    HStack(spacing: 14) {
                        Image(systemName: "waveform").font(.system(size: 20, weight: .bold)).foregroundStyle(Color.ink).frame(width: 48, height: 48).background(Circle().fill(Color.lime))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("实时步伐训练").font(.system(size: 17, weight: .bold)).foregroundStyle(.primary)
                            Text("AI 实时看对手，耳机里提示 垫 / 正 / 反，可以同时录像").font(.system(size: 15)).foregroundStyle(Color.sub).multilineTextAlignment(.leading)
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
            if loading { HStack { ProgressView(); Text("正在导入…").foregroundStyle(Color.sub) }.frame(maxWidth: .infinity) }
            Spacer()
        }
        .padding(.horizontal, 20)
        .onChange(of: pick) { _, p in
            guard let p else { return }
            loading = true
            Task {
                if let m = try? await p.loadTransferable(type: PickedMovie.self) {
                    await uprightCopy(m.url)
                    var v = VideoItem(title: "", file: m.url.lastPathComponent)
                    if let d = await videoDate(m.url) { v.date = d }
                    if let d = try? await AVURLAsset(url: m.url).load(.duration) { v.duration = CMTimeGetSeconds(d) }
                    v.title = autoTitle(v.date, "上传")
                    lib.upsert(v); loading = false; added(v.id)
                } else { loading = false }
            }
        }
        .fullScreenCover(isPresented: $recording) { RecordView { id in recording = false; if let id { added(id) } } }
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
    let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: cam.session).ignoresSafeArea()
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
        }
        .onAppear { setLandscape(true); cam.record = true; cam.start(); started = Date(); Awake.hold() }
        .onDisappear { Awake.release() }
        .onReceive(timer) { _ in tick = Date().timeIntervalSince(started) }
        .statusBarHidden()
    }
    func stop() {
        guard !stopping else { return }
        stopping = true
        Task {
            let u = await cam.stop()
            setLandscape(false)
            guard let u else { done(nil); return }
            let name = "rec_\(Int(Date().timeIntervalSince1970)).mp4"
            try? FileManager.default.copyItem(at: u, to: Library.url(name))
            var v = VideoItem(title: autoTitle(Date(), "录制"), file: name)
            v.duration = tick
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
                    guard var v = lib.item(id) else { return }
                    v.keepValid = keep; v.cutRallies = cut; v.playMode = mode
                    lib.upsert(v)
                    Analyzer.restart(id, lib: lib)
                    path.removeLast()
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

struct TagPlayersView: View {
    @EnvironmentObject var lib: Library
    let id: UUID
    @Binding var path: [VRoute]
    @State var names: [Int: String] = [:]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let v = lib.item(id) {
                    Text("找到 \(v.players.count) 位球员").font(.system(size: 28, weight: .heavy))
                    Text("给每个人起个名字，统计会按人分开").font(.system(size: 16)).foregroundStyle(Color.sub)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(v.players) { p in
                            VStack(spacing: 10) {
                                ZStack(alignment: .topLeading) {
                                    Color.field.frame(height: 220)
                                        .overlay { if let f = p.cropFile, let img = UIImage(contentsOfFile: Library.url(f).path) { Image(uiImage: img).resizable().scaledToFill() } }
                                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    Text("球员 \(p.id + 1)").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 5).glass(12, dark: true).padding(8)
                                }
                                TextField("输入名字", text: Binding(get: { names[p.id] ?? p.name }, set: { names[p.id] = $0 }))
                                    .font(.system(size: 17.5, weight: .semibold)).padding(.horizontal, 12).frame(height: 44)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.field))
                            }
                            .padding(8).background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.card))
                            .appear(Double(p.id) * 0.08)
                        }
                    }
                    if v.players.isEmpty { Text("没有找到球员：请确认手机放在底线后方，能看到整片球场。").foregroundStyle(Color.sub) }
                    Button {
                        guard var it = lib.item(id) else { return }
                        for k in it.players.indices { if let n = names[it.players[k].id], !n.isEmpty { it.players[k].name = n } }
                        lib.upsert(it); path = [.stats(id)]
                    } label: {
                        Text("下一步").font(.system(size: 17, weight: .bold)).foregroundStyle(Color(.systemBackground)).frame(maxWidth: .infinity).frame(height: 56).background(Capsule().fill(Color.primary))
                    }
                    .padding(.top, 8)
                }
            }
            .padding(16)
        }
        .contentMargins(.bottom, 100, for: .scrollContent)
        .background(Color.group)
        .navigationTitle("标记人物").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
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
        let u = unit == "mph" ? "英里/时" : "公里/时"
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
                    stat("平均球速", g.avgSpeed, u)
                    Spacer()
                    stat("最高球速", g.topSpeed, u)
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
    var body: some View {
        ScrollView {
            if let v = lib.item(id) {
                VStack(alignment: .leading, spacing: 12) {
                    if let k = v.keptFile {
                        Button { playing = Library.url(k) } label: { row("有效部分合集", "\(v.rallies.count) 个回合", k) }.buttonStyle(.plain)
                            .contextMenu { clipMenu(Library.url(k)) }
                    }
                    ForEach(Array(v.rallies.enumerated()), id: \.element.id) { k, r in
                        if let f = r.file {
                            Button { playing = Library.url(f) } label: { row("回合 \(k + 1)", "\(r.shots) 拍 · \(timeText(r.end - r.start))", f) }.buttonStyle(.plain).appear(Double(k) * 0.05)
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
            FullPlayer(url: u.url)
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
    @State var now = 0.0
    @State var playingOn = true
    @State var exporting: Double?
    @State var exportMsg: String?
    @State var exported: URL?
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    init(item: VideoItem) { self.item = item; _player = State(initialValue: AVPlayer(url: Library.url(item.file))) }
    var current: ShotRecord? { item.shots.last { $0.time <= now && now - $0.time < 2.0 && $0.speed != nil } }
    var rallyIndex: Int? { item.rallies.firstIndex { now >= $0.start && now <= $0.end } }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerLayerView(player: player).ignoresSafeArea()
            GeometryReader { g in
            let portrait = g.size.width < g.size.height
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Button { player.pause(); setLandscape(false); dismiss() } label: { Image(systemName: "chevron.left").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 44, height: 44).glass(22, dark: true) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.system(size: 16, weight: .bold)).lineLimit(1)
                        if let k = rallyIndex { Text("回合 \(k + 1)").font(.system(size: 13.5)).opacity(0.75) }
                    }
                    .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 6).glass(22, dark: true)
                    Spacer()
                    if !portrait { tools }
                }
                if portrait { HStack(spacing: 10) { tools; Spacer(minLength: 0) } }
                Spacer()
                HStack {
                    Spacer()
                    if let s = current, let v = s.speed {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(v)").font(.system(size: 40, weight: .heavy).monospacedDigit()).foregroundStyle(Color.lime)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.unit == "mph" ? "英里/时" : "公里/时").font(.system(size: 14.5, weight: .semibold))
                                Text(shotName(s.category) + (s.bounceIn.map { $0 ? " · 界内" : " · 出界" } ?? "")).font(.system(size: 14.5)).opacity(0.8)
                            }
                            .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 8).glass(20, dark: true)
                        .transition(.opacity)
                    }
                }
                if let m = exportMsg {
                    HStack(spacing: 10) {
                        Text(m).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                        if let u = exported, FileManager.default.fileExists(atPath: u.path) {
                            ShareLink(item: u) { Label("分享", systemImage: "square.and.arrow.up").font(.system(size: 15.5, weight: .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(Color.lime)) }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10).glass(20, dark: true)
                }
                timeline
            }
            .padding(.horizontal, portrait ? 12 : 20).padding(.vertical, 14)
            }
        }
        .onAppear { allowRotation(); player.play() }
        .onReceive(timer) { _ in now = player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0 }
        .statusBarHidden()
    }
    @ViewBuilder var tools: some View {
        if item.analyzed {
            Button { export() } label: {
                HStack(spacing: 6) { Image(systemName: "square.and.arrow.down"); Text(exporting.map { "导出中 \(Int($0 * 100))%" } ?? "导出带球速视频") }
                    .font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 10).glass(20, dark: true)
            }
            .disabled(exporting != nil)
        }
        if !item.rallies.isEmpty {
            HStack(spacing: 14) {
                Button { jump(-1) } label: { Image(systemName: "backward.fill") }
                Text(rallyIndex.map { "回合 \($0 + 1) / \(item.rallies.count)" } ?? "\(item.rallies.count) 个回合").monospacedDigit()
                Button { jump(1) } label: { Image(systemName: "forward.fill") }
            }
            .font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 10).glass(20, dark: true)
        }
    }
    var timeline: some View {
        HStack(spacing: 14) {
            Button { if playingOn { player.pause() } else { player.play() }; playingOn.toggle() } label: { Image(systemName: playingOn ? "pause.fill" : "play.fill").font(.system(size: 20)).foregroundStyle(.white) }
            Text(timeText(now)).font(.system(size: 15.5, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
            GeometryReader { g in
                let d = max(item.duration, 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22)).frame(height: 6)
                    ForEach(item.rallies) { r in
                        Capsule().fill(Color.lime).frame(width: max(3, g.size.width * (r.end - r.start) / d), height: 6).offset(x: g.size.width * r.start / d)
                    }
                    Circle().fill(.white).frame(width: 16, height: 16).offset(x: g.size.width * min(1, now / d) - 8)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                    player.seek(to: CMTime(seconds: max(0, min(1, v.location.x / g.size.width)) * d, preferredTimescale: 600))
                })
            }
            .frame(height: 30)
            Text(timeText(item.duration)).font(.system(size: 15.5, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
        }
        .padding(.horizontal, 18).padding(.vertical, 12).glass(24, dark: true)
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
        if let c = rallyIndex { k = max(0, min(item.rallies.count - 1, c + dir)) }
        else { k = dir > 0 ? (item.rallies.firstIndex { $0.start > now } ?? item.rallies.count - 1) : (item.rallies.lastIndex { $0.end < now } ?? 0) }
        player.seek(to: CMTime(seconds: item.rallies[k].start, preferredTimescale: 600))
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
        .onAppear { allowRotation() }
    }
}


func uprightCopy(_ url: URL) async {
    let asset = AVURLAsset(url: url)
    guard let t = try? await asset.loadTracks(withMediaType: .video).first, let tf = try? await t.load(.preferredTransform), !tf.isIdentity,
          let comp = try? await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset),
          let ex = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { return }
    let tmp = url.deletingLastPathComponent().appendingPathComponent("upright_\(url.lastPathComponent).mp4")
    try? FileManager.default.removeItem(at: tmp)
    ex.videoComposition = comp
    do {
        try await ex.export(to: tmp, as: .mp4)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
    } catch { try? FileManager.default.removeItem(at: tmp) }
}
