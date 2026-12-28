import AVFoundation
import AVKit
import SwiftUI
import YuguAIKit

@main
struct YuguAIApp: App {
    @UIApplicationDelegateAdaptor(OrientationDelegate.self) var delegate
    @StateObject var lib = Library()
    @StateObject var account = Account.shared
    var body: some Scene {
        WindowGroup { RootView().environmentObject(lib).environmentObject(account) }
    }
}

final class OrientationDelegate: NSObject, UIApplicationDelegate {
    static var mask: UIInterfaceOrientationMask = .portrait
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { Self.mask }
}

func allowRotation() {
    OrientationDelegate.mask = .allButUpsideDown
    guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
    for w in scene.windows { var vc = w.rootViewController; while let v = vc { v.setNeedsUpdateOfSupportedInterfaceOrientations(); vc = v.presentedViewController } }
}

func preferLandscape() {
    OrientationDelegate.mask = .landscape
    guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
    for w in scene.windows { var vc = w.rootViewController; while let v = vc { v.setNeedsUpdateOfSupportedInterfaceOrientations(); vc = v.presentedViewController } }
    scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape))
}

func setLandscape(_ on: Bool) {
    OrientationDelegate.mask = on ? .landscapeRight : .portrait
    guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
    for w in scene.windows { var vc = w.rootViewController; while let v = vc { v.setNeedsUpdateOfSupportedInterfaceOrientations(); vc = v.presentedViewController } }
    scene.requestGeometryUpdate(.iOS(interfaceOrientations: OrientationDelegate.mask))
}

struct RootView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var account: Account
    @Environment(\.scenePhase) var phase
    @State var showIntro = !UserDefaults.standard.bool(forKey: "introSeen")
    var body: some View {
        ZStack {
            TabView(selection: $lib.tab) {
                TrainTab().tag(0).tabItem { Label("训练", systemImage: "tennisball") }
                VideosTab().tag(1).tabItem { Label("视频", systemImage: "play.rectangle") }
                MeTab().tag(2).tabItem { Label("我", systemImage: "person") }
            }
            .tint(Color.okGreen)
            .memberGateHost()
            if showIntro {
                IntroView { UserDefaults.standard.set(true, forKey: "introSeen"); withAnimation(.easeOut(duration: 0.3)) { showIntro = false } }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .onAppear {
            Analyzer.resumePending(lib: lib)
            Task.detached(priority: .utility) { _ = OverlayTimeline.engineStamp }
            Task { await account.restoreSession() }
        }
        .onChange(of: phase) { _, p in
            if p == .background { MadeJob.sceneActive = false; MadeJob.stopAll(); Analyzer.pauseAll() }
            if p == .active {
                MadeJob.sceneActive = true
                if MadeJob.claims == 0 { MadeJob.resumePaused(lib: lib); Analyzer.resumePaused(lib: lib) }
                if !account.hasStoredToken { Task { await account.restoreSession() } }
            }
        }
    }
}

struct IntroView: View {
    let done: () -> Void
    @State private var player = AVPlayer(url: Bundle.main.url(forResource: "intro", withExtension: "mp4")!)
    @State private var canSkip = false
    @State private var obs: NSObjectProtocol?
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            PlayerLayerView(player: player, gravity: .resizeAspectFill).ignoresSafeArea()
            if canSkip {
                Button(action: finish) {
                    Text("跳过").font(.system(size: 17.5, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.35), lineWidth: 1))
                }
                .padding(.top, 12).padding(.trailing, 18)
                .transition(.opacity)
            }
        }
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            player.play()
            obs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { _ in finish() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { withAnimation { canSkip = true } }
        }
        .onDisappear { player.pause(); if let obs { NotificationCenter.default.removeObserver(obs) } }
    }
    func finish() { player.pause(); done() }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect
    func makeUIView(context: Context) -> V { let v = V(); v.pl.player = player; v.pl.videoGravity = gravity; return v }
    func updateUIView(_ v: V, context: Context) {}
    final class V: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var pl: AVPlayerLayer { layer as! AVPlayerLayer }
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

struct Glass: ViewModifier {
    var radius: CGFloat = 18
    var dark = false
    func body(content: Content) -> some View {
        content
            .background(dark ? AnyShapeStyle(.ultraThinMaterial.opacity(0.9)) : AnyShapeStyle(.regularMaterial), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(.white.opacity(dark ? 0.25 : 0.5), lineWidth: 1))
    }
}

extension View {
    func glass(_ r: CGFloat = 18, dark: Bool = false) -> some View { modifier(Glass(radius: r, dark: dark)) }
}

struct ProgressRing: View {
    let progress: Double
    let stage: String
    var failed = false
    @State private var spin = false
    @State private var pulse = false
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle().fill(Color.okGreen.opacity(pulse ? 0.16 : 0.06)).frame(width: 230, height: 230).blur(radius: 20)
                Circle().stroke(Color.okGreen.opacity(0.15), lineWidth: 14)
                Circle().trim(from: 0, to: max(0.001, progress))
                    .stroke(AngularGradient(colors: [Color.okGreen, Color.lime, Color.okGreen], center: .center), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.5), value: progress)
                Circle().fill(Color.lime).frame(width: 10, height: 10).offset(y: -95).rotationEffect(.degrees(spin ? 360 : 0))
                VStack(spacing: 6) {
                    Image(systemName: "tennisball.fill").font(.system(size: 26)).foregroundStyle(Color.lime).symbolEffect(.bounce, options: .repeating, isActive: !failed && progress < 1)
                    Text("\(Int(progress * 100))%").font(.system(size: 36, weight: .bold).monospacedDigit()).contentTransition(.numericText()).animation(.default, value: Int(progress * 100))
                }
            }
            .frame(width: 250, height: 250)
            Text(stage).font(.system(size: 17.5, weight: .semibold)).foregroundStyle(failed ? Color.red : Color.primary).multilineTextAlignment(.center)
                .lineLimit(2).frame(maxWidth: 320, minHeight: 50, alignment: .top)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.3), value: stage)
        }
        .onAppear {
            withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) { spin = true }
            withAnimation(.easeInOut(duration: 1.2).repeatForever()) { pulse = true }
        }
    }
}

struct Appear: ViewModifier {
    let delay: Double
    @State private var on = false
    func body(content: Content) -> some View {
        content.opacity(on ? 1 : 0).offset(y: on ? 0 : 18)
            .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.85).delay(delay)) { on = true } }
    }
}

extension View {
    func appear(_ delay: Double = 0) -> some View { modifier(Appear(delay: delay)) }
}
