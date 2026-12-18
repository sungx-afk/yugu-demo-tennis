import CoreML
import AVFoundation
import CoreImage
import Photos
import YuguAIKit
import SwiftUI
import UIKit

enum SourceKind: String, CaseIterable, Codable { case camera = "Camera", file = "Video file" }

struct MeasureStats: Codable {
    var modelHz: Double = 0
    var stepP50: Double = 0, stepP90: Double = 0
    var droppedPct: Double = 0
    var perModel: [String: Double] = [:]
    var thermal: String = "nominal"
    var batteryStart: Float?, batteryEnd: Float?
}

struct SavedSession: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var duration: Double
    var summary: SessionSummary
    var shots: [ShotRecord]
    var videoPath: String?
    var measure: MeasureStats
}

@MainActor final class AppModel: ObservableObject {
    @Published var rightHanded = true
    @Published var mph = false
    @Published var tutorMode = true
    @Published var splitLead = 0.5
    @Published var demoID: String?
    @Published var voiceOn = ProcessInfo.processInfo.arguments.contains("-voice")
    @Published var coachVoice = 1
    @Published var coachCat = "forehand"
    @Published var recordDemo = false
    @Published var doubles = false
    @Published var source: SourceKind = .file
    @Published var videoURL: URL?
    @Published var sessions: [SavedSession] = []
    private var store: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("sessions.json") }

    init() {
        if let d = try? Data(contentsOf: store), let s = try? JSONDecoder().decode([SavedSession].self, from: d) { sessions = s }
    }
    func save(_ s: SavedSession) {
        sessions.insert(s, at: 0)
        if let d = try? JSONEncoder().encode(sessions) { try? d.write(to: store) }
    }
    nonisolated static var modelsDir: String { YuguAIKitResources.modelsDir }
    nonisolated static var tutorDir: String { YuguAIKitResources.tutorDir }
}

actor Processor {
    let engine: Engine
    let logic = SessionLogic()
    let fps: Double
    private var pendingFocus: [(FocusRequest, CGRect)] = []
    let tutor: Tutor?
    let demo: Bool
    let builder: DemoBuilder?
    init(engine: Engine, rightHanded: Bool, mph: Bool, fps: Double, size: CGSize, tutor: Tutor?, doubles: Bool, demoID: String?, fileSource: Bool = false) {
        self.engine = engine; self.fps = fps; self.tutor = tutor; self.demo = demoID != nil
        builder = demoID.map { DemoBuilder(id: $0, rightHanded: rightHanded, mph: mph) }
        builder?.panCaptions = demoID == "pan" && fileSource
        builder?.logging = ProcessInfo.processInfo.arguments.contains("-measure") || ProcessInfo.processInfo.arguments.contains("-record")
        if doubles || ProcessInfo.processInfo.arguments.contains("-doubles") { engine.singles = false; logic.doubles = true }
        logic.rightHanded = rightHanded && !ProcessInfo.processInfo.arguments.contains("-lefty"); logic.mph = mph
        if ProcessInfo.processInfo.arguments.contains("-opp-lefty") { logic.opponentRightHanded = false }
        logic.fps = fps; logic.stride = Engine.stride(fps: fps); logic.frameSize = size
        logic.imageToCourt = { [engine] in engine.imageToCourt }
    }

    private lazy var dumpURL: URL? = {
        let a = ProcessInfo.processInfo.arguments
        guard let k = a.firstIndex(of: "-dumpobs") else { return nil }
        let name = k + 1 < a.count && !a[k + 1].hasPrefix("-") ? a[k + 1] : "app"
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("obs_\(name).jsonl")
    }()
    private var dumpLines: [String] = []
    private func dumpObs(_ o: Observation) {
        struct Row: Encodable { let t: Double; let H: [Double]?; let boxes: [AppBox]?; let v: VideoStep; let nshots: Int }
        if let d = try? JSONEncoder().encode(Row(t: o.time, H: o.courtToImage, boxes: o.boxes, v: o.video, nshots: logic.shots.count)), let line = String(data: d, encoding: .utf8) {
            dumpLines.append(line)
            if dumpLines.count % 20 == 0, let u = dumpURL { try? dumpLines.joined(separator: "\n").write(to: u, atomically: true, encoding: .utf8) }
        }
    }

    func addFrame(_ buf: CVPixelBuffer, time: Double) {
        let tg0 = DispatchTime.now().uptimeNanoseconds
        let c = copyPixelBuffer(buf)
        engineTiming("g-copy", Double(DispatchTime.now().uptimeNanoseconds - tg0) / 1e6)
        engine.addFrame(c, time: time)
    }
    func setLatency(_ s: Double) { tutor?.latency = s }
    var collectReplay = false
    let replayTrack = ReplayTrack()
    func enableReplay() { collectReplay = true; engine.wantPose = true }
    func poseOnly(_ buf: CVPixelBuffer, time: Double) async {
        guard collectReplay, let near = replayTrack.lastNear, let p = await engine.poseOnly(native: buf, time: time, near: near) else { return }
        replayTrack.addPose(time, p, box: near, H: replayTrack.lastH)
    }
    func finalShots() async -> [ShotRecord] { await settle(); logic.finish(); return logic.shots }
    func replayData() async -> (ReplayTrack, [ShotRecord]) { await settle(); logic.finish(); return (replayTrack, logic.shots) }

    private var queue: [(Observation, Double)] = []
    private var bouncePending = false, draining = false
    private var hintsOut: [Tutor.Hint] = []

    func step(_ buf: CVPixelBuffer, index: Int, time: Double) async -> (PanelState, Observation?, [Tutor.Hint], TutorState?) {
        guard let obs = try? await engine.push(native: buf, index: index, time: time) else { return (logic.state, nil, [], tutor?.state) }
        for f in engine.pollFlights(now: time) { logic.setFlightSpeed(time: f.t, kmh: f.v0, serve: f.serve, onlyServe: f.only) }
        if collectReplay { replayTrack.add(obs) }
        if dumpURL != nil { dumpObs(obs) }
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
            logic.setPlayers(bx)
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
            }
            else if let crop = logic.shotCrop(for: fr) { pendingFocus.append((fr, crop)) }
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
    func demoLog() -> [String] { builder?.log ?? [] }
    func flushDump() { if let u = dumpURL { try? dumpLines.joined(separator: "\n").write(to: u, atomically: true, encoding: .utf8) } }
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
    private var nodes: [String: AVAudioPlayerNode] = [:]
    private var bufs: [String: AVAudioPCMBuffer] = [:]
    var outputLatency: Double { AVAudioSession.sharedInstance().outputLatency + AVAudioSession.sharedInstance().ioBufferDuration }
    init() {
        let ses = AVAudioSession.sharedInstance()
        try? ses.setCategory(.playback, mode: .default, options: [.duckOthers])
        try? ses.setPreferredIOBufferDuration(0.005)
        try? ses.setActive(true)
        for n in ["dian", "ce"] {
            guard let f = try? AVAudioFile(forReading: URL(fileURLWithPath: AppModel.tutorDir + "/\(n).wav")),
                  let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { continue }
            try? f.read(into: b); bufs[n] = b
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: f.processingFormat)
            nodes[n] = node
        }
        try? engine.start(); nodes.values.forEach { $0.play() }
    }
    @discardableResult
    func play(_ name: String, hostSeconds: Double?) -> (Double, Double)? {
        guard let b = bufs[name], let node = nodes[name] else { return nil }
        if !engine.isRunning { try? engine.start(); nodes.values.forEach { $0.play() } }
        let now = CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock()))
        let len = Double(b.frameLength) / b.format.sampleRate
        if let s = hostSeconds, s - outputLatency > now + 0.005 {
            node.scheduleBuffer(b, at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: s - outputLatency)), options: .interrupts)
            return (s, len)
        }
        node.scheduleBuffer(b, at: nil, options: .interrupts)
        return (now + outputLatency, len)
    }
    static var heardByMic: Bool {
        let ear: [AVAudioSession.Port] = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
        return !AVAudioSession.sharedInstance().currentRoute.outputs.contains { ear.contains($0.portType) }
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
    private(set) var latest: CVPixelBuffer?

    private let muteLock = NSLock()
    private var mutes: [(Double, Double)] = []

    func mute(_ a: Double, _ b: Double) {
        muteLock.lock(); mutes.removeAll { $0.1 < a - 10 }; mutes.append((a, b)); muteLock.unlock()
    }

    static func muted(_ sb: CMSampleBuffer, _ w: [(Double, Double)]) -> CMSampleBuffer? {
        guard !w.isEmpty, let fd = CMSampleBufferGetFormatDescription(sb), let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee,
              asbd.mFormatID == kAudioFormatLinearPCM, asbd.mSampleRate > 0 else { return nil }
        let n = CMSampleBufferGetNumSamples(sb), sr = asbd.mSampleRate, fade = 0.01
        let t0 = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb)), t1 = t0 + Double(n) / sr
        let hit = w.filter { $0.0 - fade < t1 && $0.1 + fade > t0 }
        let isF = asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0, bits = Int(asbd.mBitsPerChannel)
        guard n > 0, !hit.isEmpty, (isF && bits == 32) || (!isF && (bits == 16 || bits == 32)) else { return nil }
        let fmt = AVAudioFormat(cmAudioFormatDescription: fd)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        pcm.frameLength = AVAudioFrameCount(n)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sb, at: 0, frameCount: Int32(n), into: pcm.mutableAudioBufferList) == noErr else { return nil }
        func gain(_ t: Double) -> Double { hit.reduce(1.0) { g, x in min(g, min(1, (t < x.0 ? x.0 - t : t > x.1 ? t - x.1 : 0) / fade)) } }
        for buf in UnsafeMutableAudioBufferListPointer(pcm.mutableAudioBufferList) {
            guard let p = buf.mData else { continue }
            let ch = Int(max(1, buf.mNumberChannels)), frames = min(n, Int(buf.mDataByteSize) / (bits / 8) / ch)
            for i in 0..<frames {
                let g = gain(t0 + Double(i) / sr)
                if g >= 1 { continue }
                for c in 0..<ch {
                    let k = i * ch + c
                    if isF { let q = p.assumingMemoryBound(to: Float.self); q[k] *= Float(g) }
                    else if bits == 16 { let q = p.assumingMemoryBound(to: Int16.self); q[k] = Int16(Double(q[k]) * g) }
                    else { let q = p.assumingMemoryBound(to: Int32.self); q[k] = Int32(Double(q[k]) * g) }
                }
            }
        }
        var out: CMSampleBuffer?
        guard CMAudioSampleBufferCreateWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: fd,
                                                              sampleCount: n, presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sb), packetDescriptions: nil, sampleBufferOut: &out) == noErr,
              let out, CMSampleBufferSetDataBufferFromAudioBufferList(out, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: pcm.audioBufferList) == noErr
        else { return nil }
        return out
    }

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
    func halt() { session.stopRunning() }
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
            if let a = aIn, writer?.status == .writing, a.isReadyForMoreMediaData {
                muteLock.lock(); let w = mutes; muteLock.unlock()
                a.append(Self.muted(sb, w) ?? sb)
            }
            return
        }
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        if record && writer == nil && fileURL == nil { startWriter(sb, pb) }
        if let v = vIn, writer?.status == .writing, v.isReadyForMoreMediaData { v.append(sb) }
        latest = pb
        onFrame?(pb, CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb)))
    }
}

@MainActor final class SessionRunner: ObservableObject {
    @Published var status = "正在加载模型…"
    @Published var ready = false
    @Published var state = PanelState()
    @Published var delayMs: Double = 0
    @Published var dropped = 0
    @Published var modelFrames = 0
    @Published var startedAt = Date()
    @Published var tutorState: TutorState?
    @Published var latencyMs: Double = 0
    let tutorMode: Bool
    private var hints: HintPlayer?
    private var lat: Double?

    let source: SourceKind
    let videoURL: URL?
    let rightHanded: Bool, mph: Bool
    let modelHz = 10.0
    var player: AVPlayer?
    let camera = CameraSource()
    private var processor: Processor?
    private var steps: [Double] = []
    private var perModel: [String: [Double]] = [:]
    private var busy = false
    private var task: Task<Void, Never>?
    private var hostStart = CACurrentMediaTime()
    private var batteryStart: Float?

    let splitLead: Double
    let demoID: String?, doubles: Bool
    @Published var demo = DemoFrame()
    let voiceOn: Bool, recordToPhotos: Bool
    @Published var recordProgress: Double?
    @Published var recordDone: String?
    init(source: SourceKind, videoURL: URL?, rightHanded: Bool, mph: Bool, tutorMode: Bool, splitLead: Double = 0.5, demoID: String? = nil, doubles: Bool = false, voiceOn: Bool = true, recordToPhotos: Bool = false) {
        self.source = source; self.videoURL = videoURL; self.rightHanded = rightHanded; self.mph = mph; self.tutorMode = tutorMode; self.splitLead = splitLead
        self.voiceOn = voiceOn; self.recordToPhotos = recordToPhotos && source == .file
        self.demoID = demoID; self.doubles = doubles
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
            let engine = try await Engine(modelsDir: AppModel.modelsDir)
            var fps = 30.0, size = CGSize(width: 1280, height: 720)
            if source == .file, let url = videoURL, let tr = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first {
                fps = Double((try? await tr.load(.nominalFrameRate)) ?? 30)
                if let sz = try? await tr.load(.naturalSize) { size = sz }
                let la = AVURLAsset(url: url)
                if let ltr = try? await la.loadTracks(withMediaType: .video).first, let rd = try? AVAssetReader(asset: la) {
                    let lo = AVAssetReaderTrackOutput(track: ltr, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
                    rd.add(lo); rd.startReading()
                    var lf: [CVPixelBuffer] = [], k = 0
                    while lf.count < 6, let sb = lo.copyNextSampleBuffer(), let raw = CMSampleBufferGetImageBuffer(sb) {
                        if k % 10 == 0 { lf.append(copyPixelBuffer(raw)) }
                        k += 1
                    }
                    rd.cancelReading()
                    await engine.lockCourt(frames: lf, time: 0)
                }
            }
            var tutor: Tutor?
            if let tm = TutorModels(path: AppModel.tutorDir + "/tutor.json") { tutor = Tutor(models: tm, lefty: !rightHanded); tutor?.lead = splitLead }
            if tutor == nil { status = "缺少教练提示模型"; return }
            processor = Processor(engine: engine, rightHanded: rightHanded, mph: mph, fps: fps, size: size, tutor: tutor, doubles: doubles, demoID: demoID, fileSource: source == .file)
            engine.wantPose = tutorMode
            if demoID == "dot" { engine.ringSeconds = 1.3 }
            status = "就绪"; ready = true
        } catch { status = "模型加载失败：\(error.localizedDescription)" }
    }

    func start() {
        guard let processor else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        batteryStart = UIDevice.current.batteryLevel >= 0 ? UIDevice.current.batteryLevel : nil
        startedAt = Date(); hostStart = CACurrentMediaTime()
        if measureName != nil { ModelCalls.start() }
        if source == .file, recordName != nil { startRecord(processor); return }
        switch source {
        case .file: startFile(processor)
        case .camera: startCamera(processor)
        }
    }

    private func apply(_ r: (PanelState, Observation?, [Tutor.Hint], TutorState?), arrived: Double) {
        state = r.0
        if let o = r.1 {
            steps.append(o.stepMs); delayMs = o.stepMs; stepLate.append(now - o.time)
            for (k, v) in o.modelMs { perModel[k, default: []].append(v) }
            let l = now - o.time
            if l.isFinite, l > 0, l < 2 { lat = lat.map { 0.8 * $0 + 0.2 * l } ?? l }
            if let lat { latencyMs = lat * 1000; let total = lat + (hints?.outputLatency ?? 0); Task { await processor?.setLatency(total) } }
        }
        for h in r.2 {
            switch h {
            case .split(let at): playHint("dian", at: at)
            case .call(_, let at, _): playHint("ce", at: at)
            @unknown default: break
            }
        }
        if var ts = r.3 { ts.latencyMs = latencyMs; tutorState = ts }
        modelFrames += 1
        logHeat()
    }

    private var heatNext = 0.0, heatLines: [String] = []
    private lazy var heatURL: URL? = {
        let a = ProcessInfo.processInfo.arguments
        guard let k = a.firstIndex(of: "-heatlog"), k + 1 < a.count else { return nil }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("heat_\(a[k + 1]).txt")
    }()
    private func logHeat() {
        guard let u = heatURL else { return }
        let el = Date().timeIntervalSince(startedAt)
        guard el >= heatNext else { return }
        heatNext = el + 10
        let recent = steps.suffix(100).sorted(), p50 = recent.isEmpty ? 0 : recent[recent.count / 2]
        heatLines.append(String(format: "%.0f\t%@\t%.2f\t%.1f\t%d", el, ["nominal", "fair", "serious", "critical"][ProcessInfo.processInfo.thermalState.rawValue],
                                UIDevice.current.batteryLevel, p50, dropped))
        try? heatLines.joined(separator: "\n").write(to: u, atomically: true, encoding: .utf8)
    }

    nonisolated static func addCues(_ cues: [(String, Double)], to video: URL) async {
        let asset = AVURLAsset(url: video)
        guard let dur = try? await asset.load(.duration), let vt = try? await asset.loadTracks(withMediaType: .video).first,
              let fmt = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2) else { return }
        let n = AVAudioFrameCount(max(1, CMTimeGetSeconds(dur) * 48000))
        guard let mix = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: n), let out = mix.floatChannelData else { return }
        mix.frameLength = n
        for c in 0..<2 { out[c].update(repeating: 0, count: Int(n)) }
        for (name, t) in cues where t >= 0 {
            guard let f = try? AVAudioFile(forReading: URL(fileURLWithPath: AppModel.tutorDir + "/\(name).wav")),
                  let src = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: src)) != nil,
                  let conv = AVAudioConverter(from: f.processingFormat, to: fmt),
                  let dst = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(Double(f.length) * 48000 / f.processingFormat.sampleRate) + 1024) else { continue }
            var fed = false
            _ = conv.convert(to: dst, error: nil) { _, st in if fed { st.pointee = .endOfStream; return nil }; fed = true; st.pointee = .haveData; return src }
            guard let d = dst.floatChannelData else { continue }
            let off = Int(t * 48000)
            for c in 0..<2 { for k in 0..<Int(dst.frameLength) where off + k < Int(n) { out[c][off + k] += d[c][k] } }
        }
        let tmpA = FileManager.default.temporaryDirectory.appendingPathComponent("cues.m4a"), tmpV = video.deletingLastPathComponent().appendingPathComponent("cues_tmp.mp4")
        try? FileManager.default.removeItem(at: tmpA); try? FileManager.default.removeItem(at: tmpV)
        do {
            let af = try AVAudioFile(forWriting: tmpA, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128000])
            try af.write(from: mix)
        } catch { return }
        let comp = AVMutableComposition()
        guard let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid),
              let at = try? await AVURLAsset(url: tmpA).loadTracks(withMediaType: .audio).first else { return }
        try? cv.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: vt, at: .zero)
        try? ca.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: at, at: .zero)
        guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough) else { return }
        guard (try? await ex.export(to: tmpV, as: .mp4)) != nil else { return }
        try? FileManager.default.removeItem(at: video); try? FileManager.default.moveItem(at: tmpV, to: video)
    }

    private func playHint(_ name: String, at: Double) {
        guard voiceOn, recordName == nil else { return }
        switch source {
        case .camera:
            if let (s, len) = hints?.play(name, hostSeconds: at), HintPlayer.heardByMic { camera.mute(s - 0.08, s + len + 0.25) }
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
                if t < clock - 1.5 * Double(stride) / Double(fps) {
                    await MainActor.run { [weak self] in self?.dropped += 1 }
                    continue
                }
                while t > clock && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 3_000_000)
                    clock = await MainActor.run { player.currentTime().seconds }
                }
                let r = await processor.step(pb, index: i, time: t)
                let dfr: DemoFrame? = await processor.demo ? processor.demoFrame() : nil
                await MainActor.run { [weak self] in self?.apply(r, arrived: t); if let dfr { self?.demo = dfr } }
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
                guard let self else { return }
                if self.busy { self.dropped += 1; return }
                self.busy = true
                let r = await processor.step(pb, index: i, time: t)
                self.apply(r, arrived: t)
                if self.demoID != nil { self.demo = await processor.demoFrame() }
                self.busy = false
            }
        }
        camera.record = true
        camera.start()
    }

    private func arg(_ k: String) -> String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: k), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    var measureName: String? { arg("-measure") }
    var recordName: String? { arg("-record") ?? (recordToPhotos ? "app_\(demoID ?? "tutor")" : nil) }
    private var stepLate: [Double] = []
    private func docs(_ n: String) -> URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(n) }

    private func writeMeasure(_ name: String, _ processor: Processor) async {
        let calls = ModelCalls.take()
        let el = Date().timeIntervalSince(startedAt)
        let d: [String: Any] = ["name": name, "seconds": el, "modelFrames": modelFrames, "dropped": dropped,
                                "steps": steps, "late": stepLate, "calls": calls,
                                "thermal": ["nominal", "fair", "serious", "critical"][ProcessInfo.processInfo.thermalState.rawValue],
                                "batteryStart": batteryStart ?? -1, "batteryEnd": UIDevice.current.batteryLevel]
        if let j = try? JSONSerialization.data(withJSONObject: d) { try? j.write(to: docs("m_\(name).json")) }
        try? (await processor.demoLog()).joined(separator: "\n").write(to: docs("demo_\(name).jsonl"), atomically: true, encoding: .utf8)
        await processor.flushDump()
        if ProcessInfo.processInfo.arguments.contains("-shots"), let j = try? JSONEncoder().encode(await processor.finalShots()) { try? j.write(to: docs("shots_\(name).json")) }
    }

    nonisolated static func fitBox(_ w: Int, _ h: Int) -> CGRect {
        let k = min(1280 / Double(max(w, 1)), 720 / Double(max(h, 1))), bw = Double(w) * k, bh = Double(h) * k
        return CGRect(x: (1280 - bw) / 2, y: (720 - bh) / 2, width: bw, height: bh)
    }

    private func startRecord(_ processor: Processor) {
        guard let url = videoURL, let name = recordName else { return }
        recordProgress = 0
        let did = demoID ?? "tutor"
        task = Task.detached(priority: .userInitiated) { [weak self] in
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let fps = try? await track.load(.nominalFrameRate),
                  let reader = try? AVAssetReader(asset: asset) else { return }
            let stride = Engine.stride(fps: Double(fps))
            let every = Double(fps) > 31 ? 2 : 1
            let total = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) } ?? 0
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            out.alwaysCopiesSampleData = false
            reader.add(out); reader.startReading()
            let dst = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("rec_\(name).mp4")
            try? FileManager.default.removeItem(at: dst)
            guard let w = try? AVAssetWriter(outputURL: dst, fileType: .mp4) else { return }
            let vin = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1280, AVVideoHeightKey: 720,
                                                                             AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000]])
            vin.expectsMediaDataInRealTime = false
            let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vin, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                                                                                                kCVPixelBufferWidthKey as String: 1280, kCVPixelBufferHeightKey as String: 720])
            let a = ProcessInfo.processInfo.arguments
            let from = a.firstIndex(of: "-recfrom").flatMap { $0 + 1 < a.count ? Double(a[$0 + 1]) : nil } ?? 0
            let to = a.firstIndex(of: "-recto").flatMap { $0 + 1 < a.count ? Double(a[$0 + 1]) : nil } ?? .greatestFiniteMagnitude
            w.add(vin); w.startWriting(); w.startSession(atSourceTime: CMTime(seconds: from, preferredTimescale: 600))
            let demoOverlay = DemoOverlay(), tutorOverlay = TutorOverlay(), ci = CIContext()
            tutorOverlay.rightHanded = true; tutorOverlay.showLatency = false
            var frame = DemoFrame()
            var i = 0
            var cues: [(String, Double)] = []
            while !Task.isCancelled, let sb = out.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sb) {
                defer { i += 1 }
                let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
                if Double(fps) <= 60 || i % max(1, Int((Double(fps) / 60).rounded())) == 0 { await processor.addFrame(pb, time: t) }
                if i % stride == 0 {
                    let r = await processor.step(pb, index: i, time: t)
                    for h in r.2 {
                        switch h {
                        case .split(let at): cues.append(("dian", at - from))
                        case .call(_, let at, _): cues.append(("ce", at - from))
                        @unknown default: break
                        }
                    }
                    frame = await processor.demoFrame(); frame.tutor = r.3
                }
                if t > to { break }
                if i % 30 == 0, total > 0 { let pr = min(1, t / min(total, to)); await MainActor.run { [weak self] in self?.recordProgress = pr } }
                guard i % every == 0, t >= from else { continue }
                while !vin.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 2_000_000) }
                guard let pool = ad.pixelBufferPool else { continue }
                var ob: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &ob)
                guard let ob else { continue }
                let box = Self.fitBox(CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb))
                let src = CIImage(cvPixelBuffer: pb)
                ci.render(src.transformed(by: CGAffineTransform(scaleX: box.width / src.extent.width, y: box.height / src.extent.height))
                    .transformed(by: CGAffineTransform(translationX: box.minX, y: 720 - box.maxY))
                    .composited(over: CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 1280, height: 720))), to: ob)
                CVPixelBufferLockBaseAddress(ob, [])
                if let db = CVPixelBufferGetBaseAddress(ob),
                   let cg = CGContext(data: db, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(ob), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) {
                    cg.translateBy(x: box.minX, y: 720 - box.minY); cg.scaleBy(x: box.width / 1280, y: -box.height / 720)
                    var f2 = frame; f2.time = max(f2.time, t); demoOverlay.draw(cg, did, f2)
                }
                CVPixelBufferUnlockBaseAddress(ob, [])
                ad.append(ob, withPresentationTime: CMSampleBufferGetPresentationTimeStamp(sb))
            }
            vin.markAsFinished()
            await w.finishWriting()
            if !cues.isEmpty { await Self.addCues(cues, to: dst) }
            let log = await processor.demoLog()
            try? log.joined(separator: "\n").write(to: dst.deletingPathExtension().appendingPathExtension("jsonl"), atomically: true, encoding: .utf8)
            if ProcessInfo.processInfo.arguments.contains("-record") { exit(0) }
            let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in
                    guard st == .authorized || st == .limited else { c.resume(returning: false); return }
                    PHPhotoLibrary.shared().performChanges({ PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: dst) }) { done, _ in c.resume(returning: done) }
                }
            }
            await MainActor.run { [weak self] in self?.recordProgress = 1; self?.recordDone = ok ? "已保存到相册" : "保存失败（请在设置里允许访问相册）" }
        }
    }

    func stop() async -> SavedSession? {
        task?.cancel(); player?.pause()
        let camFile = source == .camera ? await camera.stop() : nil
        guard let processor else { return nil }
        if let n = measureName { await writeMeasure(n, processor) }
        let (summary, shots) = await processor.finish()
        var m = MeasureStats()
        let s = steps.sorted()
        if !s.isEmpty { m.stepP50 = s[s.count / 2]; m.stepP90 = s[min(s.count - 1, Int(Double(s.count) * 0.9))] }
        m.modelHz = Double(modelFrames) / max(0.001, Date().timeIntervalSince(startedAt))
        m.droppedPct = Double(dropped) / Double(max(1, modelFrames + dropped)) * 100
        m.perModel = perModel.mapValues { a in let q = a.sorted(); return q[q.count / 2] }
        m.thermal = ["nominal", "fair", "serious", "critical"][ProcessInfo.processInfo.thermalState.rawValue]
        m.batteryStart = batteryStart
        m.batteryEnd = UIDevice.current.batteryLevel >= 0 ? UIDevice.current.batteryLevel : nil
        return SavedSession(duration: Date().timeIntervalSince(startedAt), summary: summary, shots: shots,
                            videoPath: source == .file ? videoURL?.path : camFile?.path, measure: m)
    }
}
