import Accelerate
import AVFoundation
import Foundation
import SwiftUI
import UIKit
import YuguAIKit

struct ShotGroup: Codable {
    var count = 0
    var inCount = 0
    var judged = 0
    var speeds: [Int] = []
    var successPct: Int? { judged > 0 ? Int((Double(inCount) / Double(judged) * 100).rounded()) : nil }
    var avgSpeed: Int? { speeds.isEmpty ? nil : speeds.reduce(0, +) / speeds.count }
    var topSpeed: Int? { speeds.max() }
}

struct PersonStats: Codable {
    var hits = 0
    var forehand = ShotGroup()
    var backhand = ShotGroup()
    var serve = ShotGroup()
    var distanceM = 0.0
}

struct PlayerInfo: Codable, Identifiable {
    var id: Int
    var name: String
    var cropFile: String?
    var stats = PersonStats()
    var seenSteps = 0
    var rosterID: String?
    var suggest: String?
    var appearance: [Float]?
    var near: Bool?
}

struct RallyClip: Codable, Identifiable {
    var id: Int
    var start: Double
    var end: Double
    var shots: Int
    var file: String?
}

struct VideoItem: Codable, Identifiable {
    var id = UUID()
    var title: String
    var date = Date()
    var file: String
    var duration: Double = 0
    var doubles = false
    var keepValid = true
    var cutRallies = true
    var analyzed = false
    var players: [PlayerInfo] = []
    var shots: [ShotRecord] = []
    var shotPlayer: [Int] = []
    var liveSummary: SessionSummary?
    var cues = 0
    var coachFile: String?
    var coachFiles: [String: String]?
    var coachSigs: [String: String]?
    var coachUsable: [String: Int]?
    var trackFile: String?
    var overlayFile: String?
    var checks: [ShotChecks?]?
    var overlayMeta: String?
    var reelFile: String?
    var manualTitle: Bool?
    var shotCrops: [String?]?
    var shotsChecked: Bool?
    var distLog: [[Double]]?
    var playMode: Int?
    var doublesShare: Double?
    var pendingAnalysis: Bool?
    var needsPrep: Bool?
    var analysisTries: Int?
    var runMark: String?
    var rallies: [RallyClip] = []
    var keptFile: String?
    var cloudVideoID: String?
    var unit = "km/h"
}

@MainActor final class Library: ObservableObject {
    static weak var shared: Library?
    @Published var items: [VideoItem] = []
    @Published var tab = 0
    @Published var openVideo: UUID?
    @Published var rightHanded = true { didSet { UserDefaults.standard.set(rightHanded, forKey: "rightHanded") } }
    @Published var mph = false { didSet { UserDefaults.standard.set(mph, forKey: "mph") } }
    @Published var voiceOn = true { didSet { UserDefaults.standard.set(voiceOn, forKey: "voiceOn") } }
    @Published var recordTraining = true { didSet { UserDefaults.standard.set(recordTraining, forKey: "recordTraining") } }
    @Published var youSide = -1 { didSet { UserDefaults.standard.set(youSide, forKey: "youSide") } }
    nonisolated static var youSideSetting: Int { UserDefaults.standard.object(forKey: "youSide") == nil ? -1 : UserDefaults.standard.integer(forKey: "youSide") }
    @Published var roster: [RosterPlayer] = []
    private var rosterStore: URL { Self.dir.appendingPathComponent("roster.json") }
    @Published var layers: OverlayLayers = [.cue, .call, .path, .speed, .players] { didSet { UserDefaults.standard.set(layers.rawValue, forKey: "layers3") } }
    @Published var trainLayers: OverlayLayers = [.cue, .call, .path, .players] { didSet { UserDefaults.standard.set(trainLayers.rawValue, forKey: "trainLayers") } }
    nonisolated static let dir: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("library", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private var store: URL { Self.dir.appendingPathComponent("items.json") }

    init() {
        Library.shared = self
        let u = UserDefaults.standard
        if u.object(forKey: "rightHanded") != nil { rightHanded = u.bool(forKey: "rightHanded") }
        mph = u.bool(forKey: "mph")
        if u.object(forKey: "voiceOn") != nil { voiceOn = u.bool(forKey: "voiceOn") }
        if u.object(forKey: "recordTraining") != nil { recordTraining = u.bool(forKey: "recordTraining") }
        youSide = Library.youSideSetting
        if u.object(forKey: "layers3") != nil {
            layers = OverlayLayers(rawValue: u.integer(forKey: "layers3"))
            if !u.bool(forKey: "layersPlayersAdded") { layers.insert(.players); u.set(true, forKey: "layersPlayersAdded") }
        }
        else {
            var l: OverlayLayers = layers
            if let old = (u.object(forKey: "layers2") ?? u.object(forKey: "layers")) as? Int { l = OverlayLayers(rawValue: old); if l.contains(.cue) { l.insert(.call) } }
            if u.object(forKey: "voiceOn") != nil, !u.bool(forKey: "voiceOn") { l.remove(.cue); l.remove(.call) }
            layers = l
        }
        trainLayers = u.object(forKey: "trainLayers") != nil ? OverlayLayers(rawValue: u.integer(forKey: "trainLayers")) : layers.subtracting([.speed, .score, .trail]).union([.cue, .call])
        if let d = try? Data(contentsOf: store), let s = try? JSONDecoder().decode([VideoItem].self, from: d) {
            items = s.map { v in
                var v = v
                guard v.manualTitle != true else { return v }
                if v.title == v.file || v.title.hasPrefix("上传 ") || v.title.hasPrefix("录制 ") || v.title.hasPrefix("步伐训练 ") {
                    let kind = v.liveSummary != nil ? "步伐训练" : v.analyzed ? (v.doubles ? "双打" : "单打") : v.file.hasPrefix("rec_") ? "录制" : "上传"
                    v.title = autoTitle(v.date, kind)
                }
                return v
            }
        }
        if let d = try? Data(contentsOf: rosterStore), let r = try? JSONDecoder().decode([RosterPlayer].self, from: d) { roster = r }
        cleanCameraLeftovers()
    }
    func saveRoster() { if let d = try? JSONEncoder().encode(roster) { try? d.write(to: rosterStore) } }

    func assignRoster(_ v: inout VideoItem) {
        let vec = Dictionary(uniqueKeysWithValues: v.players.filter { $0.rosterID == nil }.compactMap { p in p.appearance.map { (p.id, $0) } })
        guard !vec.isEmpty else { return }
        for (pid, m) in Roster.match(vec, roster: roster) {
            guard let k = v.players.firstIndex(where: { $0.id == pid }) else { continue }
            v.players[k].suggest = nil
            switch m {
            case .same(let u):
                if let r = roster.firstIndex(where: { $0.id == u }) {
                    roster[r].vector = Roster.blend(roster[r].vector, vec[pid]!, weightOld: Float(min(roster[r].sessions, 5)))
                    roster[r].sessions += 1; roster[r].lastSeen = Date()
                    v.players[k].rosterID = u.uuidString; v.players[k].name = roster[r].name
                }
            case .suggest(let u):
                v.players[k].suggest = u.uuidString
                fallthrough
            case .new:
                let p = RosterPlayer(name: Roster.freshName(taken: Set(roster.map(\.name)), seed: roster.count + pid), vector: vec[pid]!)
                roster.append(p); v.players[k].rosterID = p.id.uuidString; v.players[k].name = p.name
            @unknown default: break
            }
        }
        saveRoster()
    }
    func carryRoster(from old: VideoItem, to v: inout VideoItem) {
        let olds = old.players.filter { $0.rosterID != nil && $0.appearance != nil }
        let news = v.players.indices.filter { v.players[$0].appearance != nil }
        guard !olds.isEmpty, !news.isEmpty else { return }
        func cos(_ a: [Float], _ b: [Float]) -> Float { guard a.count == b.count else { return -1 }; var r: Float = 0; vDSP_dotpr(a, 1, b, 1, &r, vDSP_Length(a.count)); return r }
        let S = news.map { k in olds.map { cos(v.players[k].appearance!, $0.appearance!) } }
        var best: [(Int, Int)] = [], bestSum: Float = -1, used = [Bool](repeating: false, count: olds.count), cur: [(Int, Int)] = []
        func go(_ i: Int, _ sum: Float) {
            if i == news.count { if sum > bestSum { bestSum = sum; best = cur }; return }
            go(i + 1, sum)
            for j in olds.indices where !used[j] && S[i][j] >= 0.8 { used[j] = true; cur.append((i, j)); go(i + 1, sum + S[i][j]); cur.removeLast(); used[j] = false }
        }
        go(0, 0)
        for (i, j) in best {
            let k = news[i], u = olds[j].rosterID!
            guard let r = roster.firstIndex(where: { $0.id.uuidString == u }) else { continue }
            v.players[k].rosterID = u; v.players[k].name = roster[r].name; v.players[k].suggest = olds[j].suggest
            roster[r].sessions += 1; roster[r].lastSeen = Date()
        }
        saveRoster()
    }
    func releaseRoster(_ v: VideoItem) {
        for p in v.players { if let u = p.rosterID, let r = roster.firstIndex(where: { $0.id.uuidString == u }) { roster[r].sessions = max(0, roster[r].sessions - 1) } }
    }
    func confirmSuggestion(_ id: UUID, pid: Int) {
        guard var v = item(id), let k = v.players.firstIndex(where: { $0.id == pid }), let u = v.players[k].suggest,
              let t = roster.firstIndex(where: { $0.id.uuidString == u }) else { return }
        if let old = v.players[k].rosterID, old != u, !items.contains(where: { $0.id != id && $0.players.contains { $0.rosterID == old } }) { roster.removeAll { $0.id.uuidString == old } }
        guard let t2 = roster.firstIndex(where: { $0.id.uuidString == u }) else { return }
        _ = t
        if let a = v.players[k].appearance { roster[t2].vector = Roster.blend(roster[t2].vector, a, weightOld: Float(min(roster[t2].sessions, 5))) }
        roster[t2].sessions += 1; roster[t2].lastSeen = Date()
        v.players[k].rosterID = u; v.players[k].suggest = nil; v.players[k].name = roster[t2].name
        saveRoster(); upsert(v)
    }
    func rejectSuggestion(_ id: UUID, pid: Int) {
        guard var v = item(id), let k = v.players.firstIndex(where: { $0.id == pid }) else { return }
        v.players[k].suggest = nil; upsert(v)
    }
    @discardableResult func renamePlayer(_ id: UUID, pid: Int, name: String, isMe: Bool) -> Bool {
        guard var v = item(id), let k = v.players.firstIndex(where: { $0.id == pid }) else { return false }
        let nm = name.trimmingCharacters(in: .whitespaces)
        if let u = v.players[k].rosterID, let r = roster.firstIndex(where: { $0.id.uuidString == u }) {
            if !nm.isEmpty, roster.contains(where: { $0.name == nm && $0.id.uuidString != u }) { return false }
            if !nm.isEmpty { roster[r].name = nm }
            if isMe { for j in roster.indices { roster[j].isMe = j == r } } else if roster[r].isMe { roster[r].isMe = false }
            saveRoster()
            let shown = roster[r].name
            for i in items.indices { for j in items[i].players.indices where items[i].players[j].rosterID == u { items[i].players[j].name = shown } }
            save()
        } else if !nm.isEmpty {
            v.players[k].name = nm; upsert(v)
        }
        return true
    }
    func isMe(_ p: PlayerInfo) -> Bool { p.rosterID.map { u in roster.first { $0.id.uuidString == u }?.isMe ?? false } ?? false }
    func cleanCameraLeftovers() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        guard let names = try? fm.contentsOfDirectory(atPath: docs.path) else { return }
        func size(_ u: URL) -> Int { (try? fm.attributesOfItem(atPath: u.path)[.size] as? Int) ?? -1 }
        let libSizes = Set(((try? fm.contentsOfDirectory(atPath: Self.dir.path)) ?? []).filter { $0.hasSuffix(".mp4") || $0.hasSuffix(".mov") }.map { size(Self.url($0)) })
        for n in names where n.hasPrefix("camera_") && n.hasSuffix(".mp4") {
            let u = docs.appendingPathComponent(n), sz = size(u)
            guard sz > 0 else { continue }
            if libSizes.contains(sz) { try? fm.removeItem(at: u); continue }
            let name = "rec_" + n.dropFirst("camera_".count)
            guard (try? fm.moveItem(at: u, to: Self.url(name))) != nil else { continue }
            let made = (try? fm.attributesOfItem(atPath: Self.url(name).path)[.creationDate] as? Date) ?? Date()
            var v = VideoItem(title: autoTitle(made, "录制"), file: name)
            v.date = made
            upsert(v)
        }
    }
    nonisolated static func url(_ name: String) -> URL { dir.appendingPathComponent(name) }
    func save() { if let d = try? JSONEncoder().encode(items) { try? d.write(to: store) } }
    func upsert(_ v: VideoItem) {
        if let k = items.firstIndex(where: { $0.id == v.id }) { items[k] = v } else { items.insert(v, at: 0) }
        save()
    }
    func remove(_ v: VideoItem) {
        MadeJob.discard(v.id)
        Analyzer.discard(v.id)
        items.removeAll { $0.id == v.id }
        save()
        let fm = FileManager.default
        if !v.file.isEmpty { try? fm.removeItem(at: Self.url(v.file)) }
        if let names = try? fm.contentsOfDirectory(atPath: Self.dir.path) {
            for n in names where n.hasPrefix(v.id.uuidString) { try? fm.removeItem(at: Self.url(n)) }
        }
    }
    func item(_ id: UUID) -> VideoItem? { items.first { $0.id == id } }
    func layerShown(_ l: OverlayLayers, train: Bool = false) -> Bool {
        let s = train ? trainLayers : layers
        return s.contains(l) && (l != .path || s.contains(.court))
    }
    func toggleLayer(_ l: OverlayLayers, train: Bool = false) {
        var s = train ? trainLayers : layers
        if layerShown(l, train: train) { s.remove(l) }
        else {
            s.insert(l)
            if l == .path { s.insert(.court) }
        }
        if train { trainLayers = s } else { layers = s }
    }
    func rename(_ id: UUID, _ t: String) {
        guard var v = item(id), !t.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        v.title = t; v.manualTitle = true; upsert(v)
    }
}

extension Color {
    static let lime = Color(red: 200 / 255, green: 240 / 255, blue: 60 / 255)
    static let ink = Color(red: 11 / 255, green: 11 / 255, blue: 12 / 255)
    static let sub = Color.secondary
    static let group = Color(.systemGroupedBackground)
    static let card = Color(.secondarySystemGroupedBackground)
    static let field = Color(.tertiarySystemFill)
    static let statDark = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor.tertiarySystemGroupedBackground : UIColor.black })
    static let okGreen = Color(red: 48 / 255, green: 200 / 255, blue: 94 / 255)
}

func shotName(_ c: String) -> String {
    ["forehand": "正手", "backhand": "反手", "serve": "发球", "volley": "截击", "overhead": "高压", "dropshot": "放小球", "feed": "喂球"][c] ?? c
}

func timeText(_ s: Double) -> String {
    let t = max(0, Int(s.rounded()))
    return String(format: "%d:%02d", t / 60, t % 60)
}

extension VideoItem {
    mutating func swapPlayers(_ a: Int, _ b: Int, fromRally r: Int) {
        let start = rallies.first(where: { $0.id == r })?.start ?? shots.first(where: { $0.rally == r }).map { $0.time - 1.2 } ?? 0
        for (i, s) in shots.enumerated() where i < shotPlayer.count && s.rally >= r {
            if shotPlayer[i] == a { shotPlayer[i] = b } else if shotPlayer[i] == b { shotPlayer[i] = a }
        }
        if var log = distLog {
            for i in log.indices where log[i].count == 3 && log[i][0] >= start {
                if Int(log[i][1]) == a { log[i][1] = Double(b) } else if Int(log[i][1]) == b { log[i][1] = Double(a) }
            }
            distLog = log
        }
        recomputeStats()
    }
    mutating func recomputeStats() {
        for k in players.indices {
            let d = players[k].stats.distanceM
            players[k].stats = PersonStats()
            players[k].stats.distanceM = distLog == nil ? d : 0
        }
        for r in distLog ?? [] where r.count == 3 {
            if let k = players.firstIndex(where: { $0.id == Int(r[1]) }) { players[k].stats.distanceM += r[2] }
        }
        for (i, s) in shots.enumerated() {
            guard i < shotPlayer.count, let k = players.firstIndex(where: { $0.id == shotPlayer[i] }) else { continue }
            players[k].stats.hits += 1
            func add(_ g: inout ShotGroup) {
                g.count += 1
                if let v = s.speed { g.speeds.append(v) }
                if let b = s.bounceIn { g.judged += 1; if b { g.inCount += 1 } }
            }
            switch s.category {
            case "forehand": add(&players[k].stats.forehand)
            case "backhand": add(&players[k].stats.backhand)
            case "serve": add(&players[k].stats.serve)
            default: break
            }
        }
    }
}

nonisolated func showMph() -> Bool { UserDefaults.standard.bool(forKey: "mph") }
nonisolated func unitName() -> String { showMph() ? "英里/时" : "公里/时" }
nonisolated func speedShown(_ v: Int?, from unit: String) -> Int? {
    guard let v else { return nil }
    let stored = unit == "mph", want = showMph()
    return stored == want ? v : Int((Double(v) * (want ? 0.621371 : 1.609344)).rounded())
}
nonisolated func shotsShown(_ shots: [ShotRecord], from unit: String) -> [ShotRecord] {
    guard (unit == "mph") != showMph() else { return shots }
    return shots.map { var s = $0; s.speed = speedShown(s.speed, from: unit); return s }
}

func autoTitle(_ d: Date, _ kind: String) -> String {
    let c = Calendar.current
    let wd = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][c.component(.weekday, from: d) - 1]
    let h = c.component(.hour, from: d)
    let p = h < 6 ? "凌晨" : h < 12 ? "上午" : h < 14 ? "中午" : h < 18 ? "下午" : "晚上"
    return "\(wd)\(p) · \(kind)"
}

func videoDate(_ url: URL) async -> Date? {
    guard let m = try? await AVURLAsset(url: url).load(.creationDate) else { return nil }
    return try? await m.load(.dateValue)
}

@MainActor enum Awake {
    static var holds = 0
    static func hold() { holds += 1; UIApplication.shared.isIdleTimerDisabled = true }
    static func release() { holds = max(0, holds - 1); if holds == 0 { UIApplication.shared.isIdleTimerDisabled = false } }
}

actor HeavyGate {
    static let shared = HeavyGate()
    private var busy = false
    private var waiters: [(id: UUID, c: CheckedContinuation<Void, Error>)] = []
    func acquire() async throws {
        if !busy { busy = true; return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                if Task.isCancelled { c.resume(throwing: CancellationError()) } else { waiters.append((id, c)) }
            }
        } onCancel: {
            Task { await self.drop(id) }
        }
    }
    private func drop(_ id: UUID) {
        if let k = waiters.firstIndex(where: { $0.id == id }) { waiters.remove(at: k).c.resume(throwing: CancellationError()) }
    }
    func release() {
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().c.resume() }
    }
}
