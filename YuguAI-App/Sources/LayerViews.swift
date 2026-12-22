import AVFoundation
import CoreImage
import Photos
import SwiftUI
import YuguAIKit

struct LayerInfo: Identifiable {
    let id: Int
    let layer: OverlayLayers
    let name: String
    let icon: String
    static let all: [LayerInfo] = [
        .init(id: 0, layer: .cue, name: "垫提示", icon: "figure.stand"),
        .init(id: 9, layer: .call, name: "侧身提示", icon: "arrow.left.arrow.right"),
        .init(id: 1, layer: .path, name: "侧身路线", icon: "arrow.triangle.turn.up.right.diamond.fill"),
        .init(id: 6, layer: .speed, name: "球速", icon: "speedometer"),
        .init(id: 2, layer: .court, name: "球场图", icon: "rectangle.portrait.split.2x1"),
        .init(id: 3, layer: .courtLines, name: "球场线", icon: "square.grid.3x3"),
        .init(id: 4, layer: .dots, name: "落点", icon: "smallcircle.filled.circle"),
        .init(id: 10, layer: .players, name: "球员位置", icon: "person.2.fill"),
        .init(id: 5, layer: .score, name: "计分板", icon: "rectangle.split.3x1.fill"),
        .init(id: 7, layer: .rally, name: "回合", icon: "number"),
        .init(id: 8, layer: .shots, name: "拍数", icon: "tennis.racket"),
    ]
}

struct LayerBar: View {
    @EnvironmentObject var lib: Library
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LayerInfo.all) { l in
                    let on = lib.layerShown(l.layer)
                    let waiting = l.layer == .path && lib.layers.contains(.path) && !lib.layers.contains(.court)
                    Button {
                        withAnimation(.spring(duration: 0.25)) { lib.toggleLayer(l.layer) }
                    } label: {
                        HStack(spacing: 6) { Image(systemName: l.icon); Text(waiting ? l.name + " · 需球场图" : l.name) }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(on ? Color.ink : .white.opacity(waiting ? 0.7 : 1))
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(Capsule().fill(on ? Color.lime : Color.white.opacity(0.14)))
                            .overlay(Capsule().stroke(waiting ? Color.lime.opacity(0.6) : .white.opacity(on ? 0 : 0.25), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
    }
}

struct LayerCanvas: View {
    @ObservedObject var runner: SessionRunner
    let layers: OverlayLayers
    @State private var overlay = AppOverlay()
    var body: some View {
        GeometryReader { g in
            let vh = min(g.size.height, g.size.width * 9 / 16), vw = vh * 16 / 9
            let ox = (g.size.width - vw) / 2, oy = (g.size.height - vh) / 2
            TimelineView(.animation) { _ in
                Canvas { ctx, _ in
                    var f = runner.demo
                    f.time = max(f.time, runner.now)
                    f.rightHanded = runner.rightHanded
                    ctx.withCGContext { cg in
                        cg.translateBy(x: ox, y: oy); cg.scaleBy(x: vw / 1280, y: vh / 720)
                        overlay.doubles = runner.doubles; overlay.stepTime = runner.demo.time
                        let ps = runner.player?.currentItem?.presentationSize ?? .zero
                        overlay.imageMap = AppOverlay.imageMap(video: ps.width > 0 ? ps : CGSize(width: 1280, height: 720),
                                                               area: CGRect(origin: .zero, size: g.size), box: CGRect(x: ox, y: oy, width: vw, height: vh))
                        overlay.draw(cg, layers, f, tutor: runner.tutorState)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct LivePlayView: View {
    let item: VideoItem
    @State var round = 0
    @Environment(\.dismiss) var dismiss
    private let tl: OverlayTimeline?
    init(item: VideoItem) {
        self.item = item
        let u = UserDefaults.standard
        tl = OverlayTimeline.load(item, rightHanded: u.object(forKey: "rightHanded") == nil ? true : u.bool(forKey: "rightHanded"))
    }
    var body: some View {
        Group {
            if let tl { TimelinePlayRound(item: item, tl: tl, done: { setLandscape(false); dismiss() }) }
            else { LivePlayRound(item: item, again: { round += 1 }, done: { setLandscape(false); dismiss() }).id(round) }
        }
            .onAppear { preferLandscape(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { preferLandscape() } }
    }
}

struct LivePlayRound: View {
    @EnvironmentObject var lib: Library
    let item: VideoItem
    let again: () -> Void
    let done: () -> Void
    @StateObject var runner: SessionRunner
    @State var showBar = false
    @State var paused = false
    @State var ended = false
    @State var closing = false
    @State var shown = Shown()
    @State var holding = false
    @State var fg = false
    @State var preparing = false
    @State var endObs: NSObjectProtocol?
    init(item: VideoItem, again: @escaping () -> Void, done: @escaping () -> Void) {
        self.item = item; self.again = again; self.done = done
        let u = UserDefaults.standard
        _runner = StateObject(wrappedValue: SessionRunner(source: .file, videoURL: Library.url(item.file), rightHanded: u.object(forKey: "rightHanded") == nil ? true : u.bool(forKey: "rightHanded"), mph: u.bool(forKey: "mph"), tutorMode: true, demoID: "board", doubles: item.doubles, voiceOn: true))
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let p = runner.player { PlayerLayerView(player: p).ignoresSafeArea() }
            LayerCanvas(runner: runner, layers: lib.layers).ignoresSafeArea()
            VideoChrome(tl: {
                ChromeButton(icon: "xmark") { finish(then: done) }
            }, bl: {
                ChromeButton(icon: "square.3.layers.3d", label: "图层") { withAnimation { showBar.toggle() } }
            }, tr: {
                ChromeChip(text: runner.ready ? (paused ? "已暂停" : "AI 分析") : "加载中", dot: runner.ready && !paused ? Color.okGreen : nil)
            }, br: {
                if runner.ready && !ended {
                    ChromeButton(icon: paused ? "play.fill" : "pause.fill") { paused.toggle(); if paused { runner.player?.pause() } else { runner.player?.play() } }
                }
            }, showBar: showBar, closeBar: { withAnimation { showBar = false } })
            if !runner.ready {
                Text(runner.status).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10).glass(20, dark: true)
            }
            if ended {
                HStack(spacing: 12) {
                    Text("播放完毕").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    Button("再看一遍") { finish(then: again) }.font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 16).padding(.vertical, 9).background(Capsule().fill(Color.lime))
                    Button("关闭") { finish(then: done) }.font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 9).glass(20, dark: true)
                }
                .padding(12).glass(24, dark: true)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .onAppear { shown.on = true; if !shown.started { shown.started = true; shown.boot = Task { await boot() } }; Awake.hold(); runner.splitOn = lib.layers.contains(.cue); runner.callOn = lib.layers.contains(.call) }
        .onChange(of: lib.layers) { _, l in runner.splitOn = l.contains(.cue); runner.callOn = l.contains(.call) }
        .onDisappear {
            Awake.release()
            shown.on = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if !shown.on && !shown.closed { finish(then: {}) } }
        }
        .statusBarHidden()
    }
    func boot() async {
        fg = true
        MadeJob.foreground()
        runner.status = "等后台 AI 任务停下…"
        do { try await HeavyGate.shared.acquire() } catch { letGo(); return }
        runner.status = "正在加载模型…"
        if closing || Task.isCancelled { await HeavyGate.shared.release(); letGo(); return }
        holding = true
        preparing = true
        await runner.prepare()
        preparing = false
        if closing || Task.isCancelled {
            _ = await runner.stop()
            if holding { holding = false; await HeavyGate.shared.release() }
            letGo()
            return
        }
        runner.start()
        endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: runner.player?.currentItem, queue: .main) { _ in withAnimation { ended = true } }
    }
    func finish(then next: @escaping () -> Void) {
        shown.closed = true
        shown.boot?.cancel()
        guard !closing else { return }
        closing = true
        if let endObs { NotificationCenter.default.removeObserver(endObs) }
        runner.player?.pause()
        if preparing { next(); return }
        Task {
            _ = await runner.stop()
            if holding { holding = false; await HeavyGate.shared.release(); letGo() }
            next()
        }
    }
    func letGo() {
        guard fg else { return }
        fg = false
        MadeJob.background(lib: lib)
    }
}

@MainActor final class LayerRender: ObservableObject {
    @Published var progress: Double?
    @Published var message: String?
    @Published var queued = false
    @Published var file: URL?
    private var task: Task<Void, Never>?
    struct Fail: LocalizedError { let errorDescription: String? }

    func start(_ item: VideoItem, layers: OverlayLayers, rh: Bool, mph: Bool, lib: Library) {
        guard progress == nil else { return }
        progress = 0; message = nil
        let heavy = OverlayTimeline.load(item, rightHanded: rh) == nil
        task = Task {
            if heavy {
                queued = true
                MadeJob.foreground()
                do { try await HeavyGate.shared.acquire() } catch {
                    MadeJob.background(lib: lib)
                    queued = false; progress = nil; message = "已停止"
                    return
                }
                queued = false
            }
            Awake.hold()
            do {
                let u = try await Self.render(item, layers: layers, rh: rh, mph: mph) { p in Task { @MainActor in if self.progress != nil { self.progress = p } } }
                let ok = await Self.saveToPhotos(u)
                file = u
                message = ok ? "已保存到相册" : "已导出，但没能存入相册（请在设置里允许访问相册）"
            } catch {
                message = Task.isCancelled ? "已停止" : error.localizedDescription
            }
            progress = nil
            Awake.release()
            if heavy { await HeavyGate.shared.release(); MadeJob.background(lib: lib) }
        }
    }
    func stop() { task?.cancel() }

    nonisolated static func saveToPhotos(_ u: URL) async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in
                guard st == .authorized || st == .limited else { c.resume(returning: false); return }
                PHPhotoLibrary.shared().performChanges({ PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: u) }) { ok, _ in c.resume(returning: ok) }
            }
        }
    }

    nonisolated static func render(_ item: VideoItem, layers: OverlayLayers, rh: Bool, mph: Bool, report: @escaping (Double) -> Void) async throws -> URL {
        let src = Library.url(item.file)
        let asset = AVURLAsset(url: src)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Fail(errorDescription: "视频里没有画面") }
        let fps = Double(try await track.load(.nominalFrameRate)), size = try await track.load(.naturalSize)
        let total = max(1, CMTimeGetSeconds(try await asset.load(.duration)))
        let tl = OverlayTimeline.load(item, rightHanded: rh)
        var p: Processor?
        if tl == nil {
            let engine = try await Engine(modelsDir: EnginePaths.models)
            var tutor: Tutor?
            if let tm = TutorModels(path: EnginePaths.tutor + "/tutor.json") { tutor = Tutor(models: tm, lefty: !rh) }
            p = Processor(engine: engine, rightHanded: rh, mph: mph, fps: fps, size: size, tutor: tutor, doubles: item.doubles, demoID: "board")
            engine.wantPose = true
        }
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        out.alwaysCopiesSampleData = false
        reader.add(out); reader.startReading()
        let W = size.height >= 1000 ? 1920 : 1280, H = W * 9 / 16
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent("yuguai_layers_raw.mp4")
        let dst = Library.url("\(item.id.uuidString)_layers.mp4")
        try? FileManager.default.removeItem(at: raw); try? FileManager.default.removeItem(at: dst)
        let w = try AVAssetWriter(outputURL: raw, fileType: .mp4)
        let vin = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
                                                                         AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: W > 1280 ? 14_000_000 : 8_000_000]])
        vin.expectsMediaDataInRealTime = false
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vin, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                                                                                            kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        w.add(vin); w.startWriting(); w.startSession(atSourceTime: .zero)
        let ci = CIContext(options: [.cacheIntermediates: false])
        let overlay = AppOverlay()
        overlay.doubles = item.doubles
        let stride = Engine.stride(fps: fps)
        var frame = DemoFrame(), ts: TutorState?
        var i = 0
        while !Task.isCancelled, let sb = out.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sb) {
            defer { i += 1 }
            let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
            if let tl {
                let fr = tl.frame(at: t, shots: shotsShown(item.shots, from: item.unit), rightHanded: rh, mph: mph)
                frame = fr.frame; ts = fr.tutor; overlay.score = fr.score; overlay.stepTime = fr.stepTime
                if layers.contains(.score), let i = tl.index(at: t), let sc = fr.score {
                    let sd = tl.sides(at: i)
                    overlay.scoreNames = [OverlayTimeline.cardName(sc.aNear ? sd.near : sd.far, players: item.players) ?? "选手 A",
                                          OverlayTimeline.cardName(sc.aNear ? sd.far : sd.near, players: item.players) ?? "选手 B"]
                }
            } else if let p {
                if fps <= 60 || i % max(1, Int((fps / 60).rounded())) == 0 { await p.addFrame(pb, time: t) }
                if i % stride == 0 {
                    let r = await p.step(pb, index: i, time: t)
                    if let s = r.3 { ts = s }
                    await p.settle()
                    frame = await p.demoFrame(); overlay.stepTime = frame.time
                }
            }
            while !vin.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 2_000_000) }
            guard let pool = ad.pixelBufferPool else { continue }
            var ob: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &ob)
            guard let ob else { continue }
            let img = CIImage(cvPixelBuffer: pb)
            let sc = min(CGFloat(W) / img.extent.width, CGFloat(H) / img.extent.height)
            let fit = img.transformed(by: CGAffineTransform(scaleX: sc, y: sc))
            let dx = (CGFloat(W) - fit.extent.width) / 2, dy = (CGFloat(H) - fit.extent.height) / 2
            let placed = fit.transformed(by: CGAffineTransform(translationX: dx, y: dy)).composited(over: CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: W, height: H)))
            ci.render(placed, to: ob)
            CVPixelBufferLockBaseAddress(ob, [])
            if let base = CVPixelBufferGetBaseAddress(ob),
               let cg = CGContext(data: base, width: W, height: H, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(ob), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) {
                cg.translateBy(x: 0, y: CGFloat(H)); cg.scaleBy(x: 1, y: -1)
                cg.scaleBy(x: CGFloat(W) / 1280, y: CGFloat(H) / 720)
                let out = CGRect(x: 0, y: 0, width: W, height: H)
                overlay.imageMap = AppOverlay.imageMap(video: img.extent.size, area: out, box: out)
                var f = frame; f.time = max(f.time, t); f.rightHanded = rh
                overlay.draw(cg, layers, f, tutor: ts)
            }
            CVPixelBufferUnlockBaseAddress(ob, [])
            ad.append(ob, withPresentationTime: CMSampleBufferGetPresentationTimeStamp(sb))
            if i % 30 == 0 { report(min(0.97, t / total)) }
        }
        vin.markAsFinished()
        await w.finishWriting()
        if Task.isCancelled { try? FileManager.default.removeItem(at: raw); throw Fail(errorDescription: "已停止") }
        guard w.status == .completed else { throw Fail(errorDescription: "导出失败") }
        let comp = AVMutableComposition()
        let v = AVURLAsset(url: raw)
        if let vt = try await v.loadTracks(withMediaType: .video).first, let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let d = try await v.load(.duration)
            try cv.insertTimeRange(CMTimeRange(start: .zero, duration: d), of: vt, at: .zero)
            if let at = try await asset.loadTracks(withMediaType: .audio).first, let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try? ca.insertTimeRange(CMTimeRange(start: .zero, duration: min(d, try await asset.load(.duration))), of: at, at: .zero)
            }
        }
        guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough) else { throw Fail(errorDescription: "导出失败") }
        try await ex.export(to: dst, as: .mp4)
        try? FileManager.default.removeItem(at: raw)
        report(1)
        return dst
    }
}

struct LayerExportSheet: View {
    @EnvironmentObject var lib: Library
    let item: VideoItem
    @StateObject var job = LayerRender()
    @State var layers: OverlayLayers = []
    func shown(_ l: OverlayLayers) -> Bool { layers.contains(l) && (l != .path || layers.contains(.court)) }
    func toggle(_ l: OverlayLayers) {
        if shown(l) { layers.remove(l) } else { layers.insert(l); if l == .path { layers.insert(.court) } }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("导出带图层的视频").font(.system(size: 19, weight: .bold)).frame(maxWidth: .infinity).padding(.top, 22)
            Text("选择要显示的图层，导出后保存到相册。").font(.system(size: 15)).foregroundStyle(Color.sub)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(LayerInfo.all) { l in
                    let on = shown(l.layer)
                    Button { toggle(l.layer) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: l.icon).font(.system(size: 18, weight: .semibold))
                            Text(l.name).font(.system(size: 14.5, weight: .semibold))
                        }
                        .foregroundStyle(on ? Color.ink : Color.primary)
                        .frame(maxWidth: .infinity).frame(height: 70)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? Color.lime : Color.field))
                    }
                    .buttonStyle(.plain)
                    .disabled(job.progress != nil)
                }
            }
            if let p = job.progress {
                ProgressView(value: p).tint(Color.okGreen)
                Text(job.queued ? "排队中：等上一个 AI 任务做完…" : "导出中 \(Int(p * 100))% · 导出时请别锁屏、别离开这一页").font(.system(size: 15)).foregroundStyle(Color.sub)
                Button { job.stop() } label: {
                    Label("停止", systemImage: "stop.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.red).frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(Color.field))
                }
            } else {
                if let m = job.message {
                    HStack {
                        Text(m).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(m == "已保存到相册" ? Color.okGreen : Color.orange)
                        Spacer()
                        if let u = job.file, FileManager.default.fileExists(atPath: u.path) {
                            ShareLink(item: u) { Label("分享", systemImage: "square.and.arrow.up").font(.system(size: 15.5, weight: .semibold)) }
                        }
                    }
                }
                Button { job.start(item, layers: layers, rh: lib.rightHanded, mph: lib.mph, lib: lib) } label: {
                    Label("开始导出", systemImage: "square.and.arrow.down").font(.system(size: 17, weight: .bold)).foregroundStyle(Color(.systemBackground)).frame(maxWidth: .infinity).frame(height: 54).background(Capsule().fill(Color.primary))
                }
                .disabled(layers.isEmpty)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .interactiveDismissDisabled(job.progress != nil)
        .onAppear { layers = lib.layers.subtracting([.cue, .call]) }
    }
}

struct VideoChrome<TL: View, BL: View, TR: View, BR: View>: View {
    @ViewBuilder let tl: () -> TL
    @ViewBuilder let bl: () -> BL
    @ViewBuilder let tr: () -> TR
    @ViewBuilder let br: () -> BR
    let showBar: Bool
    var closeBar: () -> Void = {}
    var body: some View {
        GeometryReader { g in
            let W = g.size.width, H = g.size.height
            let vh = min(H, W * 9 / 16), vw = vh * 16 / 9
            let side = (W - vw) / 2, top = (H - vh) / 2
            ZStack {
                if side >= 56 {
                    VStack(spacing: 10) { tl(); Spacer(minLength: 0); bl() }
                        .padding(.vertical, 28)
                        .frame(width: side, height: H).position(x: side / 2, y: H / 2)
                    VStack(spacing: 10) { tr(); Spacer(minLength: 0); br() }
                        .padding(.vertical, 28)
                        .frame(width: side, height: H).position(x: W - side / 2, y: H / 2)
                    if showBar {
                        LayerBar().frame(width: vw - 40).position(x: W / 2, y: H - 96)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                } else {
                    let band = max(top, 60)
                    HStack(spacing: 10) { tl(); tr(); Spacer(minLength: 0); br() }
                        .padding(.horizontal, 16)
                        .frame(width: W).position(x: W / 2, y: max(band - 34, 50))
                    HStack { bl(); Spacer(minLength: 0) }
                        .padding(.horizontal, 16)
                        .frame(width: W).position(x: W / 2, y: min(H - 80, top + vh + max(40, (H - top - vh) / 2)))
                    if showBar {
                        LayerBar().padding(.horizontal, 12).frame(width: W).position(x: W / 2, y: min(top + vh + 40, H - 150))
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

struct ChromeChip: View {
    let text: String
    var dot: Color? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
            Text(text).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 6).glass(14, dark: true)
    }
}

struct ChromeButton: View {
    let icon: String
    var label: String? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 17, weight: .bold))
                if let label { Text(label).font(.system(size: 11.5, weight: .semibold)) }
            }
            .foregroundStyle(.white).frame(width: 50, height: 50).glass(25, dark: true)
        }
    }
}
