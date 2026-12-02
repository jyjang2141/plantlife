//
//  TutorialSample.swift
//  plantlife
//
//  The practice plant for the tour: a sunflower that needs no camera or internet.
//  It's saved like any other scan, so it stays in the kid's journal and garden.
//

import SwiftUI
import SwiftData

enum TutorialSample {
    static let info = PlantInfo(
        isPlant: true,
        commonName: "Sunflower",
        scientificName: "Helianthus annuus",
        confidence: "high",
        summary: "Sunflowers are tall flowers with big yellow petals and a center full of seeds.",
        funFact: "Young sunflowers turn to follow the sun across the sky during the day!",
        whereItGrows: "Sunny fields and gardens all over the world.",
        needs: PlantNeeds(sunlight: "Sunflowers love lots of sun, at least 6 hours a day.",
                          water: "Water them when the soil feels dry.",
                          soil: "Loose soil that lets water drain."),
        dangers: [],
        safetyNote: nil,
        message: nil,
        gardenPlot: GardenPlot.sunny.rawValue,
        iconMatch: PlantSpecies.sunflower.rawValue,
        flowers: true,
        flowerColor: FlowerColor.yellow.rawValue
    )

    /// Saves the practice sunflower to the Journal, with a drawing standing in for a photo.
    @MainActor
    static func makeEntry(in context: ModelContext) -> JournalEntry {
        PlantRecorder.record(info: info, image: picture(), in: context)
    }

    /// A sunflower against a blue sky, drawn with the garden's own plant art.
    @MainActor
    private static func picture() -> UIImage {
        let art = ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(red: 0.62, green: 0.82, blue: 0.97), Color(red: 0.88, green: 0.95, blue: 1)],
                           startPoint: .top, endPoint: .bottom)
            Ellipse()
                .fill(Color(red: 0.45, green: 0.68, blue: 0.32))
                .frame(width: 900, height: 160)
                .offset(y: 90)
            PlantSprite(species: .sunflower, stage: .flowering, flowerColor: .yellow, size: 300)
                .padding(.bottom, 24)
        }
        .frame(width: 600, height: 400)
        .clipped()

        let renderer = ImageRenderer(content: art)
        renderer.scale = 2
        return renderer.uiImage ?? UIImage()
    }
}
