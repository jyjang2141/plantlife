//
//  TutorialOverlay.swift
//  plantlife
//
//  Dims the screen except for a spotlight on the current step's button, and
//  shows the tour's note beside it. Only the spotlighted spot can be touched.
//

import SwiftUI

struct TutorialOverlay: View {
    /// The copy drawn inside the planting screen (true) or the app's own copy (false).
    var inCover = false
    private var tutorial: TutorialController { .shared }

    var body: some View {
        if !inCover, tutorial.coverIsUp {
            // The planting screen is up (or sliding in or out) and draws the tour itself.
            EmptyView()
        } else if tutorial.step != nil, tutorial.isShowingPage {
            // The tour is scrolling a page for the kid to look at: nothing dimmed, nothing touchable.
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture {}
        } else if let step = tutorial.step {
            let target = targetFrame(for: step)
            // An anchored step whose spot hasn't appeared yet (a screen still sliding in)
            // dims everything for a moment and waits.
            let waiting = !step.anchors.isEmpty && target == nil
            ZStack {
                GeometryReader { geometry in
                    let origin = geometry.frame(in: .global).origin
                    let hole = target.map { Spotlight.hole(around: $0.offsetBy(dx: -origin.x, dy: -origin.y)) }
                    ZStack {
                        Spotlight(hole: hole)
                            .fill(Color.black.opacity(step.dimsScreen ? 0.62 : 0), style: FillStyle(eoFill: true))
                            // A look-only step blocks the spotlight too.
                            .contentShape(Spotlight(hole: step.isLookOnly ? nil : hole), eoFill: true)
                            .onTapGesture {}   // swallow taps outside the spotlight
                        if let hole {
                            PulsingRing(hole: hole)
                        }
                    }
                }
                .ignoresSafeArea()

                if !waiting {
                    // This layer keeps clear of the keyboard, so the note stays visible while typing.
                    GeometryReader { geometry in
                        let origin = geometry.frame(in: .global).origin
                        let hole = target.map { Spotlight.hole(around: $0.offsetBy(dx: -origin.x, dy: -origin.y)).rect }
                        notePlacement(step: step, hole: hole, size: geometry.size)
                    }
                    .padding(.horizontal, 16)
                    .transition(.opacity)
                }
            }
            .transition(.opacity)
        }
    }

    /// All of the step's anchors joined into one box, in global coordinates.
    private func targetFrame(for step: TutorialStep) -> CGRect? {
        let frames = step.anchors.compactMap { tutorial.frames[$0] }.filter { !$0.isEmpty }
        guard let first = frames.first else { return nil }
        return frames.dropFirst().reduce(first) { $0.union($1) }
    }

    /// The note goes above or below the spotlight, whichever has more room, or in the middle.
    @ViewBuilder
    private func notePlacement(step: TutorialStep, hole: CGRect?, size: CGSize) -> some View {
        if let hole {
            let gap: CGFloat = 14
            let roomAbove = hole.minY
            let roomBelow = size.height - hole.maxY
            if max(roomAbove, roomBelow) < 200 {
                // The spotlight fills most of the screen (like the planting soil): the note sits over
                // the edge of the spotlight, at the end the step says is safe to cover.
                let atTop = step.crowdedNoteAtTop
                TutorialNote(step: step)
                    .frame(maxHeight: .infinity, alignment: atTop ? .top : .bottom)
                    .padding(atTop ? .top : .bottom, 8)
            } else if roomBelow >= roomAbove {
                VStack(spacing: 0) {
                    TutorialNote(step: step)
                    Spacer(minLength: 0)
                }
                .padding(.top, max(0, hole.maxY + gap))
            } else {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    TutorialNote(step: step)
                }
                .frame(height: max(0, hole.minY - gap), alignment: .bottom)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        } else if !step.dimsScreen {
            // The whole screen is on show, so the note keeps to the bottom, out of the way.
            TutorialNote(step: step)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 8)
        } else {
            TutorialNote(step: step)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - The dimmed screen with a hole

/// The whole screen, with a circle (for a button) or a rounded box (for anything wide) cut out.
struct Spotlight: Shape {
    struct Hole {
        var rect: CGRect
        var isCircle: Bool
    }

    var hole: Hole?

    /// A circle around buttons and other small, roughly square things; a rounded box around the rest.
    static func hole(around frame: CGRect) -> Hole {
        let aspect = frame.width / max(frame.height, 1)
        if max(frame.width, frame.height) <= 140, (0.45...2.2).contains(aspect) {
            let radius = hypot(frame.width, frame.height) / 2 + 6
            return Hole(rect: CGRect(x: frame.midX - radius, y: frame.midY - radius,
                                     width: radius * 2, height: radius * 2),
                        isCircle: true)
        }
        return Hole(rect: frame.insetBy(dx: -8, dy: -8), isCircle: false)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect.insetBy(dx: -500, dy: -500))
        if let hole { path.addPath(Self.holePath(hole)) }
        return path
    }

    static func holePath(_ hole: Hole) -> Path {
        hole.isCircle
            ? Path(ellipseIn: hole.rect)
            : Path(roundedRect: hole.rect, cornerRadius: 22, style: .continuous)
    }
}

/// A soft glowing ring around the spotlight so kids know where to look.
private struct PulsingRing: View {
    let hole: Spotlight.Hole
    @State private var pulse = false

    var body: some View {
        let path = Spotlight.holePath(hole)
        ZStack {
            path.stroke(Color.white, lineWidth: 3)
            path.stroke(Color.yellow.opacity(pulse ? 0 : 0.8), lineWidth: pulse ? 14 : 4)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

// MARK: - The note

private struct TutorialNote: View {
    let step: TutorialStep
    private var tutorial: TutorialController { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            progress
            HStack(alignment: .top, spacing: 12) {
                // While answering questions about the plant, the kid can still see it here.
                if step.showsPlantPhoto, let photo = tutorial.notePhoto {
                    Image(uiImage: photo)
                        .resizable().scaledToFill()
                        .frame(width: 84, height: 84)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityLabel("Your plant")
                }
                Text(step.message)
                    .font(.system(.body, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if step != .finish {
                    Button("Skip tour") { tutorial.finish() }
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let label = step.nextLabel {
                    Button {
                        tutorial.tapNext()
                    } label: {
                        Text(label).font(.system(.headline, design: .rounded))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.leaf)
                    .disabled(!tutorial.nextEnabled)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: 380, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        .frame(maxWidth: .infinity)
        .id(step)   // fade between notes instead of morphing text
        .transition(.opacity)
    }

    /// Plant · Journal · Bugs · Class, with the current part filled in.
    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(TutorialSection.allCases, id: \.self) { section in
                let current = section == step.section
                let past = section.rawValue < step.section.rawValue
                Text(section.title)
                    .font(.system(.caption2, design: .rounded, weight: .bold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundStyle(current ? Color.white : past ? Theme.leaf : .secondary)
                    .background(current ? Theme.leaf : Theme.leaf.opacity(past ? 0.15 : 0.06), in: Capsule())
            }
        }
    }
}
