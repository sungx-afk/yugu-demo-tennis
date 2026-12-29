import AVFoundation
import AVKit
import Combine
import SwiftUI
import UIKit
import YuguAIKit

enum PlaySource: Equatable {
    case original
    case kept
    case rally(Int)
}

struct PlayRequest: Identifiable {
    let id = UUID()
    let item: VideoItem
    let source: PlaySource
    var url: URL {
        switch source {
        case .original: return Library.url(item.file)
        case .kept: return Library.url(item.keptFile ?? item.file)
        case .rally(let r): return Library.url(item.rallies.first { $0.id == r }?.file ?? item.file)
        }
    }
    var segments: [(Double, Double)] {
        switch source {
        case .original: return []
        case .kept: return item.keptFile == nil ? [] : item.rallies.map { ($0.start, $0.end) }
        case .rally(let r): return item.rallies.first { $0.id == r && $0.file != nil }.map { [($0.start, $0.end)] } ?? []
        }
    }
    var title: String {
        switch source {
        case .original: return "录制的视频"
        case .kept: return "有效部分合集"
        case .rally(let r): return "回合 \((item.rallies.firstIndex { $0.id == r } ?? 0) + 1)"
        }
    }
}

struct ClipMap {
    let parts: [(clip: Double, src: Double, len: Double)]
    init(_ segments: [(Double, Double)], total: Double) {
        var acc = 0.0, out: [(Double, Double, Double)] = []
        for s in segments {
            let a = max(0, s.0), b = min(s.1, total - 0.05)
            guard b > a + 0.3 else { continue }
            out.append((acc, a, b - a)); acc += b - a
        }
        parts = out
    }
    var identity: Bool { parts.isEmpty }
    func source(_ t: Double) -> Double? {
        if parts.isEmpty { return t }
        for p in parts where t <= p.clip + p.len { return t >= p.clip ? p.src + (t - p.clip) : nil }
        return nil
    }
    var marks: [(Double, Double)] { parts.map { ($0.clip, $0.clip + $0.len) } }
}

struct UnifiedPlayer: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var account: Account
    let req: PlayRequest
    @Environment(\.dismiss) var dismiss
    @State private var player: AVPlayer
    @StateObject private var c: PlaybackControl
    @State private var overlay = AppOverlay()
    @State private var hints: HintPlayer?
    @State private var nextCue = 0
    @State private var lastT = 0.0
    @State private var now = 0.0
    @State private var playing = true
    @State private var showBar = false
    @State private var ended = false
    @State private var endObs: NSObjectProtocol?
    @State private var rate: Float = 1
    @State private var exportOpen = false
    @State private var shareItem: ShareFile?
    @StateObject private var job = LayerRender()
    @State private var jobPurpose = 0
    private let tl: OverlayTimeline?
    private let map: ClipMap
    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()

    init(req: PlayRequest) {
        self.req = req
        let p = AVPlayer(url: req.url)
        _player = State(initialValue: p)
        _c = StateObject(wrappedValue: PlaybackControl(player: p, duration: 0))
        let u = UserDefaults.standard
        tl = req.source == .original ? nil : OverlayTimeline.load(req.item, rightHanded: u.object(forKey: "rightHanded") == nil ? true : u.bool(forKey: "rightHanded"))
        map = ClipMap(req.segments, total: req.item.duration > 0 ? req.item.duration : .infinity)
    }

    var plain: Bool { req.source == .original }
    var shots: [ShotRecord] { shotsShown(req.item.shots, from: req.item.unit) }
    var layers: OverlayLayers {
        guard !plain else { return [] }
        var l = lib.layers
        if !account.isMember { l.remove(.speed) }
        return l
    }
    var srcNow: Double? { map.source(now) }
    var speedShot: ShotRecord? {
        guard !plain, lib.layers.contains(.speed), let s = srcNow else { return nil }
        return shotOnScreen(req.item.shots, at: s)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerLayerView(player: player).ignoresSafeArea()
            if let tl, !plain { canvas(tl) }
            GestureSurface(onTap: { c.tap() }, onDoubleTap: { c.doubleTap($0) }, onDrag: { c.drag($0) }, onHold: { c.hold($0) }).ignoresSafeArea()
            PlaybackHUD(c: c) { t in rallyLabel(t) }
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    if let s = speedShot {
                        if !account.isMember { SpeedLockCard().transition(.opacity) }
                        else if tl == nil { SpeedCard(shot: s, unit: req.item.unit).transition(.opacity) }
                    }
                }
                .padding(.trailing, 110).padding(.bottom, 70)
            }
            if c.controls && !ended {
                VStack {
                    Spacer()
                    ThinBar(c: c, now: now, marks: map.identity ? req.item.rallies.map { ($0.start, $0.end) } : map.marks) { EmptyView() }
                        .padding(.horizontal, 96).padding(.bottom, 14)
                }
                .transition(.opacity)
            }
            VideoChrome(tl: {
                ChromeButton(icon: "xmark") { close() }
            }, bl: {
                VStack(spacing: 10) {
                    if !plain && tl != nil { ChromeButton(icon: "square.3.layers.3d", label: "图层") { withAnimation { showBar.toggle() } } }
                    ChromeButton(icon: "arrow.down.to.line", label: plain ? "保存" : "导出") { exportTapped() }
                }
            }, tr: {
                if let p = job.progress {
                    ChromeChip(text: job.queued ? "排队中" : "\(jobPurpose == 1 ? "分享" : "导出") \(Int(p * 100))%", dot: Color.lime)
                } else if let m = job.message {
                    ChromeChip(text: m, dot: m.hasPrefix("已") ? Color.okGreen : .orange)
                }
            }, br: {
                VStack(spacing: 10) {
                    ChromeButton(icon: "square.and.arrow.up", label: "分享") { shareTapped() }
                    Menu {
                        ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { r in
                            Button { setRate(Float(r)) } label: { if abs(Double(rate) - r) < 0.01 { Label(rateText(Float(r)), systemImage: "checkmark") } else { Text(rateText(Float(r))) } }
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Text(rateText(rate)).font(.system(size: 15, weight: .heavy).monospacedDigit())
                            Text("倍速").font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(.white).frame(width: 50, height: 50).glass(25, dark: true)
                    }
                    if !ended { ChromeButton(icon: playing ? "pause.fill" : "play.fill") { c.toggle(); playing = c.isPlaying } }
                }
            }, showBar: showBar, closeBar: { withAnimation { showBar = false } })
            if ended {
                HStack(spacing: 12) {
                    Text("播放完毕").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    Button("再看一遍") { replay() }.font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink).padding(.horizontal, 16).padding(.vertical, 9).background(Capsule().fill(Color.lime))
                    Button("关闭") { close() }.font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 9).glass(20, dark: true)
                }
                .padding(12).glass(24, dark: true)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .statusBarHidden()
        .sheet(isPresented: $exportOpen) { exportSheet.presentationDetents([.height(plain ? 300 : 560)]).environment(\.colorScheme, .dark) }
        .sheet(item: $shareItem) { s in ActivitySheet(items: [s.url]).presentationDetents([.medium, .large]) }
        .memberGateHost()
        .onAppear {
            preferLandscape(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { preferLandscape() }
            Awake.hold()
            if hints == nil && tl != nil { hints = HintPlayer() }
            player.play()
            c.scheduleHide()
            endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { _ in withAnimation { ended = true } }
        }
        .onReceive(tick) { _ in now = c.now; playing = c.isPlaying; if ended && now < c.dur - 0.5 { ended = false; player.play() } }
        .onDisappear {
            Awake.release(); player.pause(); job.stop()
            if let endObs { NotificationCenter.default.removeObserver(endObs) }
        }
    }

    func canvas(_ tl: OverlayTimeline) -> some View {
        GeometryReader { g in
            let vh = min(g.size.height, g.size.width * 9 / 16), vw = vh * 16 / 9
            let ox = (g.size.width - vw) / 2, oy = (g.size.height - vh) / 2
            TimelineView(.animation) { _ in
                Canvas { ctx, _ in
                    let pt = player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0
                    guard let t = map.source(pt) else { return }
                    let fr = tl.frame(at: t, shots: shots, rightHanded: lib.rightHanded, mph: lib.mph)
                    ctx.withCGContext { cg in
                        cg.translateBy(x: ox, y: oy); cg.scaleBy(x: vw / 1280, y: vh / 720)
                        overlay.doubles = req.item.doubles; overlay.stepTime = fr.stepTime; overlay.score = fr.score
                        if layers.contains(.score), let i = tl.index(at: t), let sc = fr.score {
                            let sd = tl.sides(at: i)
                            overlay.scoreNames = [OverlayTimeline.cardName(sc.aNear ? sd.near : sd.far, players: req.item.players) ?? "选手 A",
                                                  OverlayTimeline.cardName(sc.aNear ? sd.far : sd.near, players: req.item.players) ?? "选手 B"]
                        }
                        let ps = player.currentItem?.presentationSize ?? .zero
                        overlay.imageMap = AppOverlay.imageMap(video: ps.width > 0 ? ps : CGSize(width: 1280, height: 720),
                                                               area: CGRect(origin: .zero, size: g.size), box: CGRect(x: ox, y: oy, width: vw, height: vh))
                        overlay.draw(cg, layers, fr.frame, tutor: fr.tutor)
                    }
                    DispatchQueue.main.async { cues(t, tl) }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    var exportSheet: some View {
        PlayerExportSheet(req: req, job: job, purpose: $jobPurpose, hasLayers: tl != nil && !plain, hasTrail: !(tl?.balls ?? []).isEmpty) { url in
            if jobPurpose == 1 { shareItem = ShareFile(url: url) }
        }
        .environmentObject(lib).environmentObject(account)
    }

    func rallyLabel(_ t: Double) -> String? {
        guard let s = map.source(t) else { return nil }
        return req.item.rallies.firstIndex { s >= $0.start && s <= $0.end }.map { "回合 \($0 + 1)" }
    }
    func cues(_ t: Double, _ tl: OverlayTimeline) {
        if t < lastT - 0.2 || t > lastT + 1.5 { nextCue = tl.cues.firstIndex { $0.at >= t } ?? tl.cues.count }
        lastT = t
        guard c.isPlaying, !c.fast, c.seekTarget == nil, rate == 1 else { return }
        while nextCue < tl.cues.count, tl.cues[nextCue].at < t + 0.25 {
            let x = tl.cues[nextCue]; nextCue += 1
            guard x.at >= t - 0.1 else { continue }
            let on = x.kind == 0 ? lib.layers.contains(.cue) : lib.layers.contains(.call)
            guard on else { continue }
            let host = CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock()))
            hints?.play(x.kind == 0 ? "dian" : "ce", hostSeconds: host + max(0, x.at - t))
        }
    }
    func setRate(_ r: Float) {
        rate = r
        player.defaultRate = r
        if player.rate > 0 { player.rate = r }
        c.flashText(rateText(r) + " 倍速")
    }
    func rateText(_ r: Float) -> String { r == 1 ? "1×" : String(format: "%g×", r) }
    func exportTapped() {
        guard job.progress == nil else { return }
        jobPurpose = 0
        exportOpen = true
    }
    func shareTapped() {
        guard job.progress == nil else { return }
        if plain || tl == nil { shareItem = ShareFile(url: req.url); return }
        jobPurpose = 1
        exportOpen = true
    }
    func replay() {
        withAnimation { ended = false }
        player.seek(to: .zero) { _ in player.play() }
        c.showControls()
    }
    func close() { player.pause(); job.stop(); setLandscape(false); dismiss() }
}

struct ShareFile: Identifiable { let url: URL; var id: String { url.path } }

struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

struct PlayerExportSheet: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var account: Account
    let req: PlayRequest
    @ObservedObject var job: LayerRender
    @Binding var purpose: Int
    let hasLayers: Bool
    var hasTrail = false
    let done: (URL) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var layers: OverlayLayers = []
    func shown(_ l: OverlayLayers) -> Bool { layers.contains(l) && (l != .path || layers.contains(.court)) }
    func toggle(_ l: OverlayLayers) {
        if l == .speed && !account.isMember { _ = account.unlock(.speed); return }
        if shown(l) { layers.remove(l) } else { layers.insert(l); if l == .path { layers.insert(.court) } }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(purpose == 1 ? "分享给微信好友" : (hasLayers ? "导出到相册" : "保存到相册")).font(.system(size: 19, weight: .bold)).frame(maxWidth: .infinity).padding(.top, 22)
            Text(hasLayers ? "选好要画在视频上的图层，生成一段新视频\(purpose == 1 ? "后打开分享" : "存进相册")。" : "把这段视频\(purpose == 1 ? "分享出去" : "存进相册")。").font(.system(size: 15)).foregroundStyle(Color.sub)
            if hasLayers {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(LayerInfo.all.filter { $0.layer != .cue && $0.layer != .call } + (hasTrail ? [LayerInfo.trail] : [])) { l in
                        let on = shown(l.layer)
                        let locked = l.layer == .speed && !account.isMember
                        Button { toggle(l.layer) } label: {
                            VStack(spacing: 6) {
                                Image(systemName: locked ? "lock.fill" : l.icon).font(.system(size: 18, weight: .semibold))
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
            }
            if let p = job.progress {
                ProgressView(value: p).tint(Color.okGreen)
                Text(job.queued ? "排队中：等上一个 AI 任务做完…" : "生成中 \(Int(p * 100))% · 请别锁屏").font(.system(size: 15)).foregroundStyle(Color.sub)
                Button { job.stop() } label: {
                    Label("停止", systemImage: "stop.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.red).frame(maxWidth: .infinity).frame(height: 52).background(Capsule().fill(Color.field))
                }
            } else {
                if let m = job.message { Text(m).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(m.hasPrefix("已") ? Color.okGreen : Color.orange) }
                Button { go() } label: {
                    Label(purpose == 1 ? "生成并分享" : (hasLayers ? "开始导出" : "保存到相册"), systemImage: purpose == 1 ? "square.and.arrow.up" : "arrow.down.to.line")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(Color.ink).frame(maxWidth: .infinity).frame(height: 54).background(Capsule().fill(Color.lime))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .interactiveDismissDisabled(job.progress != nil)
        .memberGateHost()
        .onAppear {
            var l = lib.layers.subtracting([.cue, .call])
            if !account.isMember { l.remove(.speed) }
            layers = l
        }
        .onChange(of: job.file) { _, f in
            guard let f, job.progress == nil else { return }
            if purpose == 1 { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { done(f) } }
        }
    }
    func go() {
        var l = hasLayers ? layers : []
        if !account.isMember { l.remove(.speed) }
        job.start(req, layers: l, rh: lib.rightHanded, mph: lib.mph, lib: lib, save: purpose == 0)
    }
}
