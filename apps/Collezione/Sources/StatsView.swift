import SwiftUI
import CollezioneCore

struct StatsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.m3) private var m3

    var body: some View {
        let s = CollectionStats(model.data)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ExpressiveHero(overline: "In numeri", title: "Statistiche", seedShape: .gem)
                if s.pieces == 0 {
                    EmptyStateView(icon: "chart.bar.xaxis", title: "Ancora nessun dato", message: "Le statistiche partono dal primo pezzo.")
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        StatTile(value: "\(s.pieces)", label: "Pezzi", icon: "square.grid.2x2.fill", tones: m3.primaryTones)
                        StatTile(value: Fmt.euro(s.value.rounded()), label: "Valore stimato", icon: "eurosign", tones: m3.tertiaryTones, shape: .gem)
                        StatTile(value: Fmt.euro(s.spent.rounded()), label: "Speso", icon: "cart.fill", shape: .clover4)
                        StatTile(value: "\(s.seriesComplete)/\(s.seriesTotal)", label: "Serie complete", icon: "books.vertical.fill", shape: .flower)
                    }
                    pieces(s)
                    money(s)
                    M3Card {
                        VStack(spacing: 12) {
                            InfoRow(label: "Volumi mancanti", value: "\(s.missingVolumes)")
                            InfoRow(label: "In prestito", value: "\(s.onLoan)")
                            InfoRow(label: "Desideri", value: "\(s.wished)")
                            InfoRow(label: "Pezzi senza valore stimato", value: "\(s.withoutValue)")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(m3.surface)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func pieces(_ s: CollectionStats) -> some View {
        let top = Double(s.categories.map(\.pieces).max() ?? 1)
        return M3Card {
            VStack(alignment: .leading, spacing: 16) {
                Text("Pezzi per categoria").font(.m3TitleMedium)
                ForEach(s.categories) { c in
                    Button { model.filter = ItemFilter(); model.filter.categoryID = c.id; model.path = []; model.tab = .collection } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label(c.name, systemImage: c.icon)
                                Spacer()
                                Text("\(c.pieces)").fontWeight(.semibold).monospacedDigit()
                            }
                            .font(.m3BodyMedium).foregroundStyle(m3.onSurface)
                            Bar(value: Double(c.pieces) / top, color: m3.tones(c.color).accent)
                        }
                    }
                    .buttonStyle(SquashStyle())
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// One scale for all the bars, so categories can be compared.
    private func money(_ s: CollectionStats) -> some View {
        let rows = s.categories.filter { $0.spent > 0 || $0.value > 0 }
        let top = max(1, rows.map { max($0.spent, $0.value) }.max() ?? 1)
        return Group {
            if !rows.isEmpty {
                M3Card {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Speso e valore stimato").font(.m3TitleMedium)
                        HStack(spacing: 16) { legend(m3.outline, "Speso"); legend(m3.primary, "Stimato") }
                        ForEach(rows) { c in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(c.name).font(.m3BodyMedium).foregroundStyle(m3.onSurface)
                                money(c.spent, top, m3.outline)
                                money(c.value, top, m3.primary)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(c.name): speso \(Fmt.euro(c.spent)), stimato \(Fmt.euro(c.value))")
                        }
                        if s.comparedSpent > 0 {
                            let diff = s.comparedValue - s.comparedSpent
                            Text("Sui pezzi con prezzo e stima: \(diff >= 0 ? "+" : "−")\(Fmt.euro(abs(diff).rounded())) (\(diff >= 0 ? "+" : "−")\(Int((abs(diff) / s.comparedSpent * 100).rounded()))%).").font(.m3BodySmall).foregroundStyle(m3.onSurfaceVariant)
                        }
                    }
                }
            }
        }
    }

    private func money(_ v: Double, _ top: Double, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Bar(value: v / top, color: color)
            Text(Fmt.euro(v.rounded())).font(.m3LabelMedium).foregroundStyle(m3.onSurfaceVariant).monospacedDigit().frame(width: 78, alignment: .trailing)
        }
    }

    private func legend(_ c: Color, _ s: String) -> some View {
        HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(c).frame(width: 12, height: 12); Text(s).font(.m3LabelMedium).foregroundStyle(m3.onSurfaceVariant) }
    }
}

/// Horizontal bar: square at the baseline, rounded at the data end.
private struct Bar: View {
    let value: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 4, topTrailingRadius: 4)
                .fill(color).frame(width: value <= 0 ? 0 : max(3, g.size.width * value))
        }
        .frame(height: 12)
    }
}
