import SwiftUI

struct ProductRowView: View {
    let product: Product
    /// «для рациона · к вторнику» и т. п.
    var note: String? = nil

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(product.name)
                if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)

            if product.isFavorite {
                Image(systemName: "star.fill")
                    .font(.footnote)
                    .foregroundStyle(.yellow)
                    .accessibilityLabel("Мастхэв")
            }
        }
        .contentShape(Rectangle())
    }
}
