import AVFAudio
import OSLog

/// Owns every player away from the main actor, including hardware preparation.
actor GameAudio {
    static let shared = GameAudio()
    private var configured = false
    private var activation: Task<Void, Error>?
    private var gardenPlayer: AVAudioPlayer?
    private var gardenTrack: String?
    private var gardenRevision = 0
    private var effects: [String: AVAudioPlayer] = [:]
    private var effectsRevision = 0
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "plantlife", category: "Audio")

    private func activate() async throws {
        if let activation {
            try await activation.value
            return
        }
        if !configured {
            // Configure once, before activation; respect Silent Mode and other apps' audio.
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
            configured = true
        }
        let task = Task {
            guard try await AVAudioSession.sharedInstance().activate() else {
                throw AudioError.activationFailed
            }
        }
        activation = task
        defer { activation = nil }
        try await task.value
    }

    func playGarden(_ filename: String) async {
        guard !Task.isCancelled else { return }
        gardenRevision += 1
        let revision = gardenRevision
        if gardenTrack != filename { gardenPlayer?.pause() }
        do {
            try await activate()
            // Ignore an old swipe if a newer swipe or pause arrived during activation.
            guard revision == gardenRevision, !Task.isCancelled else { return }
            if gardenTrack == filename, let gardenPlayer {
                if !gardenPlayer.isPlaying { gardenPlayer.play() }
                return
            }
            gardenPlayer?.stop()
            gardenPlayer = nil
            gardenTrack = nil
            let next = try makePlayer(filename, loops: -1)
            guard next.play() else { throw AudioError.playbackFailed }
            gardenPlayer = next
            gardenTrack = filename
        } catch {
            logger.error("Garden audio failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func pauseGarden() {
        gardenRevision += 1
        gardenPlayer?.pause()
    }

    func playEffect(_ filename: String, volume: Float) async {
        guard !Task.isCancelled else { return }
        let revision = effectsRevision
        do {
            try await activate()
            guard revision == effectsRevision, !Task.isCancelled else { return }
            let player: AVAudioPlayer
            if let cached = effects[filename] {
                player = cached
            } else {
                player = try makePlayer(filename, loops: 0)
                effects[filename] = player
            }
            player.stop()
            player.currentTime = 0
            player.volume = volume
            guard player.play() else { throw AudioError.playbackFailed }
        } catch {
            logger.error("Bug sound failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stopEffects() {
        effectsRevision += 1
        for player in effects.values { player.stop() }
    }

    private func makePlayer(_ filename: String, loops: Int) throws -> AVAudioPlayer {
        guard let url = Bundle.main.url(forResource: filename, withExtension: "mp3", subdirectory: "Sounds")
                ?? Bundle.main.url(forResource: filename, withExtension: "mp3") else {
            throw AudioError.missingFile(filename)
        }
        let player = try AVAudioPlayer(contentsOf: url)
        player.numberOfLoops = loops
        player.prepareToPlay()
        return player
    }

    private enum AudioError: LocalizedError {
        case activationFailed, playbackFailed, missingFile(String)

        var errorDescription: String? {
            switch self {
            case .activationFailed: "The audio session could not activate."
            case .playbackFailed: "The audio player could not start."
            case .missingFile(let filename): "Missing sound file: \(filename).mp3"
            }
        }
    }
}
