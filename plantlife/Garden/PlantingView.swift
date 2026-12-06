import SwiftUI
import SwiftData

struct PlantingView: View {
    let entry: JournalEntry
    let bed: GardenPlot
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \GardenPlant.datePlanted) private var allPlants: [GardenPlant]
    @State private var chosenPosition: CGPoint?
    @State private var placementSize = GardenLayout.referenceSize
    /// Set as this screen starts sliding away, so its copy of the tour's dimming doesn't slide down with it.
    @State private var closing = false

    var body: some View {
        // A plant visiting the classroom garden frees its spot until it comes home.
        let plants = allPlants.filter { $0.plot == bed && !$0.isInClassroom }
        ZStack {
            Theme.background.ignoresSafeArea()
            if let position = chosenPosition {
                PlantingActivity(entry: entry, bed: bed,
                                 slot: (0..<GardenPlot.plotCount).first { slot in !plants.contains { $0.slot == slot } } ?? 0,
                                 position: position,
                                 placementSize: placementSize,
                                 onBack: { chosenPosition = nil },
                                 onClose: close)
            } else {
                FreePlantPicker(entry: entry, bed: bed, plants: plants,
                                onPick: { position, size in
                                    placementSize = size
                                    chosenPosition = position
                                    TutorialController.shared.done(.plantHere)
                                }, onClose: close)
            }
        }
        // This screen covers the app, so it carries its own copy of the tour's spotlight.
        // (The app's copy underneath steps aside while this screen is up: see `TutorialController.coverIsUp`.)
        .overlay {
            if !closing { TutorialOverlay(inCover: true) }
        }
        .onAppear { TutorialController.shared.coverIsUp = true }
        .onDisappear { TutorialController.shared.coverIsUp = false }
        // The garden was full and the tour moved on: close this screen.
        .onChange(of: TutorialController.shared.step) { old, new in
            if old == .bedFull, new != nil { close() }
        }
    }

    private func close() {
        closing = true
        // The tour's next note shows right away, in the app's own copy of the tour, while this
        // screen slides off (rather than after it's gone). Only does anything on the All done step.
        TutorialController.shared.coverIsUp = false
        TutorialController.shared.done(.allDone)
        dismiss()
    }
}

/// The same full-screen scene as the garden, with a continuous placement map.
private struct FreePlantPicker: View {
    let entry: JournalEntry
    let bed: GardenPlot
    let plants: [GardenPlant]
    let onPick: (CGPoint, CGSize) -> Void
    let onClose: () -> Void
    @State private var candidate: CGPoint?
    @State private var feedback = "Touch anywhere on the green ground."
    @State private var viewportSize = GardenLayout.referenceSize
    private var full: Bool { plants.count >= GardenPlot.plotCount }
    private var occupied: [CGPoint] { GardenLayout.positions(plants, size: viewportSize) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onClose) { Label("Close", systemImage: "xmark") }
                Spacer()
                Text(bed.title).font(.headline)
            }
            .padding(14)
            GeometryReader { geometry in
                let crop = GardenLayout.topControlsHeight
                let landscape = CGSize(width: geometry.size.width, height: geometry.size.height + crop)
                ZStack {
                    GardenGround(bed: bed, plants: plants, placement: true)
                        .frame(width: landscape.width, height: landscape.height)
                        .offset(y: -crop)
                        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let point = CGPoint(x: value.location.x / landscape.width,
                                                    y: (value.location.y + crop) / landscape.height)
                                candidate = point
                                feedback = allowed(point) ? "This spot has room to grow!" : "Choose green ground, away from plants and scenery."
                            }
                            .onEnded { _ in
                                // The tour moves on once the finger lifts on a good spot.
                                if let candidate, allowed(candidate) { TutorialController.shared.done(.pickSpot) }
                            })
                    if let point = candidate {
                        let valid = allowed(point)
                        Circle().stroke(valid ? .green : .red, lineWidth: 4)
                            .background((valid ? Color.green : Color.red).opacity(0.15), in: Circle())
                            .overlay(Image(systemName: valid ? "checkmark" : "xmark").font(.title2.bold()).foregroundStyle(valid ? .green : .red))
                            .frame(width: 52, height: 52)
                            .position(x: point.x * landscape.width, y: point.y * landscape.height - crop)
                            .allowsHitTesting(false)
                    }
                }
                .clipped()
                .onGeometryChange(for: CGSize.self) {
                    CGSize(width: $0.size.width, height: $0.size.height + GardenLayout.topControlsHeight)
                } action: { viewportSize = $0 }
            }
            .tutorialAnchor(.plantingGround)
            VStack(spacing: 8) {
                Text(full ? "This garden has nine plants!" : "Where will your plant grow?")
                    .font(.title3.bold())
                Text(full ? "Make room before planting another." : feedback)
                    .font(.subheadline).multilineTextAlignment(.center)
                HStack {
                    Label("Plant here", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Label("Leave clear", systemImage: "xmark.circle.fill").foregroundStyle(.red)
                }
                .font(.caption.bold())
                HStack(spacing: 18) {
                    if !full {
                        Button("Find an open spot") {
                            candidate = suggestedPoint
                            feedback = candidate == nil ? "Try another place on the green ground." : "This spot has room to grow!"
                        }
                    }
                    Button("Plant here") {
                        if let candidate, allowed(candidate) { onPick(candidate, viewportSize) }
                    }
                    .buttonStyle(.borderedProminent).tint(.green)
                    .disabled(candidate.map { !allowed($0) } ?? true)
                    .tutorialAnchor(.plantHereButton)
                }
            }
            .padding(12)
        }
        .background(Theme.background)
        .onAppear {
            let tutorial = TutorialController.shared
            // Opened from a step that isn't about planting yet: catch the tour up, so the
            // spotlight isn't left over the journal page's buttons.
            if let step = tutorial.step, step.rawValue < TutorialStep.pickSpot.rawValue {
                tutorial.go(to: .pickSpot)
            }
            // No room to practice planting: the tour explains and moves on.
            if full { tutorial.done(.pickSpot, next: .bedFull) }
        }
    }

    private func allowed(_ point: CGPoint) -> Bool {
        !full && GardenLayout.isAllowed(point, bed: bed, occupied: occupied, size: viewportSize)
    }

    private var suggestedPoint: CGPoint? {
        if let point = GardenLayout.fallbackPoints.first(where: allowed) { return point }
        for row in 0..<18 {
            for column in 0..<22 {
                let point = CGPoint(x: 0.04 + Double(column) * 0.043, y: 0.04 + Double(row) * 0.054)
                if allowed(point) { return point }
            }
        }
        return nil
    }
}

// MARK: - Steps 1 to 4: dig, seed, cover, water

private struct PlantingActivity: View {
    let entry: JournalEntry
    let bed: GardenPlot
    let slot: Int
    let position: CGPoint
    let placementSize: CGSize
    let onBack: () -> Void
    let onClose: () -> Void

    @Environment(\.modelContext) private var context

    enum Step: Int, CaseIterable {
        case dig, seed, cover, water, done
    }

    @State private var step: Step = .dig
    @State private var dig = 0.0        // 0 = flat soil, 1 = deep hole
    @State private var seedPlaced = false
    @State private var cover = 0.0      // 0 = hole open, 1 = filled back in
    @State private var water = 0.0      // 0 = dry, 1 = watered

    // Dragging a tool
    @State private var fingerPoint: CGPoint?    // nil = tool resting on the soil
    @State private var lastPoint: CGPoint?
    @State private var waitForLift = false      // a step just finished; ignore the finger until it lifts
    @State private var soilFrame: CGRect = .zero

    @State private var hint: String?
    @State private var tickCount = 0
    @State private var ticks = 0
    @State private var cheers = 0

    /// How far (in points) the finger has to rub over the soil to finish digging or covering.
    private let digDistance: CGFloat = 900
    private let coverDistance: CGFloat = 700
    /// Watering fills in about 2 seconds of holding.
    private let waterPerTick = 0.025

    private var species: PlantSpecies {
        guard let info = entry.info else { return .other }
        return PlantSpecies.match(info)
    }
    private var flowerColor: FlowerColor? { entry.info?.flowerColor.flatMap(FlowerColor.init(rawValue:)) }

    private var isPouring: Bool {
        guard step == .water, let point = fingerPoint else { return false }
        return workArea.contains(point)
    }

    var body: some View {
        VStack(spacing: 14) {
            topBar
            StepTracker(current: step.rawValue)
            instruction
            soil
                .tutorialAnchor(.plantingSoil)
            if let hint { HintCard(text: hint) }
            if step == .done { doneButton }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(.named("planting"))
        .overlay { toolCursor }
        .sensoryFeedback(.impact(weight: .light), trigger: ticks)
        .sensoryFeedback(.success, trigger: cheers)
        // Each planting step the kid finishes moves the tour's note along with it.
        .onChange(of: step) { _, newStep in
            let tutorial = TutorialController.shared
            switch newStep {
            case .seed:  tutorial.done(.dig)
            case .cover: tutorial.done(.seed)
            case .water: tutorial.done(.cover)
            case .done:  tutorial.done(.water)
            case .dig:   break
            }
        }
        // Fills the water bar while the can is held over the soil, even if the finger stops moving.
        .task(id: isPouring) {
            guard isPouring else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                water = min(1, water + waterPerTick)
                if water >= 1 {
                    finishPlanting()
                    return
                }
            }
        }
        .task(id: hint) {
            guard hint != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            withAnimation { hint = nil }
        }
    }

    // MARK: Top

    private var topBar: some View {
        HStack {
            if step != .done {
                RoundIconButton(systemImage: "chevron.left", label: "Pick a different plot", action: onBack)
            }
            Spacer()
            Label(bed.title, systemImage: bed.symbol)
                .font(.headline)
                .foregroundStyle(.secondary)
        }
        .frame(height: 44)
    }

    private var instruction: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title2.bold())
            Text(why)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(nil, value: step)
    }

    private var title: String {
        switch step {
        case .dig:   "Dig a hole"
        case .seed:  "Drop in the seed"
        case .cover: "Cover it up"
        case .water: "Give it a drink"
        case .done:  "You planted your \(entry.name)!"
        }
    }

    private var why: String {
        switch step {
        case .dig:   "Seeds need a cozy spot under the soil to start growing."
        case .seed:  "Put it right in the middle of the hole."
        case .cover: "Soil keeps the seed warm, damp, and safe from hungry birds."
        case .water: "Water wakes the seed up so it can sprout."
        case .done:  "It's a seedling now."
        }
    }

    // MARK: The soil

    private var soil: some View {
        SoilPatch(bed: bed, dig: dig, seedPlaced: seedPlaced, cover: cover, water: water)
            .frame(minHeight: 280, maxHeight: .infinity)
            .overlay {
                if step == .done {
                    // The sprite's ground line sits on the little mound in the middle.
                    PlantSprite(species: species, stage: .sprout, flowerColor: flowerColor, size: 130)
                        .offset(y: -40)
                        .transition(.scale(scale: 0.1, anchor: .bottom).combined(with: .opacity))
                }
            }
            // Each step's tool and bar rest right on the ground instead of in a card below.
            .overlay(alignment: .bottom) {
                if step != .done {
                    soilToolRow
                        .padding(16)
                        .tutorialAnchor(.plantingTray)
                }
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named("planting"))
            } action: { frame in
                soilFrame = frame
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityHint(step == .done ? "" : why)
            .accessibilityAction(named: accessibilityVerb) { finishStepForVoiceOver() }
    }

    // MARK: The tool tray

    /// How much of the bottom of the soil the resting tool and bar take up. The tool only works above it,
    /// so a step doesn't start the moment you pick the tool up.
    private let toolRowHeight: CGFloat = 96

    /// The part of the soil where the tool actually digs, covers, or waters.
    private var workArea: CGRect {
        var area = soilFrame
        area.size.height = max(0, area.height - toolRowHeight)
        return area
    }

    /// The step's tool and its bar, sitting on the dirt at the bottom of the patch. The seed step has no bar.
    private var soilToolRow: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(.white.opacity(0.22))
                if fingerPoint == nil {
                    toolArt.frame(width: 44, height: 44)
                } else {
                    Circle().strokeBorder(.white.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
            }
            .frame(width: 64, height: 64)
            .contentShape(Circle())
            .gesture(toolDrag)

            if let progress = stepProgress {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.black.opacity(0.25))
                        Capsule().fill(Theme.leaf)
                            .frame(width: proxy.size.width * progress)
                    }
                }
                .frame(height: 12)
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(height: 64)
        .accessibilityHidden(true)
    }

    /// Once the seed is planted, the All done button sits below the soil.
    private var doneButton: some View {
        Button(action: onClose) {
            Label("All done!", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.leaf)
        .tutorialAnchor(.allDoneButton)
    }

    @ViewBuilder private var toolArt: some View {
        switch step {
        case .dig, .cover: Trowel()
        case .seed:        SeedArt()
        case .water:       WateringCan()
        case .done:        EmptyView()
        }
    }

    private var stepProgress: Double? {
        switch step {
        case .dig:   dig
        case .cover: cover
        case .water: water
        default:     nil
        }
    }

    /// The tool follows your finger.
    @ViewBuilder private var toolCursor: some View {
        if let point = fingerPoint {
            ZStack {
                switch step {
                case .dig, .cover:
                    Trowel()
                        .frame(width: 70, height: 70)
                        .position(x: point.x + 23, y: point.y - 33)   // blade tip just above the finger
                case .seed:
                    SeedArt()
                        .frame(width: 36, height: 36)
                        .position(seedPoint(for: point))
                case .water:
                    if isPouring {
                        WaterDrops()
                            .frame(width: 30, height: 46)
                            .position(x: point.x, y: point.y - 24)
                    }
                    WateringCan()
                        .frame(width: 76, height: 76)
                        .rotationEffect(.degrees(isPouring ? -28 : -8))
                        .position(x: point.x + 34, y: point.y - 62)
                        .animation(.easeInOut(duration: 0.2), value: isPouring)
                case .done:
                    EmptyView()
                }
            }
            .shadow(color: .black.opacity(0.25), radius: 6, y: 4)
            .allowsHitTesting(false)
        }
    }

    /// The seed floats a little above the finger so you can see it.
    private func seedPoint(for finger: CGPoint) -> CGPoint {
        CGPoint(x: finger.x, y: finger.y - 40)
    }

    // MARK: Dragging

    private var toolDrag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("planting"))
            .onChanged { value in
                guard !waitForLift, step != .done else { return }
                let point = value.location
                defer { lastPoint = point }
                fingerPoint = point
                guard let last = lastPoint, workArea.contains(point) else { return }
                let moved = hypot(point.x - last.x, point.y - last.y)

                switch step {
                case .dig:
                    dig = min(1, dig + Double(moved / digDistance))
                    tick(dig)
                    if dig >= 1 { advance(to: .seed) }
                case .cover:
                    cover = min(1, cover + Double(moved / coverDistance))
                    tick(cover)
                    if cover >= 1 { advance(to: .water) }
                default:
                    break
                }
            }
            .onEnded { value in
                if !waitForLift && step == .seed {
                    dropSeed(at: seedPoint(for: value.location))
                }
                waitForLift = false
                lastPoint = nil
                withAnimation(.spring(duration: 0.3)) { fingerPoint = nil }
            }
    }

    /// A little tap you can feel every eighth of the way.
    private func tick(_ progress: Double) {
        let reached = Int(progress * 8)
        if reached > tickCount {
            tickCount = reached
            ticks += 1
        }
    }

    private func dropSeed(at point: CGPoint) {
        // The hole is drawn a little below the middle of the soil (see SoilPatch).
        let holeY = soilFrame.minY + soilFrame.height * 0.55
        let hole = CGRect(x: soilFrame.midX - 80, y: holeY - 60, width: 160, height: 120)
        if hole.contains(point) {
            withAnimation(.spring(duration: 0.4)) { seedPlaced = true }
            advance(to: .cover)
        } else {
            withAnimation { hint = "Almost! Drop the seed right into the hole." }
        }
    }

    private func advance(to next: Step) {
        tickCount = 0
        cheers += 1
        waitForLift = fingerPoint != nil
        withAnimation(.spring(duration: 0.4)) {
            fingerPoint = nil
            step = next
        }
    }

    private func finishPlanting() {
        guard step == .water else { return }
        guard PlantRecorder.plant(entry, in: bed, slot: slot, position: position, placementSize: placementSize, context: context) else {
            hint = "That spot isn't available. Let's choose another one."
            onBack()
            return
        }
        advance(to: .done)
    }

    // MARK: VoiceOver

    private var accessibilityVerb: String {
        switch step {
        case .dig:   "Dig"
        case .seed:  "Drop in seed"
        case .cover: "Cover with soil"
        case .water: "Water"
        case .done:  "Done"
        }
    }

    private func finishStepForVoiceOver() {
        switch step {
        case .dig:   dig = 1; advance(to: .seed)
        case .seed:  seedPlaced = true; advance(to: .cover)
        case .cover: cover = 1; advance(to: .water)
        case .water: water = 1; finishPlanting()
        case .done:  onClose()
        }
    }
}

// MARK: - Pieces

/// "1 Dig · 2 Seed · 3 Cover · 4 Water", with checkmarks for finished steps.
private struct StepTracker: View {
    let current: Int
    private let names = ["Dig", "Seed", "Cover", "Water"]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(names.indices, id: \.self) { index in
                let finished = index < current
                let active = index == current
                HStack(spacing: 5) {
                    ZStack {
                        Circle().fill(finished || active ? Theme.leaf : Color.secondary.opacity(0.25))
                        if finished {
                            Image(systemName: "checkmark").font(.caption2.bold())
                        } else {
                            Text("\(index + 1)").font(.caption2.bold())
                        }
                    }
                    .foregroundStyle(finished || active ? Color.white : Color.secondary)
                    .frame(width: 22, height: 22)
                    Text(names[index])
                        .font(.caption.weight(active ? .bold : .regular))
                        .foregroundStyle(active ? .primary : .secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(Theme.card.opacity(0.8), in: Capsule())
        .animation(.easeInOut(duration: 0.3), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(current < names.count ? "Step \(current + 1) of 4: \(names[current])" : "All 4 steps done")
    }
}

private struct HintCard: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "info.circle.fill")
            .font(.headline)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
            .shadow(color: .black.opacity(0.07), radius: 8, y: 3)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

private struct RoundIconButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(Theme.card, in: Circle())
                .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
        }
        .accessibilityLabel(label)
    }
}

extension View {
    /// Soil and the wooden frame around a bed's 3 x 3 plots (matches BedView).
    func bedFrame(_ bed: GardenPlot) -> some View {
        self
            .padding(12)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 18).fill(bed.wetSoil).brightness(-0.12)
                    if bed == .shady {
                        RoundedRectangle(cornerRadius: 18)
                            .fill(LinearGradient(colors: [.black.opacity(0.25), .clear],
                                                 startPoint: .topTrailing, endPoint: .bottomLeading))
                    }
                }
            }
            .padding(8)
            .background(Color(red: 0.55, green: 0.37, blue: 0.22), in: RoundedRectangle(cornerRadius: 26))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
    }
}

// MARK: - Drawing: the close-up of one plot

/// One plot up close. The hole, dirt pile, seed and mound are all drawn from the progress values.
private struct SoilPatch: View {
    let bed: GardenPlot
    let dig: Double
    let seedPlaced: Bool
    let cover: Double
    let water: Double

    /// Little stones, as fractions of the patch size, so they stay put at any screen size.
    private static let pebbles: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [
        (0.08, 0.15, 9), (0.22, 0.80, 7), (0.35, 0.12, 6), (0.62, 0.88, 8), (0.80, 0.20, 10),
        (0.90, 0.72, 6), (0.15, 0.48, 5), (0.70, 0.40, 5), (0.48, 0.92, 6), (0.95, 0.45, 7),
    ]

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let patch = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 26)
            let center = CGPoint(x: w / 2, y: h * 0.55)
            let dirt = bed.dugSoil   // fresh dug-up dirt, a bit darker than the bed

            // Soil
            context.fill(patch, with: .color(bed.drySoil))
            if bed == .shady {
                context.fill(patch, with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.25), .clear]),
                    startPoint: CGPoint(x: w, y: 0), endPoint: CGPoint(x: 0, y: h)))
            }
            for pebble in Self.pebbles {
                let rect = CGRect(x: pebble.x * w, y: pebble.y * h, width: pebble.size, height: pebble.size * 0.7)
                context.fill(Path(ellipseIn: rect), with: .color(.black.opacity(0.12)))
            }

            // Wet patch spreading out from the middle
            if water > 0 {
                let radius = 40 + 90 * water
                context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius * 0.5,
                                                    width: radius * 2, height: radius)),
                             with: .radialGradient(Gradient(colors: [.black.opacity(0.35 * water), .clear]),
                                                   center: center, startRadius: 0, endRadius: radius))
            }

            // The hole: grows while digging, fills back in while covering
            let open = dig * (1 - cover)
            let holeWidth = w * (0.16 + 0.22 * dig)
            let holeHeight = 16 + 34 * dig
            let hole = CGRect(x: center.x - holeWidth / 2, y: center.y - holeHeight / 2,
                              width: holeWidth, height: holeHeight)
            if open > 0.01 {
                context.fill(Path(ellipseIn: hole), with: .color(.black.opacity(0.55 * open)))
                context.fill(Path(ellipseIn: hole.insetBy(dx: holeWidth * 0.18, dy: holeHeight * 0.22)
                                    .offsetBy(dx: 0, dy: holeHeight * 0.08)),
                             with: .color(.black.opacity(0.35 * open)))
            }

            // The seed, sitting in the hole until the dirt covers it
            if seedPlaced && cover < 0.7 {
                var seedContext = context
                seedContext.opacity = 1 - cover / 0.7
                SeedArt.draw(in: seedContext, at: CGPoint(x: center.x, y: center.y + 2), size: 26)
            }

            // A little mound once it's covered
            if cover > 0 && seedPlaced {
                let moundWidth = holeWidth * (0.6 + 0.3 * cover)
                let mound = CGRect(x: center.x - moundWidth / 2, y: center.y - 10 * cover,
                                   width: moundWidth, height: 22 * cover)
                context.fill(Path(ellipseIn: mound), with: .color(dirt.opacity(0.85)))
            }

            // The pile of dug-up dirt beside the hole
            let pile = dig * (1 - cover)
            if pile > 0.01 {
                let base = CGPoint(x: center.x + w * 0.30, y: center.y + 16)
                let pileWidth = w * (0.10 + 0.18 * pile)
                let pileHeight = 10 + 44 * pile
                context.fill(Path { p in
                    p.move(to: CGPoint(x: base.x - pileWidth / 2, y: base.y))
                    p.addQuadCurve(to: CGPoint(x: base.x + pileWidth / 2, y: base.y),
                                   control: CGPoint(x: base.x, y: base.y - pileHeight * 2))
                    p.closeSubpath()
                }, with: .color(dirt))
                for (dx, dy) in [(-0.6, 4.0), (0.55, 6.0), (-0.2, 9.0), (0.3, 2.0)] {
                    context.fill(Path(ellipseIn: CGRect(x: base.x + pileWidth * dx, y: base.y + dy, width: 5, height: 4)),
                                 with: .color(dirt))
                }
            }

            context.stroke(Path(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1), cornerRadius: 26),
                           with: .color(.black.opacity(0.15)), lineWidth: 2)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
    }
}

// MARK: - Drawing: tools

/// A garden trowel with the blade tip pointing down and to the left.
private struct Trowel: View {
    var body: some View {
        Canvas { context, canvasSize in
            // Drawn in a 48 x 48 box, standing up, then tipped over 45°.
            context.scaleBy(x: canvasSize.width / 48, y: canvasSize.height / 48)
            context.translateBy(x: 24, y: 24)
            context.rotate(by: .degrees(45))

            let blade = Path { p in
                p.move(to: CGPoint(x: 0, y: 22))
                p.addQuadCurve(to: CGPoint(x: -8, y: 2), control: CGPoint(x: -10, y: 15))
                p.addLine(to: CGPoint(x: 8, y: 2))
                p.addQuadCurve(to: CGPoint(x: 0, y: 22), control: CGPoint(x: 10, y: 15))
                p.closeSubpath()
            }
            context.fill(blade, with: .linearGradient(
                Gradient(colors: [Color(white: 0.88), Color(white: 0.62)]),
                startPoint: CGPoint(x: -8, y: 0), endPoint: CGPoint(x: 8, y: 0)))
            context.stroke(blade, with: .color(Color(white: 0.40)), lineWidth: 1.2)
            context.stroke(Path { p in
                p.move(to: CGPoint(x: 0, y: 4)); p.addLine(to: CGPoint(x: 0, y: 17))
            }, with: .color(Color(white: 0.5)), lineWidth: 1)

            context.fill(Path(CGRect(x: -1.5, y: -4, width: 3, height: 7)), with: .color(Color(white: 0.45)))

            let handle = Path(roundedRect: CGRect(x: -4.5, y: -22, width: 9, height: 19), cornerRadius: 4.5)
            context.fill(handle, with: .color(Color(red: 0.62, green: 0.40, blue: 0.20)))
            context.stroke(handle, with: .color(Color(red: 0.40, green: 0.25, blue: 0.12)), lineWidth: 1.2)
        }
        .accessibilityHidden(true)
    }
}

/// A seed: a brown teardrop with a light stripe.
private struct SeedArt: View {
    var body: some View {
        Canvas { context, canvasSize in
            Self.draw(in: context, at: CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2),
                      size: min(canvasSize.width, canvasSize.height) * 0.8)
        }
        .accessibilityHidden(true)
    }

    static func draw(in context: GraphicsContext, at center: CGPoint, size: CGFloat) {
        var seed = context
        seed.translateBy(x: center.x, y: center.y)
        seed.rotate(by: .degrees(-25))
        let w = size * 0.55, h = size
        let shape = Path { p in
            p.move(to: CGPoint(x: 0, y: -h / 2))
            p.addCurve(to: CGPoint(x: 0, y: h / 2), control1: CGPoint(x: w * 0.9, y: -h * 0.2), control2: CGPoint(x: w * 0.7, y: h / 2))
            p.addCurve(to: CGPoint(x: 0, y: -h / 2), control1: CGPoint(x: -w * 0.7, y: h / 2), control2: CGPoint(x: -w * 0.9, y: -h * 0.2))
            p.closeSubpath()
        }
        seed.fill(shape, with: .color(Color(red: 0.42, green: 0.26, blue: 0.12)))
        seed.stroke(Path { p in
            p.move(to: CGPoint(x: 0, y: -h * 0.36))
            p.addQuadCurve(to: CGPoint(x: 0, y: h * 0.38), control: CGPoint(x: w * 0.18, y: 0))
        }, with: .color(Color(red: 0.86, green: 0.74, blue: 0.52)), lineWidth: max(1, size * 0.07))
    }
}

#Preview {
    let container = try! ModelContainer(
        for: JournalEntry.self, GardenPlant.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    let entry = JournalEntry(name: "Marigold", photoData: nil, infoData: Data())
    container.mainContext.insert(entry)
    container.mainContext.insert(GardenPlant(name: "Sunflower", species: .sunflower, plot: .sunny, slot: 0))
    container.mainContext.insert(GardenPlant(name: "Basil", species: .basil, plot: .sunny, slot: 4))
    return PlantingView(entry: entry, bed: .sunny).modelContainer(container)
}
