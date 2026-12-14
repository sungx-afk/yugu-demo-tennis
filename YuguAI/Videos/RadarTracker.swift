import CoreGraphics
import Foundation

final class RadarTracker {
    struct Dot { let label: Int; let p: CGPoint; let alpha: CGFloat; let age: Double }
    static let net = 11.885
    static let q = 0.6, s0 = 0.4, s1 = 1.0, huber = 1.0, gate = 4.0, lose = 2.5, vote = 4.0, keep = 1.0, confirm = 3, showFor = 0.6

    private final class Track {
        var x: [Double]
        var P: [[Double]]
        var t: Double
        var hits = 1
        var votes: [(t: Double, label: Int)]
        var label: Int
        let side: Int
        init(_ z: (Double, Double), _ t: Double, _ label: Int, _ side: Int) {
            self.side = side
            x = [z.0, z.1, 0, 0]; P = [[0.3, 0, 0, 0], [0, 0.3, 0, 0], [0, 0, 4, 0], [0, 0, 0, 4]]
            self.t = t; votes = [(t, label)]; self.label = label
        }
    }
    private var tracks: [Track] = []
    private var lastStep = -1.0

    func reset() { tracks = []; lastStep = -1 }

    static func sigma(_ y: Double) -> Double { s0 + (s1 - s0) * min(1, max(0, y / 23.77)) }

    private static func predict(_ tr: Track, _ t: Double) -> (x: [Double], P: [[Double]]) {
        let dt = t - tr.t
        let F = [[1, 0, dt, 0], [0, 1, 0, dt], [0, 0, 1, 0], [0, 0, 0, 1.0]]
        let h = dt * dt / 2
        let G = [[h, 0], [0, h], [dt, 0], [0, dt]]
        var x = [Double](repeating: 0, count: 4)
        for i in 0..<4 { for k in 0..<4 { x[i] += F[i][k] * tr.x[k] } }
        var FP = [[Double]](repeating: [0, 0, 0, 0], count: 4)
        for i in 0..<4 { for j in 0..<4 { for k in 0..<4 { FP[i][j] += F[i][k] * tr.P[k][j] } } }
        var P = [[Double]](repeating: [0, 0, 0, 0], count: 4)
        for i in 0..<4 { for j in 0..<4 {
            var s = 0.0
            for k in 0..<4 { s += FP[i][k] * F[j][k] }
            s += (G[i][0] * G[j][0] + G[i][1] * G[j][1]) * q
            P[i][j] = s
        } }
        return (x, P)
    }

    private static func update(_ tr: Track, _ z: (Double, Double), _ t: Double) {
        let (x, P) = predict(tr, t)
        let sy = sigma(x[1])
        var r0 = (0.6 * sy) * (0.6 * sy), r1 = sy * sy
        let v = [z.0 - x[0], z.1 - x[1]]
        func S() -> (Double, Double, Double, Double) { (P[0][0] + r0, P[0][1], P[1][0], P[1][1] + r1) }
        var (a, b, c, d) = S()
        var det = a * d - b * c
        let m = (v[0] * (d * v[0] - b * v[1]) + v[1] * (-c * v[0] + a * v[1])) / det
        if m > 0, sqrt(m) > huber { let k = (sqrt(m) / huber) * (sqrt(m) / huber); r0 *= k; r1 *= k; (a, b, c, d) = S(); det = a * d - b * c }
        let Si = [[d / det, -b / det], [-c / det, a / det]]
        var K = [[Double]](repeating: [0, 0], count: 4)
        for i in 0..<4 { for j in 0..<2 { K[i][j] = P[i][0] * Si[0][j] + P[i][1] * Si[1][j] } }
        var nx = x
        for i in 0..<4 { nx[i] += K[i][0] * v[0] + K[i][1] * v[1] }
        var nP = P
        for i in 0..<4 { for j in 0..<4 { nP[i][j] = P[i][j] - (K[i][0] * P[0][j] + K[i][1] * P[1][j]) } }
        tr.x = nx; tr.P = nP; tr.t = t
    }

    private static func assign(_ cost: [[Double]]) -> [(Int, Int)] {
        let n = cost.count, m = cost.first?.count ?? 0
        guard n > 0, m > 0 else { return [] }
        var best: [(Int, Int)] = [], bestScore = (count: -1, sum: Double.infinity)
        var used = [Bool](repeating: false, count: m), cur: [(Int, Int)] = []
        func go(_ i: Int, _ sum: Double) {
            if i == n {
                if cur.count > bestScore.count || (cur.count == bestScore.count && sum < bestScore.sum) { bestScore = (cur.count, sum); best = cur }
                return
            }
            go(i + 1, sum)
            for j in 0..<m where !used[j] && cost[i][j].isFinite {
                used[j] = true; cur.append((i, j)); go(i + 1, sum + cost[i][j]); cur.removeLast(); used[j] = false
            }
        }
        go(0, 0)
        return best
    }

    private static func maxVotes(_ s: [[Double]]) -> [(Int, Int)] {
        let n = s.count, m = s.first?.count ?? 0
        var best: [(Int, Int)] = [], bestSum = -1.0, used = [Bool](repeating: false, count: m), cur: [(Int, Int)] = []
        let need = min(n, m)
        func go(_ i: Int, _ sum: Double) {
            if cur.count == need || i == n { if cur.count == need, sum > bestSum + 1e-9 { bestSum = sum; best = cur }; return }
            if n - i - 1 >= need - cur.count { go(i + 1, sum) }
            for j in 0..<m where !used[j] { used[j] = true; cur.append((i, j)); go(i + 1, sum + s[i][j]); cur.removeLast(); used[j] = false }
        }
        go(0, 0)
        return best
    }

    func step(_ t: Double, _ dets: [(label: Int, x: Double, y: Double, side: Int)]) {
        if lastStep >= 0, t < lastStep - 0.05 || t > lastStep + 1.0 { reset() }
        guard t != lastStep else { return }
        lastStep = t
        var cost = [[Double]](repeating: [Double](repeating: .infinity, count: dets.count), count: tracks.count)
        for (i, tr) in tracks.enumerated() {
            let p = Self.predict(tr, t).x
            let g = Self.gate + 1.5 * min(1, max(0, p[1] / 23.77))
            for (j, d) in dets.enumerated() where d.side == tr.side { let dist = hypot(d.x - p[0], d.y - p[1]); if dist < g { cost[i][j] = dist } }
        }
        var usedDet = Set<Int>()
        let rows = cost.indices.filter { cost[$0].contains { $0.isFinite } }
        let sub = rows.map { cost[$0] }
        for (ri, j) in Self.assign(sub) {
            let i = rows[ri]
            let tr = tracks[i], d = dets[j]
            Self.update(tr, (d.x, d.y), t); tr.hits += 1; tr.votes.append((t, d.label)); usedDet.insert(j)
        }
        tracks.removeAll { t - $0.t > Self.lose }
        for (j, d) in dets.enumerated() where !usedDet.contains(j) { tracks.append(Track((d.x, d.y), t, d.label, d.side)) }
        let live = tracks.filter { $0.hits >= Self.confirm }
        for tr in tracks { tr.votes.removeAll { t - $0.t > Self.vote } }
        let labels = Array(Set(live.flatMap { $0.votes.map(\.label) })).sorted()
        guard !live.isEmpty, !labels.isEmpty else { return }
        var score = [[Double]](repeating: [Double](repeating: 0, count: labels.count), count: live.count)
        for (i, tr) in live.enumerated() {
            for v in tr.votes { if let k = labels.firstIndex(of: v.label) { score[i][k] += 1 } }
            if let k = labels.firstIndex(of: tr.label) { score[i][k] += Self.keep * Double(tr.votes.count) }
        }
        for (i, k) in Self.maxVotes(score) where score[i][k] > 0 { live[i].label = labels[k] }
    }

    func dots(at t: Double) -> [Dot] {
        tracks.compactMap { tr in
            guard tr.hits >= Self.confirm else { return nil }
            let age = t - tr.t
            guard age <= Self.showFor else { return nil }
            let a = min(max(age, 0), 0.15)
            var y = tr.x[1] + tr.x[3] * a
            y = tr.side == 0 ? min(y, Self.net - 0.4) : max(y, Self.net + 0.4)
            let p = CGPoint(x: tr.x[0] + tr.x[2] * a, y: y)
            let alpha = CGFloat(age < 0.3 ? 1 : max(0, 1 - (age - 0.3) / 0.3))
            return Dot(label: tr.label, p: p, alpha: alpha, age: age)
        }
    }
}
