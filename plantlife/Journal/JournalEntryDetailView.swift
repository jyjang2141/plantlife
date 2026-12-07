import SwiftUI
import SwiftData

/// A plant's Journal page. The first time it opens, the kid answers the
/// observation questions and only then is the plant revealed. After that the
/// page just shows the plant along with their saved answers.
struct JournalEntryDetailView: View {
    @Bindable var entry: JournalEntry
    @Environment(\.modelContext) private var context
    @Environment(\.goToGarden) private var goToGarden
    /// To show whether this plant has died in the garden.
    @Query private var gardenPlants: [GardenPlant]
    @Query private var allEntries: [JournalEntry]
    @State private var saveFailed = false
    /// A second try at the bed question, for kids whose first guess was wrong.
    @State private var retryGuess: GardenPlot?
    @State private var showPlanting = false
    @State private var showingNewPost = false
    /// Which tour question box has the cursor.
    @FocusState private var focusedQuestion: TutorialAnchor?
    /// Where the plant's page is scrolled, and how far down it can go, for the tour's slow scroll.
    @State private var overviewPosition = ScrollPosition(edge: .top)
    @State private var overviewScrollRange: ClosedRange<CGFloat> = 0...0
    private var tutorial: TutorialController { .shared }

    var body: some View {
        ScrollViewReader { scroller in
            Group {
                if entry.observationsCompleted {
                    overviewPage
                } else {
                    questionsPage
                }
            }
            // Behind the tour's dimming, the page stays put: the tour scrolls it itself.
            .scrollDisabled(tutorial.isActive)
            // The tour can't let kids scroll (only the spotlight takes touches), so bring its spot into view.
            .task(id: tutorial.step) {
                if tutorial.step == .journalNotes {
                    await showWholePage()
                    return
                }
                guard let anchor = tutorial.step?.anchors.first else { return }
                // First question of the tour: the page stays undimmed for a moment so the kid sees their plant.
                if tutorial.step == .question1, tutorial.isShowingPage {
                    try? await Task.sleep(for: .seconds(1.5))
                    withAnimation(.easeInOut(duration: 0.3)) { tutorial.isShowingPage = false }
                }
                // On to the second question: the cursor jumps into its box.
                if tutorial.step == .question2 { focusedQuestion = .question2 }
                try? await Task.sleep(for: .milliseconds(350))   // let a new page lay out first
                withAnimation(.easeInOut(duration: 0.4)) {
                    scroller.scrollTo(anchor, anchor: UnitPoint(x: 0.5, y: 0.15))
                }
            }
        }
        .background(Theme.background)
        .onAppear {
            tutorial.notePhoto = entry.image
            tutorial.done(.journalList)
        }
        // Typing steps wait for an answer before the tour's Next button works.
        .onChange(of: tutorial.step, initial: true) { syncTutorialNext() }
        .onChange(of: entry.plantTypeAnswer) { syncTutorialNext() }
        .onChange(of: entry.plantSizeAnswer) { syncTutorialNext() }
        .onChange(of: entry.terrainAnswer) { syncTutorialNext() }
        .navigationTitle(entry.observationsCompleted ? entry.name : "New plant")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { saveAnswers() }
        .sheet(isPresented: $showingNewPost) {
            NewEntrySheet(journalEntry: entry)
        }
        .fullScreenCover(isPresented: $showPlanting, onDismiss: {
            // Planted it? Head back to the garden to see it growing in its bed.
            // (Closing the planting screen early keeps you on this page.)
            if entry.plantedInGarden {
                goToGarden(entry.correctTerrain)
                tutorial.done(.allDone)
            } else if tutorial.step == .journalBook {
                // The tour skipped planting (the garden was full) and moved on to the Journal part.
                goToGarden()
            }
        }) {
            if let bed = entry.correctTerrain {
                PlantingView(entry: entry, bed: bed)
            }
        }
        .alert("Your answers couldn't be saved yet", isPresented: $saveFailed) {
            Button("Try again") { saveAnswers() }
        } message: { Text("Please try saving again.") }
        .toolbar {
            if entry.observationsCompleted {
                Button { entry.isFavorite.toggle() } label: {
                    Image(systemName: entry.isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(entry.isFavorite ? .pink : .primary)
                }
                .accessibilityLabel(entry.isFavorite ? "Remove from favorites" : "Add to favorites")
            }
        }
    }

    private var questionsPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Let's look closely!").font(.title2.bold())
                Text("Tell us what you notice. Then we'll reveal your plant!")
                    .foregroundStyle(.secondary)
                photo
                question(JournalPrompts.observations[0], answer: $entry.plantTypeAnswer, hint: "I think it is…",
                         anchor: .question1)
                question(JournalPrompts.observations[1], answer: $entry.plantSizeAnswer, hint: "Tiny, tall, or somewhere in between…",
                         anchor: .question2)
                question(JournalPrompts.observations[2], answer: $entry.plantAppearanceAnswer, hint: "I see these colors and shapes…")
                question(JournalPrompts.observations[3], answer: $entry.plantLocationAnswer, hint: "I found it…")
                terrainQuestion
                Button {
                    withAnimation { entry.observationsCompleted = true }
                    saveAnswers()
                    let guessedRight = entry.terrainGuess == entry.correctTerrain
                    tutorial.done(.reveal, next: guessedRight ? .terrainRight : .terrainWrong)
                } label: {
                    Label("Reveal my plant!", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(Theme.leaf)
                .disabled(entry.terrainGuess == nil)
                .id(TutorialAnchor.revealButton)
                .tutorialAnchor(.revealButton)
                if entry.terrainGuess == nil {
                    Text("Pick a terrain to reveal your plant.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var overviewPage: some View {
        ScrollView {
            VStack(spacing: 16) {
                photo
                    // Only this page's photo gets the id: the questions page fading out has the same
                    // photo, and the tour's scroll must find this one.
                Text("Found on " + entry.dateFound.formatted(date: .long, time: .shortened))
                    .font(.footnote).foregroundStyle(.secondary)
                if let plant = entry.gardenPlant(in: gardenPlants, entries: allEntries), plant.isDead {
                    deathCard(plant)
                }
                // Until it's planted, the bed question and the "Plant it" button come first.
                if !entry.plantedInGarden { terrainFeedback }
                if let info = entry.info { PlantResultView(info: info) }
                observationsCard
                if !entry.observationAnswer.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("My earlier observation").font(.headline)
                        Text(entry.observationAnswer)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.card).clipShape(Theme.cardShape)
                }
                journalPosts
            }
            .padding(20)
        }
        .scrollPosition($overviewPosition)
        .onScrollGeometryChange(for: ClosedRange<CGFloat>.self) { geometry in
            let top = -geometry.contentInsets.top
            let bottom = geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height
            return top...max(top, bottom)
        } action: { _, range in
            overviewScrollRange = range
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var journalPosts: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("My plant posts", systemImage: "text.bubble.fill")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Theme.leaf)
                Spacer()
                Button { showingNewPost = true } label: {
                    Label("New post", systemImage: "plus")
                        .font(.subheadline.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.leaf)
            }
            if entry.posts.isEmpty && entry.notes.isEmpty {
                Text("What did you notice today? Add a message or a photo!")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(entry.posts.sorted { $0.date > $1.date }) { post in
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    let kind = CareEntry.Kind(rawValue: post.kind) ?? .reflection
                    HStack(alignment: .top) {
                        Label(kind.title, systemImage: kind.symbol)
                            .font(.system(.subheadline, design: .rounded).bold())
                            .foregroundStyle(Theme.leaf)
                        Spacer()
                        Text(post.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !post.note.isEmpty { Text(post.note).font(.system(.body, design: .rounded)) }
                    if let data = post.photoData, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable().scaledToFit()
                            .frame(maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
            if !entry.notes.isEmpty {
                Divider()
                Text("My earlier notes")
                    .font(.system(.subheadline, design: .rounded).bold())
                    .foregroundStyle(Theme.leaf)
                Text(entry.notes).font(.system(.body, design: .rounded))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .clipShape(Theme.cardShape)
        .id(TutorialAnchor.notesField)
        .tutorialAnchor(.notesField)
    }

    /// Shown when this plant has died in the garden.
    private func deathCard(_ plant: GardenPlant) -> some View {
        VStack(spacing: 6) {
            Label("\(plant.displayName) has died", systemImage: "leaf.fill")
                .font(.headline)
                .foregroundStyle(.brown)
            if let cause = plant.causeOfDeath {
                Text(cause.explanation(for: plant.displayName))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if let diedAt = plant.diedAt {
                Text("Died " + diedAt.formatted(date: .long, time: .omitted))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(Theme.card).clipShape(Theme.cardShape)
    }

    /// The kid's answers from before the reveal, shown read-only.
    private var observationsCard: some View {
        let answers = [entry.plantTypeAnswer, entry.plantSizeAnswer, entry.plantAppearanceAnswer, entry.plantLocationAnswer,
                       entry.terrainGuess?.title ?? ""]
        return VStack(alignment: .leading, spacing: 14) {
            Label("My observations", systemImage: "magnifyingglass")
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Theme.leaf)
            ForEach(Array(zip(JournalPrompts.observations + [JournalPrompts.terrain], answers)), id: \.0) { prompt, answer in
                VStack(alignment: .leading, spacing: 4) {
                    Text(prompt)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    Text(answer.isEmpty ? "No answer" : answer)
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(answer.isEmpty ? .secondary : .primary)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card).clipShape(Theme.cardShape)
    }

    // MARK: Terrain question

    /// Multiple choice: one button per garden bed.
    private var terrainQuestion: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(JournalPrompts.terrain).font(.system(.headline, design: .rounded))
            ForEach(GardenPlot.allCases) { plot in
                let selected = entry.terrainGuess == plot
                Button {
                    entry.terrainAnswer = plot.rawValue
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: plot.symbol)
                            .font(.title2).foregroundStyle(plot.tint)
                            .frame(width: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(plot.title)
                                .font(.system(.body, design: .rounded, weight: .semibold))
                            Text(plot.needs)
                                .font(.system(.footnote, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(selected ? Theme.leaf : .secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(selected ? Theme.leaf.opacity(0.12) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .stroke(selected ? Theme.leaf : Color.secondary.opacity(0.3), lineWidth: selected ? 2 : 1))
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card).clipShape(Theme.cardShape)
        .id(TutorialAnchor.terrainQuestion)
        .tutorialAnchor(.terrainQuestion)
    }

    /// After the reveal: tells the kid if their terrain guess was right, and if not, why.
    /// A wrong guess gets one more try. Then the kid plants it in the right bed.
    @ViewBuilder private var terrainFeedback: some View {
        if let guess = entry.terrainGuess, let correct = entry.correctTerrain {
            let isRight = guess == correct
            let answerShown = isRight || retryGuess != nil || entry.plantedInGarden
            VStack(alignment: .leading, spacing: 10) {
                Label(isRight ? "You got the terrain right!" : "Not quite the right terrain",
                      systemImage: isRight ? "checkmark.seal.fill" : "arrow.triangle.2.circlepath")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(isRight ? Theme.leaf : Theme.alert)
                ForEach(terrainFeedbackLines(guess: guess, correct: correct, showAnswer: answerShown), id: \.self) { line in
                    Text(line).font(.system(.body, design: .rounded))
                }

                if !answerShown {
                    retryButtons(excluding: guess)
                } else if let retryGuess, !isRight, !entry.plantedInGarden {
                    Label(retryGuess == correct
                          ? "Yes! The \(correct.title) is just right."
                          : "Not that one either. It belongs in the \(correct.title).",
                          systemImage: retryGuess == correct ? "checkmark.seal.fill" : "lightbulb.fill")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(retryGuess == correct ? Theme.leaf : Theme.sun)
                }

                if entry.plantedInGarden {
                    Label("\(entry.name) is growing in the \(correct.title) in your garden.", systemImage: correct.symbol)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(correct.tint)
                } else if answerShown {
                    Button {
                        showPlanting = true
                        // The button is inside the spotlight on all of these steps, so any of them can lead here.
                        for step in [TutorialStep.plantButton, .terrainRight, .retryRight, .retryWrong] {
                            tutorial.done(step, next: .pickSpot)
                        }
                    } label: {
                        Label("Plant it in the \(correct.title)", systemImage: "leaf.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.leaf)
                    .tutorialAnchor(.plantButton)
                    .padding(.top, 4)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card).clipShape(Theme.cardShape)
            .id(TutorialAnchor.terrainFeedback)
            .tutorialAnchor(.terrainFeedback)
        }
    }

    /// The other beds, as buttons, for a second guess.
    private func retryButtons(excluding guess: GardenPlot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Which bed fits it better? Try again!")
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
            HStack(spacing: 10) {
                ForEach(GardenPlot.allCases.filter { $0 != guess }) { plot in
                    Button {
                        withAnimation { retryGuess = plot }
                        tutorial.done(.terrainWrong, next: plot == entry.correctTerrain ? .retryRight : .retryWrong)
                    } label: {
                        Label(plot.title, systemImage: plot.symbol)
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(Theme.leaf)
                }
            }
        }
        .padding(.top, 4)
    }

    private func terrainFeedbackLines(guess: GardenPlot, correct: GardenPlot, showAnswer: Bool) -> [String] {
        let needs = entry.info?.needs
        let plantNeeds = [needs?.sunlight, needs?.water].compactMap { $0?.isEmpty == false ? $0 : nil }
        var lines: [String] = []
        if guess == correct {
            lines.append("You picked the \(correct.title). That's where \(entry.name) belongs!")
        } else {
            lines.append("You picked the \(guess.title). That bed is for plants that need \(guess.needs.lowercased()). "
                         + "\(entry.name) needs something different.")
        }
        if !plantNeeds.isEmpty {
            lines.append(plantNeeds.joined(separator: " "))
        }
        if guess != correct && showAnswer {
            lines.append("That's why it grows best in the \(correct.title): \(correct.needs.lowercased()).")
        }
        return lines
    }

    @ViewBuilder private var photo: some View {
        if let image = entry.image {
            Image(uiImage: image)
                .resizable().scaledToFill()
                .frame(height: 200).frame(maxWidth: .infinity).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 22))
        }
    }

    private func question(_ title: String, answer: Binding<String>, hint: String,
                          anchor: TutorialAnchor? = nil) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(.headline, design: .rounded))
            if let anchor {
                questionField(hint, answer: answer, title: title)
                    .focused($focusedQuestion, equals: anchor)
            } else {
                questionField(hint, answer: answer, title: title)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card).clipShape(Theme.cardShape)
        .tutorialScrollID(anchor)
        .tutorialAnchor(anchor)
    }

    /// The tour's Journal stop: start at the top and glide down the plant's page in two even steps,
    /// so the kid sees everything on it, then spotlight the posts at the bottom.
    /// Steps go by distance, not by card, so the page only ever moves down.
    private func showWholePage() async {
        tutorial.isShowingPage = true
        overviewPosition.scrollTo(edge: .top)
        do {
            try await Task.sleep(for: .seconds(0.8))
            let range = overviewScrollRange
            withAnimation(.easeInOut(duration: 1.0)) {
                overviewPosition.scrollTo(y: (range.lowerBound + range.upperBound) / 2)
            }
            try await Task.sleep(for: .seconds(1.3))
            withAnimation(.easeInOut(duration: 1.0)) { overviewPosition.scrollTo(edge: .bottom) }
            try await Task.sleep(for: .seconds(1.3))
        } catch {
            return   // the tour moved on or the page closed
        }
        withAnimation(.easeInOut(duration: 0.3)) { tutorial.isShowingPage = false }
    }

    private func questionField(_ hint: String, answer: Binding<String>, title: String) -> some View {
        TextField(hint, text: answer, axis: .vertical)
            .lineLimit(2...5).font(.system(.body, design: .rounded))
            .textFieldStyle(.roundedBorder).accessibilityLabel(title)
    }

    /// On the tour's typing and terrain steps, Next waits until there's an answer.
    private func syncTutorialNext() {
        let hasText = { (text: String) in !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        switch tutorial.step {
        case .question1?: tutorial.nextEnabled = hasText(entry.plantTypeAnswer)
        case .question2?: tutorial.nextEnabled = hasText(entry.plantSizeAnswer)
        case .terrain?:   tutorial.nextEnabled = entry.terrainGuess != nil
        default:          break
        }
    }

    private func saveAnswers() {
        do { try context.save() }
        catch { saveFailed = true }
    }
}
