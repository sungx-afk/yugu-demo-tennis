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
    static let trail = LayerInfo(id: 11, layer: .trail, name: "球轨迹", icon: "point.topleft.down.curvedto.point.bottomright.up")
}

struct LayerBar: View {
    @EnvironmentObject var lib: Library
    @ObservedObject var account = Account.shared
    var train = false
    var body: some View {
        let set = train ? lib.trainLayers : lib.layers
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(train ? LayerInfo.all.filter { $0.layer != .speed && $0.layer != .score } : LayerInfo.all) { l in
                    let locked = l.layer == .speed && !account.isMember
                    let on = lib.layerShown(l.layer, train: train) && !locked
                    let waiting = l.layer == .path && set.contains(.path) && !set.contains(.court)
                    Button {
                        if locked { _ = account.unlock(.speed); return }
                        withAnimation(.spring(duration: 0.25)) { lib.toggleLayer(l.layer, train: train) }
                    } label: {
                        HStack(spacing: 6) { Image(systemName: locked ? "lock.fill" : l.icon); Text(waiting ? l.name + " · 需球场图" : l.name) }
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

@MainActor final class LayerRender: ObservableObject {
    @Published var progress: Double?
    @Published var message: String?
    @Published var queued = false
    @Published var file: URL?
    private var task: Task<Void, Never>?
    struct Fail: LocalizedError { let errorDescription: String? }

    func start(_ req: PlayRequest, layers: OverlayLayers, rh: Bool, mph: Bool, lib: Library, save: Bool) {
        guard progress == nil else { return }
        progress = 0; message = nil; file = nil
        task = Task {
            Awake.hold()
            defer { Awake.release() }
            do {
                let u: URL
                if layers.isEmpty { u = req.url }
                else { u = try await Self.render(req, layers: layers, rh: rh, mph: mph) { p in Task { @MainActor in if self.progress != nil { self.progress = p } } } }
                if save {
                    let ok = await Self.saveToPhotos(u)
                    message = ok ? "已保存到相册" : "没能存入相册，请在设置里允许访问相册"
                }
                progress = nil
                file = u
            } catch {
                message = Task.isCancelled ? "已停止" : error.localizedDescription
                progress = nil
            }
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

    nonisolated static func render(_ req: PlayRequest, layers: OverlayLayers, rh: Bool, mph: Bool, report: @escaping (Double) -> Void) async throws -> URL {
        let item = req.item
        guard let tl = OverlayTimeline.load(item, rightHanded: rh) else { throw Fail(errorDescription: "这个视频需要重新分析后才能导出图层") }
        let asset = AVURLAsset(url: req.url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Fail(errorDescription: "视频里没有画面") }
        let size = try await track.load(.naturalSize)
        let total = max(1, CMTimeGetSeconds(try await asset.load(.duration)))
        let map = ClipMap(req.segments, total: item.duration > 0 ? item.duration : .infinity)
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        out.alwaysCopiesSampleData = false
        reader.add(out)
        guard reader.startReading() else { throw Fail(errorDescription: "视频读不出来") }
        let W = size.height >= 1000 ? 1920 : 1280, H = W * 9 / 16
        let tag = UUID().uuidString.prefix(6)
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent("yuguai_layers_raw_\(tag).mp4")
        let dst = Library.url("\(item.id.uuidString)_layers_\(tag).mp4")
        try? FileManager.default.removeItem(at: raw)
        for n in (try? FileManager.default.contentsOfDirectory(atPath: Library.dir.path)) ?? [] where n.hasPrefix("\(item.id.uuidString)_layers") { try? FileManager.default.removeItem(at: Library.url(n)) }
        let w = try AVAssetWriter(outputURL: raw, fileType: .mp4)
        let vin = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
                                                                         AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: W > 1280 ? 10_000_000 : 6_000_000]])
        vin.expectsMediaDataInRealTime = false
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vin, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                                                                                            kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        w.add(vin)
        guard w.startWriting() else { throw Fail(errorDescription: "导出失败") }
        w.startSession(atSourceTime: .zero)
        let ci = CIContext(options: [.cacheIntermediates: false])
        let black = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: W, height: H))
        let overlay = AppOverlay()
        overlay.doubles = item.doubles
        overlay.balls = tl.balls ?? []
        let shots = shotsShown(item.shots, from: item.unit)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        var i = 0
        while !Task.isCancelled, let sb = out.copyNextSampleBuffer() {
            guard let pb = CMSampleBufferGetImageBuffer(sb) else { continue }
            defer { i += 1 }
            let pts = CMSampleBufferGetPresentationTimeStamp(sb)
            let t = CMTimeGetSeconds(pts)
            while !vin.isReadyForMoreMediaData && !Task.isCancelled && w.status == .writing { try? await Task.sleep(nanoseconds: 2_000_000) }
            guard w.status == .writing else { break }
            guard let pool = ad.pixelBufferPool else { continue }
            var ob: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &ob)
            guard let ob else { continue }
            autoreleasepool {
                let img = CIImage(cvPixelBuffer: pb)
                let sc = min(CGFloat(W) / img.extent.width, CGFloat(H) / img.extent.height)
                let fit = img.transformed(by: CGAffineTransform(scaleX: sc, y: sc))
                let dx = (CGFloat(W) - fit.extent.width) / 2, dy = (CGFloat(H) - fit.extent.height) / 2
                ci.render(fit.transformed(by: CGAffineTransform(translationX: dx, y: dy)).composited(over: black), to: ob)
                guard let s = map.source(t) else { return }
                let fr = tl.frame(at: s, shots: shots, rightHanded: rh, mph: mph)
                overlay.score = fr.score; overlay.stepTime = fr.stepTime
                if layers.contains(.score), let k = tl.index(at: s), let scr = fr.score {
                    let sd = tl.sides(at: k)
                    overlay.scoreNames = [OverlayTimeline.cardName(scr.aNear ? sd.near : sd.far, players: item.players) ?? "选手 A",
                                          OverlayTimeline.cardName(scr.aNear ? sd.far : sd.near, players: item.players) ?? "选手 B"]
                }
                CVPixelBufferLockBaseAddress(ob, [])
                defer { CVPixelBufferUnlockBaseAddress(ob, []) }
                guard let base = CVPixelBufferGetBaseAddress(ob),
                      let cg = CGContext(data: base, width: W, height: H, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(ob), space: space,
                                         bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) else { return }
                cg.translateBy(x: 0, y: CGFloat(H)); cg.scaleBy(x: 1, y: -1)
                cg.scaleBy(x: CGFloat(W) / 1280, y: CGFloat(H) / 720)
                let area = CGRect(x: 0, y: 0, width: W, height: H)
                overlay.imageMap = AppOverlay.imageMap(video: img.extent.size, area: area, box: area)
                var f = fr.frame; f.time = max(f.time, s); f.rightHanded = rh
                overlay.draw(cg, layers, f, tutor: fr.tutor)
            }
            if !ad.append(ob, withPresentationTime: pts) { break }
            if i % 30 == 0 { report(min(0.97, t / total)) }
        }
        reader.cancelReading()
        if Task.isCancelled { vin.markAsFinished(); w.cancelWriting(); try? FileManager.default.removeItem(at: raw); throw Fail(errorDescription: "已停止") }
        vin.markAsFinished()
        await w.finishWriting()
        guard w.status == .completed else { try? FileManager.default.removeItem(at: raw); throw Fail(errorDescription: "导出失败：\(w.error?.localizedDescription ?? "写入出错")") }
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

struct VideoChrome<TL: View, BL: View, TR: View, BR: View>: View {
    @ViewBuilder let tl: () -> TL
    @ViewBuilder let bl: () -> BL
    @ViewBuilder let tr: () -> TR
    @ViewBuilder let br: () -> BR
    let showBar: Bool
    var closeBar: () -> Void = {}
    var train = false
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
                        LayerBar(train: train).frame(width: vw - 40).position(x: W / 2, y: H - 96)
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
                        LayerBar(train: train).padding(.horizontal, 12).frame(width: W).position(x: W / 2, y: min(top + vh + 40, H - 150))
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
