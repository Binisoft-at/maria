#if os(iOS)
import SwiftUI
import MediaPlayer
import MariaCore

/// Playlists and songs from the Music app (your library, Apple Music included). Maria starts them in the Music app
/// and pauses them when the step is done – the routine's own sounds mix with it.
enum MusicLibrary {
    struct Item: Identifiable, Hashable {
        let id: UInt64
        let kind: RoutineMusic.LibraryKind
        let title: String
        let subtitle: String
    }

    static var status: MPMediaLibraryAuthorizationStatus { MPMediaLibrary.authorizationStatus() }

    static func requestAccess() async -> Bool {
        if status == .authorized { return true }
        guard status == .notDetermined else { return false }
        return await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    static func playlists() -> [Item] {
        guard status == .authorized else { return [] }
        let lists = (MPMediaQuery.playlists().collections as? [MPMediaPlaylist]) ?? []
        return lists.compactMap { list in
            let name = list.name ?? ""
            guard !name.isEmpty, list.count > 0 else { return nil }
            let songs = list.count == 1 ? tr("1 song", "1 Titel") : tr("\(list.count) songs", "\(list.count) Titel")
            return Item(id: list.persistentID, kind: .playlist, title: name, subtitle: songs)
        }
        .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    static func songs(matching search: String, limit: Int = 150) -> [Item] {
        guard status == .authorized else { return [] }
        let query = MPMediaQuery.songs()
        let text = search.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty {
            query.addFilterPredicate(MPMediaPropertyPredicate(value: text, forProperty: MPMediaItemPropertyTitle, comparisonType: .contains))
        }
        let items = query.items ?? []
        return items.prefix(limit).map { song in
            Item(id: song.persistentID, kind: .song, title: song.title ?? tr("Song", "Titel"),
                 subtitle: [song.artist, song.albumTitle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
        }
    }

    /// The query for a chosen playlist or song – by its id, else by its name (ids can differ between devices).
    static func query(for music: RoutineMusic) -> MPMediaQuery? {
        guard status == .authorized, let item = music.libraryItem else { return nil }
        switch item.kind {
        case .playlist:
            let byID = MPMediaQuery.playlists()
            byID.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: item.id), forProperty: MPMediaPlaylistPropertyPersistentID))
            if !(byID.items ?? []).isEmpty { return byID }
            guard !music.title.isEmpty else { return nil }
            let byName = MPMediaQuery.playlists()
            byName.addFilterPredicate(MPMediaPropertyPredicate(value: music.title, forProperty: MPMediaPlaylistPropertyName))
            return (byName.items ?? []).isEmpty ? nil : byName
        case .song:
            let byID = MPMediaQuery.songs()
            byID.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: item.id), forProperty: MPMediaItemPropertyPersistentID))
            if !(byID.items ?? []).isEmpty { return byID }
            guard !music.title.isEmpty else { return nil }
            let byName = MPMediaQuery.songs()
            byName.addFilterPredicate(MPMediaPropertyPredicate(value: music.title, forProperty: MPMediaItemPropertyTitle))
            return (byName.items ?? []).isEmpty ? nil : byName
        }
    }

    // MARK: Playing

    private static var player: MPMusicPlayerController { .systemMusicPlayer }

    /// Starts the playlist or song in the Music app. false: no access or not found.
    @discardableResult
    static func play(_ music: RoutineMusic) -> Bool {
        guard let query = query(for: music) else { return false }
        // Maria's own sounds keep playing next to the Music app.
        AudioSessionManager.mixWithMusicApp = true
        AudioSessionManager.activate()
        player.setQueue(with: query)
        player.prepareToPlay { _ in }
        player.play()
        return true
    }

    static func pause() {
        player.pause()
    }

    static func resume() {
        player.play()
    }

    static func stop() {
        player.pause()
        AudioSessionManager.mixWithMusicApp = false
    }
}

/// Pick a playlist or song from the Music app.
struct MusicLibraryPicker: View {
    let onPick: (RoutineMusic) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var kind = RoutineMusic.LibraryKind.playlist
    @State private var search = ""
    @State private var access = MusicLibrary.status
    @State private var playlists: [MusicLibrary.Item] = []
    @State private var songs: [MusicLibrary.Item] = []

    var body: some View {
        NavigationStack {
            List {
                switch access {
                case .authorized:
                    Picker(selection: $kind) {
                        Text(verbatim: tr("Playlists", "Playlists")).tag(RoutineMusic.LibraryKind.playlist)
                        Text(verbatim: tr("Songs", "Titel")).tag(RoutineMusic.LibraryKind.song)
                    } label: { EmptyView() }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    let items = kind == .playlist ? filtered(playlists) : songs
                    if items.isEmpty {
                        Text(verbatim: kind == .playlist
                             ? tr("No playlists in your library yet.", "Noch keine Playlists in deiner Mediathek.")
                             : tr("No songs found.", "Keine Titel gefunden."))
                            .foregroundStyle(Tone.textSecondary)
                    }
                    ForEach(items) { item in
                        Button {
                            onPick(.library(item.kind, id: item.id, title: item.title))
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.kind == .playlist ? "music.note.list" : "music.note")
                                    .frame(width: 28)
                                    .foregroundStyle(Tone.accentText)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: item.title).foregroundStyle(Tone.textPrimary).lineLimit(2)
                                    if !item.subtitle.isEmpty {
                                        Text(verbatim: item.subtitle).font(.caption).foregroundStyle(Tone.textSecondary).lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                case .notDetermined:
                    Section {
                        Text(verbatim: tr("Maria starts a playlist or song from your Music app during the step and pauses it when you’re done.",
                                          "Maria startet während des Schritts eine Playlist oder einen Titel aus deiner Musik-App und pausiert sie, wenn du fertig bist."))
                        Button {
                            Task {
                                _ = await MusicLibrary.requestAccess()
                                access = MusicLibrary.status
                                reload()
                            }
                        } label: {
                            Label { Text(verbatim: tr("Allow access to the Music app", "Zugriff auf die Musik-App erlauben")) } icon: { Image(systemName: "music.note.list") }
                        }
                    }
                default:
                    Section {
                        Text(verbatim: tr("Maria may not use your media library. You can allow it in Settings › Apps › Maria › Media & Apple Music.",
                                          "Maria darf deine Mediathek nicht nutzen. Du kannst es in den Einstellungen › Apps › Maria › Medien & Apple Music erlauben."))
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } label: {
                            Label { Text(verbatim: tr("Open Settings", "Einstellungen öffnen")) } icon: { Image(systemName: "gear") }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .pageBackground()
            .searchable(text: $search, prompt: Text(verbatim: kind == .playlist ? tr("Search playlists", "Playlists suchen") : tr("Search songs", "Titel suchen")))
            .task { reload() }
            // Songs only once their tab is open, and the search once typing rests – reading a large library on
            // every letter made typing stutter.
            .task(id: songsQuery) {
                guard let query = songsQuery else { return }
                if !query.isEmpty { try? await Task.sleep(nanoseconds: 250_000_000) }
                guard !Task.isCancelled else { return }
                songs = MusicLibrary.songs(matching: query)
            }
            .navigationTitle(Text(verbatim: tr("Music app", "Musik-App")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(verbatim: tr("Cancel", "Abbrechen")) }
                }
            }
        }
    }

    private func reload() {
        guard access == .authorized else { return }
        playlists = MusicLibrary.playlists()
    }

    /// The song search to show – nil while the playlists are shown.
    private var songsQuery: String? {
        access == .authorized && kind == .song ? search : nil
    }

    private func filtered(_ items: [MusicLibrary.Item]) -> [MusicLibrary.Item] {
        let text = search.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return items }
        return items.filter { $0.title.localizedCaseInsensitiveContains(text) }
    }
}
#endif
