import SwiftUI
import CollezioneCore

// Material 3 Expressive components: shape-shifting buttons, connected button
// groups, FAB menu, loading indicator, hero headers.

// MARK: - Shape-shifting press

/// Pressed buttons squash from pill to rounded square and shrink a little
/// (M3 Expressive "shape morph on press"), with a bouncy spring.
struct ShapeShiftButtonStyle: ButtonStyle {
    var restingRadius: CGFloat = 999
    var pressedRadius: CGFloat = 14
    var fill: Color
    var foreground: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foreground)
            .background(fill, in: RoundedRectangle(cornerRadius: configuration.isPressed ? pressedRadius : restingRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: restingRadius, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.m3FastSpatial, value: configuration.isPressed)
    }
}

/// Card press: slight squash + rotation-free scale (for big tappable surfaces).
struct SquashStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(x: configuration.isPressed ? 0.97 : 1, y: configuration.isPressed ? 0.95 : 1)
            .animation(.m3FastSpatial, value: configuration.isPressed)
    }
}

// MARK: - Connected button group

/// Connected button group: segments share small inner corners; the selected
/// one becomes a full pill, grows a bit and is filled (M3 Expressive).
struct ConnectedButtonGroup<ID: Hashable>: View {
    @Environment(\.m3) private var m3
    struct Segment: Identifiable {
        let id: ID
        let title: String
        var icon: String?
        var badge: String?
    }

    let segments: [Segment]
    let selection: ID?
    var height: CGFloat = 44
    let onSelect: (ID) -> Void

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(segments.enumerated()), id: \.element.id) { index, seg in
                let selected = seg.id == selection
                let first = index == 0, last = index == segments.count - 1
                let outer = height / 2, inner: CGFloat = 8
                Button { onSelect(seg.id) } label: {
                    HStack(spacing: 6) {
                        if let icon = seg.icon {
                            Image(systemName: selected ? "checkmark" : icon).font(.system(size: 13, weight: .heavy))
                        }
                        Text(seg.title).font(selected ? .m3LabelLargeEmph : .m3LabelLarge).lineLimit(1)
                        if let badge = seg.badge {
                            Text(badge).font(.m3LabelSmall).monospacedDigit().opacity(0.8)
                        }
                    }
                    .padding(.horizontal, selected ? 18 : 14)
                    .frame(height: height)
                    .foregroundStyle(selected ? m3.onPrimary : m3.onSecondaryContainer)
                    .background(
                        selected ? m3.primary : m3.secondaryContainer,
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: selected || first ? outer : inner,
                            bottomLeadingRadius: selected || first ? outer : inner,
                            bottomTrailingRadius: selected || last ? outer : inner,
                            topTrailingRadius: selected || last ? outer : inner,
                            style: .continuous)
                    )
                }
                .buttonStyle(SquashStyle())
            }
        }
        .animation(.m3FastSpatial, value: selection)
    }
}

// MARK: - FAB menu

/// M3 Expressive FAB menu: a large FAB that turns into a close button and
/// unfolds a column of pill actions with a staggered spring.
struct FABMenu: View {
    @Environment(\.m3) private var m3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    struct Action: Identifiable {
        let id = UUID()
        let title: String
        let icon: String
        let run: () -> Void
    }

    let icon: String
    let title: String
    let actions: [Action]
    @State private var open = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            if open {
                ForEach(Array(actions.enumerated()), id: \.element.id) { index, a in
                    Button {
                        withAnimation(.m3Spatial) { open = false }
                        a.run()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: a.icon).font(.system(size: 18, weight: .bold))
                            Text(a.title).font(.m3TitleMediumEmph)
                        }
                        .padding(.horizontal, 22)
                        .frame(height: 56)
                    }
                    .buttonStyle(ShapeShiftButtonStyle(fill: m3.primaryContainer, foreground: m3.onPrimaryContainer))
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
                    .transition(AnyTransition.asymmetric(
                        insertion: AnyTransition.scale(scale: 0.6, anchor: .bottomTrailing).combined(with: AnyTransition.opacity)
                            .animation(reduceMotion ? Animation.m3Effects : Animation.m3FastSpatial.delay(Double(actions.count - index) * 0.04)),
                        removal: AnyTransition.scale(scale: 0.6, anchor: .bottomTrailing).combined(with: AnyTransition.opacity)
                            .animation(Animation.m3FastEffects)))
                }
            }
            Button {
                Haptics.selection()
                withAnimation(.m3Spatial) { open.toggle() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: open ? "xmark" : icon)
                        .font(.system(size: 22, weight: .heavy))
                        .rotationEffect(.degrees(open ? 90 : 0))
                    if !open { Text(title).font(.m3TitleMediumEmph) }
                }
                .padding(.horizontal, open ? 0 : 24)
                .frame(minWidth: 64, minHeight: 64)
                .foregroundStyle(open ? m3.onPrimary : m3.onPrimaryContainer)
                .background(open ? m3.primary : m3.primaryContainer,
                            in: RoundedRectangle(cornerRadius: open ? 32 : 22, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
            }
            .buttonStyle(SquashStyle())
            .accessibilityLabel(open ? "Chiudi menu" : title)
        }
        .background {
            if open {
                // Tap outside closes the menu.
                Color.black.opacity(0.001)
                    .frame(width: 4000, height: 4000)
                    .onTapGesture { withAnimation(.m3Spatial) { open = false } }
            }
        }
    }
}

// MARK: - Loading indicator

/// M3 Expressive loading indicator: a shape that keeps morphing and turning.
struct ExpressiveLoader: View {
    @Environment(\.m3) private var m3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var size: CGFloat = 28
    var contained = false
    private static let cycle: [M3ShapeKind] = [.softBurst, .cookie9, .pentagon, .pill, .sunny, .cookie4, .gem]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.65)) { ctx in
            let step = Int(ctx.date.timeIntervalSinceReferenceDate / 0.65)
            let kind = Self.cycle[step % Self.cycle.count]
            M3Shape(reduceMotion ? .cookie9 : kind, rotation: reduceMotion ? 0 : Double(step) * 75)
                .fill(m3.primary)
                .padding(contained ? size * 0.2 : 0)
                .background { if contained { Circle().fill(m3.primaryContainer) } }
                .animation(.m3Spatial, value: step)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Caricamento")
    }
}

// MARK: - Hero header

/// Big emphasized header with a cluster of tonal shapes behind it.
struct ExpressiveHero<Trailing: View>: View {
    @Environment(\.m3) private var m3
    let overline: String
    let title: String
    var subtitle: String?
    var seedShape: M3ShapeKind = .cookie9
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(overline.uppercased())
                    .font(.m3LabelLargeEmph)
                    .tracking(1.2)
                    .foregroundStyle(m3.primary)
                Text(title)
                    .font(.m3DisplayMedium)
                    .foregroundStyle(m3.onSurface)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.m3BodyLarge).foregroundStyle(m3.onSurfaceVariant)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background(alignment: .topTrailing) {
            ZStack {
                M3Shape(seedShape, rotation: 12).fill(m3.primaryContainer.opacity(0.75))
                    .frame(width: 120, height: 120)
                    .offset(x: 30, y: -36)
                M3Shape(.clover4, rotation: 20).fill(m3.tertiaryContainer.opacity(0.8))
                    .frame(width: 62, height: 62)
                    .offset(x: -64, y: -10)
                M3Shape(.pill, rotation: -28).fill(m3.secondaryContainer)
                    .frame(width: 54, height: 34)
                    .offset(x: -10, y: 52)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

extension ExpressiveHero where Trailing == EmptyView {
    init(overline: String, title: String, subtitle: String? = nil, seedShape: M3ShapeKind = .cookie9) {
        self.init(overline: overline, title: title, subtitle: subtitle, seedShape: seedShape) { EmptyView() }
    }
}

// MARK: - Shapes for app objects

extension M3ShapeKind {
    /// Shape that grows "fuller" with progress: spiky when empty, a flower
    /// half way, a sunny burst when done.
    static func forProgress(_ f: Double) -> M3ShapeKind {
        switch f {
        case ..<0.01: return .cookie12
        case ..<0.34: return .cookie9
        case ..<0.67: return .clover8
        case ..<1: return .flower
        default: return .sunny
        }
    }
}

/// Asymmetric big-corner card shape (alternating per index for rhythm).
struct ExpressiveCardShape: InsettableShape {
    var big: CGFloat = 36
    var small: CGFloat = 14
    var flip = false
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        return UnevenRoundedRectangle(
            topLeadingRadius: flip ? small : big,
            bottomLeadingRadius: big,
            bottomTrailingRadius: flip ? big : small,
            topTrailingRadius: big,
            style: .continuous).path(in: r)
    }

    func inset(by amount: CGFloat) -> ExpressiveCardShape {
        var s = self
        s.inset += amount
        return s
    }
}
