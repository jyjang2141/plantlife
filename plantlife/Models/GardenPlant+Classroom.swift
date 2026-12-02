//
//  GardenPlant+Classroom.swift
//  plantlife
//
//  Classroom garden and story helpers for GardenPlant.
//  (The stored properties classroomCode, storyAnswersJSON, storyText and storyDate live in GardenPlant.swift.)
//

import SwiftUI

extension GardenPlant {
    /// True while the plant is visiting a classroom garden.
    var isInClassroom: Bool { !classroomCode.isEmpty }

    /// Every story answer so far, keyed by question id.
    var storyAnswers: [String: String] {
        (try? JSONDecoder().decode([String: String].self, from: Data(storyAnswersJSON.utf8))) ?? [:]
    }

    func storyAnswer(_ id: String) -> String { storyAnswers[id] ?? "" }

    func setStoryAnswer(_ answer: String, for id: String) {
        var answers = storyAnswers
        answers[id] = answer
        storyAnswersJSON = (try? JSONEncoder().encode(answers)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// Brings the plant back from the classroom garden into the student's own garden.
    /// If something was planted in its old spot meanwhile, the garden finds it a new one.
    /// - Parameters:
    ///   - neighbors: every garden plant (used to check its bed has room).
    ///   - evenIfFull: come home even if its bed already has 9 plants (used when leaving a class).
    /// - Returns: false (and stays in class) if its bed is full.
    @discardableResult
    func comeHome(neighbors: [GardenPlant], evenIfFull: Bool = false) -> Bool {
        let residents = neighbors.filter { $0 !== self && $0.plot == plot && !$0.isInClassroom }
        guard evenIfFull || residents.count < GardenPlot.plotCount else { return false }
        if gardenX >= 0, gardenY >= 0,
           !GardenLayout.isAllowed(CGPoint(x: gardenX, y: gardenY), bed: plot,
                                   occupied: GardenLayout.positions(residents)) {
            gardenX = -1
            gardenY = -1
        }
        classroomCode = ""
        return true
    }
}
