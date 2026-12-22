import SwiftUI
import AVFoundation
import MariaCore

/// Free background music from Openverse (openverse.org, WordPress): Creative-Commons music from Jamendo, ccMixter,
/// Freesound and Wikimedia – searchable without an account or key. A track you pick is downloaded into the routine
/// audio folder, so it plays offline; its title and licence stay with it for attribution.
enum FreeMusic {
    struct Track: Identifiable, Hashable, Sendable {
        let id: String
        let title: String
        let creator: String
        let audioURL: URL
        let pageURL: URL?
        /// e.g. "CC BY 4.0".
        let license: String
        let provider: String
        let seconds: Double?

        /// "Title – Creator · CC BY 4.0" – shown wherever the track is used.
        var credit: String {
            var parts = title
            if !creator.isEmpty { parts += " – \(creator)" }
            return "\(parts) · \(license)"
        }
    }

    /// Searches to start from – the user can type anything else.
    static var presets: [(title: String, query: String)] {
        [
            (tr("Morning energy", "Morgenenergie"), "uplifting morning"),
            (tr("Motivation", "Motivation"), "motivational"),
            (tr("Epic", "Episch"), "epic orchestral"),
            (tr("Drums", "Trommeln"), "drums energetic"),
            (tr("Calm piano", "Ruhiges Klavier"), "calm piano"),
            (tr("Ambient", "Ambient"), "ambient"),
            (tr("Lo-fi", "Lo-fi"), "lofi"),
            (tr("Nature", "Natur"), "nature ambient"),
        ]
    }

    private struct Response: Decodable {
        let results: [Item]
    }

    private struct Item: Decodable {
        let id: String
        let title: String?
        let url: String?
        let foreign_landing_url: String?
        let creator: String?
        let license: String?
        let license_version: String?
        let provider: String?
        let source: String?
        let duration: Double?
        let filetype: String?
    }

    enum Failure: LocalizedError {
        case offline
        case server(Int)

        var errorDescription: String? {
            switch self {
            case .offline: return tr("No connection to the music library.", "Keine Verbindung zur Musikbibliothek.")
            case .server(let code): return tr("The music library answered with error \(code).", "Die Musikbibliothek hat mit Fehler \(code) geantwortet.")
            }
        }
    }

    /// Music only, at least half a minute long, playable formats.
    static func search(_ query: String) async throws -> [Track] {
        var components = URLComponents(string: "https://api.openverse.org/v1/audio/")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "category", value: "music"),
            URLQueryItem(name: "page_size", value: "20"),
            URLQueryItem(name: "mature", value: "false"),
        ]
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch {
            throw Failure.offline
        }
        let (data, response) = result
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failure.server(http.statusCode)
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        let playable: Set<String> = ["mp3", "m4a", "aac", "wav"]
        return decoded.results.compactMap { item in
            guard let raw = item.url, let url = URL(string: raw), url.scheme == "https" else { return nil }
            let type = (item.filetype ?? url.pathExtension).lowercased()
            if !type.isEmpty, !playable.contains(type), !raw.contains("jamendo") { return nil }
            // Openverse gives the duration in milliseconds.
            let seconds = item.duration.map { $0 / 1000 }
            if let seconds, seconds < 30 { return nil }
            let license = "CC " + (item.license ?? "").uppercased() + (item.license_version.map { " \($0)" } ?? "")
            let title = (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Track(
                id: item.id,
                title: title.isEmpty ? tr("Untitled", "Ohne Titel") : title,
                creator: item.creator ?? "",
                audioURL: url,
                pageURL: item.foreign_landing_url.flatMap(URL.init(string:)),
                license: license == "CC " ? "CC" : license,
                provider: item.source ?? item.provider ?? "",
                seconds: seconds
            )
        }
    }

    /// Downloads a track into the routine audio folder and returns the music setting for a step.
    static func download(_ track: Track, volume: Double) async throws -> RoutineMusic {
        let (temp, response) = try await URLSession.shared.download(from: track.audioURL)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failure.server(http.statusCode)
        }
        let ext = ["mp3", "m4a", "aac", "wav"].contains(track.audioURL.pathExtension.lowercased()) ? track.audioURL.pathExtension.lowercased() : "mp3"
        let name = "music-" + UUID().uuidString + "." + ext
        try FileManager.default.moveItem(at: temp, to: RoutineAudio.url(name))
        return RoutineMusic(source: .file, value: name, title: track.credit, volume: volume)
    }
}

/// Search the free library, listen, pick – the track is downloaded for offline use.
struct FreeMusicPicker: View {
    /// Called with the downloaded music.
    let onPick: (RoutineMusic) -> Void
    var volume: Double = 0.5

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var tracks: [FreeMusic.Track] = []
    @State private var isSearching = false
    @State private var error: String?
    @State private var downloading: String?
    @State private var previewing: String?
    @State private var player: AVPlayer?
    @State private var searchTask: Task<Void, Never>?
    @State private var downloadTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(FreeMusic.presets, id: \.query) { preset in
                                Button {
                                    query = preset.title
                                    run(preset.query)
                                } label: {
                                    Text(verbatim: preset.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Tone.onSubtle)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .frame(minHeight: 44)
                                        .background(Capsule().fill(Tone.subtleSurface))
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
                if let error {
                    Section {
                        Label { Text(verbatim: error) } icon: { Image(systemName: "wifi.exclamationmark") }
                            .foregroundStyle(Tone.warningText)
                    }
                }
                Section {
                    if isSearching {
                        HStack {
                            ProgressView()
                            Text(verbatim: tr("Searching …", "Suche …")).foregroundStyle(Tone.textSecondary)
                        }
                    } else if tracks.isEmpty {
                        Text(verbatim: tr("Pick a mood above or search for anything – e.g. “sunrise”, “piano”, “drums”.",
                                          "Wähle oben eine Stimmung oder such nach allem – z. B. „Sonnenaufgang“, „Klavier“, „Trommeln“."))
                            .font(.footnote)
                            .foregroundStyle(Tone.textSecondary)
                    }
                    ForEach(tracks) { track in
                        row(track)
                    }
                } footer: {
                    Text(verbatim: tr("Creative-Commons music via Openverse. The track is saved on this device and plays offline; its credit stays with it.",
                                      "Creative-Commons-Musik über Openverse. Der Titel wird auf diesem Gerät gespeichert und spielt offline; die Quellenangabe bleibt dabei."))
                }
            }
            .scrollContentBackground(.hidden)
            .pageBackground()
            .searchable(text: $query, prompt: Text(verbatim: tr("Search music", "Musik suchen")))
            .onSubmit(of: .search) { run(query) }
            .navigationTitle(Text(verbatim: tr("Free music", "Freie Musik")))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(verbatim: tr("Close", "Schließen")) }
                }
            }
            .task {
                if tracks.isEmpty, let first = FreeMusic.presets.first { run(first.query) }
            }
            .onDisappear {
                player?.pause()
                searchTask?.cancel()
                // Closed while a track was loading: don't add it behind the user's back.
                downloadTask?.cancel()
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification).receive(on: DispatchQueue.main)) { note in
                // The preview played to its end: show the play symbol again.
                if let item = note.object as? AVPlayerItem, item === player?.currentItem { previewing = nil }
            }
        }
    }

    private func row(_ track: FreeMusic.Track) -> some View {
        HStack(spacing: 12) {
            Button {
                togglePreview(track)
            } label: {
                Image(systemName: previewing == track.id ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title2)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Tone.accentText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: previewing == track.id ? tr("Stop preview", "Vorschau stoppen") : tr("Preview", "Vorhören")))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: track.title)
                    .foregroundStyle(Tone.textPrimary)
                    .lineLimit(2)
                Text(verbatim: [track.creator, track.seconds.map { TimeCode.clock($0) } ?? "", track.license]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Tone.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if downloading == track.id {
                ProgressView()
            } else {
                Button {
                    pick(track)
                } label: {
                    Text(verbatim: tr("Use", "Nehmen"))
                }
                .buttonStyle(.primaryAction)
                .disabled(downloading != nil)
            }
        }
    }

    private func run(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchTask?.cancel()
        isSearching = true
        error = nil
        searchTask = Task { @MainActor in
            do {
                let found = try await FreeMusic.search(trimmed)
                guard !Task.isCancelled else { return }
                tracks = found
                if found.isEmpty { error = tr("Nothing found – try another word.", "Nichts gefunden – versuch ein anderes Wort.") }
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            isSearching = false
        }
    }

    private func togglePreview(_ track: FreeMusic.Track) {
        if previewing == track.id {
            player?.pause()
            previewing = nil
            return
        }
        // Playback category, so the preview is heard with the ring/silent switch on.
        AudioSessionManager.activate()
        let item = AVPlayerItem(url: track.audioURL)
        if let player {
            player.replaceCurrentItem(with: item)
        } else {
            player = AVPlayer(playerItem: item)
        }
        player?.play()
        previewing = track.id
    }

    private func pick(_ track: FreeMusic.Track) {
        player?.pause()
        previewing = nil
        downloading = track.id
        error = nil
        downloadTask = Task { @MainActor in
            do {
                let music = try await FreeMusic.download(track, volume: volume)
                downloading = nil
                guard !Task.isCancelled else {
                    // The picker was closed meanwhile – the file isn't used.
                    try? FileManager.default.removeItem(at: RoutineAudio.url(music.value))
                    return
                }
                onPick(music)
                dismiss()
            } catch {
                downloading = nil
                guard !Task.isCancelled else { return }
                self.error = (error as? LocalizedError)?.errorDescription ?? tr("Download failed – check the connection.", "Laden fehlgeschlagen – prüf die Verbindung.")
            }
        }
    }
}
