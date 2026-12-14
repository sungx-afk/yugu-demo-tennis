import AVFoundation
import CoreImage
import Photos
import UIKit
import YuguAIKit

enum SpeedExport {
    struct Fail: LocalizedError { let errorDescription: String? }

    static func tag(_ v: Int, _ unit: String, _ sub: String, scale s: CGFloat) -> CIImage? {
        let w = 320 * s, h = 100 * s
        let img = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; return f }()).image { _ in
            UIColor.black.withAlphaComponent(0.55).setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerRadius: h / 2).fill()
            NSString(string: "\(v)").draw(at: CGPoint(x: 28 * s, y: 12 * s), withAttributes: [.font: UIFont.systemFont(ofSize: 56 * s, weight: .heavy), .foregroundColor: UIColor(red: 200 / 255, green: 240 / 255, blue: 60 / 255, alpha: 1)])
            NSString(string: unit).draw(at: CGPoint(x: 150 * s, y: 20 * s), withAttributes: [.font: UIFont.systemFont(ofSize: 22 * s, weight: .semibold), .foregroundColor: UIColor.white])
            NSString(string: sub).draw(at: CGPoint(x: 150 * s, y: 52 * s), withAttributes: [.font: UIFont.systemFont(ofSize: 20 * s, weight: .medium), .foregroundColor: UIColor.white.withAlphaComponent(0.85)])
        }
        return img.cgImage.map { CIImage(cgImage: $0) }
    }

    static func mark(scale s: CGFloat) -> CIImage? {
        let img = UIGraphicsImageRenderer(size: CGSize(width: 220 * s, height: 44 * s), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; return f }()).image { _ in
            NSString(string: "鱼骨AI").draw(at: CGPoint(x: 0, y: 0), withAttributes: [.font: UIFont.systemFont(ofSize: 28 * s, weight: .bold), .foregroundColor: UIColor.white.withAlphaComponent(0.85)])
        }
        return img.cgImage.map { CIImage(cgImage: $0) }
    }

    static func run(_ item: VideoItem, progress: @escaping (Double) -> Void) async throws -> URL {
        let src = AVURLAsset(url: Library.url(item.file))
        guard let vt = try await src.loadTracks(withMediaType: .video).first else { throw Fail(errorDescription: "视频里没有画面") }
        let natural = try await vt.load(.naturalSize)
        let tf = try await vt.load(.preferredTransform)
        let r = CGRect(origin: .zero, size: natural).applying(tf)
        let size = CGSize(width: abs(r.width), height: abs(r.height))
        let s = size.height / 720
        let unit = unitName()
        var tags: [(t: Double, img: CIImage)] = []
        for shot in item.shots {
            guard let v = speedShown(shot.speed, from: item.unit), let im = tag(v, unit, shotName(shot.category) + (shot.bounceIn.map { $0 ? " · 界内" : " · 出界" } ?? ""), scale: s) else { continue }
            tags.append((shot.time, im.transformed(by: CGAffineTransform(translationX: size.width - 320 * s - 36 * s, y: size.height - 100 * s - 40 * s))))
        }
        let wm = mark(scale: s)?.transformed(by: CGAffineTransform(translationX: size.width - 130 * s, y: 26 * s))
        let vc = try await AVMutableVideoComposition.videoComposition(with: src) { req in
            let t = req.compositionTime.seconds
            var out = req.sourceImage.clampedToExtent()
            if let k = tags.lastIndex(where: { $0.t <= t && t < $0.t + 2.2 }) {
                let a = min(1, (t - tags[k].t) / 0.15, (tags[k].t + 2.2 - t) / 0.2)
                let im = tags[k].img.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(a))])
                out = im.composited(over: out)
            }
            if let wm { out = wm.composited(over: out) }
            req.finish(with: out.cropped(to: req.sourceImage.extent), context: nil)
        }
        let out = Library.url("\(item.id.uuidString)_speed.mp4")
        try? FileManager.default.removeItem(at: out)
        guard let ex = AVAssetExportSession(asset: src, presetName: AVAssetExportPresetHighestQuality) else { throw Fail(errorDescription: "无法导出") }
        ex.videoComposition = vc
        let poll = Task { while !Task.isCancelled { progress(Double(ex.progress)); try? await Task.sleep(nanoseconds: 300_000_000) } }
        defer { poll.cancel() }
        try await ex.export(to: out, as: .mp4)
        let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in
                guard st == .authorized || st == .limited else { c.resume(returning: false); return }
                PHPhotoLibrary.shared().performChanges({ PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: out) }) { done, _ in c.resume(returning: done) }
            }
        }
        if !ok { throw Fail(errorDescription: "已导出，但没能存入相册（请在设置里允许访问相册）") }
        return out
    }
}
