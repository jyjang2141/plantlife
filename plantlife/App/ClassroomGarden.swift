//
//  ClassroomGarden.swift
//  plantlife
//
//  The classroom garden: each student brings ONE plant from their own garden.
//  Everyone can see every plant, but only the owner can care for theirs (water it,
//  move caterpillars) and answer its story questions. The owner can swap in a
//  different plant, or move it back home, at any time.
//
//  How it works: the real plant stays on the owner's device (a `GardenPlant` whose
//  `classroomCode` is the class code, so it's hidden from their home garden).
//  A copy (`ClassPlant`) is written to Firestore at classes/{CODE}/plants/{uid}
//  for classmates to see, and updated whenever the owner cares for it.
//

import SwiftUI
import SwiftData
import FirebaseFirestore

// MARK: - Plant <-> class copy

extension GardenPlant {
    func classSnapshot(ownerNickname: String, ownerAvatar: String, sharedAt: Date) -> ClassPlant {
        ClassPlant(ownerNickname: ownerNickname,
                   ownerAvatar: ownerAvatar,
                   name: name,
                   nickname: nickname,
                   kindRaw: kindRaw,
                   plotRaw: plot.rawValue,
                   growth: growth,
                   canFlower: canFlower,
                   flowerColorRaw: flowerColorRaw,
                   datePlanted: datePlanted,
                   lastWatered: lastWatered,
                   leafHoles: leafHoles,
                   caterpillarSince: caterpillarSince,
                   ladybugUntil: ladybugUntil,
                   pollinatorRaw: pollinatorRaw,
                   pollinatorUntil: pollinatorUntil,
                   lastPollinated: lastPollinated,
                   timesWatered: timesWatered,
                   timesPollinated: timesPollinated,
                   caterpillarsMoved: caterpillarsMoved,
                   storyAnswers: storyAnswers,
                   sharedAt: sharedAt,
                   updatedAt: .now,
                   story: storyText.isEmpty ? nil : storyText,
                   diedAt: diedAt,
                   causeOfDeathRaw: causeOfDeathRaw.isEmpty ? nil : causeOfDeathRaw)
    }

    /// Changes whenever something classmates can see changes, so we only upload when needed.
    var classSyncKey: String {
        let dates = [lastWatered, caterpillarSince, ladybugUntil, pollinatorUntil, lastPollinated, diedAt]
            .map { date in date.map { String(Int($0.timeIntervalSince1970)) } ?? "-" }
        return ([nickname, String(growth), String(leafHoles), String(timesWatered), String(timesPollinated),
                 String(caterpillarsMoved), pollinatorRaw, storyAnswersJSON, storyText] + dates).joined(separator: "|")
    }
}

extension ClassPlant {
    /// A stand-in plant (never saved) so classmates' plants draw with the same art, bugs and droop.
    func makeGardenPlant() -> GardenPlant {
        let plant = GardenPlant(name: name,
                                species: PlantSpecies(rawValue: kindRaw) ?? .other,
                                plot: GardenPlot(rawValue: plotRaw) ?? .sunny,
                                flowerColor: FlowerColor(rawValue: flowerColorRaw),
                                canFlower: canFlower,
                                datePlanted: datePlanted)
        plant.nickname = nickname
        plant.growth = growth
        plant.lastWatered = lastWatered
        plant.leafHoles = leafHoles
        plant.caterpillarSince = caterpillarSince
        plant.ladybugUntil = ladybugUntil
        plant.pollinatorRaw = pollinatorRaw
        plant.pollinatorUntil = pollinatorUntil
        plant.lastPollinated = lastPollinated
        plant.timesWatered = timesWatered
        plant.timesPollinated = timesPollinated
        plant.caterpillarsMoved = caterpillarsMoved
        plant.diedAt = diedAt
        plant.causeOfDeathRaw = causeOfDeathRaw ?? ""
        return plant
    }
}

/// Kid-friendly wording for class garden errors. "Missing or insufficient permissions" means
/// the Firestore rules don't allow classes/{CODE}/plants yet.
func classGardenErrorText(_ message: String) -> String {
    if message.lowercased().contains("permission") {
        return "The class garden isn't switched on yet. Ask your teacher to update the Firebase rules."
    }
    return message
}

/// Keeps one stand-in plant per classmate, rebuilt only when their copy changes.
final class ClassPlantPreviews {
    private var cache: [String: (updatedAt: Date, plant: GardenPlant)] = [:]

    func plant(for classPlant: ClassPlant) -> GardenPlant {
        let key = classPlant.id ?? classPlant.ownerNickname
        if let hit = cache[key], hit.updatedAt == classPlant.updatedAt { return hit.plant }
        let plant = classPlant.makeGardenPlant()
        cache[key] = (classPlant.updatedAt, plant)
        return plant
    }
}

// MARK: - The row in the class feed that opens the class garden

struct ClassGardenLink: View {
    @EnvironmentObject private var classService: ClassService

    var body: some View {
        Section {
            NavigationLink {
                ClassGardenView()
            } label: {
                LabeledContent {
                    Text(classService.plants.count == 1 ? "1 plant" : "\(classService.plants.count) plants")
                } label: {
                    Label("Class garden", systemImage: "leaf.fill")
                }
            }
        } footer: {
            if let mine = classService.myClassPlant {
                Text("You brought \(mine.displayName). Tap to care for it and answer its story questions.")
            } else {
                Text("Bring one plant from your garden to share with the class.")
            }
        }
    }
}

// MARK: - The class garden screen

struct ClassGardenView: View {
    @EnvironmentObject private var classService: ClassService
    @Environment(\.modelContext) private var context
    @Query(sort: \GardenPlant.datePlanted) private var allPlants: [GardenPlant]

    @State private var choosing = false
    @State private var caring: GardenPlant?
    @State private var viewing: IdentifiedClassPlant?
    @State private var readingStory: GardenPlant?
    @State private var previews = ClassPlantPreviews()
    @State private var lastSyncKey = ""
    @State private var now = Date.now
    @State private var errorText: String?

    private var code: String { classService.classCode ?? "" }
    /// My plant in this class (the real one, on this device).
    private var myPlant: GardenPlant? {
        code.isEmpty ? nil : allPlants.first { $0.classroomCode == code }
    }
    private var homePlants: [GardenPlant] { allPlants.filter { !$0.isInClassroom } }
    private var classmatesPlants: [ClassPlant] {
        classService.plants.filter { $0.id != classService.uid }
    }

    var body: some View {
        List {
            sections
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Class garden")
        .navigationBarTitleDisplayMode(.inline)
        // Hides the app's "Back to garden" link here; the back button returns to the class feed.
        .onAppear { classService.classSubpageOpen = true }
        // Keeps the plant getting thirsty and buggy while the class garden is open,
        // and keeps classmates' copy of it up to date.
        .task(id: code) {
            while !Task.isCancelled {
                BugRules.update(allPlants)
                now = .now
                if let mine = myPlant { sync(mine) }
                do { try await Task.sleep(for: .seconds(10)) } catch { break }
            }
        }
        .sheet(isPresented: $choosing) {
            ClassPlantPicker(plants: homePlants, current: myPlant) { picked in
                choosing = false
                bring(picked)
            }
        }
        .sheet(item: $caring, onDismiss: {
            if let mine = myPlant { sync(mine) }
        }) { plant in
            GardenPlantDetailView(plant: plant, inClassroom: true) {
                caring = nil
                moveHome(plant)
            }
        }
        .sheet(item: $readingStory) { plant in
            PlantStorySheet(plant: plant)
        }
        .sheet(item: $viewing) { item in
            // Show the latest copy, in case its owner waters it while we're looking.
            let latest = classService.plants.first { $0.id != nil && $0.id == item.classPlant.id } ?? item.classPlant
            ClassPlantSheet(classPlant: latest, plant: previews.plant(for: latest))
        }
        .alert("Hold on", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorText ?? "")
        }
    }

    @ViewBuilder private var sections: some View {
        if let problem = classService.plantsError {
            Section {
                Label(classGardenErrorText(problem), systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.alert)
            }
        }

        Section {
            myPlantRows
        } header: {
            Text("My class plant")
        } footer: {
            Text("Each student brings one plant from their garden. Only you can care for yours.")
        }

        if let mine = myPlant {
            Section("\(mine.displayName)'s story") {
                if mine.storyText.isEmpty {
                    NavigationLink {
                        ClassStoryView(plant: mine, onSave: { sync(mine) })
                    } label: {
                        LabeledContent {
                            Text(StoryPrompts.isComplete(for: mine) ? "Ready to write"
                                 : "\(StoryPrompts.answeredCount(for: mine)) of \(StoryPrompts.all.count)")
                        } label: {
                            Label("Story questions", systemImage: "text.book.closed.fill")
                        }
                    }
                } else {
                    // The story is written: this opens it to read.
                    Button { readingStory = mine } label: {
                        LabeledContent {
                            HStack(spacing: 6) {
                                Text("Read story")
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        } label: {
                            Label("Story", systemImage: "text.book.closed.fill")
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
        }

        Section("Class garden (\(classmatesPlants.count))") {
            if classmatesPlants.isEmpty {
                Text("No classmates have brought a plant yet.")
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
                    ForEach(classmatesPlants) { classPlant in
                        Button { viewing = IdentifiedClassPlant(classPlant: classPlant) } label: {
                            ClassPlantTile(classPlant: classPlant,
                                           plant: previews.plant(for: classPlant), now: now)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    @ViewBuilder private var myPlantRows: some View {
        if let mine = myPlant {
            let thirsty = mine.isThirsty(at: now)
            Button { caring = mine } label: {
                HStack(spacing: 14) {
                    PlantWithBugs(plant: mine, droopy: thirsty, size: 64, now: now)
                        .frame(width: 72, height: 72)
                        .background(thirsty ? mine.plot.drySoil : mine.plot.wetSoil,
                                    in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(mine.displayName).font(.headline)
                        Text("\(mine.name) · \(mine.stageName)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if mine.isDead {
                            Label(mine.causeOfDeath.map { "Died: \($0.title.lowercased())" } ?? "This plant died",
                                  systemImage: "leaf.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        } else if mine.hasCaterpillar {
                            Label("A caterpillar is chewing it!", systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.alert)
                        } else if thirsty {
                            Label("Thirsty! Tap to water it.", systemImage: "drop")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                        } else {
                            Label("Happy", systemImage: "drop.fill")
                                .font(.subheadline)
                                .foregroundStyle(.blue)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Care for your plant")

            HStack {
                Button {
                    choosing = true
                } label: {
                    Label("Change plant", systemImage: "arrow.left.arrow.right")
                }
                .disabled(homePlants.isEmpty)
                Spacer()
                Button {
                    moveHome(mine)
                } label: {
                    Label("Return home", systemImage: "house")
                }
            }
            .buttonStyle(.bordered)
            .font(.subheadline)
        } else if let elsewhere = classService.myClassPlant {
            // Brought to class from another phone or iPad: it can only be cared for there.
            VStack(alignment: .leading, spacing: 6) {
                Text("\(elsewhere.displayName) is in the class garden")
                    .font(.headline)
                Text("You brought it from another device. Care for it there, or take it out here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button("Take it out of the class garden", role: .destructive) {
                Task {
                    do { try await classService.removeMyPlant() }
                    catch { errorText = classGardenErrorText(error.localizedDescription) }
                }
            }
        } else {
            Button {
                choosing = true
            } label: {
                Label("Bring a plant to class", systemImage: "plus.circle.fill")
                    .font(.headline)
            }
            .disabled(!homePlants.contains { !$0.isDead })
            if !homePlants.contains(where: { !$0.isDead }) {
                Text("Grow a living plant in your garden first, then bring it here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("First you'll answer a few questions and write your plant's story.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Actions

    /// Brings a plant from home into the class garden, sending the old one (if any) home.
    private func bring(_ plant: GardenPlant) {
        guard !code.isEmpty else { return }
        // Dead plants can't join the class garden.
        guard !plant.isDead else {
            errorText = "\(plant.displayName) has died, so it can't join the class garden."
            return
        }
        // A plant needs its story before it can join the class garden.
        guard !plant.storyText.isEmpty else {
            errorText = "Write \(plant.displayName)'s story first, then you can bring it to class."
            return
        }
        if let current = myPlant, current !== plant {
            guard current.comeHome(neighbors: allPlants) else {
                errorText = "\(current.displayName) can't go home: your \(current.plot.title) already has 9 plants. Make room there first."
                return
            }
        }
        plant.classroomCode = code
        try? context.save()
        sync(plant, force: true, sharedAt: .now)
    }

    private func moveHome(_ plant: GardenPlant) {
        guard plant.comeHome(neighbors: allPlants) else {
            errorText = "Your \(plant.plot.title) already has 9 plants. Make room there first, then bring \(plant.displayName) home."
            return
        }
        try? context.save()
        lastSyncKey = ""
        Task {
            do { try await classService.removeMyPlant() }
            catch { errorText = classGardenErrorText(error.localizedDescription) }
        }
    }

    /// Uploads my plant's copy for classmates, if anything they can see has changed.
    private func sync(_ plant: GardenPlant, force: Bool = false, sharedAt: Date? = nil) {
        try? context.save()
        let key = plant.classSyncKey
        guard force || key != lastSyncKey else { return }
        lastSyncKey = key
        let snapshot = plant.classSnapshot(ownerNickname: classService.myNickname ?? "Student",
                                           ownerAvatar: classService.myAvatar ?? "🌱",
                                           sharedAt: sharedAt ?? classService.myClassPlant?.sharedAt ?? .now)
        Task {
            do { try await classService.putMyPlant(snapshot) }
            catch {
                lastSyncKey = ""   // the 10-second check tries again
                if force { errorText = classGardenErrorText(error.localizedDescription) }   // only speak up when the kid tapped something
            }
        }
    }
}

/// `ClassPlant.id` is optional, so sheets get a wrapper with a definite id.
private struct IdentifiedClassPlant: Identifiable {
    let classPlant: ClassPlant
    var id: String { classPlant.id ?? classPlant.ownerNickname }
}

// MARK: - A classmate's plant in the grid

private struct ClassPlantTile: View {
    let classPlant: ClassPlant
    let plant: GardenPlant
    let now: Date

    var body: some View {
        let thirsty = plant.isThirsty(at: now)
        let dead = plant.isDead
        VStack(spacing: 2) {
            PlantWithBugs(plant: plant, droopy: thirsty, size: 64, now: now)
                .frame(height: 70, alignment: .bottom)
            Text(classPlant.displayName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Text("\(classPlant.ownerAvatar) \(classPlant.ownerNickname)")
                .font(.caption2)
                .lineLimit(1)
                .opacity(0.85)
        }
        .foregroundStyle(plant.plot.textOnSoil)
        .padding(.horizontal, 4)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(thirsty ? plant.plot.drySoil : plant.plot.wetSoil, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .topLeading) {
            if dead {
                Text("Died")
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.gray, in: Capsule())
                    .padding(5)
            } else if thirsty {
                Text("Thirsty")
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(red: 0.75, green: 0.33, blue: 0.0), in: Capsule())
                    .padding(5)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(classPlant.ownerNickname)'s \(classPlant.displayName), \(plant.stageName), \(dead ? "died" : thirsty ? "thirsty" : "happy")")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Looking at a classmate's plant (no caring allowed)

private struct ClassPlantSheet: View {
    let classPlant: ClassPlant
    let plant: GardenPlant
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                let thirsty = plant.isThirsty(at: timeline.date)
                ScrollView {
                    VStack(spacing: 18) {
                        PlantWithBugs(plant: plant, droopy: thirsty, size: 200, now: timeline.date)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                            .background {
                                ZStack(alignment: .bottom) {
                                    LinearGradient(colors: [Color.cyan.opacity(0.22), Color.green.opacity(0.10)],
                                                   startPoint: .top, endPoint: .bottom)
                                    Rectangle()
                                        .fill(thirsty ? plant.plot.drySoil : plant.plot.wetSoil)
                                        .frame(height: 50)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 24))
                            }

                        Label("Only \(classPlant.ownerNickname) can care for \(classPlant.displayName).",
                              systemImage: "hand.raised.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        card(title: "How it's doing", icon: "heart.fill") {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(plant.name) · \(plant.stageName)")
                                if plant.isDead {
                                    Text(plant.causeOfDeath.map { "Died: \($0.title.lowercased())" } ?? "This plant died")
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(thirsty ? "Thirsty" : "Happy")
                                        .foregroundStyle(thirsty ? .orange : .blue)
                                }
                                if plant.hasCaterpillar { Text("A caterpillar is chewing its leaves") }
                                if plant.hasLadybug(at: timeline.date) { Text("A ladybug is guarding it") }
                                if let pollinator = plant.pollinator(at: timeline.date) {
                                    Text("A \(pollinator.name.lowercased()) is on its flowers")
                                }
                                Text("Lives in the \(plant.plot.title)")
                            }
                            .font(.subheadline)
                        }

                        if let story = classPlant.story, !story.isEmpty {
                            card(title: "\(classPlant.displayName)'s story", icon: "text.book.closed.fill") {
                                Text(story)
                                    .font(.system(.body, design: .rounded))
                                    .lineSpacing(4)
                            }
                        }

                        card(title: "Garden log", icon: "calendar") {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Planted \(plant.datePlanted.formatted(date: .abbreviated, time: .omitted))")
                                Text(plant.timesWatered == 1 ? "Watered 1 time" : "Watered \(plant.timesWatered) times")
                                if let last = plant.lastWatered {
                                    Text("Last watered \(last.formatted(.relative(presentation: .named)))")
                                }
                                if plant.timesPollinated > 0 {
                                    Text(plant.timesPollinated == 1 ? "Pollinated 1 time" : "Pollinated \(plant.timesPollinated) times")
                                }
                                if plant.caterpillarsMoved > 0 {
                                    Text(plant.caterpillarsMoved == 1 ? "Moved 1 caterpillar away"
                                                                      : "Moved \(plant.caterpillarsMoved) caterpillars away")
                                }
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding(20)
                }
            }
            .background(Theme.background)
            .navigationTitle("\(classPlant.ownerAvatar) \(classPlant.ownerNickname)'s \(classPlant.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func card<Content: View>(title: String, icon: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Theme.leaf)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.card)
        .clipShape(Theme.cardShape)
    }
}

// MARK: - Picking which plant to bring

private struct ClassPlantPicker: View {
    let plants: [GardenPlant]
    let current: GardenPlant?
    let onPick: (GardenPlant) -> Void
    @Environment(\.dismiss) private var dismiss
    /// Picking a plant always opens its story questions first.
    @State private var path: [GardenPlant] = []

    private var living: [GardenPlant] { plants.filter { !$0.isDead } }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(plants) { plant in
                        if plant.isDead {
                            // Dead plants can't join the class garden.
                            row(plant)
                                .opacity(0.5)
                                .accessibilityHint("Can't join the class garden")
                        } else {
                            // Every plant goes through its story questions before it can join.
                            NavigationLink(value: plant) {
                                row(plant)
                            }
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Pick a plant, then answer its story questions. It can only join the class garden once its story is written. Plants that died can't join.")
                        if let current {
                            Text("\(current.displayName) will go back to your garden. Story answers stay with each plant.")
                        } else {
                            Text("Your plant moves from your garden to the class garden. You can bring it home any time.")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(current == nil ? "Bring a plant" : "Change plant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .navigationDestination(for: GardenPlant.self) { plant in
                ClassStoryView(plant: plant, onSave: {}, bringToClass: { onPick(plant) })
            }
        }
        // Only one plant to choose from: go straight to its story questions.
        .onAppear {
            if path.isEmpty, living.count == 1 { path = living }
        }
    }

    private func row(_ plant: GardenPlant) -> some View {
        HStack(spacing: 14) {
            PlantSprite(plant: plant, size: 48)
                .frame(width: 56, height: 56)
                .background(plant.plot.wetSoil.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(plant.displayName).font(.headline)
                Text("\(plant.stageName) · \(plant.plot.title)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if plant.isDead {
                    Label("This plant has died, so it can't join the class garden", systemImage: "leaf.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                } else if plant.storyText.isEmpty {
                    Label("Write its story first", systemImage: "pencil.line")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                } else {
                    Label("Story written, ready for class", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.leaf)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Story questions

struct ClassStoryView: View {
    let plant: GardenPlant
    /// Called when the kid leaves the page or writes the story, to save and share it.
    let onSave: () -> Void
    /// Set when the plant is waiting to join the class garden: once its story is written,
    /// a button brings it to class.
    var bringToClass: (() -> Void)? = nil
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var classService: ClassService
    @State private var writing = false
    @State private var showingStory = false
    @State private var storyError: String?
    /// What the kid is typing. Kept here (not saved on every keystroke) so typing stays fast;
    /// it's saved to the plant a moment after they stop, and when they leave or write the story.
    @State private var drafts: [String: String] = [:]
    @State private var loadedDrafts = false

    private var answeredCount: Int {
        StoryPrompts.all.filter { !(drafts[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }
    private var isComplete: Bool { answeredCount == StoryPrompts.all.count }

    var body: some View {
        Form {
            Section {
                Text(bringToClass == nil
                     ? "Answer these questions about \(plant.displayName). Your answers and your garden log will become a story about your plant!"
                     : plant.storyText.isEmpty
                     ? "Before \(plant.displayName) can join the class garden, write its story! Answer all the questions, then tap Write story."
                     : "\(plant.displayName)'s story is written! Bring it to the class garden with the button at the bottom.")
                    .font(.subheadline)
            }

            Section {
                ForEach(StoryPrompts.logFacts(for: plant), id: \.self) { fact in
                    Text(fact).font(.subheadline)
                }
            } header: {
                Label("Garden log", systemImage: "calendar")
            }

            ForEach(Array(StoryPrompts.all.enumerated()), id: \.element.id) { index, prompt in
                Section {
                    Text(prompt.question)
                        .font(.headline)
                    if let hint = StoryPrompts.hint(for: prompt, plant: plant) {
                        Label(hint, systemImage: "lightbulb")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    TextField(prompt.placeholder, text: answer(for: prompt.id), axis: .vertical)
                        .lineLimit(3...8)
                } header: {
                    Text("\(index + 1). \(prompt.part)")
                }
            }

            Section {
                if isComplete {
                    // The story is written once; after that you can read it (no rewrites).
                    if plant.storyText.isEmpty {
                        Button {
                            Task { await writeStory() }
                        } label: {
                            HStack(spacing: 10) {
                                if writing {
                                    ProgressView().tint(.white)
                                    Text("Writing your story...")
                                } else {
                                    Image(systemName: "sparkles")
                                    Text("Write story!")
                                }
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.leaf)
                        .disabled(writing)
                    }

                    if !plant.storyText.isEmpty {
                        Button {
                            showingStory = true
                        } label: {
                            Label("Read \(plant.displayName)'s story", systemImage: "text.book.closed.fill")
                        }
                    }

                    if let bringToClass, !plant.storyText.isEmpty {
                        Button {
                            try? context.save()
                            bringToClass()
                        } label: {
                            Label("Bring \(plant.displayName) to the class garden", systemImage: "person.3.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                    }
                } else {
                    Label("\(answeredCount) of \(StoryPrompts.all.count) answered. You can come back any time.",
                          systemImage: "pencil.line")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("\(plant.displayName)'s story")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if !loadedDrafts {
                drafts = plant.storyAnswers
                loadedDrafts = true
            }
        }
        // Save a second after the kid stops typing.
        .task(id: drafts) {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            saveDrafts()
        }
        .onDisappear {
            saveDrafts()
            try? context.save()
            onSave()
        }
        .sheet(isPresented: $showingStory) {
            PlantStorySheet(plant: plant)
        }
        .alert("Couldn't write the story", isPresented: Binding(get: { storyError != nil },
                                                               set: { if !$0 { storyError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(storyError ?? "")
        }
    }

    /// Turns the answers and the garden log into a story, saves it, and shows it.
    private func writeStory() async {
        saveDrafts()
        writing = true
        defer { writing = false }
        do {
            let story = try await StoryWriter().write(for: plant, author: classService.myNickname)
            plant.storyText = story
            plant.storyDate = .now
            try? context.save()
            onSave()
            showingStory = true
        } catch {
            storyError = error.localizedDescription
        }
    }

    private func answer(for id: String) -> Binding<String> {
        Binding(get: { drafts[id] ?? "" },
                set: { drafts[id] = $0 })
    }

    /// Copies the typed answers onto the plant (only the ones that changed).
    private func saveDrafts() {
        guard loadedDrafts else { return }
        for (id, text) in drafts where plant.storyAnswer(id) != text {
            plant.setStoryAnswer(text, for: id)
        }
    }
}

// MARK: - Reading the story

struct PlantStorySheet: View {
    let plant: GardenPlant
    @Environment(\.dismiss) private var dismiss

    private var title: String { "\(plant.displayName)'s Story" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    PlantSprite(plant: plant, size: 120)
                        .frame(width: 150, height: 150)
                        .background(plant.plot.wetSoil.opacity(0.3), in: Circle())
                    Text(title)
                        .font(.system(.title, design: .rounded).bold())
                        .multilineTextAlignment(.center)
                    if let date = plant.storyDate {
                        Text(date.formatted(date: .long, time: .omitted))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(plant.storyText)
                        .font(.system(.title3, design: .rounded))
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                        .background(Theme.card)
                        .clipShape(Theme.cardShape)
                        .textSelection(.enabled)
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(item: "\(title)\n\n\(plant.storyText)") {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share story")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
