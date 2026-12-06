//
//  TutorialController.swift
//  plantlife
//
//  The first-time tour: which step it's on, what each step says, and which
//  part of the screen it spotlights. Screens mark their buttons with
//  `.tutorialAnchor(...)` and tell the controller when the kid has done a step.
//

import SwiftUI
import SwiftData
import UIKit

/// A spot on screen the tour can shine its spotlight on.
enum TutorialAnchor: Hashable {
    // Garden
    case cameraButton, bookButton, bugButton, bugTray, journalMenuItem, classroomMenuItem
    /// The plant the bug steps use (the newest living plant in the garden on screen).
    case gardenPlant
    // A garden plant's close-up
    case plantCloseup
    // Plant Detective
    case photoButtons, samplePlantButton
    // A plant's journal page
    case question1, question2, terrainQuestion, revealButton, terrainFeedback, plantButton, notesField
    // Planting
    case plantingGround, plantHereButton, plantingSoil, plantingTray, allDoneButton
    // Journal list
    case journalSampleRow
}

/// The four parts of the tour, in order.
enum TutorialSection: Int, CaseIterable {
    case planting, journal, bugs, classroom

    var title: String {
        switch self {
        case .planting:  "Plant"
        case .journal:   "Journal"
        case .bugs:      "Bugs"
        case .classroom: "Class"
        }
    }
}

enum TutorialStep: Int, CaseIterable {
    // Planting
    case welcome, camera, photoButtons, samplePlant
    case question1, question2, terrain, reveal
    case terrainRight, terrainWrong, plantButton, retryRight, retryWrong
    case pickSpot, plantHere, bedFull, dig, seed, cover, water, allDone, plantGrowing
    // Journal
    case journalBook, journalMenu, journalList, journalNotes
    // Bugs
    case bugButton, bugTray, dragLadybug, tapPlant, removeLadybug, ladybugGone
    // Classroom
    case classBook, classMenu, classJoin, alreadyInClass, finish

    var section: TutorialSection {
        switch self {
        case .journalBook, .journalMenu, .journalList, .journalNotes: .journal
        case .bugButton, .bugTray, .dragLadybug, .tapPlant, .removeLadybug, .ladybugGone: .bugs
        case .classBook, .classMenu, .classJoin, .alreadyInClass, .finish: .classroom
        default: .planting
        }
    }

    /// What the spotlight shines on. Empty = the whole screen is dimmed and the note sits in the middle.
    var anchors: [TutorialAnchor] {
        switch self {
        case .welcome, .bedFull, .plantGrowing, .classJoin, .alreadyInClass, .finish: []
        case .camera:        [.cameraButton]
        case .photoButtons:  [.photoButtons]
        case .samplePlant:   [.samplePlantButton]
        case .question1:     [.question1]
        case .question2:     [.question2]
        case .terrain:       [.terrainQuestion]
        case .reveal:        [.revealButton]
        case .terrainRight, .terrainWrong, .retryRight, .retryWrong: [.terrainFeedback]
        case .plantButton:   [.plantButton]
        case .pickSpot:      [.plantingGround]
        case .plantHere:     [.plantHereButton]
        case .dig, .seed, .cover, .water: [.plantingSoil, .plantingTray]
        case .allDone:       [.allDoneButton]
        case .journalBook, .classBook: [.bookButton]
        case .journalMenu:   [.journalMenuItem]
        case .journalList:   [.journalSampleRow]
        case .journalNotes:  [.notesField]
        case .bugButton:     [.bugButton]
        case .bugTray:       [.bugTray]
        case .dragLadybug:   [.bugTray, .gardenPlant]
        case .tapPlant:      [.gardenPlant]
        case .removeLadybug, .ladybugGone: [.plantCloseup]
        case .classMenu:     [.classroomMenuItem]
        }
    }

    /// The button on the note. `nil` = the kid moves on by doing what the note says
    /// (tapping, dragging) in the spotlight.
    var nextLabel: String? {
        switch self {
        case .welcome:        "Let's go!"
        case .photoButtons, .question1, .question2, .terrain,
             .plantGrowing, .bugTray, .classJoin,
             .bedFull, .alreadyInClass: "Next"
        case .journalNotes, .ladybugGone: "Back to garden"
        case .finish:         "Start exploring!"
        default:              nil
        }
    }

    /// Steps whose note shows the plant's photo, since the photo itself is dimmed or scrolled away.
    var showsPlantPhoto: Bool {
        [.question1, .question2, .terrain].contains(self)
    }

    /// When the spotlight leaves no room for the note, whether it goes at the top of the screen
    /// (planting: the tools are in the tray at the bottom) or the bottom (everything else).
    var crowdedNoteAtTop: Bool {
        [.dig, .seed, .cover, .water, .dragLadybug].contains(self)
    }

    /// Steps where the kid types, so the keyboard stays up.
    var usesKeyboard: Bool {
        [.question1, .question2].contains(self)
    }

    /// Steps that only point something out: the spotlight shows it, but it can't be touched yet.
    var isLookOnly: Bool {
        [.photoButtons, .bugTray, .ladybugGone].contains(self)
    }

    /// Whether the screen is dimmed. The join step shows the whole join screen as it is
    /// (still not touchable), with the note at the top.
    var dimsScreen: Bool {
        self != .classJoin
    }

    var message: String {
        switch self {
        case .welcome:
            "Welcome to your garden! Let's take a quick tour. You'll find a plant, plant it, and see where everything lives."
        case .camera:
            "This is the Plant Detective. Tap it to add a new plant!"
        case .photoButtons:
            "Usually you take a photo of a real plant here, or pick one you already took."
        case .samplePlant:
            "For practice, we'll use a sample plant. Tap here!"
        case .question1:
            "Look at the picture. Tap the box and type what kind of plant you think it is. A few words are enough!"
        case .question2:
            "How big do you think it gets? Type your answer."
        case .terrain:
            "Every plant has a garden it likes best. Read the clues and pick one!"
        case .reveal:
            "Tap here to see what your plant really is."
        case .terrainRight:
            "You picked the right garden! Go ahead and plant it there!"
        case .terrainWrong:
            "That garden isn't the best fit. Read why, then pick a different one."
        case .plantButton:
            "Now put your plant in its garden. Tap here!"
        case .retryRight:
            "You found the right garden on your second try! Tap the button to plant it there."
        case .retryWrong:
            "Not that one either, but that's okay! Read which garden it really belongs in, then tap the button to plant it there."
        case .pickSpot:
            "Touch a spot on the green ground. A green check means your plant fits there."
        case .plantHere:
            "Great spot! Tap Plant here."
        case .bedFull:
            "There's no room left in this garden. You can plant this one later from your journal."
        case .dig:
            "Drag the trowel onto the soil and rub back and forth until the bar fills."
        case .seed:
            "Drag the seed into the hole."
        case .cover:
            "Drag the trowel over the hole to push the dirt back."
        case .water:
            "Hold the watering can over the soil until the bar fills."
        case .allDone:
            "Your seed is planted! Tap All done."
        case .plantGrowing:
            "Your new plant is growing in your garden!"
        case .journalBook:
            "Your journal is in here. Tap the book!"
        case .journalMenu:
            "Tap My journal."
        case .journalList:
            "Every plant you find is saved here. Tap your plant to open its page."
        case .journalNotes:
            "Add a post about your plant here any time! Write what you noticed, or add a photo to remember how it grows."
        case .bugButton:
            "Bugs visit your garden! Tap the ladybug to see them."
        case .bugTray:
            "These are the bugs that visit your garden. Some help your plants and some don't. You can drag a bug onto a plant to invite it."
        case .dragLadybug:
            "Let's try it! Drag the ladybug onto your plant."
        case .tapPlant:
            "The ladybug is guarding your plant now! Tap your plant to see it up close."
        case .removeLadybug:
            "To move a bug away, drag it off your plant. Try it with the ladybug!"
        case .ladybugGone:
            "Bye, ladybug! You can move any bug away like that, like a hungry caterpillar munching your leaves."
        case .classBook:
            "Your class is in here too. Tap the book!"
        case .classMenu:
            "Tap Classroom."
        case .classJoin:
            "This is where you join your class. Pick a nickname and an emoji, type the class code your teacher gives you, then tap \"Join class\" to see your class garden."
        case .alreadyInClass:
            "This is your class page. You can share plants and stories with your classmates here."
        case .finish:
            "You're all set! Have fun growing. You can watch this tour again from the book menu."
        }
    }

    /// The step after this one, when nothing else decides.
    var following: TutorialStep? {
        switch self {
        case .terrainRight: .pickSpot
        case .terrainWrong: .plantButton
        case .plantButton, .retryRight, .retryWrong: .pickSpot
        case .plantHere:    .dig
        case .bedFull:      .journalBook
        case .classJoin:    .finish
        default:            TutorialStep(rawValue: rawValue + 1)
        }
    }
}

@Observable
final class TutorialController {
    static let shared = TutorialController()
    private static let finishedKey = "tutorial.finished"

    /// The step on screen, or nil when the tour isn't running.
    private(set) var step: TutorialStep?
    /// Where each anchor is on screen, in global coordinates. Screens report these as they lay out.
    var frames: [TutorialAnchor: CGRect] = [:]
    /// Whether the note's Next button can be tapped (typing steps wait for an answer).
    var nextEnabled = true
    /// True while the tour scrolls a page by itself to show it off: no dimming, no note, no touches.
    var isShowingPage = false
    /// True while the planting screen covers the app. That screen draws the tour itself, so the
    /// app's own copy underneath hides; otherwise two dimmed layers show as the screen slides in or out.
    var coverIsUp = false
    /// The plant's photo, shown in the note while the kid answers questions about it.
    var notePhoto: UIImage?
    /// The practice plant made for this tour, so the Journal can point at it.
    var sampleEntryID: PersistentIdentifier?

    var isActive: Bool { step != nil }

    var hasFinished: Bool {
        UserDefaults.standard.bool(forKey: Self.finishedKey)
    }

    func startIfNeeded() {
        if !hasFinished && step == nil { start() }
    }

    func start() {
        sampleEntryID = nil
        go(to: .welcome)
    }

    /// The kid did what `step` asked. Moves on only if that step is the one showing,
    /// so a screen can call this freely.
    func done(_ step: TutorialStep, next: TutorialStep? = nil) {
        guard self.step == step else { return }
        if let target = next ?? step.following {
            go(to: target)
        } else {
            finish()
        }
    }

    /// The Next button on the note.
    func tapNext() {
        guard let step, nextEnabled else { return }
        done(step)
    }

    func go(to newStep: TutorialStep) {
        if !newStep.usesKeyboard {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        nextEnabled = true
        // These steps start with the page undimmed (see JournalEntryDetailView and ClassroomView):
        // the first question pauses on the plant's photo, the Journal stop scrolls the plant's page,
        // and the class page shows on its own for a moment before its note appears.
        isShowingPage = [.question1, .journalNotes, .classJoin, .alreadyInClass].contains(newStep)
        withAnimation(.easeInOut(duration: 0.25)) { step = newStep }
    }

    /// Ends the tour (finished or skipped). It won't start by itself again.
    func finish() {
        isShowingPage = false
        UserDefaults.standard.set(true, forKey: Self.finishedKey)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(.easeInOut(duration: 0.25)) { step = nil }
    }

    func isShowing(_ anyOf: TutorialStep...) -> Bool {
        step.map(anyOf.contains) ?? false
    }
}

// MARK: - Marking spots on screen

extension View {
    /// Lets a ScrollViewReader scroll to this view by its tour anchor (does nothing for nil).
    @ViewBuilder
    func tutorialScrollID(_ anchor: TutorialAnchor?) -> some View {
        if let anchor { id(anchor) } else { self }
    }

    /// Tells the tour where this view is, so it can be spotlighted.
    func tutorialAnchor(_ anchor: TutorialAnchor?) -> some View {
        modifier(TutorialAnchorModifier(anchor: anchor))
    }
}

private struct TutorialAnchorModifier: ViewModifier {
    let anchor: TutorialAnchor?

    func body(content: Content) -> some View {
        if let anchor {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    TutorialController.shared.frames[anchor] = frame
                }
                .onDisappear { TutorialController.shared.frames[anchor] = nil }
        } else {
            content
        }
    }
}
