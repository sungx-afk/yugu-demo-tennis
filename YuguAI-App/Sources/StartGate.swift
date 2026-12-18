import AVFoundation
import SwiftUI
import UIKit

struct StartGate: View {
    let cam: CameraSource
    var ready = true
    var waiting = "正在加载…"
    let onStart: () -> Void
    @AppStorage("startCountdown") var countdown = true
    @State private var zoom = 0.8
    private let haptic = UIImpactFeedbackGenerator(style: .medium)
    @State private var pinchBase: Double?
    @State private var left: Int?
    @State private var counter: Task<Void, Never>?
    @State private var lens: (Double, Double) = (1, 1)

    var presets: [Double] { [0.8, 1].filter { $0 >= lens.0 - 0.001 && $0 <= lens.1 + 0.001 } }

    var body: some View {
        ZStack {
            Color.black.opacity(left == nil ? 0.32 : 0.2).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { if left != nil { cancel() } }
            if let n = left {
                VStack(spacing: 14) {
                    Text("\(n)").font(.system(size: 76, weight: .bold).monospacedDigit()).foregroundStyle(Color.lime)
                        .frame(width: 124, height: 124).background(Circle().fill(.black.opacity(0.55)))
                    Text("倒数结束自动开始录像 · 点任意处取消").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                }
                .allowsHitTesting(false)
            } else {
                VStack(spacing: 10) {
                    Text("先把手机装好、对准球场").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                    Text("画面里能看到两条底线最好 · 装好后再点开始").font(.system(size: 14.5)).foregroundStyle(.white.opacity(0.8))
                    Button { begin() } label: {
                        HStack(spacing: 10) {
                            Circle().fill(Color.red).frame(width: 18, height: 18)
                            Text(ready ? "开始录制" : waiting).font(.system(size: 21, weight: .bold)).foregroundStyle(Color.ink)
                        }
                        .padding(.horizontal, 34).frame(height: 62).background(Capsule().fill(ready ? Color.lime : Color.lime.opacity(0.45)))
                    }
                    .disabled(!ready)
                    .padding(.top, 8)
                    Button { countdown.toggle() } label: {
                        Label("点后倒数 5 秒再开始", systemImage: countdown ? "checkmark.square.fill" : "square")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).glass(18, dark: true)
                    }
                    Text("未点开始前：只预览，不录像、不分析").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.6)).padding(.top, 4)
                }
                VStack {
                    HStack {
                        Spacer()
                        if presets.count > 1 {
                            HStack(spacing: 4) {
                                ForEach(presets, id: \.self) { p in
                                    Button { set(p) } label: {
                                        Text(label(p)).font(.system(size: 15, weight: .bold)).foregroundStyle(abs(zoom - p) < 0.05 ? Color.ink : .white)
                                            .frame(width: 58, height: 34).background(Capsule().fill(abs(zoom - p) < 0.05 ? Color.lime : .clear))
                                    }
                                }
                            }
                            .padding(4).glass(21, dark: true)
                        }
                    }
                    if presets.count > 1 {
                        HStack {
                            Spacer()
                            Text(zoom < 0.79 ? String(format: "%.1f× 超广角：远处的球和人更小，测速可能不准", zoom) : String(format: "%.1f× · 两指捏合可缩放 · 开始后镜头锁定", zoom).replacingOccurrences(of: ".0×", with: "×"))
                                .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 6).glass(14, dark: true)
                        }
                    }
                    Spacer()
                }
                .padding(.top, 16).padding(.trailing, 20)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(MagnificationGesture()
            .onChanged { m in
                guard left == nil else { return }
                let b = pinchBase ?? raw(zoom); pinchBase = b
                set(detent(b * Double(m)))
            }
            .onEnded { _ in pinchBase = nil })
        .onAppear {
            Task {
                for _ in 0..<40 {
                    if cam.device != nil { break }
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }
                lens = (cam.minZoom, cam.maxZoom)
                try? AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(true)
                set(0.8)
                haptic.prepare()
            }
        }
        .onDisappear { counter?.cancel() }
    }

    func label(_ p: Double) -> String { p == 1 ? "1×" : String(format: "%.1f×", p).replacingOccurrences(of: ".0", with: "") }
    func set(_ z: Double) {
        let v = max(lens.0, min(lens.1, z))
        if (zoom - 0.8) * (v - 0.8) < 0 || (abs(v - 0.8) < 0.001 && abs(zoom - 0.8) > 0.001) { haptic.impactOccurred() }
        zoom = v
        cam.setZoom(v)
    }
    func detent(_ r: Double) -> Double {
        if r >= 0.8 { return r }
        if r >= 0.72 { return 0.8 }
        return 0.5 + (r - 0.5) * 0.3 / 0.22
    }
    func raw(_ z: Double) -> Double { z >= 0.8 ? z : 0.5 + (z - 0.5) * 0.22 / 0.3 }
    func begin() {
        guard ready else { return }
        guard countdown else { onStart(); return }
        left = 5
        counter = Task { @MainActor in
            for n in stride(from: 4, through: 0, by: -1) {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled || left == nil { return }
                if n == 0 { left = nil; onStart() } else { left = n }
            }
        }
    }
    func cancel() { counter?.cancel(); counter = nil; left = nil }
}
