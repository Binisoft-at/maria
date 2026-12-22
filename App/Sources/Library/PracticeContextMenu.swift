import SwiftUI
import SwiftData
import MariaCore

/// Shared context menu for every place a practice appears.
struct PracticeContextMenu: View {
    let practice: Practice
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \PracticeCollection.sortIndex) private var collections: [PracticeCollection]

    var body: some View {
        Button { app.play(practice, context: context) } label: {
            Label { Text(verbatim: tr("Start", "Starten")) } icon: { Image(systemName: "play.fill") }
        }
        Button { app.sheet = .editPractice(practice) } label: { Label("Edit", systemImage: "pencil") }
        Button { duplicate() } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        Divider()
        Button { practice.isFavorite.toggle(); save() } label: {
            Label(practice.isFavorite ? "Remove from Favorites" : "Favorite", systemImage: practice.isFavorite ? "heart.slash" : "heart")
        }
        Button { practice.isPinned.toggle(); save() } label: {
            Label(practice.isPinned ? "Unpin" : "Pin to Today", systemImage: practice.isPinned ? "pin.slash" : "pin")
        }
        Menu {
            Picker("Priority", selection: Binding(get: { practice.priority }, set: { practice.priority = $0; save() })) {
                Text("High").tag(3)
                Text("Medium").tag(2)
                Text("Low").tag(1)
                Text("None").tag(0)
            }
        } label: { Label("Priority", systemImage: "exclamationmark.circle") }
        Menu {
            Button("Later today (18:00)") { plan(hour: 18, dayOffset: 0) }
            Button("Tomorrow morning (07:00)") { plan(hour: 7, dayOffset: 1) }
            Button("Tomorrow evening (21:00)") { plan(hour: 21, dayOffset: 1) }
            Button("In a week") { plan(hour: 8, dayOffset: 7) }
            if practice.plannedAt != nil {
                Button("Clear plan", role: .destructive) { practice.plannedAt = nil; save() }
            }
        } label: { Label("Plan", systemImage: "calendar.badge.plus") }
        Menu {
            ForEach(collections.filter { !$0.isHidden }) { collection in
                Button {
                    toggle(collection)
                } label: {
                    if practice.collectionList.contains(where: { $0 === collection }) {
                        Label(collection.name, systemImage: "checkmark")
                    } else {
                        Text(collection.name)
                    }
                }
            }
            Divider()
            Button { app.sheet = .newCollection } label: { Label("New collection…", systemImage: "plus") }
        } label: { Label("Collections", systemImage: "square.stack") }
        ShareLink(item: LazyCSV.practices([practice], name: practice.title), preview: SharePreview(practice.title)) {
            Label("Share as CSV", systemImage: "square.and.arrow.up")
        }
        Divider()
        Button(role: .destructive) { remove() } label: {
            Label(practice.source == .builtIn ? "Hide" : "Delete", systemImage: "trash")
        }
    }

    private func save() { try? context.save() }

    private func plan(hour: Int, dayOffset: Int) {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: dayOffset, to: Date()) ?? Date()
        practice.plannedAt = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
        save()
    }

    private func toggle(_ collection: PracticeCollection) {
        var list = practice.collections ?? []
        if let index = list.firstIndex(where: { $0 === collection }) {
            list.remove(at: index)
        } else {
            list.append(collection)
        }
        practice.collections = list
        save()
    }

    private func duplicate() {
        let copy = Practice(spec: practice.spec.duplicated(), source: .custom)
        context.insert(copy)
        copy.collections = practice.collections
        save()
        app.show(String(localized: "Duplicated “\(practice.title)”"))
    }

    private func remove() {
        // Your own practices are gone on every device once deleted: RootView asks first.
        // Built-ins are only hidden and come back via Settings.
        guard practice.source == .builtIn else {
            app.practicePendingDeletion = practice
            return
        }
        PracticeActions.remove(practice, context: context)
        app.show(String(localized: "Hidden – restore in Settings"))
    }
}

enum PracticeActions {
    @MainActor
    static func remove(_ practice: Practice, context: ModelContext) {
        if practice.source == .builtIn {
            practice.isArchived = true
        } else {
            context.delete(practice)
        }
        try? context.save()
    }
}
