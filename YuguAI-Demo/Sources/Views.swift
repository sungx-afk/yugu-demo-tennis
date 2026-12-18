import AVFoundation
import AVKit
import YuguAIKit
import SwiftUI
import UniformTypeIdentifiers

extension Color {
    static let ssBG = Color(red: 10 / 255, green: 14 / 255, blue: 19 / 255)
    static let ssCard = Color(red: 20 / 255, green: 28 / 255, blue: 36 / 255)
    static let ssCard2 = Color(red: 28 / 255, green: 38 / 255, blue: 48 / 255)
    static let ssT2 = Color(red: 140 / 255, green: 152 / 255, blue: 164 / 255)
    static let ssT3 = Color(red: 94 / 255, green: 106 / 255, blue: 117 / 255)
    static let ssBall = Color(red: 217 / 255, green: 249 / 255, blue: 157 / 255)
    static let ssGreen = Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255)
    static let ssOrange = Color(red: 1, green: 159 / 255, blue: 10 / 255)
    static let ssAmber = Color(red: 1, green: 176 / 255, blue: 32 / 255)
}

struct PrimaryButton: View {
    let title: String; let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Color(red: 0.06, green: 0.08, blue: 0.04))
                .frame(maxWidth: .infinity).frame(height: 48).background(Color.ssBall, in: Capsule())
        }
    }
}

struct Label11: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 11, weight: .bold)).kerning(1.3).foregroundStyle(Color.ssT3) }
}

enum Route: Hashable { case demo(String), setup, court, live, summary(UUID), shots(UUID), replay(UUID, Int), measure(UUID), pick(FeatureKind), coach(String), reel(String) }

@main
struct YuguAIApp: App {
    @UIApplicationDelegateAdaptor(OrientationDelegate.self) var delegate
    @StateObject var model = AppModel()
    var body: some Scene {
        WindowGroup { RootView().environmentObject(model).preferredColorScheme(.dark) }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @State var path: [Route] = []
    var body: some View {
        NavigationStack(path: $path) {
            HomeView(path: $path)
                .navigationDestination(for: Route.self) { r in
                    switch r {
                    case .demo(let id): DemoStartView(id: id, path: $path)
                    case .setup: SetupView(path: $path)
                    case .court: CourtCheckView(path: $path)
                    case .live: LiveView(path: $path)
                    case .summary(let id): SummaryView(id: id, path: $path)
                    case .shots(let id): ShotsView(id: id, path: $path)
                    case .replay(let id, let i): ReplayView(id: id, index: i)
                    case .measure(let id): MeasureView(id: id)
                    case .pick(let k): PickVideoView(kind: k, path: $path)
                    case .coach(let f): CoachView(file: f)
                    case .reel(let f): ReelView(files: f)
                    }
                }
        }
        .tint(.ssBall)
        .onChange(of: path) { _, p in setLandscape(p.last == .court || p.last == .live) }
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-camera") { model.source = .camera }
            if let k = args.firstIndex(of: "-video"), k + 1 < args.count {
                model.source = .file; model.videoURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(args[k + 1])
            }
            if args.contains("-full") { model.tutorMode = false }
            if args.contains("-recordphotos") { model.recordDemo = true }
            if let k = args.firstIndex(of: "-demo"), k + 1 < args.count, let d = DemoCatalog.item(args[k + 1]) {
                model.demoID = d.id; model.tutorMode = d.tutor; model.doubles = d.doubles; model.source = args.contains("-camera") ? .camera : .file
            }
            if args.contains("-autolive") { path = [.live] } else if args.contains("-autocourt") { path = [.setup, .court] }
            func file(_ n: String) -> String {
                FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(n).path
            }
            if let k = args.firstIndex(of: "-coach"), k + 1 < args.count {
                if let v = args.firstIndex(of: "-coachvoice"), v + 1 < args.count { model.coachVoice = (Int(args[v + 1]) ?? 1) == 0 ? 0 : 1 }
                if let c = args.firstIndex(of: "-coachcat"), c + 1 < args.count { model.coachCat = args[c + 1] }
                path = [.coach(file(args[k + 1]))]
            }
            if let k = args.firstIndex(of: "-reel"), k + 1 < args.count { path = [.reel(args[k + 1].split(separator: ",").map { file(String($0)) }.joined(separator: "\n"))] }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @Binding var path: [Route]
    let cols = [GridItem(.adaptive(minimum: 104), spacing: 10)]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("YuguAI 演示").font(.system(size: 34, weight: .heavy))
                Text("每个按钮 = 一个功能，用视频或相机实时运行").foregroundStyle(Color.ssT2)
                HStack(spacing: 10) {
                    mainButton("AI 教练回放", "figure.tennis", "选一段视频，慢动作讲解") { path.append(.pick(.coach)) }
                    mainButton("今日高光", "sparkles", "自动剪竖屏高光") { path.append(.pick(.reel)) }
                }
                Toggle("垫 / 侧 提示（语音 + 画面）", isOn: $model.voiceOn).font(.system(size: 15, weight: .semibold)).padding(.horizontal, 4)
                ForEach(DemoCatalog.groups, id: \.self) { g in
                    Label11(text: g)
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(DemoCatalog.all.filter { $0.group == g }) { d in
                            Button { path.append(.demo(d.id)) } label: {
                                VStack(spacing: 8) {
                                    Image(systemName: d.icon).font(.system(size: 24, weight: .semibold)).foregroundStyle(Color.ssBall)
                                    Text(d.title).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                                    if d.doubles { Text("双打").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.ssT3) }
                                }.frame(maxWidth: .infinity, minHeight: 96).padding(8).background(Color.ssCard, in: RoundedRectangle(cornerRadius: 14))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                PrimaryButton(title: "完整分析（自定义）") { model.demoID = nil; path.append(.setup) }.padding(.vertical, 8)
                Label11(text: "最近")
                if model.sessions.isEmpty { Text("还没有记录").foregroundStyle(Color.ssT3) }
                ForEach(model.sessions.prefix(5)) { s in
                    Button { path.append(.summary(s.id)) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(s.date.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 15, weight: .bold))
                                Text("\(Int(s.duration / 60)) 分钟 · \(s.shots.count) 拍").font(.system(size: 12)).foregroundStyle(Color.ssT2)
                            }
                            Spacer()
                        }.padding(14).background(Color.ssCard, in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain)
                }
            }.padding(20)
        }.background(Color.ssBG)
    }
}

extension HomeView {
    func mainButton(_ t: String, _ icon: String, _ sub: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).font(.system(size: 26, weight: .bold)).foregroundStyle(Color(red: 0.06, green: 0.08, blue: 0.04))
                Text(t).font(.system(size: 19, weight: .heavy)).foregroundStyle(Color(red: 0.06, green: 0.08, blue: 0.04))
                Text(sub).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(red: 0.06, green: 0.08, blue: 0.04).opacity(0.7))
            }.frame(maxWidth: .infinity, minHeight: 110, alignment: .leading).padding(14).background(Color.ssBall, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain)
    }
}

struct DemoStartView: View {
    @EnvironmentObject var model: AppModel
    let id: String
    @Binding var path: [Route]
    @State var importing = false
    @State var copying = false
    @State var importFailed = false
    var body: some View {
        let d = DemoCatalog.item(id)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Image(systemName: d?.icon ?? "questionmark").font(.system(size: 40, weight: .semibold)).foregroundStyle(Color.ssBall)
                    Text(d?.title ?? id).font(.system(size: 26, weight: .heavy))
                }.padding(.top, 10)
                Label11(text: "视频")
                Button { importing = true } label: {
                    HStack { Image(systemName: "photo.on.rectangle").foregroundStyle(Color.ssBall); Text("我的视频…").font(.system(size: 16, weight: .bold)); Spacer() }
                        .padding(14).background(Color.ssCard, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
                Toggle("录制演示视频（保存到相册）", isOn: $model.recordDemo).font(.system(size: 15, weight: .semibold)).padding(.horizontal, 4)
                Label11(text: "相机")
                PrimaryButton(title: "用相机实时运行") { start(.camera, nil) }
                Label11(text: "设置")
                Toggle("垫 / 侧 提示（语音 + 画面）", isOn: $model.voiceOn).font(.system(size: 15, weight: .semibold)).padding(.horizontal, 4)
                Picker("", selection: $model.rightHanded) { Text("右手").tag(true); Text("左手").tag(false) }.pickerStyle(.segmented)
                Picker("", selection: $model.mph) { Text("公里/时").tag(false); Text("英里/时").tag(true) }.pickerStyle(.segmented)
            }.padding(20)
        }
        .background(Color.ssBG).navigationTitle("")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie]) { r in
            if case .success(let url) = r {
                copying = true
                Task {
                    let dst = await ImportCopy.run(url, into: FileManager.default.temporaryDirectory)
                    copying = false
                    if let dst { startFile(dst) } else { importFailed = true }
                }
            }
        }
        .modifier(ImportBusy(busy: copying, failed: $importFailed))
    }
    func startFile(_ url: URL?) { start(.file, url) }
    func start(_ src: SourceKind, _ url: URL?) {
        let d = DemoCatalog.item(id)
        model.demoID = id; model.tutorMode = d?.tutor ?? false; model.doubles = d?.doubles ?? false
        model.source = src
        if src == .file { model.videoURL = url }
        path.append(.live)
    }
}

struct SetupView: View {
    @EnvironmentObject var model: AppModel
    @Binding var path: [Route]
    @State var importing = false
    @State var copying = false
    @State var importFailed = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("新的分析").font(.system(size: 26, weight: .heavy))
                Label11(text: "来源")
                Picker("", selection: $model.source) { ForEach(SourceKind.allCases, id: \.self) { Text($0 == .camera ? "相机" : "视频文件") } }.pickerStyle(.segmented)
                if model.source == .file {
                    HStack {
                        Text(model.videoURL?.lastPathComponent ?? "未选视频").font(.system(size: 13)).foregroundStyle(Color.ssT2).lineLimit(1)
                        Spacer()
                        Button("选择…") { importing = true }
                    }
                }
                Label11(text: "持拍手")
                Picker("", selection: $model.rightHanded) { Text("右手").tag(true); Text("左手").tag(false) }.pickerStyle(.segmented)
                Label11(text: "模式")
                Picker("", selection: $model.tutorMode) { Text("教练提示 (垫步 / 侧身)").tag(true); Text("完整分析").tag(false) }.pickerStyle(.segmented)
                Label11(text: "垫步提示提前（对手击球前）")
                Picker("", selection: $model.splitLead) { Text("0.4 秒").tag(0.4); Text("0.5 秒").tag(0.5); Text("0.6 秒").tag(0.6) }.pickerStyle(.segmented)
                Label11(text: "速度单位")
                Picker("", selection: $model.mph) { Text("公里/时").tag(false); Text("英里/时").tag(true) }.pickerStyle(.segmented)
                Label11(text: "手机摆放")
                VStack(spacing: 8) {
                    Image(systemName: "iphone.landscape").font(.system(size: 30)).foregroundStyle(Color.ssBall)
                    Text("横放，在你的底线后方，放高一些").font(.system(size: 12)).foregroundStyle(Color.ssT2)
                }.frame(maxWidth: .infinity).padding(16).background(Color.ssCard, in: RoundedRectangle(cornerRadius: 12))
                PrimaryButton(title: "下一步：检查球场") { path.append(.court) }.padding(.top, 8)
            }.padding(20)
        }
        .background(Color.ssBG)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie]) { r in
            if case .success(let url) = r {
                copying = true
                Task {
                    let dst = await ImportCopy.run(url, into: FileManager.default.temporaryDirectory)
                    copying = false
                    if let dst { model.videoURL = dst } else { importFailed = true }
                }
            }
        }
        .modifier(ImportBusy(busy: copying, failed: $importFailed))
    }
}

struct CourtCheckView: View {
    @EnvironmentObject var model: AppModel
    @Binding var path: [Route]
    @State var frame: CGImage?
    @State var court = false
    @State var near = false
    @State var steady = false
    @State var checking = true
    @State var keypoints: [CGPoint] = []
    @State var camera: CameraSource?
    var body: some View {
        GeometryReader { g in
            let vh = min(g.size.height, g.size.width * 9 / 16), vw = vh * 16 / 9
            ZStack {
                Color.black
                Group {
                    if let frame { Image(decorative: frame, scale: 1).resizable() }
                    else if let camera { CameraPreview(session: camera.session) }
                    else { Color.black }
                }.frame(width: vw, height: vh)
                ForEach(Array(keypoints.enumerated()), id: \.offset) { _, p in
                    Circle().fill(Color.ssGreen).frame(width: 7, height: 7)
                        .position(x: (g.size.width - vw) / 2 + p.x * vw, y: (g.size.height - vh) / 2 + p.y * vh)
                }
                VStack(alignment: .leading, spacing: 8) {
                    check("找到球场", court); check("找到你（近端）", near); check("手机稳定", steady)
                }.padding(12).background(Color.ssBG.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(16)
                PrimaryButton(title: checking ? "检查中…" : "开始") { path.append(.live) }.disabled(checking)
                    .frame(width: 180).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(16)
                Button { path.removeLast() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(Color.ssBG.opacity(0.8), in: Circle())
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16)
            }
        }
        .ignoresSafeArea().navigationBarBackButtonHidden(true).statusBarHidden(true)
        .task { await runCheck() }
        .onDisappear { camera?.halt() }
    }
    func check(_ s: String, _ ok: Bool) -> some View {
        HStack { Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? Color.ssGreen : Color.ssT3); Text(s) }
    }
    func runCheck() async {
        guard let engine = try? await Engine(modelsDir: AppModel.modelsDir) else { checking = false; return }
        var first: [CGPoint] = []
        for k in 0..<2 {
            var pb: CVPixelBuffer?
            if model.source == .file, let url = model.videoURL {
                let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url)); gen.appliesPreferredTrackTransform = true
                if let cg = try? await gen.image(at: CMTime(seconds: Double(k) * 0.5, preferredTimescale: 600)).image {
                    frame = cg; pb = pixelBuffer(cg)
                }
            } else {
                if camera == nil { let c = CameraSource(); camera = c; c.start(); try? await Task.sleep(nanoseconds: 1_200_000_000) }
                try? await Task.sleep(nanoseconds: 500_000_000)
                pb = camera?.latest
            }
            guard let pb else { continue }
            let r = await engine.check(native: pb)
            court = r.courtFound; near = r.nearFound; keypoints = r.keypoints
            if k == 0 { first = r.keypoints } else if !first.isEmpty, first.count == r.keypoints.count {
                steady = zip(first, r.keypoints).allSatisfy { hypot(($0.x - $1.x) * 640, ($0.y - $1.y) * 360) < 3 }
            }
        }
        checking = false
    }
    func pixelBuffer(_ cg: CGImage) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, cg.width, cg.height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        guard let pb else { return nil }
        CIContext().render(CIImage(cgImage: cg), to: pb)
        return pb
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewView { let v = PreviewView(); v.layer2.session = session; v.layer2.videoGravity = .resizeAspect; return v }
    func updateUIView(_ v: PreviewView, context: Context) {}
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var layer2: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        override func layoutSubviews() {
            super.layoutSubviews()
            if let c = layer2.connection, c.isVideoRotationAngleSupported(0) { c.videoRotationAngle = 0 }
        }
    }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> V { let v = V(); v.pl.player = player; v.pl.videoGravity = .resizeAspect; return v }
    func updateUIView(_ v: V, context: Context) {}
    final class V: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var pl: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

struct LiveView: View {
    @EnvironmentObject var model: AppModel
    @Binding var path: [Route]
    var body: some View {
        LiveContent(path: $path, source: model.source, url: model.videoURL, right: model.rightHanded, mph: model.mph, tutor: model.tutorMode, lead: model.splitLead, demoID: model.demoID, doubles: model.doubles, voice: model.voiceOn, record: model.recordDemo)
    }
}

struct LiveContent: View {
    @EnvironmentObject var model: AppModel
    @Binding var path: [Route]
    @StateObject var runner: SessionRunner
    let renderer: PanelRenderer
    let overlay: TutorOverlay
    @State var stopping = false
    let demoOverlay = DemoOverlay()
    init(path: Binding<[Route]>, source: SourceKind, url: URL?, right: Bool, mph: Bool, tutor: Bool, lead: Double, demoID: String? = nil, doubles: Bool = false, voice: Bool = true, record: Bool = false) {
        _path = path
        _runner = StateObject(wrappedValue: SessionRunner(source: source, videoURL: url, rightHanded: right, mph: mph, tutorMode: tutor, splitLead: lead, demoID: demoID, doubles: doubles, voiceOn: voice, recordToPhotos: record))
        let r = PanelRenderer(frameHeight: 720); r.rightHanded = right; r.unit = mph ? "mph" : "km/h"
        renderer = r
        let o = TutorOverlay(); o.rightHanded = right; o.showLatency = true
        overlay = o
    }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Color.black
                Group {
                    if runner.source == .file, let p = runner.player { PlayerLayerView(player: p) }
                    else { CameraPreview(session: runner.camera.session) }
                }

                let vh = min(g.size.height, g.size.width * 9 / 16), vw = vh * 16 / 9
                let ox = (g.size.width - vw) / 2, oy = (g.size.height - vh) / 2
                if let did = runner.demoID {
                    TimelineView(.animation) { _ in
                        Canvas { ctx, size in
                            var f = runner.demo
                            f.time = max(f.time, runner.now)
                            ctx.withCGContext { cg in
                                cg.translateBy(x: ox, y: oy); cg.scaleBy(x: vw / 1280, y: vh / 720)
                                demoOverlay.draw(cg, did, f)
                                if runner.voiceOn, did != "tutor", var ts = runner.tutorState { ts.time = runner.now; overlay.cues(cg, ts) }
                            }
                        }
                    }
                } else if runner.tutorMode {
                    TimelineView(.animation) { _ in
                        Canvas { ctx, size in
                            var ts = runner.tutorState ?? TutorState()
                            ts.time = runner.now
                            ctx.withCGContext { cg in
                                cg.translateBy(x: ox, y: oy); cg.scaleBy(x: vw / 1280, y: vh / 720)
                                overlay.draw(cg, ts)
                            }
                        }
                    }
                } else {
                TimelineView(.periodic(from: .now, by: 1 / 30)) { _ in
                    var st = runner.state
                    let _ = (st.time = max(st.time, runner.now))
                    if let img = renderer.render(st) {
                        Image(decorative: img, scale: 1).resizable()
                            .frame(width: PanelRenderer.PW * vh / 720, height: CGFloat(img.height) * vh / 720)
                            .position(x: ox + vw - (16 + PanelRenderer.PW / 2) * vh / 720,
                                      y: oy + (16 * vh / 720) + CGFloat(img.height) * vh / 720 / 2)
                    }
                }
                }
                if !runner.tutorMode && runner.demoID == nil {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Circle().fill(.red).frame(width: 9, height: 9)
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            let s = Int(Date().timeIntervalSince(runner.startedAt))
                            Text(runner.ready ? String(format: "实时 %d:%02d", s / 60, s % 60) : runner.status).font(.system(size: 13, weight: .bold))
                        }
                    }.padding(.horizontal, 12).padding(.vertical, 6).background(Color.ssBG.opacity(0.8), in: Capsule())
                    Text(String(format: "%.0f 毫秒 · 掉帧 %d", runner.delayMs, runner.dropped)).font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.ssT2).padding(.horizontal, 12).padding(.vertical, 4).background(Color.ssBG.opacity(0.6), in: Capsule())
                }.padding(14)
                }
                if let p = runner.recordProgress {
                    VStack(spacing: 14) {
                        Text(runner.recordDone ?? "正在生成演示视频…").font(.system(size: 22, weight: .heavy))
                        ProgressView(value: p).tint(Color.ssBall).frame(width: 320)
                        if runner.recordDone != nil { PrimaryButton(title: "返回") { path.removeLast() }.frame(width: 220) }
                    }.padding(28).background(Color.ssBG.opacity(0.92), in: RoundedRectangle(cornerRadius: 20))
                    .position(x: g.size.width / 2, y: g.size.height / 2)
                }
                Button {
                    stopping = true
                    Task {
                        if let s = await runner.stop() { model.save(s); path = [.summary(s.id)] } else { path.removeLast() }
                    }
                } label: {
                    ZStack { Circle().fill(Color.ssBG.opacity(0.8)).frame(width: 54, height: 54); Circle().stroke(.white, lineWidth: 2).frame(width: 54, height: 54)
                             RoundedRectangle(cornerRadius: 4).fill(.red).frame(width: 18, height: 18) }
                }.position(x: runner.tutorMode || runner.demoID != nil ? ox + vw - 60 * vh / 720 : 46, y: runner.tutorMode || runner.demoID != nil ? oy + 600 * vh / 720 : g.size.height - 46).disabled(stopping || !runner.ready)
            }
        }
        .ignoresSafeArea().navigationBarBackButtonHidden(true).statusBarHidden(true)
        .task {
            await runner.prepare(); runner.start()
            let args = ProcessInfo.processInfo.arguments
            if let k = args.firstIndex(of: "-autostop"), k + 1 < args.count, let secs = Double(args[k + 1]) {
                try? await Task.sleep(nanoseconds: UInt64(secs * 1e9))
                if let s = await runner.stop() { model.save(s); path = [.summary(s.id)] }
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

final class OrientationDelegate: NSObject, UIApplicationDelegate {
    static var mask: UIInterfaceOrientationMask = .portrait
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { Self.mask }
}

func setLandscape(_ on: Bool) {
    OrientationDelegate.mask = on ? .landscapeRight : .portrait
    guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
    scene.requestGeometryUpdate(.iOS(interfaceOrientations: OrientationDelegate.mask))
    scene.windows.forEach { $0.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
}

struct SummaryView: View {
    @EnvironmentObject var model: AppModel
    let id: UUID
    @Binding var path: [Route]
    var body: some View {
        let s = model.sessions.first { $0.id == id }
        ScrollView {
            if let s {
                let u = s.summary.unit
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(s.date.formatted(date: .abbreviated, time: .shortened)) · \(Int(s.duration / 60)) 分钟").foregroundStyle(Color.ssT2)
                    Text("本次总结").font(.system(size: 24, weight: .heavy))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        card("发球", .white, [("\(v(s.summary.serve.avgSpeed)) / \(v(s.summary.serve.topSpeed))", "平均 / 最快 \(u)"),
                                               ("\(s.summary.serve.count)", "次发球 · 界内 \(p(s.summary.serve.pctIn))")])
                        card("回合", .white, [(s.summary.shotsPerRally.map { String(format: "%.1f", $0) } ?? "—", "每回合拍数"),
                                               (v(s.summary.longestRally), "最长回合")])
                        card("正手", .ssGreen, [("\(s.summary.forehand.count) · \(v(s.summary.forehand.avgSpeed))", "次数 · 平均 \(u)"),
                                                    (p(s.summary.forehand.pctIn), "界内")])
                        card("反手", .ssOrange, [("\(s.summary.backhand.count) · \(v(s.summary.backhand.avgSpeed))", "次数 · 平均 \(u)"),
                                                     (p(s.summary.backhand.pctIn), "界内")])
                        card("回合数", .white, [("\(s.summary.rallies)", "个回合"), (p(s.summary.pctRalliesOver5), "超过 5 拍")])
                    }
                    PrimaryButton(title: "全部击球") { path.append(.shots(id)) }.padding(.top, 6)
                    if let v = s.videoPath {
                        ForEach([("serve", "发球讲解"), ("forehand", "正手讲解"), ("backhand", "反手讲解")], id: \.0) { c, t in PrimaryButton(title: t) { model.coachCat = c; path.append(.coach(v)) } }
                    }
                    if let v = s.videoPath { PrimaryButton(title: "今日高光") { path.append(.reel(v)) } }
                    Button("性能测量（本次）") { path.append(.measure(id)) }.font(.system(size: 13)).frame(maxWidth: .infinity)
                }.padding(20)
            }
        }.background(Color.ssBG).navigationBarBackButtonHidden(true)
        .toolbar { ToolbarItem(placement: .topBarLeading) { Button("首页") { path = [] } } }
    }
    func v(_ x: Int?) -> String { x.map(String.init) ?? "—" }
    func p(_ x: Int?) -> String { x.map { "\($0)%" } ?? "—" }
    func card(_ title: String, _ c: Color, _ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 10.5, weight: .heavy)).kerning(1.2).foregroundStyle(c)
            ForEach(rows.indices, id: \.self) { i in
                Text(rows[i].0).font(.system(size: 19, weight: .bold))
                Text(rows[i].1).font(.system(size: 10)).foregroundStyle(Color.ssT3)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Color.ssCard, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ShotsView: View {
    static func cn(_ c: String) -> String { ["forehand": "正手", "backhand": "反手", "serve": "发球", "volley": "截击", "overhead": "高压", "lob": "挑高球", "slice": "切削"][c] ?? c }
    @EnvironmentObject var model: AppModel
    let id: UUID
    @Binding var path: [Route]
    @State var filter = "all"
    var body: some View {
        let s = model.sessions.first { $0.id == id }
        let shots = (s?.shots ?? []).enumerated().filter { $0.element.nearHitter && (filter == "all" || $0.element.category == filter) }
        VStack(alignment: .leading) {
            Picker("", selection: $filter) {
                Text("全部").tag("all"); Text("发球").tag("serve"); Text("正手").tag("forehand"); Text("反手").tag("backhand")
            }.pickerStyle(.segmented).padding(.horizontal, 16)
            List(shots, id: \.offset) { (i, shot) in
                Button { if s?.videoPath != nil { path.append(.replay(id, i)) } } label: {
                    HStack {
                        Text(Self.cn(shot.category))
                            .font(.system(size: 10.5, weight: .heavy))
                            .foregroundStyle(shot.category == "forehand" ? Color.ssGreen : shot.category == "backhand" ? Color.ssOrange : .white)
                            .frame(width: 54, height: 26).overlay(Capsule().stroke(Color.ssT3))
                        VStack(alignment: .leading, spacing: 3) {
                            Text([shot.bounceIn.map { $0 ? "界内" : "出界" }, shot.serveSide.map { $0 == "deuce" ? "平分区" : $0 == "ad" ? "占先区" : $0 }].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 13, weight: .semibold))
                            Text(String(format: "%d:%02d%@", Int(shot.time) / 60, Int(shot.time) % 60, s?.videoPath != nil ? " · 点击回放" : ""))
                                .font(.system(size: 11)).foregroundStyle(Color.ssT3)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(shot.speed.map(String.init) ?? "—").font(.system(size: 20, weight: .bold))
                            Text(s?.summary.unit ?? "").font(.system(size: 9)).foregroundStyle(Color.ssT3)
                        }
                    }
                }.listRowBackground(Color.ssCard)
            }.scrollContentBackground(.hidden)
        }.background(Color.ssBG).navigationTitle("击球")
    }
}

struct ReplayView: View {
    @EnvironmentObject var model: AppModel
    let id: UUID, index: Int
    @State var player: AVPlayer?
    var body: some View {
        let s = model.sessions.first { $0.id == id }
        let shot = s?.shots[index]
        ZStack(alignment: .bottom) {
            Color.black
            if let player { PlayerLayerView(player: player) }
            if let shot {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(ShotsView.cn(shot.category)) · \(shot.speed.map(String.init) ?? "—") \(s?.summary.unit ?? "")\(shot.bounceIn.map { $0 ? " · 界内" : " · 出界" } ?? "")")
                        .font(.system(size: 15, weight: .bold))
                    Text("0.5 倍慢放").font(.system(size: 12)).foregroundStyle(Color.ssT2)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16).background(Color.ssBG.opacity(0.85))
            }
        }
        .ignoresSafeArea().navigationTitle("击球回放")
        .onAppear {
            guard let path = s?.videoPath, let shot else { return }
            let p = AVPlayer(url: URL(fileURLWithPath: path))
            p.seek(to: CMTime(seconds: max(0, shot.time - 1.0), preferredTimescale: 600))
            p.rate = 0.5; player = p
        }
        .onDisappear { player?.pause() }
    }
}

struct MeasureView: View {
    @EnvironmentObject var model: AppModel
    let id: UUID
    var body: some View {
        let m = model.sessions.first { $0.id == id }?.measure ?? MeasureStats()
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("性能测量").font(.system(size: 24, weight: .heavy))
                Text("本次记录，在这台手机上按实时速度运行").foregroundStyle(Color.ssT2).font(.system(size: 12))
                HStack {
                    stat(String(format: "%.1f", m.modelHz), "每秒分析"); stat(String(format: "%.0f 毫秒", m.stepP50), "每步中位")
                    stat(String(format: "%.0f 毫秒", m.stepP90), "每步 P90"); stat(String(format: "%.1f%%", m.droppedPct), "掉帧")
                }.padding(12).background(Color.ssCard, in: RoundedRectangle(cornerRadius: 12))
                Label11(text: "每个模型耗时（毫秒，中位）")
                ForEach(m.perModel.sorted { $0.value > $1.value }, id: \.key) { k, v in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(k).font(.system(size: 11)).foregroundStyle(Color.ssT2)
                        HStack { Capsule().fill(.blue).frame(width: max(4, CGFloat(v) * 10), height: 6); Text(String(format: "%.1f", v)).font(.system(size: 10)) }
                    }
                }
                Label11(text: "设备")
                VStack(alignment: .leading, spacing: 4) {
                    Text("结束时温度：\(["nominal": "正常", "fair": "偏热", "serious": "过热", "critical": "严重过热"][m.thermal] ?? m.thermal)")
                    if let a = m.batteryStart, let b = m.batteryEnd { Text(String(format: "电量：%.0f%% → %.0f%%", a * 100, b * 100)) }
                }.font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Color.ssCard, in: RoundedRectangle(cornerRadius: 12))
            }.padding(20)
        }.background(Color.ssBG)
    }
    func stat(_ v: String, _ l: String) -> some View {
        VStack { Text(v).font(.system(size: 16, weight: .bold)); Text(l).font(.system(size: 10)).foregroundStyle(Color.ssT3) }.frame(maxWidth: .infinity)
    }
}
