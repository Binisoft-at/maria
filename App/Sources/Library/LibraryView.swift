import SwiftUI
import SwiftData
import MariaCore

struct LibraryView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Practice> { !$0.isArchived }) private var practices: [Practice]
    @Query(sort: \PracticeCollection.sortIndex) private var collections: [PracticeCollection]
    @Query(sort: \Situation.sortIndex) private var situations: [Situation]

    /// What the search field shows; `search` follows it a moment later, so typing doesn't refilter on every key.
    @State private var searchText = ""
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
        .searchable(text: $searchText, prompt: "Practices, tags, collections")
        .task(id: searchText) {
            // Cleared: at once. Typing: once the keys pause.
            if !searchText.isEmpty {
                do { try await Task.sleep(nanoseconds: 150_000_000) } catch { return }
            }
            if search != searchText { search = searchText }
        }
        .navigationTitle(app.libraryCollectionFilter ?? String(localized: "Library"))
        .navigationDestination(for: Practice.self) { practice in
            PracticeDetailView(practice: practice)
                .zoomDestination(id: practice.persistentModelID, in: zoom)
        }
        .navigationDestination(for: Situation.self) { SituationDetailView(situation: $0) }
        .navigationDestination(for: LibraryRoute.self) { route in
            switch route {
            case .anchors: AnchorsView(embedded: true)
            case .kind(let kind): PracticeKindView(kind: kind)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if !isBrowsing { filterBar }
        }
        .toolbar { toolbarContent }
        .overlay {
            if results.isEmpty && !practices.isEmpty {
                if search.isEmpty {
                    // Only filters are active: say so and offer the way out.
                    BuddyEmptyState(title: tr("Nothing matches these filters", "Nichts passt zu diesen Filtern"),
                                    message: tr("You can clear the filters and choose again.", "Du kannst die Filter zurücksetzen und neu wählen."),
                                    pose: .explaining) {
                        Button(String(localized: "Clear filters")) { clearFilters() }
                            .buttonStyle(.primaryAction)
                    }
                } else {
                    BuddyEmptyState(title: tr("No results for “\(search)”", "Keine Treffer für „\(search)“"),
                                    message: tr("Try another word – or pick a session that suits you today.",
                                                "Versuch ein anderes Wort – oder wähle eine Sitzung, die heute zu dir passt."),
                                    pose: .explaining) {
                        // Back to the shelves: every session, nothing typed.
                        Button(tr("Choose a session", "Sitzung auswählen")) {
                            searchText = ""
                            search = ""
                        }
                        .buttonStyle(.primaryAction)
                    }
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
            HStack(spacing: Gap.xs) {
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
                    MenuChipLabel(title: bucket == .any ? String(localized: "Length") : bucket.title, symbol: "clock", isOn: bucket != .any)
                }
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .accessibilityAddTraits(bucket != .any ? .isSelected : [])
                if !allTags.isEmpty {
                    Menu {
                        Button("All tags") { tag = nil }
                        ForEach(allTags, id: \.self) { t in Button("#\(t)") { tag = t } }
                    } label: {
                        MenuChipLabel(title: tag.map { "#\($0)" } ?? String(localized: "Tags"), symbol: "number", isOn: tag != nil)
                    }
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .accessibilityAddTraits(tag != nil ? .isSelected : [])
                }
                ForEach(availableKinds) { kind in
                    FilterChip(title: kind.pluralTitle, symbol: kind.symbol, isOn: kinds.contains(kind), tint: kind.tint) {
                        if kinds.contains(kind) { kinds.remove(kind) } else { kinds.insert(kind) }
                        Haptics.play(.selection)
                    }
                }
            }
            .padding(.horizontal, Gap.page)
            .padding(.vertical, Gap.xxs)
        }
        .background(Tone.background)
    }

    // MARK: Browse

    private static let browseOrder: [PracticeKind] = [.breakProtocol, .breathing, .mindfulness, .meditation, .sleep, .bodyScan, .visualization, .prayer, .anchor, .movement, .focus, .timer, .custom]

    private var browseView: some View {
        let featured = ["ultra-rest-short", "ultra-rest-long"].compactMap { id in practices.first { $0.externalID == id } }
        let favorites = LibraryOrganizer.sort(practices.filter(\.isFavorite), by: .smart)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 34) {
                if !favorites.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: String(localized: "Favorites"), subtitle: String(localized: "The ones you come back to"))
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(favorites) { practice in
                                    NavigationLink(value: practice) {
                                        ArtCard(practice: practice, size: .regular)
                                            .frame(width: 210)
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
                anchorShelf
                if featured.count == 2 {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: "Ultra-Rest", subtitle: String(localized: "Your break protocol between work blocks"))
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
                            SectionHeader(title: kind.pluralTitle, subtitle: shelfSubtitle(items), actionTitle: String(localized: "See all")) {
                                app.libraryPath.append(LibraryRoute.kind(kind))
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
        .pageBackground()
    }

    /// "For hard moments": the anchors, a swipe away – "See all" opens "How are you right now?".
    @ViewBuilder
    private var anchorShelf: some View {
        let visible = situations.filter { !$0.isHidden }
        if !visible.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: tr("For hard moments", "Für schwere Momente"),
                              subtitle: tr("Pick what’s going on – Maria suggests what may fit", "Wähl, was los ist – Maria schlägt vor, was passen könnte"),
                              actionTitle: String(localized: "See all")) {
                    app.libraryPath.append(LibraryRoute.anchors)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(visible.prefix(8)) { situation in
                            NavigationLink(value: situation) {
                                SituationCard(situation: situation)
                                    .frame(width: 168)
                            }
                            .buttonStyle(PressableCardStyle())
                            .shelfScrollTransition()
                        }
                    }
                    .padding(.vertical, 8)
                }
                .scrollClipDisabled()
            }
        }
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
                            Text(group.title)
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(Tone.textPrimary)
                                .accessibilityAddTraits(.isHeader)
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
        .pageBackground()
    }

    private var collectionShelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: String(localized: "Collections"), actionTitle: String(localized: "New")) { app.sheet = .newCollection }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(visibleCollections) { collection in
                        Button {
                            app.libraryCollectionFilter = collection.name
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: collection.symbol)
                                Text(collection.name).font(.subheadline.weight(.semibold))
                                Text("\(collection.practiceList.count)").font(.caption).foregroundStyle(Tone.textSecondary)
                            }
                            .foregroundStyle(Tone.onSubtle)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Tone.subtleSurface))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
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
                            // Your own practices are gone everywhere: asked first (no destructive role, so the row doesn't
                            // slide away before you answer). Built-ins are only hidden.
                            Button(role: practice.source == .builtIn ? .destructive : nil) {
                                if practice.source == .builtIn {
                                    PracticeActions.remove(practice, context: context)
                                } else {
                                    app.practicePendingDeletion = practice
                                }
                            } label: {
                                // Built-ins are only hidden (restore in Settings).
                                Label(practice.source == .builtIn ? "Hide" : "Delete", systemImage: practice.source == .builtIn ? "eye.slash" : "trash")
                            }
                            .tint(.red)
                            Button { app.play(practice, context: context) } label: {
                                Label { Text(verbatim: tr("Start", "Starten")) } icon: { Image(systemName: "play.fill") }
                            }
                            .tint(practice.palette.middle)
                        }
                        .contextMenu { PracticeContextMenu(practice: practice) }
                        .listRowBackground(Tone.surface)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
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
                // Three short rows, each opening its choices (instead of every option in one long list).
                Section {
                    Picker("View", selection: $modeRaw) {
                        ForEach(LibraryMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                    }
                    .pickerStyle(.menu)
                    Picker("Sort", selection: $sortRaw) {
                        ForEach(LibrarySort.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.menu)
                    Picker("Group", selection: $groupRaw) {
                        ForEach(LibraryGrouping.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.menu)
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

/// Every practice of one kind ("See all" on a Library shelf).
struct PracticeKindView: View {
    @Query private var practices: [Practice]
    let kind: PracticeKind

    init(kind: PracticeKind) {
        self.kind = kind
        let raw = kind.rawValue
        _practices = Query(filter: #Predicate<Practice> { !$0.isArchived && $0.kindRaw == raw })
    }

    var body: some View {
        let items = LibraryOrganizer.sort(practices, by: .smart)
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14)], spacing: 14) {
                ForEach(items) { practice in
                    NavigationLink(value: practice) {
                        ArtCard(practice: practice, size: .regular)
                    }
                    .buttonStyle(PressableCardStyle())
                    .contextMenu { PracticeContextMenu(practice: practice) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 120)
        }
        .pageBackground()
        .navigationTitle(kind.pluralTitle)
        .overlay {
            if items.isEmpty {
                BuddyEmptyState(title: tr("Nothing here yet", "Hier ist noch nichts"),
                                message: tr("When you add or restore practices of this kind, they appear here.",
                                            "Wenn du Übungen dieser Art hinzufügst oder wiederherstellst, erscheinen sie hier."),
                                pose: .explaining)
            }
        }
    }
}

/// iOS search tab: searches practices, rituals, anchors and the journal at once.
struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Practice> { !$0.isArchived }) private var practices: [Practice]
    @Query private var situations: [Situation]
    /// The field; `query` follows it once typing pauses.
    @State private var text = ""
    @State private var query = ""
    /// How many journal entries match `query` – counted by the store, so "no results" never hides journal hits.
    @State private var journalHits: JournalHits?
    /// Screenshot runs prefill the field once (Debug only).
    @State private var didPrefill = false

    private struct JournalHits: Equatable {
        var query: String
        var count: Int
    }

    var body: some View {
        let rituals: [RitualMatch] = query.isEmpty ? [] : matchingRituals
        let matchingPractices: [Practice] = query.isEmpty ? [] : practices.filter { $0.matches(search: query) }
        let matchingSituations: [Situation] = query.isEmpty ? [] : situations.filter {
            !$0.isHidden && ($0.title.localizedCaseInsensitiveContains(query) || $0.detail.localizedCaseInsensitiveContains(query))
        }
        // Shown once the journal count for this very query is in – no flash while it is counted.
        let noResults = !query.isEmpty && rituals.isEmpty && matchingPractices.isEmpty && matchingSituations.isEmpty
            && journalHits == JournalHits(query: query, count: 0)
        List {
            if query.isEmpty {
                Section("Try") {
                    ForEach([String(localized: "sleep"), String(localized: "break"), String(localized: "breath"), String(localized: "anger"), String(localized: "morning"), String(localized: "prayer")], id: \.self) { s in
                        Button { text = s } label: { Label(s.capitalized, systemImage: "magnifyingglass") }
                            .listRowBackground(Tone.surface)
                    }
                }
            } else {
                if !rituals.isEmpty {
                    Section {
                        ForEach(rituals) { ritual in
                            Button { app.startRoutine(context: context, id: ritual.id) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: ritual.symbol)
                                        .foregroundStyle(Tone.accentText)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: ritual.title).foregroundStyle(Tone.textPrimary)
                                        Text(verbatim: ritual.detail).font(.caption).foregroundStyle(Tone.textSecondary)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "play.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(Tone.accentText)
                                        .accessibilityHidden(true)
                                }
                            }
                            .accessibilityHint(Text(verbatim: tr("Starts it", "Startet es")))
                            .listRowBackground(Tone.surface)
                        }
                    } header: {
                        Text(verbatim: tr("Rituals", "Rituale"))
                    }
                }
                if !matchingPractices.isEmpty {
                    Section("Practices") {
                        ForEach(matchingPractices) { p in
                            NavigationLink(value: p) { PracticeRow(practice: p) }
                                .contextMenu { PracticeContextMenu(practice: p) }
                                .listRowBackground(Tone.surface)
                        }
                    }
                }
                if !matchingSituations.isEmpty {
                    Section("Anchors") {
                        ForEach(matchingSituations) { s in
                            NavigationLink(value: s) { Label(s.title, systemImage: s.symbol).foregroundStyle(Tone.textPrimary) }
                                .listRowBackground(Tone.surface)
                        }
                    }
                }
                // The journal is searched by the store (newest 20), not by loading every session.
                JournalMatches(query: query)
            }
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .overlay {
            if noResults {
                BuddyEmptyState(title: tr("No results for “\(query)”", "Keine Treffer für „\(query)“"),
                                message: tr("Try another word – or pick a session that suits you today.",
                                            "Versuch ein anderes Wort – oder wähle eine Sitzung, die heute zu dir passt."),
                                pose: .explaining) {
                    Button(tr("Choose a session", "Sitzung auswählen")) { app.openLibrary() }
                        .buttonStyle(.primaryAction)
                }
            }
        }
        .navigationTitle("Search")
        .searchable(text: $text, prompt: "Search everything")
        .task(id: text) {
            if !text.isEmpty {
                do { try await Task.sleep(nanoseconds: 200_000_000) } catch { return }
            }
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if query != trimmed { query = trimmed }
        }
        .task(id: query) {
            guard !query.isEmpty else { return }
            let q = query
            let descriptor = FetchDescriptor<SessionLog>(
                predicate: #Predicate<SessionLog> { $0.title.localizedStandardContains(q) || $0.note.localizedStandardContains(q) })
            let count = (try? context.fetchCount(descriptor)) ?? 0
            journalHits = JournalHits(query: q, count: count)
        }
        #if DEBUG
        .onAppear {
            // Screenshot runs: `-MariaSearchQuery <text>` opens the search with that text typed.
            guard !didPrefill else { return }
            didPrefill = true
            if let prefill = UserDefaults.standard.string(forKey: "MariaSearchQuery"), !prefill.isEmpty {
                text = prefill
            }
        }
        #endif
        .navigationDestination(for: Practice.self) { PracticeDetailView(practice: $0) }
        .navigationDestination(for: Situation.self) { SituationDetailView(situation: $0) }
    }

    private struct RitualMatch: Identifiable {
        var id: String
        var title: String
        var detail: String
        var symbol: String
    }

    /// The morning routine, prayers and incantations whose name matches – each starts with one tap.
    private var matchingRituals: [RitualMatch] {
        let store = RoutineStore.shared
        var found: [RitualMatch] = []
        let morning = store.morning
        if !morning.activeSteps.isEmpty, morning.displayTitle.localizedCaseInsensitiveContains(query) {
            found.append(RitualMatch(id: morning.id, title: morning.displayTitle,
                                     detail: tr("\(morning.activeSteps.count) steps", "\(morning.activeSteps.count) Schritte"), symbol: "sunrise"))
        }
        for prayer in store.prayers where !(prayer.prayerStep?.prayer.parts.isEmpty ?? true) && prayer.displayTitle.localizedCaseInsensitiveContains(query) {
            found.append(RitualMatch(id: prayer.id, title: prayer.displayTitle,
                                     detail: tr("Prayer", "Gebet") + " · ≈ " + TimeCode.minutes(prayer.estimatedSeconds), symbol: "hands.sparkles"))
        }
        for incantation in store.incantations where store.isPlayable(incantation) && incantation.displayTitle.localizedCaseInsensitiveContains(query) {
            found.append(RitualMatch(id: incantation.id, title: incantation.displayTitle,
                                     detail: tr("Incantation", "Incantation") + " · ≈ " + TimeCode.minutes(incantation.estimatedSeconds), symbol: "megaphone"))
        }
        return found
    }
}

/// Journal entries whose title or note match – fetched by the store, newest first, at most 20.
private struct JournalMatches: View {
    @Environment(AppModel.self) private var app
    @Query private var logs: [SessionLog]

    init(query: String) {
        let q = query
        var descriptor = FetchDescriptor<SessionLog>(
            predicate: #Predicate { $0.title.localizedStandardContains(q) || $0.note.localizedStandardContains(q) },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 20
        _logs = Query(descriptor)
    }

    var body: some View {
        if !logs.isEmpty {
            Section(MainTab.journal.title) {
                ForEach(logs) { log in
                    // Tone text: the row's primary text in textPrimary, its `.secondary` lines derive from it.
                    Button { app.sheet = .logEntry(log) } label: { LogRow(log: log).foregroundStyle(Tone.textPrimary) }
                        .buttonStyle(.plain)
                        .listRowBackground(Tone.surface)
                }
            }
        }
    }
}

/// The label of a filter menu in the filter bar, drawn like a filter chip: a solid capsule, the action colour once a
/// value is chosen. Chosen also shows as a check mark and the value in words – never the colour alone.
private struct MenuChipLabel: View {
    let title: String
    let symbol: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isOn ? "checkmark" : symbol)
            Text(verbatim: title)
        }
        .font(.subheadline.weight(isOn ? .semibold : .regular))
        .foregroundStyle(isOn ? Tone.actionForeground : Tone.onSubtle)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(isOn ? Tone.actionFill : Tone.subtleSurface))
        // 44 pt to tap, though the capsule looks slimmer.
        .padding(.vertical, 4)
        .contentShape(Rectangle())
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
