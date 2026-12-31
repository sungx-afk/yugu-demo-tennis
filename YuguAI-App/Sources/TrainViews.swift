import AVFoundation
import SwiftUI
import YuguAIKit

struct LoopVideo: UIViewRepresentable {
    let name: String
    func makeUIView(context: Context) -> V {
        let v = V()
        if let u = Bundle.main.url(forResource: name, withExtension: "mp4") {
            let q = AVQueuePlayer(); q.isMuted = true
            v.looper = AVPlayerLooper(player: q, templateItem: AVPlayerItem(url: u))
            v.pl.player = q; v.pl.videoGravity = .resizeAspectFill; q.play()
        }
        return v
    }
    func updateUIView(_ v: V, context: Context) {}
    final class V: UIView {
        var looper: AVPlayerLooper?
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var pl: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

struct TrainTab: View {
    @EnvironmentObject var lib: Library
    @State var sample = false
    @State var soon = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    NavigationLink { BaselineTrainingView() } label: { baselineCard }.buttonStyle(.plain).appear(0)
                    Button { soon = true } label: { tossCard }.buttonStyle(.plain).appear(0.05)
                    Button { sample = true } label: { sampleCard }.buttonStyle(.plain).appear(0.1)
                }
                .padding(16)
            }
            .contentMargins(.bottom, 100, for: .scrollContent)
            .background(Color.group)
            .navigationTitle("训练")
            .fullScreenCover(isPresented: $sample) { SampleVideoPlayer() }
            .alert("发球抛球训练即将上线", isPresented: $soon) { Button("好") {} } message: { Text("AI 会看你每次抛球的高度和位置，帮你练出稳定的抛球。") }
        }
    }
    var baselineCard: some View {
        ZStack(alignment: .bottomLeading) {
            LoopVideo(name: "hero_loop").frame(height: 230).clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("底线训练").font(.system(size: 28, weight: .heavy))
                    Text("训练垫步、早侧身拉拍").font(.system(size: 16, weight: .medium)).opacity(0.85)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 17, weight: .bold)).foregroundStyle(Color.ink).frame(width: 40, height: 40).background(Circle().fill(Color.lime))
            }
            .foregroundStyle(.white).padding(18)
        }
        .frame(height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
    var tossCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.field)
                VStack(spacing: 2) {
                    Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold))
                    Image(systemName: "tennisball.fill").font(.system(size: 22))
                }
                .foregroundStyle(Color.sub)
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("发球抛球训练").font(.system(size: 18, weight: .bold)).foregroundStyle(.secondary)
                    Text("即将上线").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.sub).padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(Color.field))
                }
                Text("训练抛球稳定性").font(.system(size: 15)).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
    }
    var sampleCard: some View {
        HStack(spacing: 14) {
            ZStack {
                if let u = SampleVideoPlayer.url { BundleThumb(url: u) } else { Color.statDark }
                Image(systemName: "play.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(.white).frame(width: 34, height: 34).background(Circle().fill(.black.opacity(0.45)))
            }
            .frame(width: 64, height: 96).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text("正手击球 AI 分析").font(.system(size: 18, weight: .bold)).foregroundStyle(.primary)
                Text("视频样例 · 慢动作讲解垫步、侧身、击球点").font(.system(size: 15)).foregroundStyle(Color.sub).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.card))
    }
}

struct BundleThumb: View {
    let url: URL
    @State var img: UIImage?
    var body: some View {
        Color(white: 0.15)
            .overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } }
            .clipped()
            .task {
                let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 400, height: 400)
                if let cg = try? await g.image(at: CMTime(seconds: 6, preferredTimescale: 600)).image { img = UIImage(cgImage: cg) }
            }
    }
}

struct SampleVideoPlayer: View {
    static var url: URL? { Bundle.main.url(forResource: "sample_forehand", withExtension: "mp4") }
    @Environment(\.dismiss) var dismiss
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let u = Self.url { AVPlayerViewControllerRep(url: u).ignoresSafeArea() }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 44, height: 44).glass(22, dark: true)
            }
            .padding(.leading, 16).padding(.top, 8)
        }
    }
}

struct BaselineTrainingView: View {
    @EnvironmentObject var lib: Library
    @State var training = false
    @State var tutorial = false
    var body: some View {
        GeometryReader { g in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .bottomLeading) {
                    LoopVideo(name: "hero_loop").frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                    LinearGradient(colors: [.black.opacity(0.35), .clear, .black.opacity(0.6), .black], startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Spacer()
                            Button { tutorial = true } label: {
                                HStack(spacing: 6) { Image(systemName: "play.fill").foregroundStyle(Color.ink).padding(5).background(Circle().fill(Color.lime)); Text("看教程").font(.system(size: 15.5, weight: .semibold)) }
                                    .padding(.horizontal, 10).padding(.vertical, 6).glass(18, dark: true)
                            }
                        }
                        .padding(.top, g.safeAreaInsets.top + 50)
                        Spacer()
                        Text("底线训练").font(.system(size: 36, weight: .heavy))
                        Text("AI 看对手击球，手机语音提示垫步和侧身").font(.system(size: 16.5, weight: .medium)).opacity(0.85)
                        HStack(spacing: 8) {
                            cue("垫", "对手击球瞬间", true)
                            cue("侧", "侧身越早，水平越高", false)
                        }
                    }
                    .foregroundStyle(.white).padding(.horizontal, 20).padding(.bottom, 14)
                }
                .frame(minHeight: 420, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 12) {
                    Text("开始前").font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                    HStack(alignment: .top, spacing: 12) {
                        prep(AnyView(SelfieStickIcon()), "自拍杆", "底线中间后方\n1.5 米")
                        prep(AnyView(LandscapePhoneIcon()), "横屏", "看到整片场地")
                    }
                }
                .padding(16).background(RoundedRectangle(cornerRadius: 22).fill(Color(white: 0.11))).padding(.horizontal, 16)
                HStack {
                    Circle().fill(Color.red).frame(width: 12, height: 12)
                    Text("训练时同时录制视频").foregroundStyle(.white)
                    Spacer()
                    Toggle("", isOn: $lib.recordTraining).labelsHidden().tint(Color.okGreen)
                }
                .padding(.horizontal, 16).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.11))).padding(.horizontal, 16)
                Button { training = true } label: {
                    HStack(spacing: 10) { Image(systemName: "play.fill"); Text("开始训练").font(.system(size: 18, weight: .bold)) }
                        .foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 58)
                        .background(Capsule().fill(Color.lime)).shadow(color: Color.lime.opacity(0.45), radius: 16, y: 8)
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .frame(minHeight: g.size.height + g.safeAreaInsets.top)
        }
        .ignoresSafeArea(edges: .top)
        }
        .background(Color.black)
        .scrollIndicators(.hidden)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $training) { TrainingSessionView() }
        .fullScreenCover(isPresented: $tutorial) { IntroView { tutorial = false } }
    }
    func cue(_ a: String, _ d: String, _ hi: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(a).font(.system(size: 18, weight: .heavy)).foregroundStyle(hi ? Color.lime : .white)
            Text(d).font(.system(size: 13.5, weight: .medium)).opacity(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12).glass(16, dark: true)
    }
    func prep(_ icon: AnyView, _ a: String, _ d: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            icon.frame(width: 22, height: 22).frame(width: 40, height: 40).background(Circle().fill(Color(white: 0.18)))
            VStack(alignment: .leading, spacing: 2) {
                Text(a).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                Text(d).font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TrainingSessionView: View {
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) var dismiss
    @StateObject var runner: SessionRunner
    @State var ending = false
    @State var result: VideoItem?
    @State var cueCount = 0
    @State var showBar = false
    @State var holding = false
    @State var fg = false
    @State var preparing = false
    @State var begun = false
    @State var shown = Shown()
    init() {
        let u = UserDefaults.standard
        let r = SessionRunner(source: .camera, videoURL: nil, rightHanded: u.object(forKey: "rightHanded") == nil ? true : u.bool(forKey: "rightHanded"), mph: u.bool(forKey: "mph"), tutorMode: true, demoID: "board", voiceOn: true)
        r.recordCamera = u.object(forKey: "recordTraining") == nil ? true : u.bool(forKey: "recordTraining")
        r.speedOff = true
        _runner = StateObject(wrappedValue: r)
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: runner.camera.session).ignoresSafeArea()
            if begun {
            LayerCanvas(runner: runner, layers: lib.trainLayers.subtracting([.speed, .score, .trail])).ignoresSafeArea()
            VideoChrome(tl: {
                ChromeButton(icon: "xmark") { stop() }
            }, bl: {
                ChromeButton(icon: "square.3.layers.3d", label: "图层") { withAnimation { showBar.toggle() } }
            }, tr: {
                VStack(spacing: 8) {
                    ChromeChip(text: runner.ready ? "训练中" : "加载中", dot: runner.ready ? Color.okGreen : nil)
                    if runner.recordCamera { ChromeChip(text: "录制", dot: .red) }
                }
            }, br: {
                EmptyView()
            }, showBar: showBar, closeBar: { withAnimation { showBar = false } }, train: true)
            } else {
                StartGate(cam: runner.camera, ready: runner.ready && !ending, waiting: runner.status) {
                    guard runner.ready, !ending else { return }
                    begun = true
                    runner.start()
                }
                VStack {
                    HStack { ChromeButton(icon: "xmark") { stop() }; Spacer() }
                    Spacer()
                }
                .padding(24)
            }
        }
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .onAppear {
            shown.on = true; setLandscape(true); Awake.hold()
            guard !shown.started else { return }
            shown.started = true
            lib.trainLayers.formUnion([.cue, .call])
            runner.camera.record = false; runner.camera.start(); runner.splitOn = true; runner.callOn = true
            shown.boot = Task { await boot() }
        }
        .onChange(of: lib.trainLayers) { _, l in runner.splitOn = l.contains(.cue); runner.callOn = l.contains(.call) }
        .onDisappear {
            Awake.release()
            shown.on = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if !shown.on && !shown.closed { stop() } }
        }
        .onChange(of: runner.cueSeq) { _, _ in cueCount += 1 }
        .overlay { if let r = result { TrainingSummaryView(item: r) { setLandscape(false); dismiss() } } }
        .statusBarHidden()
    }
    func boot() async {
        fg = true
        MadeJob.foreground()
        runner.status = "等后台 AI 任务停下…"
        do { try await HeavyGate.shared.acquire() } catch { letGo(); return }
        runner.status = "正在加载模型…"
        if ending || Task.isCancelled { await HeavyGate.shared.release(); letGo(); return }
        holding = true
        preparing = true
        await runner.prepare()
        preparing = false
        if ending || Task.isCancelled {
            _ = await runner.stop()
            if holding { holding = false; await HeavyGate.shared.release() }
            letGo()
            return
        }
    }
    func stop() {
        shown.closed = true
        if !begun { shown.boot?.cancel() }
        guard !ending else { return }
        ending = true
        Task {
            if !begun {
                if !preparing {
                    _ = await runner.stop()
                    if holding { holding = false; await HeavyGate.shared.release() }
                    letGo()
                } else { _ = await runner.camera.stop() }
                setLandscape(false)
                dismiss()
                return
            }
            let wasPreparing = preparing
            let s = wasPreparing ? nil : await runner.stop()
            if !wasPreparing, holding { holding = false; await HeavyGate.shared.release(); letGo() }
            else if !wasPreparing, !holding { letGo() }
            var name = ""
            if let p = s?.videoPath {
                name = "train_\(Int(Date().timeIntervalSince1970)).mp4"
                try? FileManager.default.moveItem(at: URL(fileURLWithPath: p), to: Library.url(name))
            }
            var v = VideoItem(title: autoTitle(Date(), "步伐训练"), file: name)
            v.duration = s?.duration ?? 0
            v.shots = (s?.shots ?? []).map { var x = $0; x.speed = nil; return x }
            v.liveSummary = s?.summary
            v.cues = cueCount
            v.unit = lib.mph ? "mph" : "km/h"
            if !name.isEmpty || !(s?.shots ?? []).isEmpty || cueCount > 0 { lib.upsert(v) } else { v.title = "" }
            if !name.isEmpty { Analyzer.start(v.id, lib: lib) }
            result = v
        }
    }
    func letGo() {
        guard fg else { return }
        fg = false
        MadeJob.background(lib: lib)
    }
}


struct TrainingSummaryView: View {
    let item: VideoItem
    let done: () -> Void
    @State private var shown = false
    var body: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text("本次训练").font(.system(size: 26, weight: .heavy)).foregroundStyle(.white)
                Text("\(timeText(item.duration)) · AI 提示 \(item.cues) 次").font(.system(size: 16)).foregroundStyle(.white.opacity(0.7))
                HStack(spacing: 10) {
                    box("击球", "\(item.shots.count)")
                    box("正手", "\(item.liveSummary?.forehand.count ?? 0)")
                    box("反手", "\(item.liveSummary?.backhand.count ?? 0)")
                    box("发球", "\(item.liveSummary?.serve.count ?? 0)")
                }
                Text(!item.file.isEmpty ? "视频已保存到相册和“视频”列表，AI 会剪掉空档，在回合里测球速。" : item.title.isEmpty ? "这次没有录视频，也没有检测到击球，没有保存。" : "这次没有录视频，训练数据已保存到“视频”列表。").font(.system(size: 15.5)).foregroundStyle(.white.opacity(0.7))
                Button(action: done) {
                    Text("完成").font(.system(size: 17, weight: .bold)).foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(Color.lime))
                }
            }
            .padding(24).frame(maxWidth: 520).background(RoundedRectangle(cornerRadius: 28).fill(Color(white: 0.1)))
            .padding(24)
            .scaleEffect(shown ? 1 : 0.85).opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { shown = true } }
        }
    }
    func box(_ a: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(a).font(.system(size: 14.5)).foregroundStyle(.white.opacity(0.6))
            Text(v).font(.system(size: 28, weight: .heavy).monospacedDigit()).foregroundStyle(Color.lime)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.16)))
    }
}

final class Shown {
    var on = false
    var started = false
    var closed = false
    var boot: Task<Void, Never>?
}
