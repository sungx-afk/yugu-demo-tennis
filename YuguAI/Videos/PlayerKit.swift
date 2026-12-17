import Combine
import AVFoundation
import SwiftUI
import UIKit
import YuguAIKit

struct GestureSurface: UIViewRepresentable {
    var onTap: () -> Void
    var onDoubleTap: (CGFloat) -> Void
    var onDrag: (DragPhase) -> Void
    var onHold: (Bool) -> Void
    enum DragPhase { case began, changed(dx: CGFloat, width: CGFloat, at: CGPoint, size: CGSize), ended(at: CGPoint, size: CGSize), cancelled }

    func makeCoordinator() -> Coord { Coord(self) }
    func makeUIView(context: Context) -> UIView {
        let v = UIView(); v.backgroundColor = .clear
        let c = context.coordinator
        let dbl = UITapGestureRecognizer(target: c, action: #selector(Coord.double(_:))); dbl.numberOfTapsRequired = 2
        let hold = UILongPressGestureRecognizer(target: c, action: #selector(Coord.hold(_:))); hold.minimumPressDuration = 0.35; hold.allowableMovement = 10
        let tap = UITapGestureRecognizer(target: c, action: #selector(Coord.tap(_:))); tap.require(toFail: dbl); tap.require(toFail: hold)
        let pan = UIPanGestureRecognizer(target: c, action: #selector(Coord.pan(_:))); pan.maximumNumberOfTouches = 1; pan.require(toFail: hold)
        pan.delegate = c
        [dbl, tap, hold, pan].forEach { v.addGestureRecognizer($0) }
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { context.coordinator.p = self }

    final class Coord: NSObject, UIGestureRecognizerDelegate {
        var p: GestureSurface
        init(_ p: GestureSurface) { self.p = p }
        @objc func tap(_ g: UITapGestureRecognizer) { p.onTap() }
        @objc func double(_ g: UITapGestureRecognizer) { guard let v = g.view else { return }; p.onDoubleTap(g.location(in: v).x / max(v.bounds.width, 1)) }
        @objc func hold(_ g: UILongPressGestureRecognizer) {
            switch g.state { case .began: p.onHold(true); case .ended, .cancelled, .failed: p.onHold(false); default: break }
        }
        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let v = g.view else { return }
            switch g.state {
            case .began: p.onDrag(.began)
            case .changed: p.onDrag(.changed(dx: g.translation(in: v).x, width: v.bounds.width, at: g.location(in: v), size: v.bounds.size))
            case .ended: p.onDrag(.ended(at: g.location(in: v), size: v.bounds.size))
            case .cancelled, .failed: p.onDrag(.cancelled)
            default: break
            }
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer, let v = pan.view else { return true }
            let s = pan.velocity(in: v)
            return abs(s.x) >= abs(s.y)
        }
    }
}

@MainActor final class PlaybackControl: ObservableObject {
    @Published var controls = true
    @Published var seekTarget: Double?
    @Published var seekFrom = 0.0
    @Published var cancelArmed = false
    @Published var fast = false
    @Published var flash: String?
    @Published var preview: UIImage?
    let player: AVPlayer
    var duration: Double
    private var hideTask: Task<Void, Never>?
    private var gen: AVAssetImageGenerator?
    private var lastPreview = 0.0
    var isPlaying: Bool { player.rate > 0 }
    var onToggle: (() -> Void)?

    init(player: AVPlayer, duration: Double) {
        self.player = player; self.duration = duration
        if let a = player.currentItem?.asset {
            let g = AVAssetImageGenerator(asset: a)
            g.maximumSize = CGSize(width: 320, height: 320)
            g.appliesPreferredTrackTransform = true
            g.requestedTimeToleranceBefore = CMTime(seconds: 0.4, preferredTimescale: 600)
            g.requestedTimeToleranceAfter = CMTime(seconds: 0.4, preferredTimescale: 600)
            gen = g
        }
    }
    var now: Double { let t = player.currentTime().seconds; return t.isFinite ? t : 0 }
    var dur: Double {
        if duration > 0 { return duration }
        let d = player.currentItem?.duration.seconds ?? 0
        return d.isFinite ? d : 0
    }

    func showControls() { withAnimation(.easeOut(duration: 0.2)) { controls = true }; scheduleHide() }
    func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, !Task.isCancelled, self.isPlaying, self.seekTarget == nil else { return }
            withAnimation(.easeOut(duration: 0.3)) { self.controls = false }
        }
    }
    func tap() { if controls { hideTask?.cancel(); withAnimation(.easeOut(duration: 0.2)) { controls = false } } else { showControls() } }
    func toggle() {
        if isPlaying { player.pause() } else { player.play() }
        onToggle?(); showControls()
    }
    func doubleTap(_ x: CGFloat) {
        if x < 0.33 { jump(-10) } else if x > 0.67 { jump(10) } else { toggle(); flashText(isPlaying ? "▶" : "❚❚") }
    }
    func jump(_ s: Double) {
        let t = max(0, min(max(dur - 0.1, 0), now + s))
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        flashText(s < 0 ? "◀◀ \(Int(-s)) 秒" : "▶▶ \(Int(s)) 秒")
    }
    func seek(_ t: Double) { player.seek(to: CMTime(seconds: max(0, min(dur, t)), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
    func flashText(_ s: String) {
        flash = s
        Task { [weak self] in try? await Task.sleep(nanoseconds: 700_000_000); if self?.flash == s { withAnimation { self?.flash = nil } } }
    }
    func hold(_ on: Bool) {
        if on {
            guard isPlaying else { return }
            fast = true; player.rate = 2
        } else if fast {
            fast = false
            if player.rate > 0 { player.rate = 1 }
        }
    }
    func drag(_ ph: GestureSurface.DragPhase) {
        switch ph {
        case .began:
            seekFrom = now; seekTarget = now; cancelArmed = false; controls = true; hideTask?.cancel()
        case .changed(let dx, let w, let at, let size):
            let span = min(max(dur, 1), 120)
            let t = max(0, min(dur, seekFrom + Double(dx / max(w, 1)) * span))
            seekTarget = t
            cancelArmed = at.y < 90 && (at.x < 130 || at.x > size.width - 130)
            if abs(t - lastPreview) > 0.6 { lastPreview = t; makePreview(t) }
        case .ended, .cancelled:
            if case .ended = ph, let t = seekTarget, !cancelArmed { seek(t) }
            seekTarget = nil; cancelArmed = false; preview = nil; scheduleHide()
        }
    }
    private func makePreview(_ t: Double) {
        guard let gen else { return }
        gen.cancelAllCGImageGeneration()
        gen.generateCGImageAsynchronously(for: CMTime(seconds: t, preferredTimescale: 600)) { [weak self] cg, _, _ in
            guard let cg else { return }
            let img = UIImage(cgImage: cg)
            Task { @MainActor in if self?.seekTarget != nil { self?.preview = img } }
        }
    }
}

struct PlaybackHUD: View {
    @ObservedObject var c: PlaybackControl
    var label: (Double) -> String? = { _ in nil }
    var body: some View {
        ZStack {
            if let t = c.seekTarget {
                VStack(spacing: 8) {
                    if let im = c.preview {
                        Image(uiImage: im).resizable().scaledToFit().frame(maxWidth: 220, maxHeight: 124)
                            .clipShape(RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.8), lineWidth: 2))
                    }
                    HStack(spacing: 4) {
                        Text(timeText(t)).foregroundStyle(Color.lime)
                        Text("/ " + timeText(c.dur)).foregroundStyle(.white)
                    }
                    .font(.system(size: 20, weight: .bold).monospacedDigit())
                    .padding(.horizontal, 16).padding(.vertical, 8).glass(20, dark: true)
                    let d = t - c.seekFrom
                    Text(c.cancelArmed ? "松手取消" : ((d >= 0 ? "▶▶ +" : "◀◀ -") + "\(Int(abs(d).rounded())) 秒" + (label(t).map { " · " + $0 } ?? "")))
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 5).glass(16, dark: true)
                }
                .transition(.opacity)
            }
            if c.fast {
                VStack { Text("▶▶ 2× 倍速播放中").font(.system(size: 16, weight: .bold)).foregroundStyle(Color.lime).padding(.horizontal, 16).padding(.vertical, 8).glass(20, dark: true); Spacer() }
                    .padding(.top, 14)
            }
            if let f = c.flash, c.seekTarget == nil {
                Text(f).font(.system(size: 22, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 10).glass(22, dark: true)
            }
        }
        .allowsHitTesting(false)
    }
}

struct ThinBar<Menu: View>: View {
    @ObservedObject var c: PlaybackControl
    var now: Double
    var marks: [(Double, Double)] = []
    @ViewBuilder var menu: () -> Menu
    @State private var drag: Double?
    var body: some View {
        HStack(spacing: 10) {
            Button { c.toggle() } label: { Image(systemName: c.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 15)).foregroundStyle(.white).frame(width: 26, height: 26) }
            Text(timeText(drag ?? now)).font(.system(size: 12.5, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
            GeometryReader { g in
                let d = max(c.dur, 1), x = g.size.width * min(1, (drag ?? now) / d)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.28)).frame(height: 4)
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, m in
                        Capsule().fill(Color.lime.opacity(0.9)).frame(width: max(2, g.size.width * (m.1 - m.0) / d), height: 4).offset(x: g.size.width * m.0 / d)
                    }
                    Circle().fill(.white).frame(width: 12, height: 12).offset(x: x - 6)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in drag = max(0, min(1, v.location.x / g.size.width)) * d; c.showControls() }
                    .onEnded { v in c.seek(max(0, min(1, v.location.x / g.size.width)) * d); drag = nil })
            }
            .frame(height: 22)
            Text(timeText(c.dur)).font(.system(size: 12.5, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
            menu()
        }
        .padding(.horizontal, 14).padding(.vertical, 6).glass(18, dark: true)
    }
}

struct SpeedCard: View {
    let shot: ShotRecord
    let unit: String
    var body: some View {
        if let v = speedShown(shot.speed, from: unit) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(v)").font(.system(size: 40, weight: .heavy).monospacedDigit()).foregroundStyle(Color.lime)
                VStack(alignment: .leading, spacing: 2) {
                    Text(unitName()).font(.system(size: 14.5, weight: .semibold))
                    Text((shot.nearHitter ? "近端 · " : "远端 · ") + shotName(shot.category) + (shot.bounceIn.map { $0 ? " · 界内" : " · 出界" } ?? "")).font(.system(size: 14.5)).opacity(0.8)
                }
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 16).padding(.vertical, 8).glass(20, dark: true)
        }
    }
}

func shotOnScreen(_ shots: [ShotRecord], at t: Double) -> ShotRecord? {
    shots.last { $0.speed != nil && ($0.bounceTime ?? $0.time) + 0.35 <= t && t - (($0.bounceTime ?? $0.time) + 0.35) < 2.0 }
}

struct ClipPlayer: View {
    let url: URL
    let item: VideoItem?
    let segments: [(Double, Double)]
    @Environment(\.dismiss) var dismiss
    @State var player: AVPlayer
    @StateObject var c: PlaybackControl
    @State var now = 0.0
    @State var saved: String?
    let timer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    init(url: URL, item: VideoItem?, segments: [(Double, Double)]) {
        self.url = url; self.item = item; self.segments = segments
        let p = AVPlayer(url: url)
        _player = State(initialValue: p)
        _c = StateObject(wrappedValue: PlaybackControl(player: p, duration: 0))
    }
    func source(_ t: Double) -> Double? {
        var acc = 0.0
        let total = item?.duration ?? .infinity
        for s in segments {
            let a = max(0, s.0), b = min(s.1, total - 0.05)
            guard b > a + 0.3 else { continue }
            if t <= acc + (b - a) { return a + (t - acc) }
            acc += b - a
        }
        return nil
    }
    var current: ShotRecord? {
        guard let item, let s = source(now) else { return nil }
        return shotOnScreen(item.shots, at: s)
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerLayerView(player: player).ignoresSafeArea()
            GestureSurface(onTap: { c.tap() }, onDoubleTap: { c.doubleTap($0) }, onDrag: { c.drag($0) }, onHold: { c.hold($0) }).ignoresSafeArea()
            PlaybackHUD(c: c)
            VStack {
                HStack(spacing: 10) {
                    if c.controls {
                        Button { player.pause(); setLandscape(false); dismiss() } label: {
                            Image(systemName: "chevron.left").font(.system(size: 17, weight: .bold)).foregroundStyle(.white).frame(width: 40, height: 40).glass(20, dark: true)
                        }
                    }
                    Spacer()
                }
                Spacer()
                HStack { Spacer(); if let s = current, let item { SpeedCard(shot: s, unit: item.unit).transition(.opacity) } }
                if c.controls {
                    ThinBar(c: c, now: now) {
                        Menu {
                            Button { Task { saved = await LayerRender.saveToPhotos(url) ? "已保存到相册" : "保存失败" } } label: { Label(saved ?? "保存到相册", systemImage: "arrow.down.to.line") }
                            ShareLink(item: url) { Label("分享", systemImage: "square.and.arrow.up") }
                        } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).foregroundStyle(.white).frame(width: 30, height: 26) }
                    }
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .onAppear { preferLandscape(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { preferLandscape() }; player.play(); c.scheduleHide() }
        .onDisappear { player.pause() }
        .onReceive(timer) { _ in now = c.now }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }
}
