//
//  PlantResultView.swift
//  plantlife
//
//  The journal's identification summary for an identified plant.
//

import SwiftUI

/// Shows the plant's identity and summary. Facts live in the garden's plant view.
struct PlantResultView: View {
    let info: PlantInfo

    var body: some View {
        if info.isPlant {
            plantContent
        } else {
            notAPlant
        }
    }

    // MARK: Plant found

    private var plantContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            nameBlock

            if let summary = info.summary, !summary.isEmpty {
                Text(summary)
                    .font(.system(.body, design: .rounded))
                    .padding(.horizontal, 4)
            }

        }
    }

    /// The one bold moment on the screen: the plant's name on a solid leaf-green block.
    private var nameBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(info.commonName ?? "Mystery plant")
                .font(.system(.largeTitle, design: .rounded, weight: .heavy))

            if let scientific = info.scientificName, !scientific.isEmpty {
                Text(scientific)
                    .font(.system(.title3, design: .serif))
                    .italic()
                    .opacity(0.9)
            }
        }
        .foregroundStyle(Color.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Theme.leaf)
        .clipShape(Theme.cardShape)
    }

    // MARK: Not a plant

    private var notAPlant: some View {
        InfoCard(title: "I don't see a plant", icon: "questionmark.circle.fill", tint: Theme.water) {
            Text(info.message ?? "Try taking a photo where the plant fills more of the picture.")
        }
    }
}

// MARK: - Building blocks

private struct InfoCard<Content: View>: View {
    let title: String
    let icon: String
    let tint: Color
    let content: Content

    init(title: String, icon: String, tint: Color, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.tint = tint
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(tint)
            content
                .font(.system(.body, design: .rounded))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.card)
        .clipShape(Theme.cardShape)
    }
}
