import SwiftUI
import SwiftData
import AVFAudio
import Combine

struct GardenView: View {
    @StateObject private var ambience = GardenAmbience()
    @Environment(\.scenePhase) private var scenePhase
    @State private var audioInterrupted = false
    @Binding var selectedTab: Int
    @Environment(\.modelContext) private var context
    @Query(sort: \GardenPlant.datePlanted) private var allPlants: [GardenPlant]
    /// Plants growing at home. A plant visiting the classroom garden isn't drawn here until it comes back.
    private var plants: [GardenPlant] { allPlants.filter { !$0.isInClassroom } }
    /// The plant this kid brought to the classroom garden, if any.
    private var visitingClass: GardenPlant? { allPlants.first(where: \.isInClassroom) }
    @State private var selectedPlant: GardenPlant?
    /// Controlled by the app so returning from planting opens the right garden.
    @Binding var currentArea: Int?
    @State private var refresh = Date.now
    static let areas: [GardenPlot] = [.desert, .sunny, .shady]
    private var areas: [GardenPlot] { Self.areas }
    private let ink = Color(red: 0.23, green: 0.23, blue: 0.18)
    private let cream = Color(red: 1, green: 0.98, blue: 0.91)
    private let initialArea: Int

    // Bugs tray
    @State private var showingBugs = false
    @State private var draggedBug: BugKind?
    /// Where the finger is while dragging a bug from the tray.
    @State private var bugPoint: CGPoint?
    @State private var bugTarget: PersistentIdentifier?
    /// Bees, butterflies and ladybugs flying in to land on a plant.
    @State private var visitors: [BugVisitor] = []
    @State private var message: String?
    @State private var celebrations = 0
    /// The "visiting the class garden" note shows for a few seconds in the plant's own garden.
    @State private var showingVisitNote = false
    /// The book button's little menu: My journal, Classroom, Replay tour.
    @State private var showingBookMenu = false
    private var tutorial: TutorialController { .shared }

    // Hanging sign sway
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Bumped each time the garden changes, to swing the sign.
    @State private var signSwings = 0
    /// -1 when moving to the next garden (the sign lags, its bottom swinging right), 1 for the previous one.
    @State private var signSwingDirection: Double = 1
    /// The last garden the sign named, so we know which way we moved (the scroll position can pass through nil).
    @State private var signArea: Int

    init(selectedTab: Binding<Int>, currentArea: Binding<Int?>) {
        self._selectedTab = selectedTab
        self._currentArea = currentArea
        self.initialArea = min(2, max(0, currentArea.wrappedValue ?? 1))
        self._signArea = State(initialValue: initialArea)
    }

    private var areaIndex: Int { min(2, max(0, currentArea ?? 1)) }

    private func plants(in area: GardenPlot) -> [GardenPlant] {
        plants.filter { $0.plot == area }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(Array(areas.enumerated()), id: \.offset) { index, area in
                            GardenGround(bed: area, plants: plants(in: area),
                                         active: selectedTab == 0 && currentArea == index,
                                         now: refresh,
                                         select: { plant in
                                             selectedPlant = plant
                                             tutorial.done(.tapPlant)
                                         },
                                         invite: { plant, kind in invite(kind, to: plant) },
                                         sceneryOverflow: geometry.safeAreaInsets.bottom)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .id(index)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()   // lets the scenery run under the bottom safe area
                .scrollTargetBehavior(.paging)
                .defaultScrollAnchor(UnitPoint(x: CGFloat(initialArea) / 2, y: 0.5))
                .scrollPosition(id: $currentArea, anchor: .center)
                .scrollDisabled(bugPoint != nil || tutorial.isActive)

                visitorLayer(size: geometry.size)
                tutorialPlantMarker(size: geometry.size)

                // Tapping anywhere else closes the book menu.
                if showingBookMenu {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture { withAnimation(.spring(duration: 0.25)) { showingBookMenu = false } }
                        .accessibilityHidden(true)
                }

                VStack {
                    topBar
                        .zIndex(1)
                    Spacer()
                    if allPlants.isEmpty {
                        Button { selectedTab = 1 } label: {
                            Label("Find your first plant", systemImage: "camera")
                                .font(.headline).padding(12).background(cream, in: Capsule())
                        }
                    }
                    if let visiting = visitingClass, showingVisitNote, !showingBugs,
                       visiting.plot == areas[areaIndex] {
                        Button { selectedTab = 4 } label: {
                            Label("\(visiting.displayName) is visiting the class garden", systemImage: "person.3.fill")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(cream, in: Capsule())
                        }
                        .accessibilityHint("Opens Classroom")
                        .transition(.opacity)
                    }
                    if let message { messageCard(message) }
                    if showingBugs {
                        bugTray(size: geometry.size)
                            .tutorialAnchor(.bugTray)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    pageControls
                }
                .padding(16)
                .foregroundStyle(ink)

                bugCursor(size: geometry.size)
            }
            .coordinateSpace(.named("garden"))
            .background((currentArea == 0 ? Color(red: 0.92, green: 0.83, blue: 0.67) :
                         currentArea == 2 ? Color(red: 0.73, green: 0.82, blue: 0.75) :
                         Color(red: 0.83, green: 0.90, blue: 0.75)).ignoresSafeArea())
        }
        .onAppear { updateAmbience() }
        .onDisappear {
            ambience.pause()
            BugSounds.shared.cancelIntroduction()
        }
        .onChange(of: selectedTab) { updateAmbience() }
        .onChange(of: currentArea) { _, area in
            // Scroll position can briefly be nil between pages; keep the current track then.
            if area != nil { updateAmbience() }
        }
        .onChange(of: scenePhase) {
            updateAmbience()
            if scenePhase != .active { BugSounds.shared.stopAll() }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: AVAudioSession.didBecomeInactiveNotification,
            object: AVAudioSession.sharedInstance()
        ).receive(on: RunLoop.main)) { _ in
            BugSounds.shared.stopAll()
            audioInterrupted = true
            ambience.pause()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: AVAudioSession.resumptionRecommendationNotification,
            object: AVAudioSession.sharedInstance()
        ).receive(on: RunLoop.main)) { notification in
            guard let context = notification.userInfo?[AVAudioSession.resumptionContextKey]
                    as? AVAudioSession.ResumptionContext else { return }
            audioInterrupted = context.recommendation != .shouldResume
            // Only resume if the garden is visible and the app is active.
            updateAmbience()
        }
        // Plants get thirsty, and caterpillars come and chew, on their own.
        .task(id: selectedTab) {
            guard selectedTab == 0 else { return }
            while !Task.isCancelled {
                BugRules.update(allPlants)
                refresh = .now
                do { try await Task.sleep(for: .seconds(5)) } catch { break }
            }
        }
        // Now and then a bee, butterfly or ladybug flies in by itself.
        .task(id: selectedTab) {
            guard selectedTab == 0 else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(BugRules.visitorCheckSeconds)) } catch { break }
                maybeSendVisitor()
            }
        }
        // Show the class garden note when you open the garden the visiting plant came from,
        // then fade it out after 3 seconds.
        .task(id: "\(selectedTab)-\(areaIndex)-\(visitingClass?.displayName ?? "")") {
            guard selectedTab == 0, let visiting = visitingClass, visiting.plot == areas[areaIndex] else {
                showingVisitNote = false
                return
            }
            withAnimation(.easeIn(duration: 0.3)) { showingVisitNote = true }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.8)) { showingVisitNote = false }
        }
        .task(id: message) {
            guard message != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            withAnimation { message = nil }
        }
        .sensoryFeedback(.success, trigger: celebrations)
        // Swiping, the page controls and returning from planting all move `currentArea`:
        // swing the sign the way it would lag behind the moving scenery.
        .onChange(of: currentArea) { _, area in
            guard let area, area != signArea else { return }
            signSwingDirection = area > signArea ? -1 : 1
            signArea = area
            if !reduceMotion { signSwings += 1 }
        }
        .onChange(of: selectedTab) { showingBookMenu = false }
        // The tour moves from the bugs to the classroom: put the tray away.
        .onChange(of: tutorial.step) { _, step in
            switch step {
            case .bugButton?:
                // Show the garden the kid's newest plant is in, so the ladybug practice has a plant to use.
                let living = plants.filter { !$0.isDead }
                if !living.contains(where: { $0.plot == areas[areaIndex] }),
                   let newest = living.max(by: { $0.datePlanted < $1.datePlanted }),
                   let index = areas.firstIndex(of: newest.plot) {
                    withAnimation { currentArea = index }
                }
            case .dragLadybug?:
                // No plant to practice on: skip ahead to the classroom.
                if tutorialPlant == nil { tutorial.go(to: .classBook) }
            case .tapPlant?:
                withAnimation(.spring(duration: 0.35)) { showingBugs = false }
            case .classBook?:
                selectedPlant = nil
                if showingBugs {
                    withAnimation(.spring(duration: 0.35)) { showingBugs = false }
                }
            default:
                break
            }
        }
        // Closed the tray during the bug steps? Point at the ladybug button again.
        .onChange(of: showingBugs) { _, showing in
            if showing, selectedTab == 0, scenePhase == .active {
                BugSounds.shared.introduceTray()
            } else {
                BugSounds.shared.cancelIntroduction()
            }
            if !showing, tutorial.isShowing(.bugTray, .dragLadybug) { tutorial.go(to: .bugButton) }
        }
        .onChange(of: selectedTab) {
            if selectedTab != 0 { BugSounds.shared.cancelIntroduction() }
        }
        .fullScreenCover(item: $selectedPlant) { plant in
            // Swipe left and right through the other plants in the same bed, oldest first.
            GardenPlantPager(plants: plants(in: plant.plot), start: plant) { removed in
                selectedPlant = nil
                context.delete(removed)
                try? context.save()
            }
            // This screen covers the app, so it carries its own copy of the tour for the ladybug steps.
            // (The app's copy underneath steps aside while it's up: see `TutorialController.coverIsUp`.)
            .overlay {
                if tutorial.isShowing(.removeLadybug, .ladybugGone) { TutorialOverlay(inCover: true) }
            }
            .onAppear { tutorial.coverIsUp = true }
            .onDisappear { tutorial.coverIsUp = false }
        }
    }

    private func updateAmbience() {
        guard selectedTab == 0, scenePhase == .active, !audioInterrupted else {
            ambience.pause()
            return
        }
        ambience.play(areas[min(2, max(0, currentArea ?? initialArea))])
    }

    // MARK: Top and bottom controls

    private var topBar: some View {
        HStack(spacing: 10) {
            let area = areas[areaIndex]
            HangingGardenSign(title: area == .desert ? "Dry Dessert" : area == .sunny ? "Sunny Garden" : "Shady Corner",
                              swings: signSwings, swingDirection: signSwingDirection)
                .frame(maxWidth: 300)
                .layoutPriority(1)
            Spacer(minLength: 4)
            Button {
                withAnimation(.spring(duration: 0.35)) { showingBugs.toggle() }
                if showingBugs { tutorial.done(.bugButton) }
            } label: {
                Image(systemName: "ladybug.fill").font(.title2)
                    .foregroundStyle(showingBugs ? Color.white : Color.black)
                    .frame(width: 48, height: 48)
                    .background(showingBugs ? Color.black : cream, in: Circle())
            }
            .accessibilityLabel(showingBugs ? "Hide bugs" : "Bugs")
            .tutorialAnchor(.bugButton)
            Button {
                selectedTab = 1
                tutorial.done(.camera)
            } label: {
                Image(systemName: "camera.fill").font(.title2)
                    .frame(width: 48, height: 48).background(cream, in: Circle())
            }
            .accessibilityLabel("Plant Detective")
            .tutorialAnchor(.cameraButton)
            Button {
                withAnimation(.spring(duration: 0.25)) { showingBookMenu.toggle() }
                if showingBookMenu {
                    tutorial.done(.journalBook)
                    tutorial.done(.classBook)
                }
            } label: {
                Image(systemName: showingBookMenu ? "book.fill" : "book").font(.title2)
                    .frame(width: 48, height: 48).background(cream, in: Circle())
            }
            .accessibilityLabel("Journal, classroom and tour")
            .tutorialAnchor(.bookButton)
            .overlay(alignment: .topTrailing) {
                if showingBookMenu {
                    bookMenu
                        .offset(y: 58)
                        .transition(.scale(scale: 0.6, anchor: .topTrailing).combined(with: .opacity))
                }
            }
        }
    }

    /// Drops down from the book button. Built from plain views (not a system menu)
    /// so the tour can spotlight each choice.
    private var bookMenu: some View {
        VStack(alignment: .leading, spacing: 0) {
            bookMenuItem("My journal", systemImage: "book", anchor: .journalMenuItem) {
                selectedTab = 2
                tutorial.done(.journalMenu)
            }
            Divider()
            bookMenuItem("Classroom", systemImage: "person.3", anchor: .classroomMenuItem) {
                selectedTab = 4
                tutorial.done(.classMenu)
            }
            Divider()
            bookMenuItem("Replay tour", systemImage: "questionmark.circle") { tutorial.start() }
        }
        .frame(width: 210)
        .background(cream, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
        .fixedSize()
    }

    private func bookMenuItem(_ title: String, systemImage: String, anchor: TutorialAnchor? = nil,
                              action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.spring(duration: 0.25)) { showingBookMenu = false }
            action()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.system(.body, design: .rounded, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 13)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tutorialAnchor(anchor)
    }

    private var pageControls: some View {
        HStack(spacing: 18) {
            Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .disabled(currentArea == 0)
                .accessibilityLabel("Previous garden")
            ForEach(0..<3) { index in
                Button { withAnimation { currentArea = index } } label: {
                    Circle().fill(currentArea == index ? ink : cream)
                        .frame(width: 12, height: 12).frame(width: 32, height: 44)
                }
                .accessibilityLabel(areas[index].title)
            }
            Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .disabled(currentArea == 2)
                .accessibilityLabel("Next garden")
        }
        .font(.headline)
    }

    private func move(_ direction: Int) {
        withAnimation { currentArea = min(2, max(0, (currentArea ?? 1) + direction)) }
    }

    private func messageCard(_ text: String) -> some View {
        Label(text, systemImage: "info.circle.fill")
            .font(.subheadline.weight(.semibold))
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cream, in: RoundedRectangle(cornerRadius: 20))
            .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private func say(_ text: String) {
        withAnimation { message = text }
    }

    // MARK: Bugs tray

    private func bugTray(size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Bugs", systemImage: "ladybug.fill")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Theme.alert)
                Spacer()
                Button {
                    withAnimation(.spring(duration: 0.35)) { showingBugs = false }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Close bugs")
            }
            HStack(spacing: 6) {
                ForEach(BugKind.allCases) { kind in
                    VStack(spacing: 4) {
                        ZStack {
                            Circle().fill(kind.tint.opacity(0.18))
                            if draggedBug == kind {
                                Circle().strokeBorder(kind.tint.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                            } else {
                                BugSprite(kind: kind).frame(width: 38, height: 38)
                            }
                        }
                        .frame(width: 56, height: 56)
                        .contentShape(Circle())
                        .gesture(bugDrag(kind, size: size))
                        Text(kind.name)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    // The tour's ladybug practice: the other bugs fade out and can't be picked up.
                    .opacity(ladybugOnly && kind != .ladybug ? 0.3 : 1)
                    .allowsHitTesting(!(ladybugOnly && kind != .ladybug))
                }
            }
            if plants(in: areas[areaIndex]).isEmpty {
                Text("Plant something in this garden first, then drag a bug onto it.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(cream, in: RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.1), radius: 10, y: 4)
    }

    private func bugDrag(_ kind: BugKind, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("garden"))
            .onChanged { value in
                if draggedBug == nil { BugSounds.shared.play(kind) }
                draggedBug = kind
                bugPoint = value.location
                bugTarget = plant(at: value.location, size: size)?.persistentModelID
            }
            .onEnded { value in
                if let target = plant(at: value.location, size: size) {
                    invite(kind, to: target, droppedAt: bugDrawPoint(for: value.location))
                } else if hypot(value.translation.width, value.translation.height) > 30 {
                    say("Drop the \(kind.name.lowercased()) right on top of a plant.")
                }
                bugTarget = nil
                withAnimation(.spring(duration: 0.3)) {
                    bugPoint = nil
                    draggedBug = nil
                }
            }
    }

    /// The bug floats a little above the finger so you can see it.
    private func bugDrawPoint(for finger: CGPoint) -> CGPoint {
        CGPoint(x: finger.x, y: finger.y - 34)
    }

    /// The bug being dragged, plus a ring around the plant it will land on.
    @ViewBuilder private func bugCursor(size: CGSize) -> some View {
        if let point = bugPoint, let kind = draggedBug {
            ZStack {
                if let id = bugTarget,
                   let spot = plantSpots(size: size).first(where: { $0.plant.persistentModelID == id }) {
                    Circle()
                        .fill(Color.orange.opacity(0.12))
                        .overlay(Circle().strokeBorder(Color.orange, lineWidth: 3))
                        .frame(width: spot.frame.width + 16, height: spot.frame.height + 16)
                        .position(x: spot.frame.midX, y: spot.frame.midY)
                }
                LiveBug(kind: kind)
                    .frame(width: 50, height: 50)
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 4)
                    .position(bugDrawPoint(for: point))
            }
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
        }
    }

    /// Each plant in the garden on screen, with the box its drawing sits in (garden coordinates).
    /// Matches how `GardenGround` lays plants out.
    private func plantSpots(size: CGSize) -> [(plant: GardenPlant, frame: CGRect)] {
        let bedPlants = plants(in: areas[areaIndex])
        let positions = GardenLayout.positions(bedPlants, size: size)
        let sprite = GardenLayout.spriteSize(in: size)
        let side = max(44, sprite)
        return zip(bedPlants, positions).map { plant, point in
            let center = CGPoint(x: point.x * size.width, y: point.y * size.height - sprite * 0.40)
            return (plant, CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side))
        }
    }

    /// The plant under the finger (the closest one, if a couple overlap).
    private func plant(at point: CGPoint, size: CGSize) -> GardenPlant? {
        let distance = { (frame: CGRect) in hypot(frame.midX - point.x, frame.midY - point.y) }
        let hits = plantSpots(size: size).filter { $0.frame.insetBy(dx: -12, dy: -12).contains(point) }
        return hits.min { distance($0.frame) < distance($1.frame) }?.plant
    }

    /// A kid invited a bug onto a plant (by dragging it there, or with VoiceOver).
    private func invite(_ kind: BugKind, to plant: GardenPlant, droppedAt point: CGPoint? = nil) {
        // The tour's ladybug practice: only the ladybug, only on the plant it points at.
        if tutorial.step == .dragLadybug {
            guard kind == .ladybug, plant.persistentModelID == tutorialPlant?.persistentModelID else {
                say("For now, drag the ladybug onto \(tutorialPlant?.displayName ?? "your plant").")
                return
            }
        }
        let flying = visitors.contains { $0.plantID == plant.persistentModelID }
        let result = withAnimation(.spring(duration: 0.4)) {
            BugRules.invite(kind, to: plant, alreadyFlying: flying)
        }
        switch result {
        case .said(let text, let celebrate):
            say(text)
            if celebrate { celebrations += 1 }
        case .flies:
            sendVisitor(kind, to: plant, from: point, invited: true)
        }
        try? context.save()
        refresh = .now
        if kind == .ladybug, plant.hasLadybug() { tutorial.done(.dragLadybug) }
    }

    // MARK: Tour

    /// During the tour's ladybug practice, only the ladybug can be dragged from the tray.
    private var ladybugOnly: Bool { tutorial.step == .dragLadybug }

    /// The plant the tour's bug steps use: the newest living plant in the garden on screen
    /// (usually the one planted earlier in the tour).
    private var tutorialPlant: GardenPlant? {
        plants(in: areas[areaIndex]).filter { !$0.isDead }.max { $0.datePlanted < $1.datePlanted }
    }

    /// An invisible box over the tour's plant, so the tour can spotlight it.
    /// During the ladybug practice it also draws a dotted circle around the plant.
    @ViewBuilder private func tutorialPlantMarker(size: CGSize) -> some View {
        if tutorial.isShowing(.dragLadybug, .tapPlant), let id = tutorialPlant?.persistentModelID,
           let spot = plantSpots(size: size).first(where: { $0.plant.persistentModelID == id }) {
            let ring = visiblePlantCircle(spot.plant, in: spot.frame, size: size)
            Circle()
                .strokeBorder(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [8, 7]))
                .shadow(color: .black.opacity(0.3), radius: 2)
                .opacity(tutorial.step == .dragLadybug ? 1 : 0)
                .frame(width: ring.width, height: ring.height)
                .tutorialAnchor(.gardenPlant)   // before `position`, which fills the screen
                .position(x: ring.midX, y: ring.midY)
                .frame(width: size.width, height: size.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// A square around the part of a plant's drawing that has something in it (garden coordinates).
    /// A young plant only fills the bottom of its drawing, so this uses how tall it is at its growth stage:
    /// the spot where bees and butterflies sit is near its top.
    private func visiblePlantCircle(_ plant: GardenPlant, in box: CGRect, size: CGSize) -> CGRect {
        let sprite = GardenLayout.spriteSize(in: size)
        let unit = sprite / 80
        // In the drawing's 80 x 80 box: the ground is at 74, the top a little above the flower spot.
        let top = max(4, PlantWithBugs.perchSpot(.bee, species: plant.species, stage: plant.stage).y - 12)
        let ground: CGFloat = 76
        let diameter = (max(ground - top, 30) + 14) * unit
        // GardenGround sits the drawing at the bottom middle of the plant's box.
        let center = CGPoint(x: box.midX, y: box.maxY - sprite + (top + ground) / 2 * unit)
        return CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
    }

    // MARK: Flying visitors

    /// Sends a bee, butterfly or ladybug flying to a plant. It lands, does its job, and stays a while.
    private func sendVisitor(_ kind: BugKind, to plant: GardenPlant, from point: CGPoint? = nil,
                             invited: Bool = false) {
        let visitor = BugVisitor(kind: kind, plantID: plant.persistentModelID, from: point, invited: invited)
        visitors.append(visitor)
        Task {
            try? await Task.sleep(for: .seconds(BugVisitor.flyIn))
            land(visitor)
            visitors.removeAll { $0.id == visitor.id }
        }
    }

    private func land(_ visitor: BugVisitor) {
        guard let plant = allPlants.first(where: { $0.persistentModelID == visitor.plantID }) else { return }
        let text = withAnimation(.spring(duration: 0.4)) {
            BugRules.land(visitor.kind, on: plant, invited: visitor.invited)
        }
        guard let text else { return }
        say(text)
        celebrations += 1
        refresh = .now
        try? context.save()
    }

    /// Every so often, while the garden is on screen, a bug flies in on its own.
    private func maybeSendVisitor() {
        guard selectedTab == 0, selectedPlant == nil, visitors.isEmpty, bugPoint == nil, !tutorial.isActive,
              Double.random(in: 0..<1) < BugRules.visitorChance else { return }
        let date = Date.now
        let bedPlants = plants(in: areas[areaIndex]).filter { !$0.isDead }
        let flowers = bedPlants.filter { $0.hasFlowers && !$0.isPollinated(at: date) && $0.pollinator(at: date) == nil }
        let unguarded = bedPlants.filter { !$0.hasLadybug(at: date) }
        let roll = Double.random(in: 0..<1)
        if roll < 0.8, let plant = flowers.randomElement() {
            sendVisitor(roll < 0.45 ? .bee : .butterfly, to: plant)
        } else if let plant = unguarded.randomElement() {
            sendVisitor(.ladybug, to: plant)
        }
    }

    private func visitorLayer(size: CGSize) -> some View {
        TimelineView(.animation(paused: visitors.isEmpty)) { timeline in
            ZStack {
                ForEach(visitors) { visitor in
                    let target = visitorTarget(visitor, size: size)
                    let here = visitor.position(at: timeline.date, target: target.point, size: size)
                    let next = visitor.position(at: timeline.date.addingTimeInterval(0.05), target: target.point, size: size)
                    // Shrinks to its sitting size as it lands, so it lines up with the bug drawn on the plant.
                    let bugSize = 36 + (target.landSize - 36) * visitor.progress(at: timeline.date)
                    BugSprite(kind: visitor.kind, flap: visitor.flap(at: timeline.date))
                        .frame(width: bugSize, height: bugSize)
                        .scaleEffect(x: next.x < here.x - 0.5 ? -1 : 1, y: 1)   // face the way it's flying
                        .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
                        .position(here)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where a visiting bug lands (its spot on the plant drawing) and how big it is once it sits.
    private func visitorTarget(_ visitor: BugVisitor, size: CGSize) -> (point: CGPoint, landSize: CGFloat) {
        guard let spot = plantSpots(size: size).first(where: { $0.plant.persistentModelID == visitor.plantID }) else {
            return (CGPoint(x: size.width / 2, y: size.height / 2), 20)
        }
        let sprite = GardenLayout.spriteSize(in: size)
        let plant = spot.plant
        let perch = PlantWithBugs.perch(visitor.kind, on: plant, droopy: plant.isThirsty(at: refresh), size: sprite)
        // GardenGround sits the drawing at the bottom middle of the plant's box.
        let origin = CGPoint(x: spot.frame.midX - sprite / 2, y: spot.frame.maxY - sprite)
        return (CGPoint(x: origin.x + perch.x, y: origin.y + perch.y),
                PlantWithBugs.bugSize(visitor.kind, on: plant, size: sprite))
    }
}

/// A simple illustrated wooden plaque, with the same rounded lettering as the garden.
/// It sways from its nail when `swings` changes: first toward `swingDirection` (1 = bottom swings left), then settling.
private struct HangingGardenSign: View {
    let title: String
    var swings = 0
    var swingDirection: Double = 1

    var body: some View {
        ZStack(alignment: .bottom) {
            Canvas { context, size in
                let wood = Color(red: 0.87, green: 0.73, blue: 0.58)
                let edge = Color(red: 0.39, green: 0.33, blue: 0.21)
                var cord = Path()
                cord.move(to: CGPoint(x: 16, y: 23))
                cord.addLine(to: CGPoint(x: size.width / 2, y: 5))
                cord.addLine(to: CGPoint(x: size.width - 16, y: 23))
                context.stroke(cord, with: .color(edge.opacity(0.75)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                let board = Path(roundedRect: CGRect(x: 2, y: 20, width: size.width - 4, height: 52), cornerRadius: 9)
                context.fill(board, with: .color(wood))
                context.stroke(board, with: .color(edge), lineWidth: 2)
                // Quiet plank seams and short grain marks keep the lettering easy to read.
                for y in [CGFloat(37), CGFloat(55)] {
                    var seam = Path()
                    seam.move(to: CGPoint(x: 5, y: y))
                    seam.addQuadCurve(to: CGPoint(x: size.width - 5, y: y + 1), control: CGPoint(x: size.width * 0.55, y: y - 2))
                    context.stroke(seam, with: .color(edge.opacity(0.16)), lineWidth: 1)
                }
                for y in [CGFloat(28), CGFloat(65)] {
                    var grain = Path()
                    grain.move(to: CGPoint(x: 13, y: y))
                    grain.addQuadCurve(to: CGPoint(x: 40, y: y), control: CGPoint(x: 25, y: y - 3))
                    context.stroke(grain, with: .color(edge.opacity(0.22)), lineWidth: 1)
                }
                context.fill(Path(ellipseIn: CGRect(x: size.width / 2 - 4, y: 1, width: 8, height: 8)), with: .color(edge))
                for x in [CGFloat(14), size.width - 14] {
                    context.fill(Path(ellipseIn: CGRect(x: x - 2, y: 26, width: 4, height: 4)), with: .color(edge.opacity(0.65)))
                }
            }
            .shadow(color: .black.opacity(0.12), radius: 2, y: 3)
            .accessibilityHidden(true)
            Text(title)
                .font(.system(.title2, design: .rounded).bold())
                .foregroundStyle(Color(red: 0.20, green: 0.13, blue: 0.07)   /* darker lettering */)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .padding(.bottom, 4)
        }
        .frame(height: 76)
        // Pivot on the nail at the top of the cord (y = 5 of 76).
        .keyframeAnimator(initialValue: 0.0, trigger: swings) { content, angle in
            content.rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 5 / 76))
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(6 * swingDirection, duration: 0.18)
                CubicKeyframe(-3.5 * swingDirection, duration: 0.26)
                CubicKeyframe(1.8 * swingDirection, duration: 0.22)
                CubicKeyframe(-0.7 * swingDirection, duration: 0.18)
                CubicKeyframe(0, duration: 0.16)
            }
        }
        // Align the wooden plaque, rather than the cord, with the round buttons.
        .alignmentGuide(VerticalAlignment.center) { dimensions in dimensions[VerticalAlignment.center] + 8 }
    }
}

#Preview {
    GardenView(selectedTab: .constant(0), currentArea: .constant(1))
        .modelContainer(for: [JournalEntry.self, GardenPlant.self], inMemory: true)
}
