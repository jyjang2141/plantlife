//
//  StoryPrompts.swift
//  plantlife
//
//  Classroom story mode: a few questions about the plant a student brought to class.
//  Their answers, together with the plant's garden log, become the material for a story
//  about the plant (see `storyRequest(for:)`).
//
//  The questions follow a simple story shape: beginning, character, problem, helpers, ending.
//  Each one has a hint pulled from the garden log, so kids write about what really happened.
//

import Foundation

enum StoryPrompts {
    struct Prompt: Identifiable {
        /// Saved with the answer, so don't change ids once kids have answered.
        let id: String
        /// The part of the story this question builds.
        let part: String
        let question: String
        let placeholder: String
    }

    static let all: [Prompt] = [
        Prompt(id: "beginning", part: "The beginning",
               question: "Where did you find your plant, and what did it look like on the day you planted it?",
               placeholder: "I found it by the fence. It was a tiny seed..."),
        Prompt(id: "problem", part: "The problem",
               question: "What was the hardest thing that happened to your plant? How did it feel?",
               placeholder: "A hungry caterpillar started eating its leaves..."),
        Prompt(id: "helpers", part: "The helpers",
               question: "Who helped your plant grow? Think about you, bees, butterflies, ladybugs, sun and water.",
               placeholder: "I watered it every time it got droopy, and when a bee visited..."),
        Prompt(id: "ending", part: "The ending",
               question: "What did you learn about what your plant needs? What do you think will happen to it next?",
               placeholder: "I learned that it needs lots of sun. Next month it will..."),
    ]

    /// A nudge from the garden log, so the answer matches what really happened.
    static func hint(for prompt: Prompt, plant: GardenPlant) -> String? {
        let name = plant.displayName
        switch prompt.id {
        case "beginning":
            return "Your garden log says you planted \(name) on \(plant.datePlanted.formatted(date: .long, time: .omitted))."
        case "character":
            return plant.hasNickname
                ? "You named your \(plant.name.lowercased()) \(name). Why did you pick that name?"
                : "Tip: give your plant a name! Tap its name when you care for it."
        case "problem":
            if plant.caterpillarsMoved > 0 {
                let times = plant.caterpillarsMoved == 1 ? "1 caterpillar" : "\(plant.caterpillarsMoved) caterpillars"
                return "Your log says you moved \(times) away from \(name)."
            }
            if plant.hasCaterpillar { return "There's a caterpillar on \(name) right now!" }
            return "Did \(name) ever get thirsty and droopy?"
        case "helpers":
            let watered = plant.timesWatered == 1 ? "1 time" : "\(plant.timesWatered) times"
            if plant.timesPollinated > 0 {
                let visits = plant.timesPollinated == 1 ? "once" : "\(plant.timesPollinated) times"
                return "You watered \(name) \(watered), and pollinators visited its flowers \(visits)."
            }
            return "You watered \(name) \(watered)."
        case "ending":
            return "\(name) lives in the \(plant.plot.title) (\(plant.plot.needs.lowercased())). Right now it's at the \(plant.stageName.lowercased()) stage."
        default:
            return nil
        }
    }

    static func answeredCount(for plant: GardenPlant) -> Int {
        all.filter { !plant.storyAnswer($0.id).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    static func isComplete(for plant: GardenPlant) -> Bool {
        answeredCount(for: plant) == all.count
    }

    /// The plant's garden log as plain facts (the same numbers as the Garden log card).
    static func logFacts(for plant: GardenPlant) -> [String] {
        var facts = [
            "Kind of plant: \(plant.name)",
            "Name: \(plant.displayName)",
            "Lives in: \(plant.plot.title) (\(plant.plot.sunlight), \(plant.plot.climate.lowercased()))",
            "Planted: \(plant.datePlanted.formatted(date: .long, time: .omitted))",
            "Growth stage now: \(plant.stageName) (stage \(min(plant.growth, plant.maxGrowth) + 1) of \(plant.stages.count))",
            plant.timesWatered == 1 ? "Watered 1 time" : "Watered \(plant.timesWatered) times",
        ]
        if let last = plant.lastWatered {
            facts.append("Last watered: \(last.formatted(date: .abbreviated, time: .shortened))")
        }
        if plant.timesPollinated > 0 {
            facts.append(plant.timesPollinated == 1 ? "Pollinated 1 time" : "Pollinated \(plant.timesPollinated) times")
        }
        if plant.caterpillarsMoved > 0 {
            facts.append(plant.caterpillarsMoved == 1 ? "Moved 1 caterpillar away"
                                                      : "Moved \(plant.caterpillarsMoved) caterpillars away")
        }
        if plant.hasCaterpillar { facts.append("A caterpillar is on it right now") }
        if plant.leafHoles > 0 { facts.append("Some leaves are chewed") }
        if let cause = plant.causeOfDeath { facts.append("It died: \(cause.title.lowercased())") }
        return facts
    }

    /// Everything a story writer (or an AI model) needs: the garden log plus the student's answers.
    /// Send this to the model to get the plant's story back.
    static func storyRequest(for plant: GardenPlant, author: String? = nil) -> String {
        let answers = all.compactMap { prompt -> String? in
            let answer = plant.storyAnswer(prompt.id).trimmingCharacters(in: .whitespacesAndNewlines)
            return answer.isEmpty ? nil : "- \(prompt.part) (\(prompt.question)): \(answer)"
        }
        var lines = [
            "Write a short, warm story (about 250 words) for a young student about their plant, \(plant.displayName).",
            "Use the real facts from the garden log and the student's own answers. Keep the student's ideas and words where you can.",
            "Don't make up big events that aren't in the log or the answers. Give it a clear beginning, middle and end.",
            "Use a 3rd-grade reading level: short sentences and simple words.",
            "Always call the plant \"it\" (never he, she or they). Call the student by their nickname instead of he or she.",
            "Reply with only the story: no title, no markdown, 3 to 5 short paragraphs separated by blank lines.",
        ]
        if let author, !author.isEmpty { lines.append("The student's nickname is \(author).") }
        lines.append("")
        lines.append("Garden log:")
        lines += logFacts(for: plant).map { "- " + $0 }
        lines.append("")
        lines.append("Student's answers:")
        lines += answers.isEmpty ? ["- (none yet)"] : answers
        return lines.joined(separator: "\n")
    }
}

// MARK: - Writing the story

/// Sends the garden log and the student's answers to Gemini (same key and model as the
/// Plant Detective) and gets the plant's story back as plain text.
struct StoryWriter {
    /// Keep in step with the model in PlantIdentifier.swift.
    private let model = "gemini-3.5-flash-lite"

    private var endpoint: URL {
        URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!
    }

    private let systemPrompt = """
        You are a friendly storyteller inside a gardening app for kids in 2nd to 5th grade.
        You turn a student's notes about their real plant into a short, cheerful story.
        Keep it true to their notes and the garden log, kind, and safe for kids.
        The plant is always "it", never he, she or they.
        """

    func write(for plant: GardenPlant, author: String?) async throws -> String {
        let apiKey = Secret.geminiAPIKey
        guard !apiKey.isEmpty, apiKey != "PASTE_YOUR_KEY_HERE" else {
            throw PlantIdentifierError.missingAPIKey
        }

        let prompt = StoryPrompts.storyRequest(for: plant, author: author)
        let body: [String: Any] = [
            "system_instruction": ["parts": [["text": systemPrompt]]],
            "contents": [["role": "user", "parts": [["text": prompt]]]],
            "generationConfig": ["temperature": 0.8, "maxOutputTokens": 2048] as [String: Any]
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PlantIdentifierError.noResult }

        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONDecoder().decode(StoryErrorEnvelope.self, from: data))?.error.message
                ?? String((String(data: data, encoding: .utf8) ?? "").prefix(300))
            throw PlantIdentifierError.badResponse(status: http.statusCode, message: message)
        }

        let decoded = try JSONDecoder().decode(StoryResponse.self, from: data)
        let text = (decoded.candidates?.first?.content?.parts ?? [])
            .compactMap(\.text)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw PlantIdentifierError.noResult }
        return text
    }
}

private struct StoryResponse: Decodable {
    struct Candidate: Decodable {
        struct Content: Decodable {
            struct Part: Decodable { let text: String? }
            let parts: [Part]?
        }
        let content: Content?
    }
    let candidates: [Candidate]?
}

private struct StoryErrorEnvelope: Decodable {
    struct Detail: Decodable { let message: String }
    let error: Detail
}
