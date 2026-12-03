//
//  ClassService.swift
//  Classroom mode backed by Firebase (Firestore + Anonymous Auth).
//
//  Firestore layout:
//    classes/{CODE}                      -> ClassGroup     (CODE looks like "KLM-482")
//    classes/{CODE}/members/{uid}        -> Member
//    classes/{CODE}/entries/{autoID}     -> CareEntry
//    classes/{CODE}/plants/{uid}         -> ClassPlant   (one per student: the doc ID is their uid)
//

import Foundation
import Combine
import UIKit
import FirebaseAuth
import FirebaseFirestore

struct ClassGroup: Codable {
    var name: String
    var createdBy: String
    var createdAt: Date
}

struct Member: Codable, Identifiable {
    @DocumentID var id: String?
    var nickname: String
    var avatar: String
    var joinedAt: Date
}

struct CareEntry: Codable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case water, photo, problem, reflection
        // Posted by the app (not the student): joined the class, class plant fully grown or died,
        // brought a plant to the class garden, swapped it for another.
        case joined, grown, died, added, swapped

        /// Kinds a student can choose when they write a post.
        static var postable: [Kind] { [.water, .photo, .problem, .reflection] }
        /// Updates the app posts on its own.
        var isEvent: Bool { [.joined, .grown, .died, .added, .swapped].contains(self) }
    }

    @DocumentID var id: String?
    var authorID: String
    var authorNickname: String
    var plantName: String
    var kind: Kind
    var note: String
    var createdAt: Date
    var thumbnail: Data?
    /// Classmates' reactions: [their uid: emoji]. One reaction each.
    var reactions: [String: String]? = nil
}

/// A student's plant in the classroom garden. The real plant lives on the owner's device
/// (a `GardenPlant` with `classroomCode` set); this is the copy classmates see.
/// Only the owner writes it, so only the owner can care for the plant.
struct ClassPlant: Codable, Identifiable {
    /// The owner's uid, so each student can have just one plant in the class garden.
    @DocumentID var id: String?
    var ownerNickname: String
    var ownerAvatar: String

    var name: String
    var nickname: String
    var kindRaw: String
    var plotRaw: String
    var growth: Int
    var canFlower: Bool
    var flowerColorRaw: String
    var datePlanted: Date
    var lastWatered: Date?
    var leafHoles: Int
    var caterpillarSince: Date?
    var ladybugUntil: Date?
    var pollinatorRaw: String
    var pollinatorUntil: Date?
    var lastPollinated: Date?

    // The garden log
    var timesWatered: Int
    var timesPollinated: Int
    var caterpillarsMoved: Int

    /// Answers to the story questions, keyed by `StoryPrompts` id.
    var storyAnswers: [String: String]

    var sharedAt: Date
    var updatedAt: Date

    /// The plant's story, once the owner has written it (nil before that, and on older copies).
    var story: String?
    /// When the plant died (nil = alive), and why (a `CauseOfDeath` raw value).
    var diedAt: Date?
    var causeOfDeathRaw: String?

    var isDead: Bool { diedAt != nil }

    var displayName: String {
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? name : trimmed
    }
}

enum ClassError: LocalizedError {
    case notSignedIn, classNotFound, notInClass, couldNotMakeCode

    var errorDescription: String? {
        switch self {
        case .notSignedIn:      return "Couldn't sign in. Check your internet connection."
        case .classNotFound:    return "No class found with that code."
        case .notInClass:       return "Join a class first."
        case .couldNotMakeCode: return "Couldn't create a class code. Try again."
        }
    }
}

@MainActor
final class ClassService: ObservableObject {
    @Published private(set) var classCode: String?
    @Published private(set) var className: String?
    @Published private(set) var members: [Member] = []
    @Published private(set) var entries: [CareEntry] = []
    /// Everyone's plant in the classroom garden, oldest first.
    @Published private(set) var plants: [ClassPlant] = []
    /// Set when the class garden can't be read (usually: the Firestore rules don't allow `plants` yet).
    @Published private(set) var plantsError: String?
    /// True while a screen is pushed on top of the class feed (the Class garden),
    /// so the app's "Back to garden" link only shows on the feed itself.
    @Published var classSubpageOpen = false
    @Published var errorMessage: String?

    private let db = Firestore.firestore()
    private var listeners: [ListenerRegistration] = []
    private var plantsListener: ListenerRegistration?
    private var plantsRetryTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private let savedCodeKey = "savedClassCode"
    /// Timeline events this device has already posted (so "fully grown" is only posted once).
    private let postedEventsKey = "postedClassEvents"

    /// The emoji classmates can react with.
    static let reactionChoices = ["❤️", "👏", "🌱", "😮", "😢"]

    var uid: String? { Auth.auth().currentUser?.uid }
    var myNickname: String? { members.first { $0.id == uid }?.nickname }
    var myAvatar: String? { members.first { $0.id == uid }?.avatar }
    /// This student's plant in the class garden (as classmates see it).
    var myClassPlant: ClassPlant? { plants.first { $0.id != nil && $0.id == uid } }

    func signIn() async throws {
        if Auth.auth().currentUser == nil {
            _ = try await Auth.auth().signInAnonymously()
        }
    }

    func restore() async {
        guard let code = UserDefaults.standard.string(forKey: savedCodeKey) else { return }
        do {
            try await signIn()
            try await enter(code: code)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createClass(name: String, nickname: String, avatar: String) async throws -> String {
        try await signIn()
        guard let uid else { throw ClassError.notSignedIn }

        for _ in 0..<5 {
            let code = Self.makeCode()
            let ref = db.collection("classes").document(code)
            if try await ref.getDocument().exists { continue }

            // Wait for each write to reach the server before listening,
            // so the security rules already see this student as a member.
            let group = ClassGroup(name: name, createdBy: uid, createdAt: .now)
            try await ref.setData(Firestore.Encoder().encode(group))
            try await addSelfAsMember(code: code, nickname: nickname, avatar: avatar)
            try await enter(code: code)
            postEventOnce(.joined, plantName: "", note: "", key: "class", nickname: nickname)
            return code
        }
        throw ClassError.couldNotMakeCode
    }

    func joinClass(code rawCode: String, nickname: String, avatar: String) async throws {
        try await signIn()
        let code = Self.formatCode(rawCode)

        let snapshot = try await db.collection("classes").document(code).getDocument()
        guard snapshot.exists else { throw ClassError.classNotFound }

        try await addSelfAsMember(code: code, nickname: nickname, avatar: avatar)
        try await enter(code: code)
        postEventOnce(.joined, plantName: "", note: "", key: "class", nickname: nickname)
    }

    func leaveClass() async {
        if let code = classCode, let uid {
            let classRef = db.collection("classes").document(code)
            // Take the plant out first, while the rules still see this student as a member.
            try? await classRef.collection("plants").document(uid).delete()
            try? await classRef.collection("members").document(uid).delete()
        }
        stopListening()
        classCode = nil
        className = nil
        members = []
        entries = []
        plants = []
        plantsError = nil
        errorMessage = nil
        UserDefaults.standard.removeObject(forKey: savedCodeKey)
    }

    func addEntry(plantName: String, kind: CareEntry.Kind, note: String, photo: UIImage? = nil) throws {
        guard let code = classCode, let uid else { throw ClassError.notInClass }

        let entry = CareEntry(
            authorID: uid,
            authorNickname: myNickname ?? "Student",
            plantName: plantName,
            kind: kind,
            note: note,
            createdAt: .now,
            thumbnail: photo.flatMap(Self.makeThumbnail)
        )
        _ = try db.collection("classes").document(code)
            .collection("entries").addDocument(from: entry)
    }

    /// Posts an app update to the timeline (joined, fully grown, died) the first time only.
    /// The doc ID is fixed per event, so even a retry can't post it twice.
    func postEventOnce(_ kind: CareEntry.Kind, plantName: String, note: String, key: String,
                       nickname: String? = nil) {
        guard let code = classCode, let uid else { return }
        let docID = "\(kind.rawValue)-\(uid)-\(key)"
        let token = "\(code)/\(docID)"
        var posted = Set(UserDefaults.standard.stringArray(forKey: postedEventsKey) ?? [])
        guard !posted.contains(token) else { return }
        posted.insert(token)
        UserDefaults.standard.set(Array(posted), forKey: postedEventsKey)

        let entry = CareEntry(authorID: uid,
                              authorNickname: nickname ?? myNickname ?? "Student",
                              plantName: plantName,
                              kind: kind,
                              note: note,
                              createdAt: .now,
                              thumbnail: nil)
        let ref = db.collection("classes").document(code).collection("entries").document(docID)
        Task {
            do { try await ref.setData(Firestore.Encoder().encode(entry)) }
            catch {
                // Let it try again next time.
                var again = Set(UserDefaults.standard.stringArray(forKey: postedEventsKey) ?? [])
                again.remove(token)
                UserDefaults.standard.set(Array(again), forKey: postedEventsKey)
            }
        }
    }

    /// Posts an app update to the timeline that can happen more than once
    /// (bringing a plant to the class garden, swapping it for another).
    func postEvent(_ kind: CareEntry.Kind, plantName: String, note: String = "") {
        guard let code = classCode, let uid else { return }
        let entry = CareEntry(authorID: uid,
                              authorNickname: myNickname ?? "Student",
                              plantName: plantName,
                              kind: kind,
                              note: note,
                              createdAt: .now,
                              thumbnail: nil)
        let ref = db.collection("classes").document(code).collection("entries").document()
        Task { try? await ref.setData(Firestore.Encoder().encode(entry)) }
    }

    /// Deletes one of this student's own timeline posts.
    func deleteEntry(_ entry: CareEntry) {
        guard let code = classCode, let uid, let id = entry.id, entry.authorID == uid else { return }
        let ref = db.collection("classes").document(code).collection("entries").document(id)
        Task { try? await ref.delete() }
    }

    /// Adds, changes or takes back this student's reaction on a classmate's update.
    /// Tapping the same emoji again takes it back.
    func react(to entry: CareEntry, with emoji: String) {
        guard let code = classCode, let uid, let id = entry.id, entry.authorID != uid else { return }
        let ref = db.collection("classes").document(code).collection("entries").document(id)
        let value: Any
        if entry.reactions?[uid] == emoji {
            value = FieldValue.delete()
        } else {
            value = emoji
        }
        Task { try? await ref.updateData(["reactions.\(uid)": value]) }
    }

    /// Puts this student's plant in the class garden, or updates it. The doc ID is their uid,
    /// so bringing a different plant replaces the old one.
    func putMyPlant(_ plant: ClassPlant) async throws {
        guard let code = classCode, let uid else { throw ClassError.notInClass }
        try await db.collection("classes").document(code)
            .collection("plants").document(uid)
            .setData(Firestore.Encoder().encode(plant))
    }

    /// Takes this student's plant out of the class garden.
    func removeMyPlant() async throws {
        guard let code = classCode, let uid else { throw ClassError.notInClass }
        try await db.collection("classes").document(code)
            .collection("plants").document(uid).delete()
    }

    func entries(for memberID: String) -> [CareEntry] {
        entries.filter { $0.authorID == memberID }
    }

    private func addSelfAsMember(code: String, nickname: String, avatar: String) async throws {
        guard let uid else { throw ClassError.notSignedIn }
        let member = Member(nickname: nickname, avatar: avatar, joinedAt: .now)
        try await db.collection("classes").document(code)
            .collection("members").document(uid)
            .setData(Firestore.Encoder().encode(member))
    }

    private func enter(code: String) async throws {
        let snapshot = try await db.collection("classes").document(code).getDocument()
        guard snapshot.exists else {
            UserDefaults.standard.removeObject(forKey: savedCodeKey)
            throw ClassError.classNotFound
        }
        className = try? snapshot.data(as: ClassGroup.self).name
        classCode = code
        UserDefaults.standard.set(code, forKey: savedCodeKey)
        startListening(code: code)
    }

    // Live listeners: when anyone in the class posts, every phone updates.
    // If a listener is refused or drops, it reconnects automatically.
    private func startListening(code: String) {
        stopListening()
        let classRef = db.collection("classes").document(code)

        listeners.append(
            classRef.collection("members")
                .order(by: "joinedAt")
                .addSnapshotListener { [weak self] snapshot, error in
                    Task { @MainActor in
                        guard let self else { return }
                        if let error {
                            self.errorMessage = error.localizedDescription
                            self.retryListening(code: code)
                            return
                        }
                        self.errorMessage = nil
                        self.members = snapshot?.documents.compactMap { try? $0.data(as: Member.self) } ?? []
                    }
                }
        )

        listeners.append(
            classRef.collection("entries")
                .order(by: "createdAt", descending: true)
                .limit(to: 200)
                .addSnapshotListener { [weak self] snapshot, error in
                    Task { @MainActor in
                        guard let self else { return }
                        if let error {
                            self.errorMessage = error.localizedDescription
                            self.retryListening(code: code)
                            return
                        }
                        self.entries = snapshot?.documents.compactMap { try? $0.data(as: CareEntry.self) } ?? []
                    }
                }
        )

        listenToPlants(code: code)
    }

    /// The class garden has its own listener, so if it fails (say the Firestore rules don't
    /// allow `plants` yet) the classmates list and timeline keep working. It retries slowly.
    private func listenToPlants(code: String) {
        plantsListener?.remove()
        plantsListener = db.collection("classes").document(code).collection("plants")
            .order(by: "sharedAt")
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let error {
                        self.plants = []
                        self.plantsError = error.localizedDescription
                        self.plantsRetryTask?.cancel()
                        self.plantsRetryTask = Task { [weak self] in
                            try? await Task.sleep(for: .seconds(15))
                            guard let self, !Task.isCancelled, self.classCode == code else { return }
                            self.listenToPlants(code: code)
                        }
                        return
                    }
                    self.plantsError = nil
                    self.plants = snapshot?.documents.compactMap { try? $0.data(as: ClassPlant.self) } ?? []
                }
            }
    }

    private func retryListening(code: String) {
        guard retryTask == nil else { return }
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self else { return }
            self.retryTask = nil
            if self.classCode == code { self.startListening(code: code) }
        }
    }

    private func stopListening() {
        retryTask?.cancel()
        retryTask = nil
        listeners.forEach { $0.remove() }
        listeners.removeAll()
        plantsRetryTask?.cancel()
        plantsRetryTask = nil
        plantsListener?.remove()
        plantsListener = nil
    }

    // Codes look like "KLM-482": 3 letters with no vowels (so they can't spell words)
    // and 3 digits, skipping look-alikes like 0/O and 1/I.
    nonisolated static func makeCode() -> String {
        let letters = Array("BCDFGHJKLMNPQRSTVWXZ")
        let digits = Array("23456789")
        let blockedLetters: Set<String> = ["FCK", "FKK", "KKK", "WTF", "STD", "DCK", "CNT",
                                           "FGT", "NGR", "PNS", "SHT", "TTS", "KYS", "KMS",
                                           "CCK", "SXX", "XXX", "GTF", "PSS"]
        while true {
            let l = String((0..<3).map { _ in letters.randomElement()! })
            let d = String((0..<3).map { _ in digits.randomElement()! })
            if blockedLetters.contains(l) || d.contains("69") || d == "666" || d == "420" { continue }
            return l + "-" + d
        }
    }

    // Turns whatever a kid types ("klm482", "KLM 482", "klm-482") into "KLM-482".
    nonisolated static func formatCode(_ raw: String) -> String {
        let s = String(raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(6))
        return s.count > 3 ? String(s.prefix(3)) + "-" + String(s.dropFirst(3)) : s
    }

    static func makeThumbnail(_ image: UIImage) -> Data? {
        let maxSide: CGFloat = 480
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.6)
    }
}
