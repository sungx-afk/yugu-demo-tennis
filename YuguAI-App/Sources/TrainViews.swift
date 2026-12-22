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
    @State var training = false
    @State var tutorial = false
    @State var menu = false
    var body: some View {
        GeometryReader { g in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .bottomLeading) {
                    LoopVideo(name: "hero_loop").frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                    LinearGradient(colors: [.black.opacity(0.35), .clear, .black.opacity(0.6), .black], startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            HStack(spacing: 6) { Circle().fill(Color.lime).frame(width: 9, height: 9); Text("YuguAI 步伐教练").font(.system(size: 15.5, weight: .semibold)) }
                                .padding(.horizontal, 12).padding(.vertical, 7).glass(15, dark: true)
                            Spacer()
                            Button { tutorial = true } label: {
                                HStack(spacing: 6) { Image(systemName: "play.fill").foregroundStyle(Color.ink).padding(5).background(Circle().fill(Color.lime)); Text("看教程").font(.system(size: 15.5, weight: .semibold)) }
                                    .padding(.horizontal, 10).padding(.vertical, 6).glass(18, dark: true)
                            }
                        }
                        .padding(.top, 60)
                        Spacer()
                        Text("步伐训练").font(.system(size: 36, weight: .heavy))
                        Text("AI 看对手击球，耳机里实时提示你的步伐").font(.system(size: 16.5, weight: .medium)).opacity(0.8)
                        HStack(spacing: 8) {
                            cue("垫", "对手击球瞬间", true)
                            cue("侧", "来球前提前侧身", false)
                        }
                    }
                    .foregroundStyle(.white).padding(.horizontal, 20).padding(.bottom, 14)
                }
                .frame(minHeight: 400, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 12) {
                    Text("开始前").font(.system(size: 15.5, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                    HStack(alignment: .top) {
                        prep("camera.on.rectangle", "三脚架", "底线后方\n1.2–1.5 米")
                        prep("rectangle", "横屏", "看到整片球场")
                        prep("earbuds", "蓝牙耳机", "听语音提示")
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
                Button { menu = true } label: {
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
        .sheet(isPresented: $menu) {
            AddVideoSheet(live: { menu = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { training = true } }) { id in
                menu = false
                lib.tab = 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { lib.openVideo = id }
            }
            .presentationDetents([.height(560)])
        }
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
    func prep(_ icon: String, _ a: String, _ d: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.lime)
                .frame(width: 34, height: 34).background(Circle().fill(Color(white: 0.18)))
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
        _runner = StateObject(wrappedValue: r)
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: runner.camera.session).ignoresSafeArea()
            if begun {
            LayerCanvas(runner: runner, layers: lib.layers).ignoresSafeArea()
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
            }, showBar: showBar, closeBar: { withAnimation { showBar = false } })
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
            runner.camera.record = false; runner.camera.start(); runner.splitOn = lib.layers.contains(.cue); runner.callOn = lib.layers.contains(.call)
            shown.boot = Task { await boot() }
        }
        .onChange(of: lib.layers) { _, l in runner.splitOn = l.contains(.cue); runner.callOn = l.contains(.call) }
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
            v.shots = s?.shots ?? []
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
                HStack(spacing: 10) {
                    box("正手最高球速", item.liveSummary?.forehand.topSpeed.map(String.init) ?? "—")
                    box("反手最高球速", item.liveSummary?.backhand.topSpeed.map(String.init) ?? "—")
                }
                Text(!item.file.isEmpty ? "视频已保存到相册和“视频”列表。" : item.title.isEmpty ? "这次没有录视频，也没有检测到击球，没有保存。" : "这次没有录视频，训练数据已保存到“视频”列表。").font(.system(size: 15.5)).foregroundStyle(.white.opacity(0.7))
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
