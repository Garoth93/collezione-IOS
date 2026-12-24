import SwiftUI

// Material 3 Expressive foundations, shared by the app and the widgets:
// the shape library (with morphing), motion tokens and emphasized type.

// MARK: - Shape library

/// The M3 Expressive shapes, drawn from a polar radius function so that any
/// shape can morph into any other (same number of samples).
enum M3ShapeKind: String, CaseIterable, Hashable, Sendable {
    case circle, squircle, cookie4, cookie6, cookie9, cookie12, clover4, clover8
    case sunny, verySunny, softBurst, flower, gem, pentagon, puffy, pill

    static let sampleCount = 180

    /// Normalized radii (max = 1), smoothed so every corner is rounded.
    var radii: [Double] { M3ShapeKind.cache[self] ?? [] }

    private static let cache: [M3ShapeKind: [Double]] = {
        var d: [M3ShapeKind: [Double]] = [:]
        for k in M3ShapeKind.allCases { d[k] = k.compute() }
        return d
    }()

    private func raw(_ t: Double) -> Double {
        func lobes(_ n: Double, _ base: Double, _ amp: Double, _ sharp: Double) -> Double {
            let c = cos(n * t)
            // sharp > 1 → pointy peaks, < 1 → round lobes and pinched valleys.
            let x = pow((c + 1) / 2, sharp)
            return base + amp * x
        }
        func polygon(_ n: Double) -> Double {
            let seg = 2 * Double.pi / n
            let a = (t + Double.pi / 2).truncatingRemainder(dividingBy: seg) - seg / 2
            return cos(Double.pi / n) / cos(a)
        }
        switch self {
        case .circle: return 1
        case .squircle:
            let p = 4.0
            return pow(pow(abs(cos(t)), p) + pow(abs(sin(t)), p), -1 / p)
        case .cookie4: return lobes(4, 0.80, 0.20, 1)
        case .cookie6: return lobes(6, 0.84, 0.16, 1)
        case .cookie9: return lobes(9, 0.88, 0.12, 1)
        case .cookie12: return lobes(12, 0.90, 0.10, 1)
        case .clover4: return lobes(4, 0.62, 0.38, 0.45)
        case .clover8: return lobes(8, 0.72, 0.28, 0.5)
        case .sunny: return lobes(8, 0.84, 0.16, 2.2)
        case .verySunny: return lobes(8, 0.74, 0.26, 1.7)
        case .softBurst: return lobes(10, 0.80, 0.20, 1.8)
        case .flower: return lobes(8, 0.70, 0.30, 0.6)
        case .gem: return polygon(6) * 0.92 + 0.08
        case .pentagon: return polygon(5) * 0.9 + 0.1
        case .puffy: return lobes(6, 0.80, 0.20, 0.55)
        case .pill:
            // Horizontal superellipse (stadium-like).
            let p = 3.2, b = 0.6
            return pow(pow(abs(cos(t)), p) + pow(abs(sin(t)) / b, p), -1 / p)
        }
    }

    private func compute() -> [Double] {
        let n = Self.sampleCount
        var r = (0..<n).map { raw(Double($0) / Double(n) * 2 * Double.pi - Double.pi / 2) }
        // Circular moving average: rounds every corner (M3 shapes have no sharp points).
        let window = (self == .gem || self == .pentagon) ? 9 : 3
        if window > 1 {
            let h = window / 2
            r = (0..<n).map { i in
                var s = 0.0
                for k in -h...h { s += r[(i + k + n) % n] }
                return s / Double(window)
            }
        }
        let m = r.max() ?? 1
        return r.map { $0 / m }
    }

    /// A stable "random" shape for an id (trips, templates…).
    static func forKey(_ key: String) -> M3ShapeKind {
        let palette: [M3ShapeKind] = [.cookie9, .clover4, .sunny, .flower, .gem, .cookie6, .puffy, .softBurst, .pentagon, .cookie4]
        var h: UInt64 = 1469598103934665603
        for b in key.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return palette[Int(h % UInt64(palette.count))]
    }
}

/// Vector of radii that SwiftUI can interpolate: changing `kind` inside an
/// animation morphs one shape into the other.
struct RadiiVector: VectorArithmetic {
    var values: [Double]

    static var zero: RadiiVector { RadiiVector(values: []) }

    private static func combine(_ a: RadiiVector, _ b: RadiiVector, _ op: (Double, Double) -> Double) -> RadiiVector {
        let n = max(a.values.count, b.values.count)
        return RadiiVector(values: (0..<n).map { i in
            op(i < a.values.count ? a.values[i] : 0, i < b.values.count ? b.values[i] : 0)
        })
    }

    static func + (l: RadiiVector, r: RadiiVector) -> RadiiVector { combine(l, r, +) }
    static func - (l: RadiiVector, r: RadiiVector) -> RadiiVector { combine(l, r, -) }
    static func += (l: inout RadiiVector, r: RadiiVector) { l = l + r }
    static func -= (l: inout RadiiVector, r: RadiiVector) { l = l - r }

    mutating func scale(by rhs: Double) { values = values.map { $0 * rhs } }

    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

/// An M3 Expressive shape. Animatable: `M3Shape(kind)` with a different kind
/// inside `withAnimation` morphs between the two.
struct M3Shape: Shape {
    var radii: RadiiVector
    /// Degrees.
    var rotation: Double

    init(_ kind: M3ShapeKind, rotation: Double = 0) {
        radii = RadiiVector(values: kind.radii)
        self.rotation = rotation
    }

    var animatableData: AnimatablePair<RadiiVector, Double> {
        get { AnimatablePair(radii, rotation) }
        set { radii = newValue.first; rotation = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let v = radii.values
        guard !v.isEmpty else { return Path(ellipseIn: rect) }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let rx = rect.width / 2, ry = rect.height / 2
        let rot = rotation * Double.pi / 180
        var p = Path()
        for (i, r) in v.enumerated() {
            let a = Double(i) / Double(v.count) * 2 * Double.pi - Double.pi / 2 + rot
            let pt = CGPoint(x: c.x + CGFloat(cos(a) * r) * rx, y: c.y + CGFloat(sin(a) * r) * ry)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - Motion (M3 Expressive spring tokens)

extension Animation {
    /// Spatial springs (position, size, shape): slightly bouncy.
    static let m3FastSpatial = Animation.spring(response: 0.32, dampingFraction: 0.62)
    static let m3Spatial = Animation.spring(response: 0.5, dampingFraction: 0.68)
    static let m3SlowSpatial = Animation.spring(response: 0.7, dampingFraction: 0.74)
    /// Effect springs (color, opacity): no bounce.
    static let m3FastEffects = Animation.spring(response: 0.18, dampingFraction: 1)
    static let m3Effects = Animation.spring(response: 0.3, dampingFraction: 1)
}

// MARK: - Emphasized type

extension Font {
    static let m3DisplayLarge = Font.system(size: 57, weight: .heavy, design: .rounded)
    static let m3DisplayMedium = Font.system(size: 45, weight: .heavy, design: .rounded)
    static let m3HeadlineLargeEmph = Font.system(size: 32, weight: .heavy, design: .rounded)
    static let m3HeadlineSmallEmph = Font.system(size: 24, weight: .heavy, design: .rounded)
    static let m3TitleLargeEmph = Font.system(size: 22, weight: .heavy, design: .rounded)
    static let m3TitleMediumEmph = Font.system(size: 17, weight: .heavy, design: .rounded)
    static let m3LabelLargeEmph = Font.system(size: 15, weight: .heavy, design: .rounded)
}

// MARK: - Shaped badge

/// Icon on an M3 Expressive shape (morphs when `shape` changes).
struct ShapeBadge: View {
    let icon: String
    let tones: Tones
    var shape: M3ShapeKind = .cookie9
    var size: CGFloat = 48
    var filled = false
    var rotation: Double = 0

    var body: some View {
        ZStack {
            M3Shape(shape, rotation: rotation)
                .fill(filled ? tones.accent : tones.container)
            Image(systemName: icon)
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(filled ? tones.onAccent : tones.onContainer)
        }
        .frame(width: size, height: size)
        .animation(.m3Spatial, value: shape)
    }
}
