//
//  ClassPage.swift
//  plantlife
//
//  The class page: "Go to class garden" and "See classmates" tiles, the class timeline
//  (posts, plus joined / fully grown / died updates) with emoji reactions, the
//  classmates list, and the "Show class code" popup from the ... menu.
//

import SwiftUI
import SwiftData

struct ClassFeedView: View {
    @EnvironmentObject private var classService: ClassService
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \GardenPlant.datePlanted) private var allPlants: [GardenPlant]
    @State private var showingNewEntry = false
    @State private var showingGarden = false
    @State private var showingClassmates = false
    @State private var showingCode = false

    var body: some View {
        List {
            // Two big buttons: the class garden and the classmates list.
            Section {
                HStack(spacing: 12) {
                    Button { showingGarden = true } label: {
                        ClassTile(title: "Go to class garden",
                                  subtitle: classService.plants.count == 1 ? "1 plant" : "\(classService.plants.count) plants") {
                            Image(systemName: "leaf.fill")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .frame(width: 48, height: 48)
                                .background(Theme.leaf, in: Circle())
                        }
                    }
                    .buttonStyle(.plain)

                    Button { showingClassmates = true } label: {
                        ClassTile(title: "See classmates",
                                  subtitle: classService.members.count == 1 ? "1 classmate" : "\(classService.members.count) classmates") {
                            HStack(spacing: -12) {
                                ForEach(classService.members.prefix(4)) { member in
                                    Text(member.avatar)
                                        .font(.title2)
                                        .frame(width: 44, height: 44)
                                        .background(Theme.background, in: Circle())
                                        .overlay(Circle().stroke(Theme.card, lineWidth: 3))
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section {
                if classService.entries.isEmpty {
                    Text("No updates yet. Tap Post to share what you did for your plant.")
                        .foregroundStyle(.secondary)
                }
                ForEach(classService.entries) { entry in
                    EntryRow(entry: entry,
                             avatar: avatar(for: entry),
                             myID: classService.uid,
                             onReact: { emoji in classService.react(to: entry, with: emoji) })
                        // Slide your own post to the left to delete it.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if entry.authorID == classService.uid {
                                Button(role: .destructive) {
                                    withAnimation { classService.deleteEntry(entry) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                }
            } header: {
                HStack {
                    Text("Class timeline")
                    Spacer()
                    Button {
                        showingNewEntry = true
                    } label: {
                        Label("Post", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .tint(Theme.leaf)
                }
                .textCase(nil)
            }

            if let error = classService.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Button("Show class code",){
                    showingCode = true
                }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Leave class", role: .destructive) {
                    Task { await leave() }
                }
            }
        }
        .navigationDestination(isPresented: $showingGarden) {
            ClassGardenView()
        }
        .navigationDestination(isPresented: $showingClassmates) {
            ClassmatesView()
        }
        .sheet(isPresented: $showingNewEntry) {
            NewEntrySheet()
        }
        .sheet(isPresented: $showingCode) {
            ClassCodeSheet(code: classService.classCode ?? "", className: classService.className ?? "your class")
                .presentationDetents([.medium])
        }
        .task(id: classService.classCode) {
            guard let code = classService.classCode else { return }
            // A plant left in a different class (from before joining this one) comes home.
            var changed = false
            for plant in allPlants where plant.isInClassroom && plant.classroomCode != code {
                plant.comeHome(neighbors: allPlants, evenIfFull: true)
                changed = true
            }
            if changed { try? modelContext.save() }
            // Keep an eye on my class plant: post "fully grown" or "died" to the timeline (once each).
            while !Task.isCancelled {
                BugRules.update(allPlants)
                if let mine = allPlants.first(where: { $0.classroomCode == code }) {
                    classService.postMilestones(for: mine)
                }
                do { try await Task.sleep(for: .seconds(10)) } catch { break }
            }
        }
        // Back on the feed: show the app's "Back to garden" link again.
        .onAppear { classService.classSubpageOpen = false }
    }

    /// Leaving the class sends your class plant back to your garden.
    private func leave() async {
        for plant in allPlants where plant.isInClassroom {
            plant.comeHome(neighbors: allPlants, evenIfFull: true)
        }
        try? modelContext.save()
        await classService.leaveClass()
    }

    private func avatar(for entry: CareEntry) -> String {
        classService.members.first { $0.id == entry.authorID }?.avatar ?? "🌱"
    }
}

/// One of the two big buttons at the top of the class page.
struct ClassTile<Preview: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let preview: Preview

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            preview
                .frame(height: 48, alignment: .leading)
            Spacer(minLength: 12)
            Text(title)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Everyone in the class, with their emoji and plant.
struct ClassmatesView: View {
    @EnvironmentObject private var classService: ClassService

    var body: some View {
        List {
            Section {
                ForEach(classService.members) { member in
                    HStack(spacing: 14) {
                        Text(member.avatar)
                            .font(.system(size: 34))
                            .frame(width: 52, height: 52)
                            .background(Theme.background, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(member.nickname).font(.headline)
                                if member.id != nil && member.id == classService.uid {
                                    Text("(you)").foregroundStyle(.secondary)
                                }
                            }
                            if let plant = classService.plants.first(where: { $0.id != nil && $0.id == member.id }) {
                                Label("Brought \(plant.displayName) to the class garden", systemImage: "leaf.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.leaf)
                            } else {
                                Text("Joined \(member.joinedAt.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text(classService.members.count == 1 ? "1 classmate" : "\(classService.members.count) classmates")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Classmates")
        .navigationBarTitleDisplayMode(.inline)
        // Hides the app's "Back to garden" link here; the back button returns to the class page.
        .onAppear { classService.classSubpageOpen = true }
    }
}

/// The popup from "Show class code" in the ... menu.
struct ClassCodeSheet: View {
    let code: String
    let className: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("Share this code so classmates can join \(className).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Text(code)
                    .font(.system(size: 46, weight: .bold, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(.vertical, 18)
                    .frame(maxWidth: .infinity)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .accessibilityLabel("Class code \(code.map { String($0) }.joined(separator: " "))")
                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = code
                        copied = true
                    } label: {
                        Label(copied ? "Copied!" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    ShareLink(item: "Join my PlantLife class with code \(code)") {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
                .tint(Theme.leaf)
                Spacer(minLength: 0)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle("Class code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct ReactionCount: Identifiable {
    let emoji: String
    let count: Int
    var id: String { emoji }
}

struct EntryRow: View {
    let entry: CareEntry
    let avatar: String
    /// The signed-in student (they can react to classmates' updates, not their own).
    var myID: String? = nil
    var onReact: (String) -> Void = { _ in }

    private var isMine: Bool { myID != nil && entry.authorID == myID }
    private var myReaction: String? { myID.flatMap { entry.reactions?[$0] } }
    private var reactionCounts: [ReactionCount] {
        let all = Array((entry.reactions ?? [:]).values)
        return ClassService.reactionChoices.compactMap { emoji in
            let count = all.filter { $0 == emoji }.count
            return count > 0 ? ReactionCount(emoji: emoji, count: count) : nil
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(avatar).font(.title)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.authorNickname).bold()
                        Text(entry.createdAt.formatted(.relative(presentation: .named)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    reactions
                }
                headline
                    .font(.subheadline)
                if !entry.note.isEmpty && !entry.kind.isEvent {
                    Text(entry.note)
                }
                if let data = entry.thumbnail, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var headline: some View {
        switch entry.kind {
        case .joined:
            Label("Joined the class!", systemImage: entry.kind.symbol)
                .foregroundStyle(.orange)
        case .grown:
            Label("\(entry.plantName) is fully grown!", systemImage: entry.kind.symbol)
                .foregroundStyle(Theme.leaf)
        case .died:
            Label(entry.note.isEmpty ? "\(entry.plantName) died" : "\(entry.plantName) died: \(entry.note.lowercased())",
                  systemImage: entry.kind.symbol)
                .foregroundStyle(.secondary)
        case .added:
            Label("Brought \(entry.plantName) to the class garden", systemImage: entry.kind.symbol)
                .foregroundStyle(Theme.leaf)
        case .swapped:
            Label(entry.note.isEmpty ? "Swapped in \(entry.plantName)" : "Swapped \(entry.note) for \(entry.plantName)",
                  systemImage: entry.kind.symbol)
                .foregroundStyle(Theme.leaf)
        default:
            Label("\(entry.kind.title) · \(entry.plantName)", systemImage: entry.kind.symbol)
                .foregroundStyle(.green)
        }
    }

    /// Emoji reactions in the top-right corner, plus a button to react (on classmates' updates).
    private var reactions: some View {
        HStack(spacing: 4) {
            ForEach(reactionCounts) { item in
                Text(item.count > 1 ? "\(item.emoji)\(item.count)" : item.emoji)
                    .font(.footnote)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(item.emoji == myReaction ? Theme.leaf.opacity(0.2) : Color.secondary.opacity(0.12),
                                in: Capsule())
            }
            if !isMine && myID != nil && entry.id != nil {
                Menu {
                    ForEach(ClassService.reactionChoices, id: \.self) { emoji in
                        Button {
                            onReact(emoji)
                        } label: {
                            Text(emoji == myReaction ? "\(emoji)  (tap to take back)" : emoji)
                        }
                    }
                } label: {
                    Image(systemName: myReaction == nil ? "face.smiling" : "face.smiling.inverse")
                        .font(.title3)
                        .foregroundStyle(myReaction == nil ? Color.secondary : Theme.leaf)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(myReaction == nil ? "React" : "Change your reaction")
            }
        }
    }
}
