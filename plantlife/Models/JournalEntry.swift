//
//  JournalEntry.swift
//  plantlife
//
//  A saved scan in the Journal: photo, AI facts, notes, favorite.
//

import Foundation
import SwiftData
import UIKit

// MARK: - Journal entry (one scanned plant, saved forever)

@Model
final class JournalEntry {
    var name: String
    var dateFound: Date
    var notes: String
    /// Private updates for this plant; kept separate from the shared classroom feed.
    @Attribute(.externalStorage) var postsData: Data?
    var isFavorite: Bool
    var observationPromptIndex: Int = -1
    var observationAnswer: String = ""
    var observationSkipped: Bool = false
    var plantTypeAnswer: String = ""
    var plantSizeAnswer: String = ""
    var plantAppearanceAnswer: String = ""
    var plantLocationAnswer: String = ""
    /// The garden bed the kid guessed (a `GardenPlot` raw value), empty until they pick one.
    var terrainAnswer: String = ""
    /// True once the kid has answered the observation questions and seen the plant revealed.
    var observationsCompleted: Bool = false
    /// True once the kid has dug, seeded, covered and watered this plant into the Garden.
    /// Defaults to true so plants saved before this existed (already in the Garden) aren't planted twice;
    /// new scans set it to false in init.
    var plantedInGarden: Bool = true
    @Attribute(.externalStorage) var photoData: Data?
    /// The full AI answer (fun fact, needs, dangers...) saved as JSON.
    var infoData: Data

    init(name: String, photoData: Data?, infoData: Data, dateFound: Date = .now) {
        self.name = name
        self.photoData = photoData
        self.infoData = infoData
        self.dateFound = dateFound
        self.notes = ""
        self.isFavorite = false
        self.plantedInGarden = false
    }

    var info: PlantInfo? { try? JSONDecoder().decode(PlantInfo.self, from: infoData) }
    var image: UIImage? { photoData.flatMap(UIImage.init(data:)) }
    var posts: [JournalPost] {
        guard let postsData else { return [] }
        return (try? JSONDecoder().decode([JournalPost].self, from: postsData)) ?? []
    }

    var terrainGuess: GardenPlot? { GardenPlot(rawValue: terrainAnswer) }

    /// The bed this plant really belongs in: the same rule PlantRecorder uses to plant it.
    var correctTerrain: GardenPlot? {
        guard let info else { return nil }
        return GardenPlot.from(species: PlantSpecies.match(info), info: info)
    }
}

struct JournalPost: Codable, Identifiable {
    var id = UUID()
    var date = Date.now
    let kind: String
    let note: String
    let photoData: Data?
}

// MARK: - Journal page <-> garden plant

extension GardenPlant {
    /// The journal page saved for this plant: the one with its name found closest to when it was planted.
    func journalEntry(in entries: [JournalEntry]) -> JournalEntry? {
        entries
            .filter { $0.name == name }
            .min { abs($0.dateFound.timeIntervalSince(datePlanted)) < abs($1.dateFound.timeIntervalSince(datePlanted)) }
    }
}

extension JournalEntry {
    /// This page's plant in the garden (nil if it was never planted or was removed).
    func gardenPlant(in plants: [GardenPlant], entries: [JournalEntry]) -> GardenPlant? {
        guard plantedInGarden else { return nil }
        return plants.first { $0.name == name && $0.journalEntry(in: entries)?.persistentModelID == persistentModelID }
    }
}
