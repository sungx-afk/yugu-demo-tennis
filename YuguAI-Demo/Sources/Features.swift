import AVFoundation
import os
import AVKit
import Photos
import SwiftUI
import UniformTypeIdentifiers
import YuguAIKit

struct PickItem: Identifiable, Hashable { let id: String; let title: String; let sub: String; let path: String }

enum FeatureKind: String, Hashable { case coach, reel }

enum ImportCopy {
    static func run(_ url: URL, into dir: URL) async -> URL? {
        let dst = dir.appendingPathComponent(url.lastPathComponent)
        let ok: Bool = await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var done = false
            var err: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { src in
                try? FileManager.default.removeItem(at: dst)
                done = (try? FileManager.default.copyItem(at: src, to: dst)) != nil
            }
            return done && err == nil
        }.value
        guard ok, let tracks = try? await AVURLAsset(url: dst).loadTracks(withMediaType: .video), !tracks.isEmpty else {
            try? FileManager.default.removeItem(at: dst)
            return nil
        }
        return dst
    }
}

struct ImportBusy: ViewModifier {
    let busy: Bool
    @Binding var failed: Bool
    func body(content: Content) -> some View {
        content
            .overlay {
                if busy {
                    ZStack {
                        Color.black.opacity(0.45).ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView().controlSize(.large).tint(.white)
                            Text("正在导入视频…").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        }
                        .padding(24).background(Color.ssCard, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .allowsHitTesting(!busy)
            .alert("这个视频导入失败", isPresented: $failed) { Button("好") {} } message: { Text("读不出画面。iCloud 里的视频请先下载到手机，或换一段相机录的视频再试。") }
    }
}

struct PickVideoView: View {
    @EnvironmentObject var model: AppModel
    let kind: FeatureKind
    @Binding var path: [Route]
    @State var importing = false
    @State var copying = false
    @State var importFailed = false
    @State var chosen: [String] = []
    @State var imported: [PickItem] = []
    var items: [PickItem] {
        let rec = model.sessions.compactMap { s -> PickItem? in
            guard let p = s.videoPath, FileManager.default.fileExists(atPath: p) else { return nil }
            return PickItem(id: p, title: s.date.formatted(date: .abbreviated, time: .shortened), sub: "录制 · \(s.shots.count) 拍", path: p)
        }
        return imported + rec
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(kind == .coach ? "AI 教练回放" : "今日高光").font(.system(size: 30, weight: .heavy))
                Text(kind == .coach ? "选一段视频，生成慢动作教练讲解" : "选一段或几段视频，自动剪出竖屏高光").foregroundStyle(Color.ssT2)
                Label11(text: "选择视频")
                ForEach(items) { it in
                    Button { toggle(it.path) } label: {
                        HStack {
                            Image(systemName: chosen.contains(it.path) ? "checkmark.circle.fill" : "circle").foregroundStyle(chosen.contains(it.path) ? Color.ssBall : Color.ssT3)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(it.title).font(.system(size: 16, weight: .bold))
                                Text(it.sub).font(.system(size: 12)).foregroundStyle(Color.ssT2)
                            }
                            Spacer()
                        }.padding(14).background(Color.ssCard, in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain)
                }
                Button { importing = true } label: {
                    HStack { Image(systemName: "photo.on.rectangle").foregroundStyle(Color.ssBall); Text("上传视频…").font(.system(size: 16, weight: .bold)); Spacer() }
                        .padding(14).background(Color.ssCard, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
                if kind == .coach {
                    Label11(text: "讲解哪一类")
                    Picker("", selection: $model.coachCat) { Text("发球").tag("serve"); Text("正手").tag("forehand"); Text("反手").tag("backhand") }.pickerStyle(.segmented)
                    Label11(text: "解说语音")
                    Picker("", selection: $model.coachVoice) { Text("语音 开").tag(1); Text("关").tag(0) }.pickerStyle(.segmented)
                }
                Picker("", selection: $model.rightHanded) { Text("右手").tag(true); Text("左手").tag(false) }.pickerStyle(.segmented)
                PrimaryButton(title: chosen.isEmpty ? "先选视频" : (kind == .coach ? "生成教练回放" : "生成高光（\(chosen.count) 段）")) {
                    path.append(kind == .coach ? .coach(chosen[0]) : .reel(chosen.joined(separator: "\n")))
                }.disabled(chosen.isEmpty).padding(.top, 8)
            }.padding(20)
        }
        .background(Color.ssBG)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie]) { r in
            if case .success(let url) = r {
                copying = true
                Task {
                    let dst = await ImportCopy.run(url, into: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])
                    copying = false
                    guard let dst else { importFailed = true; return }
                    imported.insert(PickItem(id: dst.path, title: url.lastPathComponent, sub: "上传", path: dst.path), at: 0)
                    toggle(dst.path)
                }
            }
        }
        .modifier(ImportBusy(busy: copying, failed: $importFailed))
    }
    func toggle(_ p: String) {
        if kind == .coach { chosen = [p]; return }
        if let i = chosen.firstIndex(of: p) { chosen.remove(at: i) } else if chosen.count < 6 { chosen.append(p) }
    }
}

enum Analyze {
    static func run(video: URL, rightHanded: Bool, mph: Bool, replay: Bool, doubles: Bool, progress: @escaping (Double) -> Void) async throws -> (Engine, Processor, ReelTrack) {
        let engine = try await Engine(modelsDir: AppModel.modelsDir)
        let asset = AVURLAsset(url: video)
        guard let tr = try await asset.loadTracks(withMediaType: .video).first else { throw NSError(domain: "analyze", code: 1) }
        let fps = Double(try await tr.load(.nominalFrameRate)), size = try await tr.load(.naturalSize)
        let dur = max(1, try await asset.load(.duration).seconds)
        let p = Processor(engine: engine, rightHanded: rightHanded, mph: mph, fps: fps, size: size, tutor: nil, doubles: doubles, demoID: nil, fileSource: true)
        if replay { await p.enableReplay() }
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: tr, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        out.alwaysCopiesSampleData = false
        reader.add(out); reader.startReading()
        let stride = Engine.stride(fps: fps), track = ReelTrack()
        var i = 0
        while let sb = out.copyNextSampleBuffer(), let pb = CMSampleBufferGetImageBuffer(sb) {
            defer { i += 1 }
            let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sb))
            await p.addFrame(pb, time: t)
            if i % stride == 0 {
                let r = await p.step(pb, index: i, time: t)
                if let o = r.1 { track.add(o) }
            } else if replay { await p.poseOnly(pb, time: t) }
            if i % 15 == 0 { progress(min(1, t / dur)) }
            if i % 300 == 0 { trace("analyze \(Int(t))s") }
        }
        return (engine, p, track)
    }

    static func export(_ url: URL, seconds: Double, name: String) {
        let a = ProcessInfo.processInfo.arguments
        guard a.contains("-coach") || a.contains("-reel") else { return }
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let o = d.appendingPathComponent("out_\(name).mp4")
        try? FileManager.default.removeItem(at: o); try? FileManager.default.copyItem(at: url, to: o)
        let j = ["seconds": seconds, "thermal": Double(ProcessInfo.processInfo.thermalState.rawValue)]
        try? JSONSerialization.data(withJSONObject: j).write(to: d.appendingPathComponent("out_\(name).json"))
        exit(0)
    }

    static func trace(_ s: String) {
        let a = ProcessInfo.processInfo.arguments
        guard a.contains("-coach") || a.contains("-reel") else { return }
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("trace.txt")
        let line = String(format: "%.1f %@ avail %d MB\n", Date().timeIntervalSince1970, s, Int(os_proc_available_memory() / 1_048_576))
        if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() } else { try? line.write(to: u, atomically: true, encoding: .utf8) }
    }

    static func save(_ url: URL, _ done: @escaping (String) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in
            guard st == .authorized || st == .limited else { Task { @MainActor in done("请在设置里允许访问相册") }; return }
            PHPhotoLibrary.shared().performChanges({ PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url) }) { ok, _ in
                Task { @MainActor in done(ok ? "已保存到相册" : "保存失败") }
            }
        }
    }
}

@MainActor final class CoachJob: ObservableObject {
    @Published var progress = 0.0
    @Published var stage = "正在分析动作…"
    @Published var url: URL?
    @Published var failed: String?
    @Published var saved: String?
    @Published var seconds = 0.0
    private var started = false

    func run(video: URL, rightHanded: Bool, mph: Bool, voice: Int, category: String) {
        guard !started else { return }
        started = true
        let t0 = Date()
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let (engine, p, _) = try await Analyze.run(video: video, rightHanded: rightHanded, mph: mph, replay: true, doubles: false) { v in Task { @MainActor [weak self] in self?.progress = v * 0.5 } }
                let (track, shots) = await p.replayData()
                Analyze.trace("builder init")
                ReplayBuilder.trace = { Analyze.trace($0) }
                let rb = try ReplayBuilder(modelsDir: AppModel.modelsDir)
                Analyze.trace("builder ok")
                ReplayBuilder.lefty = !rightHanded
                ReplayBuilder.mph = mph
                rb.style = 2
                let vdir = Bundle.main.resourcePath! + "/voice/"
                let pack = VoicePack(dir: vdir + "pack_male")
                if let pack { rb.voice = VoiceBank(pack: pack) }
                let picks = ReplayBuilder.pickShots(shots, track: track, count: rb.maxShots, introSeconds: rb.introSeconds, category: category)
                rb.oppHits = shots.filter { !$0.nearHitter }.map(\.time)
                guard !picks.isEmpty else { await MainActor.run { [weak self] in self?.failed = "没有找到画面完整的近端\(["serve": "发球", "forehand": "正手", "backhand": "反手"][category] ?? "击球")" }; return }
                Analyze.trace("render start")
                await MainActor.run { [weak self] in self?.stage = "正在生成慢动作讲解…" }
                rb.onProgress = { v in Analyze.trace("render \(Int(v * 100))%"); Task { @MainActor [weak self] in self?.progress = 0.5 + 0.45 * v } }
                let tmp = FileManager.default.temporaryDirectory
                let raw = tmp.appendingPathComponent("yuguai_coach_raw.mp4"), dst = tmp.appendingPathComponent("yuguai_coach.mp4")
                try await rb.render(video: video, track: track, shots: picks, out: raw, engine: engine)
                if let pack {
                    let ls = voice == 0 ? [] : rb.voice.timeline.compactMap { d -> ReplayAudio.Line? in
                        guard let t = d["text"] as? String, let f = d["frame"] as? Int64 else { return nil }
                        return ReplayAudio.Line(text: t, at: Double(f) / 30)
                    }
                    try await ReplayAudio.build(video: raw, lines: ls, pack: pack, music: URL(fileURLWithPath: vdir + "coach_music.m4a"), source: video, sourceRange: rb.introRange, out: dst)
                } else { try? FileManager.default.removeItem(at: dst); try FileManager.default.moveItem(at: raw, to: dst) }
                let el = Date().timeIntervalSince(t0)
                Analyze.export(dst, seconds: el, name: "coach_" + category)
                await MainActor.run { [weak self] in self?.progress = 1; self?.seconds = el; self?.url = dst }
            } catch {
                await MainActor.run { [weak self] in self?.failed = "生成失败：\(error.localizedDescription)" }
            }
        }
    }
}

@MainActor final class ReelJob: ObservableObject {
    @Published var progress = 0.0
    @Published var stage = "正在找高光时刻…"
    @Published var url: URL?
    @Published var failed: String?
    @Published var saved: String?
    @Published var seconds = 0.0
    private var started = false

    func run(videos: [URL], rightHanded: Bool, mph: Bool) {
        guard !started else { return }
        started = true
        let t0 = Date()
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                var clips: [ReelClip] = []
                let n = Double(videos.count)
                for (k, v) in videos.enumerated() {
                    let (_, p, track) = try await Analyze.run(video: v, rightHanded: rightHanded, mph: mph, replay: false, doubles: false) { x in Task { @MainActor [weak self] in self?.progress = (Double(k) + x) / n * 0.6 } }
                    let (_, shots) = await p.finish()
                    var ms = ReelPlanner.pick(shots, mph: mph)
                    if videos.count > 1 { ms = Array(ms.prefix(max(1, 8 / videos.count))) }
                    clips += ms.map { ReelClip(video: v, moment: $0, track: track, shots: shots) }
                }
                guard !clips.isEmpty else { await MainActor.run { [weak self] in self?.failed = "这段视频里还没有找到高光时刻" }; return }
                await MainActor.run { [weak self] in self?.stage = "正在剪辑…" }
                let dst = FileManager.default.temporaryDirectory.appendingPathComponent("yuguai_highlights.mp4")
                try await ReelB.render(clips, out: dst, music: Bundle.main.url(forResource: "reel_music", withExtension: "m4a")) { v in Task { @MainActor [weak self] in self?.progress = 0.6 + 0.4 * v } }
                let el = Date().timeIntervalSince(t0)
                Analyze.export(dst, seconds: el, name: ProcessInfo.processInfo.arguments.contains("-coach") ? "coach" : "reel")
                await MainActor.run { [weak self] in self?.progress = 1; self?.seconds = el; self?.url = dst }
            } catch {
                await MainActor.run { [weak self] in self?.failed = "生成失败：\(error.localizedDescription)" }
            }
        }
    }
}

struct JobScreen: View {
    let title: String, stage: String, progress: Double, url: URL?, failed: String?, saved: String?, seconds: Double, aspect: CGFloat
    let save: () -> Void
    var body: some View {
        VStack(spacing: 18) {
            if let url {
                VideoPlayer(player: AVPlayer(url: url)).aspectRatio(aspect, contentMode: .fit)
                Text(String(format: "本机生成用时 %.0f 秒", seconds)).font(.system(size: 13)).foregroundStyle(Color.ssT2)
                PrimaryButton(title: saved ?? "保存到相册") { save() }.disabled(saved != nil).padding(.horizontal, 40)
            } else if let f = failed {
                Text(f).font(.system(size: 18, weight: .bold)).foregroundStyle(Color.ssT2).padding(40)
            } else {
                Spacer()
                Text(stage).font(.system(size: 22, weight: .heavy))
                ProgressView(value: progress).tint(Color.ssBall).frame(width: 280)
                Spacer()
            }
        }
        .padding(.vertical, 20).navigationTitle(title)
    }
}

struct CoachView: View {
    @EnvironmentObject var model: AppModel
    let file: String
    @StateObject private var job = CoachJob()
    var body: some View {
        JobScreen(title: ["serve": "发球讲解", "forehand": "正手讲解", "backhand": "反手讲解"][model.coachCat] ?? "AI 教练回放", stage: job.stage, progress: job.progress, url: job.url, failed: job.failed, saved: job.saved, seconds: job.seconds, aspect: 9 / 16) {
            if let u = job.url { Analyze.save(u) { job.saved = $0 } }
        }
        .onAppear { job.run(video: URL(fileURLWithPath: file), rightHanded: model.rightHanded, mph: model.mph, voice: model.coachVoice, category: model.coachCat) }
    }
}

struct ReelView: View {
    @EnvironmentObject var model: AppModel
    let files: String
    @StateObject private var job = ReelJob()
    var body: some View {
        JobScreen(title: "今日高光", stage: job.stage, progress: job.progress, url: job.url, failed: job.failed, saved: job.saved, seconds: job.seconds, aspect: 9 / 16) {
            if let u = job.url { Analyze.save(u) { job.saved = $0 } }
        }
        .onAppear { job.run(videos: files.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }, rightHanded: model.rightHanded, mph: model.mph) }
    }
}
