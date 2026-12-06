import SwiftUI
import SwiftData
import Combine
import PhotosUI

struct ClassroomView: View {
    @EnvironmentObject private var classService: ClassService

    var body: some View {
        NavigationStack {
            Group {
                if classService.classCode == nil {
                    JoinClassView()
                } else {
                    ClassFeedView()
                }
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 4, for: .scrollContent)
            .listSectionSpacing(.compact)
            .background(Theme.background)
            .navigationTitle(classService.className ?? "Classroom")
            .toolbarTitleDisplayMode(.inlineLarge)
        }
        // Already in a class? The tour shows the class page instead of the join form.
        .onChange(of: TutorialController.shared.step, initial: true) { _, step in
            if classService.classCode != nil, step == .classJoin {
                TutorialController.shared.go(to: .alreadyInClass)
            }
        }
        // The tour's class stop: show the page on its own for a moment, then bring in the note.
        .task(id: TutorialController.shared.step) {
            let tutorial = TutorialController.shared
            guard tutorial.isShowing(.classJoin, .alreadyInClass), tutorial.isShowingPage else { return }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.3)) { tutorial.isShowingPage = false }
        }
    }
}

private let avatarChoices = ["🌱", "🌵", "🌻", "🌿", "🍄", "🌸", "🌳", "🪴"]

struct JoinClassView: View {
    @EnvironmentObject private var classService: ClassService
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \GardenPlant.datePlanted) private var allPlants: [GardenPlant]
    /// A plant still marked as in a class garden (say the class was deleted, or couldn't reconnect).
    private var plantsAwayInClass: [GardenPlant] { allPlants.filter(\.isInClassroom) }

    enum Mode: String, CaseIterable, Identifiable {
        case join = "Join a class"
        case create = "Start a class"
        var id: Self { self }
    }

    @State private var mode: Mode = .join
    @AppStorage("classNickname") private var nickname = ""
    @AppStorage("classAvatar") private var avatar = "🌱"
    @State private var code = ""
    @State private var className = ""
    @State private var isWorking = false
    @State private var errorText: String?

    private var canSubmit: Bool {
        guard !isWorking, !nickname.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        switch mode {
        case .join:   return code.count == 7
        case .create: return !className.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    var body: some View {
        Form {
            ForEach(plantsAwayInClass) { plant in
                Section {
                    Button {
                        plant.comeHome(neighbors: allPlants, evenIfFull: true)
                        try? modelContext.save()
                    } label: {
                        Label("Bring \(plant.displayName) back to my garden", systemImage: "house")
                    }
                } footer: {
                    Text("\(plant.displayName) is still in class \(plant.classroomCode). Rejoin that class to keep it there, or bring it home.")
                }
            }

            Section {
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Section("You") {
                TextField("Please enter your name", text: $nickname)
                    .textInputAutocapitalization(.words)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(avatarChoices, id: \.self) { choice in
                            Text(choice)
                                .font(.largeTitle)
                                .padding(6)
                                .background(Circle().fill(choice == avatar ? Color.green.opacity(0.25) : .clear))
                                .onTapGesture { avatar = choice }
                        }
                    }
                }
            }

            if mode == .join {
                Section("Class code") {
                    TextField("e.g. KLM-482", text: $code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.title2.monospaced())
                        .onChange(of: code) { _, newValue in
                            let cleaned = ClassService.formatCode(newValue)
                            if cleaned != newValue { code = cleaned }
                        }
                }
            } else {
                Section("Class name") {
                    TextField("e.g. Room 12 Plant Lab", text: $className)
                }
            }

            Section {
                Button {
                    Task { await submit() }
                } label: {
                    HStack {
                        Spacer()
                        if isWorking {
                            ProgressView()
                        } else {
                            Text(mode == .join ? "Join class" : "Create class").bold()
                        }
                        Spacer()
                    }
                }
                .disabled(!canSubmit)
            }
        }
        // The tour shows how to join, so it needs the join form, not the start-a-class one.
        .onChange(of: TutorialController.shared.step, initial: true) { _, step in
            if step?.section == .classroom, mode != .join { mode = .join }
        }
        .scrollDisabled(TutorialController.shared.isActive)
        .onAppear { classService.classSubpageOpen = false }
        .alert("Something went wrong",
               isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorText ?? "")
        }
    }

    private func submit() async {
        isWorking = true
        defer { isWorking = false }
        let name = nickname.trimmingCharacters(in: .whitespaces)
        do {
            switch mode {
            case .join:
                try await classService.joinClass(code: code, nickname: name, avatar: avatar)
            case .create:
                _ = try await classService.createClass(
                    name: className.trimmingCharacters(in: .whitespaces),
                    nickname: name,
                    avatar: avatar
                )
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct NewEntrySheet: View {
    /// When provided, save privately on this journal page instead of posting to class.
    var journalEntry: JournalEntry? = nil
    @EnvironmentObject private var classService: ClassService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var plantName = ""
    @State private var kind: CareEntry.Kind = .water
    @State private var note = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Plant") {
                    if let journalEntry {
                        Text(journalEntry.name)
                    } else {
                        TextField("Plant name", text: $plantName)
                    }
                }

                Section("What happened?") {
                    Picker("Type", selection: $kind) {
                        ForEach(CareEntry.Kind.postable, id: \.self) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    TextField(kind.prompt, text: $note, axis: .vertical)
                        .lineLimit(3...8)
                }

                Section("Photo (optional)") {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(photo == nil ? "Add a photo of your plant" : "Change photo", systemImage: "photo")
                    }
                    if let photo {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 200)
                    }
                }

                if let errorText {
                    Text(errorText).foregroundStyle(.red)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("New post")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Post") { post() }
                        .disabled(plantName.trimmingCharacters(in: .whitespaces).isEmpty)
                        .disabled(journalEntry != nil && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photo == nil)
                }
            }
            .onAppear {
                if let journalEntry {
                    plantName = journalEntry.name
                } else if plantName.isEmpty, let mine = classService.myClassPlant {
                    plantName = mine.displayName
                }
            }
            .onChange(of: photoItem) { _, item in
                Task {
                    if let data = try? await item?.loadTransferable(type: Data.self) {
                        photo = UIImage(data: data)
                    }
                }
            }
        }
    }

    private func post() {
        do {
            if let journalEntry {
                let previous = journalEntry.postsData
                let update = JournalPost(kind: kind.rawValue,
                                         note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                         photoData: photo?.jpegData(compressionQuality: 0.75))
                journalEntry.postsData = try JSONEncoder().encode(journalEntry.posts + [update])
                do { try modelContext.save() }
                catch {
                    journalEntry.postsData = previous
                    throw error
                }
                dismiss()
                return
            }
            try classService.addEntry(
                plantName: plantName.trimmingCharacters(in: .whitespaces),
                kind: kind,
                note: note,
                photo: photo
            )
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

extension CareEntry.Kind {
    var title: String {
        switch self {
        case .water:      return "Watered"
        case .photo:      return "Photo"
        case .problem:    return "Problem"
        case .reflection: return "Reflection"
        case .joined:     return "Joined the class"
        case .grown:      return "Fully grown"
        case .died:       return "Plant died"
        case .added:      return "Brought a plant"
        case .swapped:    return "Swapped plants"
        }
    }

    var symbol: String {
        switch self {
        case .water:      return "drop.fill"
        case .photo:      return "camera"
        case .problem:    return "exclamationmark.triangle"
        case .reflection: return "text.bubble"
        case .joined:     return "hand.wave.fill"
        case .grown:      return "sparkles"
        case .died:       return "leaf.fill"
        case .added:      return "plus.circle.fill"
        case .swapped:    return "arrow.left.arrow.right"
        }
    }

    var prompt: String {
        switch self {
        case .water:      return "Why did you water today? (e.g. soil was dry 2 cm down)"
        case .photo:      return "What do you notice about your plant today?"
        case .problem:    return "What happened? What do you think caused it? What did you do?"
        case .reflection: return "What have you learned? What would you do differently?"
        case .joined, .grown, .died, .added, .swapped: return ""
        }
    }
}
