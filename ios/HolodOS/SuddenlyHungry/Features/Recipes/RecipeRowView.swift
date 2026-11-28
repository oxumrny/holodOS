import SwiftUI

struct RecipeRowView: View {
    let recipe: Recipe
    let evaluation: RecipeEvaluation

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(recipe.title)
                        .font(.body)
                    if recipe.isSafe {
                        Image(systemName: "checkmark.shield")
                            .foregroundStyle(.tint)
                            .accessibilityLabel("Безопасное блюдо")
                    }
                }

                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                EnergyIcon(energy: recipe.energy)
                    .accessibilityLabel(recipe.energy.title)
                if let time = recipe.cookTimeMinutes.cookTimeLabel {
                    Text(time)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String? {
        switch evaluation.status {
        case .ready:
            return evaluation.readyLabel
        case .missing:
            return "Не хватает: \(evaluation.missingSummary)"
        case .broken:
            return "Продукт удалён из каталога"
        }
    }
}

/// Батарейка «сколько сил». Всегда монохромная: красная «разряженная» читалась бы как тревога.
struct EnergyIcon: View {
    let energy: Energy

    var body: some View {
        Image(systemName: energy.symbolName)
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(.secondary)
    }
}
