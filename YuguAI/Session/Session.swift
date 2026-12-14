import AVFoundation
import CoreImage
import Photos
import SwiftUI
import UIKit
import YuguAIKit

enum SourceKind { case camera, file }

enum EnginePaths {
    static var models: String { YuguAIKitResources.modelsDir }
    static var tutor: String { YuguAIKitResources.tutorDir }
}

struct SessionResult {
    var duration: Double
    var summary: SessionSummary
    var shots: [ShotRecord]
    var videoPath: String?
}

actor Processor {
    let engine: Engine
    let logic = SessionLogic()
    let fps: Double
    let tutor: Tutor?
    let demo: Bool
    let builder: DemoBuilder?
    private var pendingFocus: [(FocusRequest, CGRect)] = []
    private var queue: [(Observation, Double)] = []
    private var bouncePending = false, draining = false
    private var hintsOut: [Tutor.Hint] = []
    var collectReplay = false
    let replayTrack = ReplayTrack()

    init(engine: Engine, rightHanded: Bool, mph: Bool, fps: Double, size: CGSize, tutor: Tutor?, doubles: Bool, demoID: String?) {
        self.engine = engine; self.fps = fps; self.tutor = tutor; self.demo = demoID != nil
        builder = demoID.map { DemoBuilder(id: $0, rightHanded: rightHanded, mph: mph) }
        if doubles { engine.singles = false; logic.doubles = true }
        let ys = Library.youSideSetting
        if doubles, ys >= 0 { engine.youSide = ys }
        logic.rightHanded = rightHanded; logic.mph = mph
        logic.fps = fps; logic.stride = Engine.stride(fps: fps); logic.frameSize = size
        logic.imageToCourt = { [engine] in engine.imageToCourt }
    }

    func addFrame(_ buf: CVPixelBuffer, time: Double) { engine.addFrame(copyPixelBuffer(buf), time: time) }
    func setLatency(_ s: Double) { tutor?.latency = s }
    func enableReplay() { collectReplay = true; engine.wantPose = true }
    func poseOnly(_ buf: CVPixelBuffer, time: Double) async {
        guard collectReplay, let near = replayTrack.lastNear, let p = await engine.poseOnly(native: buf, time: time, near: near) else { return }
        replayTrack.addPose(time, p, box: near, H: replayTrack.lastH)
    }
    func replayData() async -> (ReplayTrack, [ShotRecord]) { await settle(); logic.finish(); return (replayTrack, logic.shots) }

    func step(_ buf: CVPixelBuffer, index: Int, time: Double) async -> (PanelState, Observation?, [Tutor.Hint], TutorState?) {
        guard let obs = try? await engine.push(native: buf, index: index, time: time) else { return (logic.state, nil, [], tutor?.state) }
        if collectReplay { replayTrack.add(obs) }
        queue.append((obs, time))
        await drain()
        let h = hintsOut; hintsOut = []
        return (logic.state, obs, h, tutor?.state)
    }

    private func drain() async {
        guard !draining else { return }
        draining = true
        while !bouncePending, !queue.isEmpty {
            let (obs, now) = queue.removeFirst()
            if let ok = engine.setupOK, ok != logic.setupOK { logic.setupOK = ok }
            logic.update(obs)
            if let builder { await builder.build(obs, engine: engine, logic: logic, tutor: tutor?.state) }
            if let tutor {
                tutor.doubles = logic.doubles; tutor.voiceSide = engine.youSide ?? 1
                let hints = tutor.update(obs)
                if let builder { for h in hints { builder.hint(h, t: obs.time) } }
                tutor.check(shots: logic.shots, now: obs.time); tutor.setDots(logic.state.dots)
                hintsOut += hints
            }
            await windows(time: now)
        }
        draining = false
    }

    private func bounceDone(_ r: BounceWindowResult, _ fr: FocusRequest, time: Double) async {
        logic.setBounceResult(r, eventId: fr.eventId)
        builder?.bounce(time, r, fr.crop, engine: engine, trigger: fr.trigger)
        await shotWindows(time: time)
        bouncePending = false
        await drain()
    }

    func settle() async {
        while bouncePending || !queue.isEmpty {
            await drain()
            if bouncePending || draining { try? await Task.sleep(nanoseconds: 5_000_000) }
        }
    }

    private func windows(time: Double) async {
        if let wp = logic.wantsPlayers {
            let bx = await engine.players(hitSide: wp.side, hitImage: wp.image)
            logic.setPlayers(bx, at: time)
            if let builder, let h = bx.first(where: { $0.isHitter }) { builder.hitter(time, h.rect) }
        }
        if let fr = logic.focusRequest {
            if fr.bounce {
                let job = engine.prepareBounceWindow(trigger: fr.trigger, courtSide: fr.courtSide, crop: fr.crop, fps: fps)
                bouncePending = true
                Task.detached(priority: .utility) { [weak self] in
                    let r = await job()
                    await self?.bounceDone(r, fr, time: time)
                }
                return
            } else if let crop = logic.shotCrop(for: fr) { pendingFocus.append((fr, crop)) }
        }
        await shotWindows(time: time)
    }

    private func shotWindows(time: Double) async {
        while let (fr, crop) = pendingFocus.first, time >= fr.trigger + fr.extra {
            pendingFocus.removeFirst()
            let r = await engine.runShotWindow(trigger: fr.trigger, courtSide: fr.courtSide, crop: crop, fps: fps, extra: fr.extra)
            logic.setShotResult(r, eventId: fr.eventId)
            builder?.contact(r, side: fr.courtSide, crop: crop, engine: engine)
        }
        if logic.rallyEnded { engine.forceCourtUpdate = true }
    }

    func finish() async -> (SessionSummary, [ShotRecord]) { await settle(); logic.finish(); return (logic.summary(), logic.shots) }
    func demoFrame() -> DemoFrame { builder?.df ?? DemoFrame() }
    func still(at t: Double, crop: CGRect, maxWidth: Int) -> CGImage? { engine.still(at: t, crop: crop, maxWidth: maxWidth) }
}

func copyPixelBuffer(_ src: CVPixelBuffer) -> CVPixelBuffer {
    let w = CVPixelBufferGetWidth(src), h = CVPixelBufferGetHeight(src)
    var p: CVPixelBuffer?
    CVPixelBufferCreate(nil, w, h, CVPixelBufferGetPixelFormatType(src), [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &p)
    guard let dst = p else { return src }
    CVPixelBufferLockBaseAddress(src, .readOnly); CVPixelBufferLockBaseAddress(dst, [])
    let sr = CVPixelBufferGetBytesPerRow(src), dr = CVPixelBufferGetBytesPerRow(dst)
    if let sb = CVPixelBufferGetBaseAddress(src), let db = CVPixelBufferGetBaseAddress(dst) {
        copyRows(db, dr, sb, sr, h, min(sr, dr))
    }
    CVPixelBufferUnlockBaseAddress(dst, []); CVPixelBufferUnlockBaseAddress(src, .readOnly)
    return dst
}

final class HintPlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var bufs: [String: AVAudioPCMBuffer] = [:]
    var outputLatency: Double { AVAudioSession.sharedInstance().outputLatency + AVAudioSession.sharedInstance().ioBufferDuration }
    init() {
        let ses = AVAudioSession.sharedInstance()
        try? ses.setCategory(.playback, mode: .default, options: [.duckOthers])
        try? ses.setPreferredIOBufferDuration(0.005)
        try? ses.setActive(true)
        var fmt: AVAudioFormat?
        for n in ["dian", "zheng", "fan"] {
            guard let f = try? AVAudioFile(forReading: URL(fileURLWithPath: EnginePaths.tutor + "/\(n).wav")),
                  let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { continue }
            try? f.read(into: b); bufs[n] = b; fmt = f.processingFormat
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: fmt)
        try? engine.start(); node.play()
    }
    func play(_ name: String, hostSeconds: Double?) {
        guard let b = bufs[name] else { return }
        if !engine.isRunning { try? engine.start(); node.play() }
        let now = CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock()))
        if let s = hostSeconds, s - outputLatency > now + 0.005 {
            node.scheduleBuffer(b, at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: s - outputLatency)), options: .interrupts)
        } else {
            node.scheduleBuffer(b, at: nil, options: .interrupts)
        }
    }
}

final class CameraSource: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera")
    private var writer: AVAssetWriter?, vIn: AVAssetWriterInput?, aIn: AVAssetWriterInput?
    private var audioOut: AVCaptureAudioDataOutput?
    private(set) var fileURL: URL?
    var record = false
    var onFrame: ((CVPixelBuffer, Double) -> Void)?

    func start() {
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        if let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) {
            session.addInput(input)
            try? dev.lockForConfiguration()
            dev.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            dev.unlockForConfiguration()
        }
        let out = AVCaptureVideoDataOutput()
        out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(out) { session.addOutput(out) }
        out.connection(with: .video)?.videoRotationAngle = 0
        if let mic = AVCaptureDevice.default(for: .audio), let mi = try? AVCaptureDeviceInput(device: mic), session.canAddInput(mi) {
            session.addInput(mi)
            let ao = AVCaptureAudioDataOutput(); ao.setSampleBufferDelegate(self, queue: queue)
            if session.canAddOutput(ao) { session.addOutput(ao); audioOut = ao }
        }
        session.commitConfiguration()
        DispatchQueue.global().async { self.session.startRunning() }
    }

    func stop() async -> URL? {
        session.stopRunning()
        let (w, v, a, u) = queue.sync { () -> (AVAssetWriter?, AVAssetWriterInput?, AVAssetWriterInput?, URL?) in
            let r = (writer, vIn, aIn, fileURL); writer = nil; return r
        }
        guard let w, let u, w.status == .writing else { return nil }
        v?.markAsFinished(); a?.markAsFinished()
        await w.finishWriting()
        guard w.status == .completed else { return nil }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in
                guard st == .authorized || st == .limited else { c.resume(); return }
                PHPhotoLibrary.shared().performChanges({ PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: u) }) { _, _ in c.resume() }
            }
        }
        return u
    }

    private func startWriter(_ sb: CMSampleBuffer, _ pb: CVPixelBuffer) {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("camera_\(Int(Date().timeIntervalSince1970)).mp4")
        guard let w = try? AVAssetWriter(outputURL: u, fileType: .mp4) else { return }
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: CVPixelBufferGetWidth(pb), AVVideoHeightKey: CVPixelBufferGetHeight(pb)])
        v.expectsMediaDataInRealTime = true
        w.add(v)
        var a: AVAssetWriterInput?
        if audioOut != nil {
            let ai = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000])
            ai.expectsMediaDataInRealTime = true
            if w.canAdd(ai) { w.add(ai); a = ai }
        }
        guard w.startWriting() else { return }
        w.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sb))
        writer = w; vIn = v; aIn = a; fileURL = u
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOut {
            if let a = aIn, writer?.status == .writing, a.isReadyForMoreMediaData { a.append(sb) }
            return
        }
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        if record && writer == nil && fileURL == nil { startWriter(sb, pb) }
        if let v = vIn, writer?.status == .writing, v.isReadyForMoreMediaData { v.append(sb) }
        onFrame?(pb, CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb)))
    }
}

@MainActor final class SessionRunner: ObservableObject {
    @Published var status = "正在加载模型…"
    @Published var ready = false
    @Published var tutorState: TutorState?
    @Published var demo = DemoFrame()
    @Published var cueSeq = 0
    let source: SourceKind
    let videoURL: URL?
    let rightHanded: Bool, mph: Bool
    let tutorMode: Bool
    let splitLead: Double
    let demoID: String?, doubles: Bool
    let voiceOn: Bool
    var player: AVPlayer?
    let camera = CameraSource()
    var recordCamera = true
    var splitOn = true
    var callOn = true
    private var hints: HintPlayer?
    private var lat: Double?
    private var processor: Processor?
    private var busy = false
    private var task: Task<Void, Never>?
    private var startedAt = Date()

    init(source: SourceKind, videoURL: URL?, rightHanded: Bool, mph: Bool, tutorMode: Bool, splitLead: Double = 0.5, demoID: String? = nil, doubles: Bool = false, voiceOn: Bool = true) {
        self.source = source; self.videoURL = videoURL; self.rightHanded = rightHanded; self.mph = mph; self.tutorMode = tutorMode; self.splitLead = splitLead
        self.voiceOn = voiceOn; self.demoID = demoID; self.doubles = doubles
        hints = HintPlayer()
        if source == .file, let videoURL { player = AVPlayer(url: videoURL) }
    }

    var now: Double {
        switch source {
        case .file: return player?.currentTime().seconds ?? 0
        case .camera: return CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock()))
        }
    }

    func prepare() async {
        do {
            let engine = try await Engine(modelsDir: EnginePaths.models)
            var fps = 30.0, size = CGSize(width: 1280, height: 720)
            if source == .file, let url = videoURL, let tr = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first {
                fps = Double((try? await tr.load(.nominalFrameRate)) ?? 30)
                if let sz = try? await tr.load(.naturalSize) { size = sz }
            }
            guard let tm = TutorModels(path: EnginePaths.tutor + "/tutor.json") else { status = "缺少教练提示模型"; return }
            let tutor = Tutor(models: tm, lefty: !rightHanded)
            tutor.lead = splitLead
            processor = Processor(engine: engine, rightHanded: rightHanded, mph: mph, fps: fps, size: size, tutor: tutor, doubles: doubles, demoID: demoID)
            engine.wantPose = tutorMode
            status = "就绪"; ready = true
        } catch { status = "模型加载失败：\(error.localizedDescription)" }
    }

    func start() {
        guard let processor else { return }
        startedAt = Date()
        switch source {
        case .file: startFile(processor)
        case .camera: startCamera(processor)
        }
    }

    private func apply(_ r: (PanelState, Observation?, [Tutor.Hint], TutorState?)) {
        if let o = r.1 {
            let l = now - o.time
            if l.isFinite, l > 0, l < 2 { lat = lat.map { 0.8 * $0 + 0.2 * l } ?? l }
            if let lat { let total = lat + (hints?.outputLatency ?? 0); Task { await processor?.setLatency(total) } }
        }
        for h in r.2 {
            switch h {
            case .split(let at): if splitOn { playHint("dian", at: at); cueSeq += 1 }
            case .call(let fh, let at, _): if callOn { playHint(fh ? "zheng" : "fan", at: at); cueSeq += 1 }
            }
        }
        if let ts = r.3 { tutorState = ts }
    }

    private func playHint(_ name: String, at: Double) {
        guard voiceOn else { return }
        switch source {
        case .camera: hints?.play(name, hostSeconds: at)
        case .file:
            let host = CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock()))
            hints?.play(name, hostSeconds: host + max(0, at - now))
        }
    }

    private func startFile(_ processor: Processor) {
        guard let url = videoURL, let player else { return }
        player.play()
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let fps = try? await track.load(.nominalFrameRate),
                  let reader = try? AVAssetReader(asset: asset) else { return }
            let stride = Engine.stride(fps: Double(fps))
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            out.alwaysCopiesSampleData = false
            reader.add(out); reader.startReading()
            var i = 0
            while !Task.isCancelled, let sb = out.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sb) {
                defer { i += 1 }
                let tf = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
                if Double(fps) <= 60 || i % max(1, Int((Double(fps) / 60).rounded())) == 0 { await processor.addFrame(pb, time: tf) }
                guard i % stride == 0 else { continue }
                let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
                var clock = await MainActor.run { player.currentTime().seconds }
                if t < clock - 1.5 * Double(stride) / Double(fps) { continue }
                while t > clock && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 3_000_000)
                    clock = await MainActor.run { player.currentTime().seconds }
                }
                let r = await processor.step(pb, index: i, time: t)
                let dfr: DemoFrame? = await processor.demo ? processor.demoFrame() : nil
                await MainActor.run { self?.apply(r); if let dfr { self?.demo = dfr } }
            }
        }
    }

    private func startCamera(_ processor: Processor) {
        var i = 0
        camera.onFrame = { [weak self] pb, t in
            i += 1
            Task { await processor.addFrame(pb, time: t) }
            guard i % Engine.stride(fps: 30) == 0 else { return }
            Task { @MainActor in
                guard let self, !self.busy else { return }
                self.busy = true
                let r = await processor.step(pb, index: i, time: t)
                self.apply(r)
                if self.demoID != nil { self.demo = await processor.demoFrame() }
                self.busy = false
            }
        }
        camera.record = recordCamera
        camera.start()
    }

    func stop() async -> SessionResult? {
        task?.cancel(); player?.pause()
        let camFile = source == .camera ? await camera.stop() : nil
        guard let processor else { return nil }
        let (summary, shots) = await processor.finish()
        return SessionResult(duration: Date().timeIntervalSince(startedAt), summary: summary, shots: shots,
                             videoPath: source == .file ? videoURL?.path : camFile?.path)
    }
}
