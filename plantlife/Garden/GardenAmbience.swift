import Combine

/// One looping track at a time; pausing preserves the place when leaving the garden.
@MainActor
final class GardenAmbience: ObservableObject {
    private var request: Task<Void, Never>?

    func play(_ bed: GardenPlot) {
        request?.cancel()
        let filename: String
        switch bed {
        case .desert: filename = "Dry Dessert"
        case .sunny: filename = "Sunny Garden"
        case .shady: filename = "Shady Corner"
        }
        request = Task { await GameAudio.shared.playGarden(filename) }
    }

    func pause() {
        request?.cancel()
        request = Task { await GameAudio.shared.pauseGarden() }
    }
}
