import Combine
import AVFoundation
import SwiftUI
import YuguAIKit

struct TimelinePlayRound: View {
    @EnvironmentObject var lib: Library
    let item: VideoItem
    let tl: OverlayTimeline
    let done: () -> Void
    @State private var player: AVPlayer
    @State private var overlay = AppOverlay()
    @State private var hints: HintPlayer?
    @State private var nextCue = 0
    @State private var lastT = 0.0
    @State private var showBar = false
    @State private var paused = false
    @State private var ended = false
    @State private var endObs: NSObjectProtocol?
    @StateObject private var c: PlaybackControl
    @State private var now = 0.0
    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    private var shots: [ShotRecord] { shotsShown(item.shots, from: item.unit) }

    init(item: VideoItem, tl: OverlayTimeline, done: @escaping () -> Void) {
        self.item = item; self.tl = tl; self.done = done
        let p = AVPlayer(url: Library.url(item.file))
        _player = State(initialValue: p)
        _c = StateObject(wrappedValue: PlaybackControl(player: p, duration: item.duration))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerLayerView(player: player).ignoresSafeArea()
            GeometryReader { g in
                let vh = min(g.size.height, g.size.width * 9 / 16), vw = vh * 16 / 9
                let ox = (g.size.width - vw) / 2, oy = (g.size.height - vh) / 2
                TimelineView(.animation) { _ in
                    Canvas { ctx, _ in
                        let t = player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0
                        let fr = tl.frame(at: t, shots: shots, rightHanded: lib.rightHanded, mph: lib.mph)
                        ctx.withCGContext { cg in
                            cg.translateBy(x: ox, y: oy); cg.scaleBy(x: vw / 1280, y: vh / 720)
                            overlay.doubles = item.doubles; overlay.stepTime = fr.stepTime; overlay.score = fr.score
                            if lib.layers.contains(.score), let i = tl.index(at: t), let sc = fr.score {
                                let sd = tl.sides(at: i)
                                let a = OverlayTimeline.cardName(sc.aNear ? sd.near : sd.far, players: item.players), b = OverlayTimeline.cardName(sc.aNear ? sd.far : sd.near, players: item.players)
                                overlay.scoreNames = [a ?? "选手 A", b ?? "选手 B"]
                            }
                            let ps = player.currentItem?.presentationSize ?? .zero
                            overlay.imageMap = AppOverlay.imageMap(video: ps.width > 0 ? ps : CGSize(width: 1280, height: 720),
                                                                   area: CGRect(origin: .zero, size: g.size), box: CGRect(x: ox, y: oy, width: vw, height: vh))
                            overlay.draw(cg, lib.layers, fr.frame, tutor: fr.tutor)
                        }
                        DispatchQueue.main.async { cues(t) }
                    }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            GestureSurface(onTap: { c.tap() }, onDoubleTap: { c.doubleTap($0) }, onDrag: { c.drag($0) }, onHold: { c.hold($0) }).ignoresSafeArea()
            PlaybackHUD(c: c) { t in item.rallies.firstIndex { t >= $0.start && t <= $0.end }.map { "回合 \($0 + 1)" } }
            if c.controls && !ended {
                VStack {
                    Spacer()
                    ThinBar(c: c, now: now, marks: item.rallies.map { ($0.start, $0.end) }) { EmptyView() }
                        .padding(.horizontal, 96).padding(.bottom, 14)
                }
                .transition(.opacity)
            }
            VideoChrome(tl: {
                ChromeButton(icon: "xmark") { close() }
            }, bl: {
                ChromeButton(icon: "square.3.layers.3d", label: "图层") { withAnimation { showBar.toggle() } }
            }, tr: {
                ChromeChip(text: paused ? "已暂停" : "AI 回放", dot: paused ? nil : Color.okGreen)
            }, br: {
                if !ended {
                    ChromeButton(icon: paused ? "play.fill" : "pause.fill") { c.toggle() }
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
        .onAppear {
            Awake.hold()
            if hints == nil { hints = HintPlayer() }
            player.play()
            c.onToggle = { paused = !c.isPlaying }
            c.scheduleHide()
            endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { _ in withAnimation { ended = true } }
        }
        .onReceive(tick) { _ in now = c.now; if ended && now < c.dur - 0.5 { ended = false; paused = false; player.play() } }
        .onDisappear {
            Awake.release(); player.pause()
            if let endObs { NotificationCenter.default.removeObserver(endObs) }
        }
    }

    private func cues(_ t: Double) {
        if t < lastT - 0.2 { nextCue = tl.cues.firstIndex { $0.at >= t } ?? tl.cues.count }
        lastT = t
        guard !paused, !c.fast, c.seekTarget == nil else { return }
        while nextCue < tl.cues.count, tl.cues[nextCue].at < t + 0.25 {
            let c = tl.cues[nextCue]; nextCue += 1
            guard c.at >= t - 0.1 else { continue }
            let on = c.kind == 0 ? lib.layers.contains(.cue) : lib.layers.contains(.call)
            guard on else { continue }
            let host = CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock()))
            hints?.play(c.kind == 0 ? "dian" : "ce", hostSeconds: host + max(0, c.at - t))
        }
    }
    private func replay() {
        withAnimation { ended = false }
        paused = false
        player.seek(to: .zero) { _ in player.play() }
        c.showControls()
    }
    private func close() { player.pause(); done() }
}
