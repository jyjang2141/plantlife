//
//  GardenPlantDetailView.swift
//  plantlife
//
//  The card that slides up when you tap a plant in the Garden.
//

import SwiftUI
import SwiftData

// MARK: - What you see when you tap a plant in the garden

struct GardenPlantDetailView: View {
    let plant: GardenPlant
    /// True when it's the student's plant in the classroom garden: "remove" sends it back home instead.
    var inClassroom = false
    let onRemove: () -> Void
    /// Classroom only: swap in a different plant from home.
    var onChangePlant: (() -> Void)? = nil
    /// Classroom only: false when there's no other living plant at home to swap in.
    var canChangePlant = true
    /// Set by GardenPlantPager: true while a bug or the watering can is being dragged.
    var pagingLocked: Binding<Bool>? = nil
    /// Set by GardenPlantPager: go to the plant before or after this one in the bed. Nil hides that arrow.
    var onPrevious: (() -> Void)? = nil
    var onNext: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var journalEntries: [JournalEntry]
    @State private var confirmRemove = false
    @State private var detent: PresentationDetent = .large
    @State private var draggingBug = false
    /// A bug on the close-up saying something in a speech bubble.
    @State private var bugSpeech: BugSpeech?
    /// A bug already moved off the plant, still drawn while it says goodbye.
    @State private var leaving: BugDeparture?
    @State private var notice: String?
    /// The notice is a warning (too much water, or the plant died), not good news.
    @State private var noticeIsWarning = false
    @State private var canPoint: CGPoint?
    @State private var isWatering = false
    @State private var wateringProgress = 0.0
    @State private var renaming = false
    @State private var newName = ""
    @State private var showingStory = false
    @State private var careTopic: CareTopic = .sunlight
    @State private var selectedFact: FactTopic?

    private enum FactTopic: String, CaseIterable {
        case funFact = "Fun fact", whereItGrows = "Where it grows", safety = "Stay safe"

        var symbol: String {
            switch self {
            case .funFact: "sparkles"
            case .whereItGrows: "globe.americas.fill"
            case .safety: "hand.raised.fill"
            }
        }

        var tint: Color {
            switch self {
            case .funFact: Theme.sun
            case .whereItGrows: Theme.leaf
            case .safety: .orange
            }
        }

        func text(from info: PlantInfo) -> String? {
            let text: String?
            switch self {
            case .funFact: text = info.funFact
            case .whereItGrows: text = info.whereItGrows
            case .safety: text = info.safetyNote
            }
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return text
        }
    }

    private enum CareTopic: String, CaseIterable {
        case sunlight = "Sunlight", water = "Water", soil = "Soil", bugs = "Bugs"

        var symbol: String {
            switch self {
            case .sunlight: "sun.max.fill"
            case .water: "drop.fill"
            case .soil: "mountain.2.fill"
            case .bugs: "ladybug.fill"
            }
        }

        var tint: Color {
            switch self {
            case .sunlight: Theme.sun
            case .water: Theme.water
            case .soil: Theme.leaf
            case .bugs: Theme.alert
            }
        }
    }

    /// The journal page saved at the same moment this plant was planted.
    private var journalEntry: JournalEntry? {
        plant.journalEntry(in: journalEntries)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { viewport in
                // Ticks every second so the "thirsty in…" countdown stays live.
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    ScrollView {
                        VStack(spacing: 18) {
                            // A nicknamed plant shows what kind of plant it is, under the name in the bar.
                            if plant.hasNickname {
                                Text(plant.name)
                                    .font(.title3.italic())
                                    .foregroundStyle(.gray)
                                    .lineLimit(1)
                            }
                            // In the class garden, the story sits right under the plant's name.
                            if inClassroom {
                                storyButton
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.large)
                                    .tint(Theme.leaf)
                            }
                            // A little smaller in the class garden, to make room for the class buttons.
                            header(now: timeline.date, careHeight: viewport.size.height * (inClassroom ? 0.62 : 0.73) + 12)
                                .zIndex(1)   // a dragged bug stays on top of the cards below
                            growthCard
                            careCard(now: timeline.date)
                            if let info = journalEntry?.info {
                                factsCard(info: info)
                            }
                            statsCard
                            actions
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                        .padding(.top, 8)   // the plant box starts closer to the name
                    }
                    .scrollDisabled(draggingBug || canPoint != nil)
                }
            }
            .background(Theme.background)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    nameTag
                        .offset(y: 8) 
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: bugSpeech?.id) {
                // Thanks, hints and the like go away by themselves; questions wait for an answer.
                guard let speech = bugSpeech, let lasts = speech.lasts else { return }
                try? await Task.sleep(for: .seconds(lasts))
                guard !Task.isCancelled, bugSpeech?.id == speech.id else { return }
                withAnimation { bugSpeech = nil }
            }
            .task(id: leaving?.id) {
                guard let departure = leaving else { return }
                try? await Task.sleep(for: .seconds(departure.lasts))
                guard !Task.isCancelled, leaving?.id == departure.id else { return }
                finishLeaving(departure)
            }
            .task(id: notice) {
                guard notice != nil else { return }
                try? await Task.sleep(for: .seconds(noticeIsWarning ? 10 : 4))
                guard !Task.isCancelled else { return }
                withAnimation { notice = nil }
            }
            .task(id: isWatering) {
                guard isWatering else { return }
                while !Task.isCancelled && !plant.isDead {
                    do { try await Task.sleep(for: .milliseconds(100)) }
                    catch { return }
                    guard !Task.isCancelled else { return }
                    wateringProgress = min(1, wateringProgress + 0.025)
                    if wateringProgress >= 1 {
                        waterPlant()
                        return
                    }
                }
            }
            .alert("Name your plant", isPresented: $renaming) {
                TextField(plant.name, text: $newName)
                    .textInputAutocapitalization(.words)
                Button("Save") { rename() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Give your \(plant.name.lowercased()) a name. Leave it empty to call it \(plant.name).")
            }
            .sheet(isPresented: $showingStory) {
                PlantStorySheet(plant: plant)
            }
        }
        .presentationDetents([.large], selection: $detent)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(draggingBug || canPoint != nil)
        // Tells GardenPlantPager to stop paging while a bug or the watering can is being dragged.
        .onChange(of: draggingBug || canPoint != nil) { _, busy in pagingLocked?.wrappedValue = busy }
    }

    // MARK: Pieces

    private func header(now: Date, careHeight: CGFloat) -> some View {
        let thirsty = plant.isThirsty(at: now)
        return VStack(spacing: 10) {
            plantCare(now: now, thirsty: thirsty, height: careHeight)

            if let notice {
                Label(notice, systemImage: noticeIsWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(noticeIsWarning ? .orange : Theme.leaf)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }
            if let cause = plant.causeOfDeath {
                VStack(spacing: 4) {
                    Label("\(plant.displayName) has died", systemImage: "leaf.fill")
                        .font(.headline)
                        .foregroundStyle(.brown)
                    Text(cause.explanation(for: plant.displayName))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            } else if thirsty {
                Label("Thirsty!", systemImage: "drop")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            } else if !inClassroom {
                Label("Happy. Thirsty again in \(timeLeft(now: now)).", systemImage: "drop.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.blue)
            }

            if inClassroom { classroomButtons }
        }
    }

    /// Class garden: "Read story" (or "Write its story" if there isn't one yet).
    @ViewBuilder private var storyButton: some View {
        if plant.storyText.isEmpty {
            NavigationLink {
                ClassStoryView(plant: plant, onSave: {})
            } label: {
                Label("Write its story", systemImage: "text.book.closed.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
        } else {
            Button {
                showingStory = true
            } label: {
                Label("Read story", systemImage: "text.book.closed.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// Class garden: swap in another plant, or take this one home.
    private var classroomButtons: some View {
        HStack(spacing: 12) {
            Button {
                onChangePlant?()
            } label: {
                Label("Change plant", systemImage: "arrow.left.arrow.right")
                    .frame(maxWidth: .infinity)
            }
            .disabled(onChangePlant == nil || !canChangePlant)
            Button {
                confirmRemove = true
            } label: {
                Label("Return home", systemImage: "house")
                    .frame(maxWidth: .infinity)
            }
            .confirmationDialog("Move \(plant.displayName) back to your garden?",
                                isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Move back home") { onRemove() }
            } message: {
                Text("It will leave the class garden and grow in your own garden again. Its story stays with it.")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .tint(Theme.leaf)
        .font(.subheadline.weight(.semibold))
    }

    /// The plant's name. Tap it to give the plant a nickname.
    private var nameTag: some View {
        Button {
            newName = plant.nickname
            renaming = true
        } label: {
            Label(plant.displayName, systemImage: "pencil")
                .labelStyle(NameTagLabelStyle())
                .font(.system(size: 25, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(plant.displayName). Change name")
    }

    private func rename() {
        plant.nickname = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        try? context.save()
    }

    private func plantCare(now: Date, thirsty: Bool, height: CGFloat) -> some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                ZStack(alignment: .top) {
                    closeup(now: now, thirsty: thirsty, size: geometry.size)
                    pageArrows
                        .frame(maxHeight: .infinity)
                        .offset(y: -geometry.size.height * 0.05)
                        // Above the plant, below the watering can.
                        .zIndex(1.5)
                    // The can is always there, so kids have to decide when it's time to water.
                    if !plant.isDead {
                        let point = canPoint ?? CGPoint(x: geometry.size.width * 0.84, y: geometry.size.height * 0.88)
                        WateringCan()
                            .frame(width: 66, height: 66)
                            .overlay(alignment: .topLeading) {
                                if isWatering {
                                    WaterDrops().frame(width: 38, height: 66).offset(x: -20, y: 22)
                                }
                            }
                            .position(point)
                            .gesture(
                                DragGesture(coordinateSpace: .named("plantCare"))
                                    .onChanged { value in
                                        canPoint = value.location
                                        let target = CGRect(x: geometry.size.width * 0.08,
                                                            y: geometry.size.height * 0.08,
                                                            width: geometry.size.width * 0.84,
                                                            height: geometry.size.height * 0.70)
                                        isWatering = target.contains(value.location)
                                    }
                                    .onEnded { _ in
                                        canPoint = nil
                                        isWatering = false
                                    }
                            )
                            // The tour's bug steps aren't about watering: the can stays put, so the plant can't be overwatered.
                            .allowsHitTesting(!TutorialController.shared.isActive)
                            .accessibilityLabel("Watering can. Drag over your plant")
                            // VoiceOver users can't drag, so they water with an action instead.
                            .accessibilityAction(named: "Water") { waterPlant() }
                            // The closeup uses zIndex 1 (so dragged bugs float over the cards);
                            // the can must sit above it, or it slides behind the soil.
                            .zIndex(2)
                    }
                }
                .coordinateSpace(name: "plantCare")
            }
            .frame(height: height)
            if !plant.isDead {
                // In the class garden, the bar only shows while watering or when thirsty.
                if !inClassroom || thirsty || isWatering {
                    ProgressView(value: wateringProgress).tint(thirsty ? Theme.water : .orange)
                }
            }
        }
    }

    /// Gives the plant a drink. Watering when it isn't thirsty soaks the soil, and too much of that rots the roots.
    private func waterPlant() {
        withAnimation {
            let result = plant.water()
            let left = plant.plot.maxExtraDrinks - plant.extraDrinks
            noticeIsWarning = [.tooMuch, .drowned, .dead].contains(result)
            notice = switch result {
            case .grew, .grewExtra, .slowed, .happy:
                "A lovely drink! Your plant feels better."
            case .tooMuch:
                "Too much water! The soil is soggy. "
                    + (left == 1 ? "One more drink before it's thirsty will rot its roots!" : "Wait until it's thirsty to water it again.")
            case .drowned:
                "Oh no! It got too much water."
            case .dead:
                "\(plant.displayName) has died. Water can't bring it back."
            }
        }
        try? context.save()
        isWatering = false
        wateringProgress = 0
        canPoint = nil
    }

    /// Arrows on either side of the close-up that page to the neighbouring plants, like a swipe.
    private var pageArrows: some View {
        HStack {
            if let onPrevious {
                pageArrow("chevron.left", label: "Previous plant", action: onPrevious)
            }
            Spacer()
            if let onNext {
                pageArrow("chevron.right", label: "Next plant", action: onNext)
            }
        }
        .padding(.horizontal, 10)
        .disabled(draggingBug || canPoint != nil)
    }

    private func pageArrow(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.leaf)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// The plant up close, standing in its soil, with its bugs on it. Kids drag bugs off to move them away.
    private func closeup(now: Date, thirsty: Bool, size: CGSize) -> some View {
        let spriteSize = min(size.width * 0.86, size.height * 0.68)
        // Icon drawings meet the ground at y = 74 in an 80-point canvas,
        // leaving transparent space beneath the roots. Compensate for that
        // space, including the same wilt transforms used by PlantSprite.
        let lean = PlantSprite.lean(droopy: thirsty, holes: plant.leafHoles) * .pi / 180
        let groundInset = spriteSize * (6.0 / 80.0) *
            PlantSprite.squash(holes: plant.leafHoles) * cos(lean)
        return PlantWithBugs(plant: plant, droopy: thirsty, size: spriteSize, now: now,
                      speech: bugSpeech, leaving: leaving?.kind,
                      onLetGo: { kind, touch in letGo(kind, touch) },
                      onDragging: { draggingBug = $0 })
            .offset(y: groundInset)
            .frame(maxWidth: .infinity)
            .frame(height: size.height * 0.78, alignment: .bottom)
            .frame(height: size.height, alignment: .top)
            // Only the background is clipped, so a bug can be dragged out past the edge.
            .background {
                ZStack(alignment: .bottom) {
                    LinearGradient(colors: [Color.cyan.opacity(0.22), Color.green.opacity(0.10)],
                                   startPoint: .top, endPoint: .bottom)
                    Rectangle()
                        .fill(thirsty ? plant.plot.drySoil : plant.plot.wetSoil)
                        .frame(height: size.height * 0.22)
                }
                .clipShape(RoundedRectangle(cornerRadius: 24))
            }
            .zIndex(1)
            .tutorialAnchor(.plantCloseup)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(closeupDescription(now: now))
            .accessibilityActions {
                ForEach(plant.bugs(at: now)) { kind in
                    Button("Move the \(kind.name.lowercased()) away") {
                        BugSounds.shared.play(kind)
                        letGo(kind, .draggedOff)
                    }
                }
            }
    }

    private func closeupDescription(now: Date) -> String {
        let bugs = plant.bugs(at: now).map { "a " + $0.name.lowercased() }
        var text = "\(plant.displayName), \(plant.stageName)"
        if plant.leafHoles > 0 { text += ", with chewed, wilted leaves" }
        text += bugs.isEmpty ? ". No bugs on it." : ". On it: " + bugs.joined(separator: ", ") + "."
        return text
    }

    /// A bug was tapped, or let go after a drag. Bugs talk back: dragged off the plant, a bug
    /// says goodbye and leaves; tapped (or dragged only a little), it says what it does.
    private func letGo(_ kind: BugKind, _ touch: BugTouch) {
        guard kind != leaving?.kind else { return }
        // The tour's ladybug practice: only the ladybug can be moved away.
        let tourKeepsIt = TutorialController.shared.isShowing(.removeLadybug, .ladybugGone) && kind != .ladybug
        guard touch == .draggedOff, !tourKeepsIt else {
            say(BugRules.tapLine(kind), by: kind, lasts: 3.5)
            return
        }
        // It's off the plant straight away, even if the kid leaves before the goodbye ends.
        withAnimation(.spring(duration: 0.4)) {
            switch kind {
            case .caterpillar:     plant.removeCaterpillar()
            case .ladybug:         plant.shooLadybug()
            case .bee, .butterfly: plant.shooPollinator()
            }
        }
        if kind == .caterpillar {
            notice = nil
            leaving = BugDeparture(kind: kind, lasts: 4)
            say(BugRules.caterpillarGoodbye, by: kind, lasts: nil)
        } else {
            leaving = BugDeparture(kind: kind, lasts: 1.6)
            say(BugRules.helperGoodbye, by: kind, lasts: nil)
        }
        if kind == .ladybug { TutorialController.shared.done(.removeLadybug) }
    }

    /// The goodbye is over: the bug disappears. A caterpillar leaves a note about the leaves growing back.
    private func finishLeaving(_ departure: BugDeparture) {
        withAnimation(.spring(duration: 0.4)) {
            leaving = nil
            if bugSpeech?.kind == departure.kind { bugSpeech = nil }
            if departure.kind == .caterpillar {
                notice = "The leaves will grow back in \(BugRules.healText)."
            }
        }
        noticeIsWarning = false
    }

    /// A bug moved off the plant that's still saying goodbye for `lasts` seconds.
    private struct BugDeparture: Equatable {
        let kind: BugKind
        let lasts: Double
        let id = UUID()
    }

    private func say(_ text: String, by kind: BugKind, lasts: Double?) {
        withAnimation(.spring(duration: 0.3)) {
            bugSpeech = BugSpeech(kind: kind, text: text, lasts: lasts)
        }
        AccessibilityNotification.Announcement("\(kind.name): \(text)").post()
    }

    private var growthCard: some View {
        card(title: "Growing up", icon: "chart.line.uptrend.xyaxis", tint: Theme.leaf) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 0) {
                    ForEach(Array(plant.stages.enumerated()), id: \.offset) { index, stage in
                        let current = index == min(plant.growth, plant.maxGrowth)
                        VStack(spacing: 4) {
                            PlantSprite(plant: plant, stage: stage, size: 36)
                                .frame(height: 40, alignment: .bottom)
                                .opacity(index <= plant.growth ? 1 : 0.25)
                            Text(stage.title)
                                .font(.caption2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .foregroundStyle(current ? .primary : .secondary)
                                .fontWeight(current ? .bold : .regular)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                Text(growthHint)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var growthHint: String {
        if plant.isDead { return "\(plant.displayName) reached the \(plant.stageName.lowercased()) stage before it died." }
        if plant.growth >= plant.maxGrowth { return "\(plant.displayName) is fully grown! Keep watering to keep it happy." }
        if plant.leafHoles > 0 {
            return plant.halfGrown
                ? "Halfway to the next stage! Chewed leaves mean it needs 2 drinks to grow."
                : "Chewed leaves slow it down: it needs 2 drinks to grow each stage."
        }
        return "Water it when it's thirsty to help it grow."
    }

    // MARK: Bugs

    private func bugsInformation(now: Date) -> some View {
        let quiet = !plant.hasCaterpillar && plant.leavesHealDate == nil
            && !plant.hasLadybug(at: now) && !plant.isPollinated(at: now)
        return VStack(alignment: .leading, spacing: 12) {
                if plant.hasCaterpillar {
                    bugRow(.caterpillar, "A caterpillar is chewing holes in the leaves, so they're wilting and falling off. Chewed plants grow more slowly.")
                } else if let heal = plant.leavesHealDate {
                    bugRow(.caterpillar, "The caterpillar is gone! The chewed leaves grow back \(heal.formatted(.relative(presentation: .named))).")
                }
                if plant.hasLadybug(at: now) {
                    bugRow(.ladybug, "A ladybug is guarding it. Ladybugs eat tiny bug eggs, so new caterpillars stay away.")
                }
                if let pollinator = plant.pollinator(at: now) {
                    bugRow(pollinator, "A \(pollinator.name.lowercased()) is resting on its flowers.")
                }
                if plant.isPollinated(at: now) {
                    bugRow(.bee, plant.pollenBoost
                           ? "A pollinator visited its flowers today! Water it when it's thirsty for a growth boost."
                           : "A pollinator visited its flowers today. Pollen helps plants make seeds.")
                }
                if quiet {
                    Text(inClassroom
                         ? "No bugs right now. Bees and butterflies visit flowers, and ladybugs keep caterpillars away."
                         : "No bugs right now. Bees and butterflies visit flowers, and ladybugs keep caterpillars away.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
        }
    }

    private func bugRow(_ kind: BugKind, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            BugSprite(kind: kind).frame(width: 30, height: 30)
            Text(text).font(.subheadline)
        }
    }

    private func careCard(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                ForEach(CareTopic.allCases, id: \.self) { topic in
                    Button {
                        careTopic = topic
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: topic.symbol)
                                .font(.system(size: 26, weight: .semibold))
                                .frame(height: 32)
                            Text(topic.rawValue)
                                .font(.system(.caption, design: .rounded).bold())
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(topic.tint)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .padding(.vertical, 6)
                        .background(topic == careTopic ? topic.tint.opacity(0.14) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 16))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(topic == careTopic ? topic.tint : .clear, lineWidth: 2)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(topic.rawValue)
                    .accessibilityAddTraits(topic == careTopic ? .isSelected : [])
                    .accessibilityHint("Shows information below")
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text(careTopic.rawValue)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(careTopic.tint)
                if careTopic == .bugs {
                    if plant.isDead {
                        Text("This plant is no longer growing. Bugs can visit your other plants.")
                            .font(.subheadline)
                    } else {
                        bugsInformation(now: now)
                    }
                } else {
                    Text(careInformation)
                        .font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(18)
        .background(Theme.card)
        .clipShape(Theme.cardShape)
    }

    @ViewBuilder private func factsCard(info: PlantInfo) -> some View {
        let topics = FactTopic.allCases.filter { $0.text(from: info) != nil }
        if let topic = selectedFact.flatMap({ topics.contains($0) ? $0 : nil }) ?? topics.first {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    ForEach(topics, id: \.self) { item in
                        Button {
                            selectedFact = item
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 26, weight: .semibold))
                                    .frame(height: 32)
                                Text(item.rawValue)
                                    .font(.system(.caption, design: .rounded).bold())
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                            }
                            .foregroundStyle(item.tint)
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .padding(.vertical, 6)
                            .background(item == topic ? item.tint.opacity(0.14) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 16))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16)
                                    .strokeBorder(item == topic ? item.tint : .clear, lineWidth: 2)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.rawValue)
                        .accessibilityAddTraits(item == topic ? .isSelected : [])
                        .accessibilityHint("Shows information below")
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text(topic.rawValue)
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(topic.tint)
                    Text(topic.text(from: info) ?? "")
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(18)
            .background(Theme.card)
            .clipShape(Theme.cardShape)
        }
    }

    private var careInformation: String {
        let needs = journalEntry?.info?.needs
        let information: String?
        switch careTopic {
        case .sunlight: information = needs?.sunlight
        case .water: information = needs?.water
        case .soil: information = needs?.soil
        case .bugs: information = nil
        }
        guard let information, !information.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "We haven't learned about this plant's \(careTopic.rawValue.lowercased()) needs yet."
        }
        return information
    }

    private var statsCard: some View {
        card(title: "Garden log", icon: "calendar", tint: Theme.leaf) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Planted \(plant.datePlanted.formatted(date: .abbreviated, time: .shortened))")
                Text(plant.timesWatered == 1 ? "Watered 1 time" : "Watered \(plant.timesWatered) times")
                if let last = plant.lastWatered {
                    Text("Last watered \(last.formatted(.relative(presentation: .named)))")
                }
                if let diedAt = plant.diedAt, let cause = plant.causeOfDeath {
                    Text("Died \(diedAt.formatted(date: .abbreviated, time: .shortened)): \(cause.title.lowercased())")
                }
                if plant.timesPollinated > 0 {
                    Text(plant.timesPollinated == 1 ? "Pollinated 1 time" : "Pollinated \(plant.timesPollinated) times")
                }
                if plant.caterpillarsMoved > 0 {
                    Text(plant.caterpillarsMoved == 1 ? "Moved 1 caterpillar away" : "Moved \(plant.caterpillarsMoved) caterpillars away")
                }
            }
            .font(.subheadline)
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            if let journalEntry {
                NavigationLink {
                    JournalEntryDetailView(entry: journalEntry)
                } label: {
                    Label("Open journal page", systemImage: "list.bullet.clipboard.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
            }

            if !inClassroom {
            Button(role: inClassroom ? nil : ButtonRole.destructive) {
                confirmRemove = true
            } label: {
                Label(inClassroom ? "Move back to my garden" : "Remove from garden",
                      systemImage: inClassroom ? "house" : "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            // Attached to the button (not the NavigationStack) so the popover points at it.
            .confirmationDialog(inClassroom ? "Move \(plant.displayName) back to your garden?"
                                            : "Remove \(plant.displayName) from your garden?",
                                isPresented: $confirmRemove, titleVisibility: .visible) {
                if inClassroom {
                    Button("Move back home") { onRemove() }
                } else {
                    Button("Remove", role: .destructive) { onRemove() }
                }
            } message: {
                Text(inClassroom
                     ? "It will leave the class garden and grow in your own garden again. Its story answers stay with it."
                     : "It will stay in your Journal.")
            }
            }
        }
    }

    // MARK: Helpers

    private func timeLeft(now: Date) -> String {
        guard let last = plant.lastWatered else { return "0s" }
        let seconds = max(0, Int(plant.thirstInterval - now.timeIntervalSince(last)))
        if seconds >= 3600 { return "\(seconds / 3600)h \((seconds % 3600) / 60)m" }
        if seconds >= 60 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds)s"
    }

    private func card<Content: View>(title: String, icon: String, tint: Color,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(tint)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.card)
        .clipShape(Theme.cardShape)
    }
}


/// Name first, then a small pencil, so kids can see the name can be changed.
private struct NameTagLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon
                .font(.title2)
                .foregroundStyle(.secondary)
        }
    }
}
