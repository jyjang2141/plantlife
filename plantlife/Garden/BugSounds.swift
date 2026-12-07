/// Short, non-looping interaction sounds, independent of the garden's background track.
@MainActor
final class BugSounds {
    static let shared = BugSounds()
    private var introduction: Task<Void, Never>?

    func play(_ kind: BugKind) {
        // A pickup takes priority over the remaining tray introduction.
        cancelIntroduction()
        let filename = soundName(kind)
        Task { await GameAudio.shared.playEffect(filename, volume: 0.8) }
    }

    func introduceTray() {
        cancelIntroduction()
        introduction = Task { @MainActor [weak self] in
            for kind in BugKind.allCases {
                guard !Task.isCancelled else { return }
                guard let filename = self?.soundName(kind) else { return }
                await GameAudio.shared.playEffect(filename, volume: 0.32)
                do { try await Task.sleep(for: .milliseconds(40)) }
                catch { return }
            }
        }
    }

    func cancelIntroduction() {
        introduction?.cancel()
        introduction = nil
    }

    func stopAll() {
        cancelIntroduction()
        Task { await GameAudio.shared.stopEffects() }
    }

    private func soundName(_ kind: BugKind) -> String {
        kind == .ladybug ? "Lady Bug" : kind.name
    }
}
