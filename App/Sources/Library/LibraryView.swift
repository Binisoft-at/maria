import SwiftUI
import SwiftData
import MariaCore

struct LibraryView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Practice> { !$0.isArchived }) private var practices: [Practice]
    @Query(sort: \PracticeCollection.sortIndex) private var collections: [PracticeCollection]

    @State private var search = ""
    @State private var kinds: Set<PracticeKind> = []
    @State private var favoritesOnly = false
    @State private var bucket: DurationBucket = .any
    @State private var tag: String?
    @State private var selection = Set<PersistentIdentifier>()
    @State private var isSelecting = false
    @State private var confirmBulkDelete = false
    @AppStorage("library.sort") private var sortRaw = LibrarySort.smart.rawValue
    @AppStorage("library.group") private var groupRaw = LibraryGrouping.kind.rawValue
    @AppStorage("library.mode") private var modeRaw = LibraryMode.browse.rawValue
    @Namespace private var zoom

    private var sort: LibrarySort { LibrarySort(rawValue: sortRaw) ?? .smart }
    private var mode: LibraryMode { LibraryMode(rawValue: modeRaw) ?? .browse }
    private var hasFilters: Bool { !kinds.isEmpty || favoritesOnly || bucket != .any || tag != nil || app.libraryCollectionFilter != nil }
    /// Browse shows curated shelves; as soon as you search or filter, results appear as cards.
    private var isBrowsing: Bool { mode == .browse && search.isEmpty && !hasFilters && !isSelecting }
    private var visibleCollections: [PracticeCollection] { collections.filter { !$0.isHidden } }
    private var grouping: LibraryGrouping { LibraryGrouping(rawValue: groupRaw) ?? .kind }

    private var filtered: [Practice] {
        let base = practices.filter { p in
            (kinds.isEmpty || kinds.contains(p.kind))
                && (!favoritesOnly || p.isFavorite)
                && bucket.contains(p.durationSeconds)
                && (tag == nil || p.tags.contains { $0.caseInsensitiveCompare(tag ?? "") == .orderedSame })
                && (app.libraryCollectionFilter == nil || p.collectionList.contains { $0.name == app.libraryCollectionFilter })
                && p.matches(search: search)
        }
        return LibraryOrganizer.sort(base, by: sort)
    }

    private var availableKinds: [PracticeKind] {
        let present = Set(practices.map(\.kind))
        return PracticeKind.allCases.filter { present.contains($0) }
    }

    private var allTags: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for p in practices {
            for t in p.tags where !seen.contains(t.lowercased()) {
                seen.insert(t.lowercased())
                result.append(t)
            }
        }
        return result.sorted()
    }

    var body: some View {
        // Filtered once per update (the shelves in Browse don't need it at all).
        let results = isBrowsing ? practices : filtered
        let groups = isBrowsing ? [] : LibraryOrganizer.group(results, by: grouping)
        Group {
            if isBrowsing {
                browseView
            } else if mode != .list && !isSelecting {
                gridView(groups)
            } else {
                listView(groups)
            }
        }
        .searchable(text: $search, prompt: "Practices, tags, collections")
        .navigationTitle(app.libraryCollectionFilter ?? String(localized: "Library"))
        .navigationDestination(for: Practice.self) { practice in
            PracticeDetailView(practice: practice)
                .zoomDestination(id: practice.persistentModelID, in: zoom)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if !isBrowsing { filterBar }
        }
        .toolbar { toolbarContent }
        .overlay {
            if results.isEmpty && !practices.isEmpty {
                if search.isEmpty {
                    // Only filters are active: say so and offer the way out.
                    ContentUnavailableView {
                        Label { Text(verbatim: tr("Nothing matches these filters", "Nichts passt zu diesen Filtern")) } icon: { Image(systemName: "line.3.horizontal.decrease.circle") }
                    } actions: {
                        Button(String(localized: "Clear filters")) { clearFilters() }
                            .buttonStyle(.glassProminent)
                    }
                } else {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
        .confirmationDialog(
            Text(verbatim: selection.count == 1 ? tr("Delete 1 practice?", "1 Übung löschen?") : tr("Delete \(selection.count) practices?", "\(selection.count) Übungen löschen?")),
            isPresented: $confirmBulkDelete,
            titleVisibility: .visible
        ) {
            Button(tr("Delete", "Löschen"), role: .destructive) {
                selectedPractices.forEach { PracticeActions.remove($0, context: context) }
                finishBulk()
            }
        } message: {
            Text(verbatim: tr("Your own practices disappear from all your devices; built-in ones are only hidden (restore them in Settings).",
                              "Eigene Übungen verschwinden von all deinen Geräten; mitgelieferte werden nur ausgeblendet (in den Einstellungen wiederherstellbar)."))
        }
    }

    private func clearFilters() {
        kinds = []
        favoritesOnly = false
        bucket = .any
        tag = nil
        app.libraryCollectionFilter = nil
    }

    // MARK: Filter bar

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if let name = app.libraryCollectionFilter {
                        FilterChip(title: name, symbol: "xmark.circle.fill", isOn: true, tint: Palette.dusk.middle) {
                            app.libraryCollectionFilter = nil
                        }
                    }
                    FilterChip(title: String(localized: "Favorites"), symbol: "heart", isOn: favoritesOnly, tint: .pink) { favoritesOnly.toggle() }
                    Menu {
                        Picker("Length", selection: $bucket) {
                            ForEach(DurationBucket.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        Label(bucket == .any ? String(localized: "Length") : bucket.title, systemImage: "clock")
                            .font(.subheadline)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .foregroundStyle(bucket == .any ? Color.primary : Color.white)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(bucket == .any ? .regular.interactive() : .regular.tint(.teal).interactive(), in: .capsule)
                    if !allTags.isEmpty {
                        Menu {
                            Button("All tags") { tag = nil }
                            ForEach(allTags, id: \.self) { t in Button("#\(t)") { tag = t } }
                        } label: {
                            Label(tag.map { "#\($0)" } ?? String(localized: "Tags"), systemImage: "number")
                                .font(.subheadline)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .foregroundStyle(tag == nil ? Color.primary : Color.white)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(tag == nil ? .regular.interactive() : .regular.tint(.indigo).interactive(), in: .capsule)
                    }
                    ForEach(availableKinds) { kind in
                        FilterChip(title: kind.pluralTitle, symbol: kind.symbol, isOn: kinds.contains(kind), tint: kind.tint) {
                            if kinds.contains(kind) { kinds.remove(kind) } else { kinds.insert(kind) }
                            Haptics.play(.selection)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
        }
    }

    // MARK: Browse

    private static let browseOrder: [PracticeKind] = [.breakProtocol, .breathing, .mindfulness, .meditation, .sleep, .bodyScan, .visualization, .prayer, .anchor, .movement, .focus, .timer, .custom]

    private var browseView: some View {
        let featured = ["ultra-rest-short", "ultra-rest-long"].compactMap { id in practices.first { $0.externalID == id } }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 34) {
                if featured.count == 2 {
                    VStack(alignment: .leading, spacing: 14) {
                        ShelfHeader(title: "Ultra-Rest", subtitle: String(localized: "Your break protocol between work blocks"))
                        HStack(spacing: 14) {
                            ForEach(featured) { practice in
                                NavigationLink(value: practice) {
                                    ArtCard(practice: practice, size: .regular)
                                        .zoomSource(id: practice.persistentModelID, in: zoom)
                                }
                                .buttonStyle(PressableCardStyle())
                                .contextMenu { PracticeContextMenu(practice: practice) }
                            }
                        }
                    }
                }
                if !visibleCollections.isEmpty {
                    collectionShelf
                }
                ForEach(Self.browseOrder) { kind in
                    let items = LibraryOrganizer.sort(practices.filter { $0.kind == kind && !featured.contains($0) }, by: .smart)
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            ShelfHeader(title: kind.pluralTitle, subtitle: shelfSubtitle(items), actionTitle: String(localized: "See all")) {
                                withAnimation(.snappy) { kinds = [kind] }
                            }
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 14) {
                                    ForEach(items) { practice in
                                        NavigationLink(value: practice) {
                                            ArtCard(practice: practice, size: .compact)
                                                .frame(width: 168)
                                                .zoomSource(id: practice.persistentModelID, in: zoom)
                                        }
                                        .buttonStyle(PressableCardStyle())
                                        .contextMenu { PracticeContextMenu(practice: practice) }
                                        .shelfScrollTransition()
                                    }
                                }
                                .padding(.vertical, 8)
                            }
                            .scrollClipDisabled()
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(alignment: .top) { AmbientAura(palette: .dusk, height: 360) }
    }

    // MARK: Layouts

    private func gridView(_ groups: [PracticeGroup]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if app.libraryCollectionFilter == nil && search.isEmpty && !visibleCollections.isEmpty {
                    collectionShelf
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 14) {
                        if !group.title.isEmpty {
                            Text(group.title).font(.displayTitle2)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14)], spacing: 14) {
                            ForEach(group.items) { practice in
                                NavigationLink(value: practice) {
                                    ArtCard(practice: practice, size: .regular)
                                        .zoomSource(id: practice.persistentModelID, in: zoom)
                                }
                                .buttonStyle(PressableCardStyle())
                                .contextMenu { PracticeContextMenu(practice: practice) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 120)
        }
    }

    private var collectionShelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            ShelfHeader(title: String(localized: "Collections"), actionTitle: String(localized: "New")) { app.sheet = .newCollection }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(visibleCollections) { collection in
                        Button {
                            app.libraryCollectionFilter = collection.name
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: collection.symbol)
                                Text(collection.name).font(.subheadline.weight(.semibold))
                                Text("\(collection.practiceList.count)").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.tint(collection.palette.middle.opacity(0.25)).interactive(), in: .capsule)
                        .contextMenu {
                            Button(role: .destructive) {
                                LibraryService.remove(collection, in: context)
                            } label: { Label("Delete collection", systemImage: "trash") }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollClipDisabled()
        }
    }

    private func listView(_ groups: [PracticeGroup]) -> some View {
        List(selection: $selection) {
            ForEach(groups) { group in
                Section(group.title) {
                    ForEach(group.items) { practice in
                        NavigationLink(value: practice) {
                            PracticeRow(practice: practice)
                                .zoomSource(id: practice.persistentModelID, in: zoom)
                        }
                        .tag(practice.persistentModelID)
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button { practice.isFavorite.toggle(); try? context.save() } label: {
                                Label("Favorite", systemImage: practice.isFavorite ? "heart.slash" : "heart")
                            }
                            .tint(.pink)
                            Button { practice.isPinned.toggle(); try? context.save() } label: {
                                Label("Pin", systemImage: practice.isPinned ? "pin.slash" : "pin")
                            }
                            .tint(.orange)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) { PracticeActions.remove(practice, context: context) } label: {
                                // Built-ins are only hidden (restore in Settings).
                                Label(practice.source == .builtIn ? "Hide" : "Delete", systemImage: practice.source == .builtIn ? "eye.slash" : "trash")
                            }
                            Button { app.play(practice, context: context) } label: { Label("Play", systemImage: "play.fill") }
                                .tint(practice.palette.middle)
                        }
                        .contextMenu { PracticeContextMenu(practice: practice) }
                    }
                }
            }
        }
        .selectionMode(isSelecting)
    }

    // MARK: Toolbar

    /// "4 practices · 2–16 min" (or a single length when they are all alike).
    private func shelfSubtitle(_ items: [Practice]) -> String {
        let minutes = items.map { max(1, Int(($0.durationSeconds / 60).rounded())) }
        let lo = minutes.min() ?? 1, hi = minutes.max() ?? 1
        let count = items.count == 1 ? String(localized: "1 practice") : String(localized: "\(items.count) practices")
        return lo == hi ? String(localized: "\(count) · \(lo) min") : String(localized: "\(count) · \(lo)–\(hi) min")
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker("Sort", selection: $sortRaw) {
                    ForEach(LibrarySort.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("Group", selection: $groupRaw) {
                    ForEach(LibraryGrouping.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("View", selection: $modeRaw) {
                    ForEach(LibraryMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                }
                Section {
                    Toggle(isOn: $isSelecting) { Label("Select multiple", systemImage: "checkmark.circle") }
                }
                if hasFilters {
                    Button("Clear filters", role: .destructive) { clearFilters() }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
            }
            .accessibilityLabel("Sort, group and filter")
        }
        ToolbarItem(placement: .primaryAction) { CreateMenu() }
        if isSelecting && !selection.isEmpty {
            ToolbarItem(placement: bulkPlacement) {
                bulkMenu
            }
        }
    }

    private var bulkPlacement: ToolbarItemPlacement {
        #if os(iOS)
        return .bottomBar
        #else
        return .primaryAction
        #endif
    }

    private var selectedPractices: [Practice] {
        practices.filter { selection.contains($0.persistentModelID) }
    }

    private var bulkMenu: some View {
        Menu {
            Button { selectedPractices.forEach { $0.isFavorite = true }; finishBulk() } label: { Label("Favorite", systemImage: "heart") }
            Button { selectedPractices.forEach { $0.isPinned = true }; finishBulk() } label: { Label("Pin", systemImage: "pin") }
            Menu("Priority") {
                ForEach([3, 2, 1, 0], id: \.self) { p in
                    Button([String(localized: "None"), String(localized: "Low"), String(localized: "Medium"), String(localized: "High")][p]) { selectedPractices.forEach { $0.priority = p }; finishBulk() }
                }
            }
            Menu("Add to collection") {
                ForEach(visibleCollections) { collection in
                    Button(collection.name) {
                        for p in selectedPractices where !p.collectionList.contains(where: { $0 === collection }) {
                            p.collections = (p.collections ?? []) + [collection]
                        }
                        finishBulk()
                    }
                }
            }
            ShareLink(item: LazyCSV.practices(selectedPractices, name: "maria-selection"), preview: SharePreview("Maria practices")) {
                Label("Export CSV", systemImage: "square.and.arrow.up")
            }
            Button(role: .destructive) {
                confirmBulkDelete = true
            } label: { Label("Delete", systemImage: "trash") }
        } label: {
            Label("\(selection.count) selected", systemImage: "ellipsis.circle")
        }
    }

    private func finishBulk() {
        try? context.save()
        app.show(String(localized: "Updated \(selection.count) practices"))
        selection.removeAll()
        isSelecting = false
    }
}

/// iOS search tab: searches practices, anchors and the journal at once.
struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Practice> { !$0.isArchived }) private var practices: [Practice]
    @Query private var situations: [Situation]
    @Query(sort: \SessionLog.startedAt, order: .reverse) private var logs: [SessionLog]
    @State private var query = ""

    var body: some View {
        List {
            if query.isEmpty {
                Section("Try") {
                    ForEach([String(localized: "sleep"), String(localized: "break"), String(localized: "breath"), String(localized: "anger"), String(localized: "morning"), String(localized: "prayer")], id: \.self) { s in
                        Button { query = s } label: { Label(s.capitalized, systemImage: "magnifyingglass") }
                    }
                }
            } else {
                let matchingPractices = practices.filter { $0.matches(search: query) }
                if !matchingPractices.isEmpty {
                    Section("Practices") {
                        ForEach(matchingPractices) { p in
                            NavigationLink(value: p) { PracticeRow(practice: p) }
                                .contextMenu { PracticeContextMenu(practice: p) }
                        }
                    }
                }
                let matchingSituations = situations.filter { !$0.isHidden && ($0.title.localizedCaseInsensitiveContains(query) || $0.detail.localizedCaseInsensitiveContains(query)) }
                if !matchingSituations.isEmpty {
                    Section("Anchors") {
                        ForEach(matchingSituations) { s in
                            NavigationLink(value: s) { Label(s.title, systemImage: s.symbol) }
                        }
                    }
                }
                let matchingLogs = logs.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.note.localizedCaseInsensitiveContains(query) }.prefix(20)
                if !matchingLogs.isEmpty {
                    Section("Journal") {
                        ForEach(Array(matchingLogs)) { log in
                            Button { app.sheet = .logEntry(log) } label: { LogRow(log: log) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Search everything")
        .navigationDestination(for: Practice.self) { PracticeDetailView(practice: $0) }
        .navigationDestination(for: Situation.self) { SituationDetailView(situation: $0) }
    }
}

private extension View {
    @ViewBuilder
    func selectionMode(_ active: Bool) -> some View {
        #if os(iOS)
        self.environment(\.editMode, .constant(active ? .active : .inactive))
        #else
        self
        #endif
    }
}
