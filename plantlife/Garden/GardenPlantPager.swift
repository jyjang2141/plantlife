//
//  GardenPlantPager.swift
//  plantlife
//
//  The plant closeup, with a swipe left or right (or the arrow buttons) to the next plant in the same bed.
//

import SwiftUI
import SwiftData

struct GardenPlantPager: View {
    /// The bed's plants, oldest first (the order they were planted).
    let plants: [GardenPlant]
    let onRemove: (GardenPlant) -> Void

    @State private var current: PersistentIdentifier?
    /// True while a bug or the watering can is being dragged, so the drag doesn't flip the page.
    @State private var busy = false
    private let startIndex: Int

    init(plants: [GardenPlant], start: GardenPlant, onRemove: @escaping (GardenPlant) -> Void) {
        self.plants = plants
        self.onRemove = onRemove
        self._current = State(initialValue: start.persistentModelID)
        self.startIndex = plants.firstIndex { $0.persistentModelID == start.persistentModelID } ?? 0
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(plants.enumerated()), id: \.element.persistentModelID) { index, plant in
                        GardenPlantDetailView(plant: plant, onRemove: { onRemove(plant) }, pagingLocked: $busy,
                                              onPrevious: index > 0 ? { go(to: index - 1) } : nil,
                                              onNext: index < plants.count - 1 ? { go(to: index + 1) } : nil)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .id(plant.persistentModelID)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .defaultScrollAnchor(UnitPoint(x: plants.count > 1 ? CGFloat(startIndex) / CGFloat(plants.count - 1) : 0,
                                           y: 0.5))
            .scrollPosition(id: $current)
            .scrollDisabled(busy || plants.count < 2)
        }
        .background(Theme.background)
    }

    /// The arrow buttons slide to a neighbouring plant, the same as a swipe.
    private func go(to index: Int) {
        guard plants.indices.contains(index) else { return }
        withAnimation { current = plants[index].persistentModelID }
    }
}
