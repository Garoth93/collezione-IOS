import SwiftUI
import UniformTypeIdentifiers
import CollezioneCore

/// "1 pezzo", "3 pezzi".
func counted(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
func pieces(_ n: Int) -> String { counted(n, "pezzo", "pezzi") }

// MARK: - Surfaces

/// Material 3 card: tonal surface, large continuous corners.
struct M3Card<Content: View>: View {
    @Environment(\.m3) private var m3
    var color: Color?
    var padding: CGFloat
    var corner: CGFloat
    let content: Content

    init(color: Color? = nil, padding: CGFloat = 18, corner: CGFloat = 32, @ViewBuilder content: () -> Content) {
        self.color = color
        self.padding = padding
        self.corner = corner
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color ?? m3.surfaceContainerLow, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

struct SectionTitle: View {
    @Environment(\.m3) private var m3
    let title: String
    var trailing: String?

    init(_ title: String, trailing: String? = nil) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            M3Shape(.cookie4, rotation: 45)
                .fill(m3.primary)
                .frame(width: 12, height: 12)
            Text(title)
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(m3.onSurface)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.m3LabelMedium)
                    .foregroundStyle(m3.onSurfaceVariant)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 14)
    }
}

// MARK: - Buttons

/// Pressed-state squash used by tappable cards (M3 Expressive spring).
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(x: configuration.isPressed ? 0.97 : 1, y: configuration.isPressed ? 0.95 : 1)
            .animation(.m3FastSpatial, value: configuration.isPressed)
    }
}

/// Material 3 filled / tonal pill button.
struct PillButton: View {
    let title: String
    let icon: String
    let tones: Tones
    var filled = true
    var height: CGFloat = 64
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .heavy))
                Text(title)
                    .font(.m3TitleMediumEmph)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .buttonStyle(ShapeShiftButtonStyle(pressedRadius: height * 0.28,
                                           fill: filled ? tones.accent : tones.container,
                                           foreground: filled ? tones.onAccent : tones.onContainer))
    }
}

/// Small selectable chip (filter / house switcher).
struct Chip: View {
    @Environment(\.m3) private var m3
    let title: String
    var icon: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                } else if let icon {
                    Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                }
                Text(title).font(.m3LabelLarge)
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .foregroundStyle(selected ? m3.onSecondaryContainer : m3.onSurfaceVariant)
            .background(selected ? m3.secondaryContainer : Color.clear,
                        in: RoundedRectangle(cornerRadius: selected ? 11 : 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: selected ? 11 : 18, style: .continuous)
                .strokeBorder(selected ? Color.clear : m3.outlineVariant, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .animation(.m3FastSpatial, value: selected)
        }
        .buttonStyle(SquashStyle())
    }
}

// MARK: - Toast

struct ToastView: View {
    @Environment(\.m3) private var m3
    let toast: Toast

    var body: some View {
        let tones: Tones = {
            switch toast.style {
            case .success: return m3.successTones
            case .info: return m3.neutral
            case .error: return m3.errorTones
            }
        }()
        HStack(spacing: 10) {
            ShapeBadge(icon: toast.icon, tones: tones, shape: .sunny, size: 30, filled: true)
            Text(toast.message)
                .font(.m3LabelLargeEmph)
        }
        .foregroundStyle(tones.onContainer)
        .padding(.leading, 8)
        .padding(.trailing, 18)
        .padding(.vertical, 8)
        .background(tones.container, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
}

// MARK: - Empty state

struct EmptyStateView: View {
    @Environment(\.m3) private var m3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let icon: String
    let title: String
    let message: String
    private static let shapes: [M3ShapeKind] = [.cookie9, .clover4, .sunny, .flower, .gem, .puffy]

    var body: some View {
        VStack(spacing: 16) {
            TimelineView(.periodic(from: .now, by: 2.4)) { ctx in
                let step = reduceMotion ? 0 : Int(ctx.date.timeIntervalSinceReferenceDate / 2.4)
                ZStack {
                    M3Shape(Self.shapes[(step + 2) % Self.shapes.count], rotation: Double(step) * -20)
                        .fill(m3.tertiaryContainer)
                        .frame(width: 70, height: 70)
                        .offset(x: 58, y: -38)
                    M3Shape(Self.shapes[step % Self.shapes.count], rotation: Double(step) * 30)
                        .fill(m3.primaryContainer)
                        .frame(width: 128, height: 128)
                    Image(systemName: icon)
                        .font(.system(size: 46, weight: .bold))
                        .foregroundStyle(m3.onPrimaryContainer)
                }
                .animation(.m3SlowSpatial, value: step)
            }
            .frame(height: 150)
            .accessibilityHidden(true)
            Text(title)
                .font(.m3HeadlineSmallEmph)
                .foregroundStyle(m3.onSurface)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.m3BodyLarge)
                .foregroundStyle(m3.onSurfaceVariant)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 24)
    }
}

// MARK: - Pieces

/// Big number + label tile, with a decorative M3 shape.
struct StatTile: View {
    @Environment(\.m3) private var m3
    let value: String
    let label: String
    var icon: String?
    var tones: Tones?
    var shape: M3ShapeKind = .cookie9

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let icon {
                ShapeBadge(icon: icon, tones: tones ?? m3.primaryTones, shape: shape, size: 38, filled: true)
                    .padding(.bottom, 4)
            }
            Text(value)
                .font(.m3HeadlineLargeEmph)
                .foregroundStyle(tones?.onContainer ?? m3.onSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            Text(label)
                .font(.m3LabelLarge)
                .foregroundStyle(tones?.onContainer.opacity(0.75) ?? m3.onSurfaceVariant)
                .lineLimit(2)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottomTrailing) {
            M3Shape(shape, rotation: 18)
                .fill((tones?.accent ?? m3.primary).opacity(0.12))
                .frame(width: 96, height: 96)
                .offset(x: 26, y: 26)
        }
        .background(tones?.container ?? m3.surfaceContainer)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

/// Small colored capsule (class, role).
struct TagLabel: View {
    let text: String
    let icon: String?
    let tones: Tones

    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) }
            Text(text).font(.m3LabelMedium)
        }
        .foregroundStyle(tones.onContainer)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tones.container, in: Capsule())
    }
}

/// Plain file wrapper used by `fileExporter` for the JSON backup and CSV export.
struct DataFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText, .plainText] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
