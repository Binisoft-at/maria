import Foundation
import MariaCore

struct ElevenLabsVoice: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var category: String
    var gender: String
    var accent: String
    var detail: String
    var previewURL: URL?
}

struct ElevenLabsSubscription: Hashable {
    var tier: String
    var used: Int
    var limit: Int
    var resetsAt: Date?

    var remaining: Int { max(0, limit - used) }
}

enum ElevenLabsError: LocalizedError {
    case missingKey
    /// Status code, message and ElevenLabs' own status word ("quota_exceeded", "system_busy", …).
    case http(Int, String, status: String = "")
    case emptyAudio

    /// The month's characters are used up (ElevenLabs answers 401 with "quota_exceeded").
    var isQuotaExceeded: Bool {
        guard case .http(let code, let message, let status) = self else { return false }
        return status == "quota_exceeded" || ((code == 401 || code == 402) && message.localizedCaseInsensitiveContains("quota"))
    }

    /// Too many requests at once or ElevenLabs busy – worth another try in a moment.
    var isTransient: Bool {
        guard case .http(let code, _, _) = self, !isQuotaExceeded else { return false }
        return code == 429 || code == 408 || (500...599).contains(code)
    }

    var errorDescription: String? {
        if isQuotaExceeded {
            return tr("Your ElevenLabs characters for this month are used up – the Apple voice fills in until they renew (Settings → Voice).",
                      "Deine ElevenLabs-Zeichen für diesen Monat sind aufgebraucht – bis sie sich erneuern, spricht die Apple-Stimme (Einstellungen → Stimme).")
        }
        switch self {
        case .missingKey: return String(localized: "Add your ElevenLabs API key in Settings → Voice.")
        case .http(let code, let message, _):
            switch code {
            case 401: return String(localized: "ElevenLabs rejected the API key (401). Check it in Settings → Voice.")
            case 402: return tr("This voice needs a paid ElevenLabs plan (402). \(message)", "Diese Stimme braucht einen bezahlten ElevenLabs-Plan (402). \(message)")
            case 429: return tr("ElevenLabs is busy right now (429) – the rest follows later.", "ElevenLabs ist gerade ausgelastet (429) – der Rest kommt später.")
            default: return String(localized: "ElevenLabs error \(code): \(message)")
            }
        case .emptyAudio: return String(localized: "ElevenLabs returned no audio.")
        }
    }
}

/// Minimal ElevenLabs REST client: voices, subscription, text-to-speech.
struct ElevenLabsClient {
    let apiKey: String
    private let base = URL(string: "https://api.elevenlabs.io")!

    private func request(_ path: String, method: String = "GET", body: Data? = nil, accept: String = "application/json") -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.timeoutInterval = 60
        return request
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            var message = String(data: data, encoding: .utf8) ?? ""
            var status = ""
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let detail = json["detail"] as? [String: Any] {
                if let text = detail["message"] as? String { message = text }
                status = detail["status"] as? String ?? ""
            }
            throw ElevenLabsError.http(code, String(message.prefix(200)), status: status)
        }
        return data
    }

    func voices() async throws -> [ElevenLabsVoice] {
        let data = try await perform(request("v1/voices"))
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["voices"] as? [[String: Any]] else { return [] }
        return list.compactMap { item in
            guard let id = item["voice_id"] as? String, let name = item["name"] as? String else { return nil }
            let labels = item["labels"] as? [String: Any] ?? [:]
            return ElevenLabsVoice(
                id: id,
                name: name,
                category: item["category"] as? String ?? "",
                gender: labels["gender"] as? String ?? "",
                accent: labels["accent"] as? String ?? "",
                detail: (labels["description"] as? String) ?? (labels["use_case"] as? String) ?? "",
                previewURL: (item["preview_url"] as? String).flatMap(URL.init(string:))
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func subscription() async throws -> ElevenLabsSubscription {
        let data = try await perform(request("v1/user/subscription"))
        let json = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let reset = (json["next_character_count_reset_unix"] as? Double).map { Date(timeIntervalSince1970: $0) }
        return ElevenLabsSubscription(
            tier: json["tier"] as? String ?? "",
            used: json["character_count"] as? Int ?? 0,
            limit: json["character_limit"] as? Int ?? 0,
            resetsAt: reset
        )
    }

    /// `previousText`/`nextText` are the neighbouring sentences: the voice keeps its intonation across clips.
    func speech(text: String, voiceID: String, modelID: String, style: VoiceStyle,
                previousText: String? = nil, nextText: String? = nil) async throws -> Data {
        let settings = style.elevenLabsSettings
        var body: [String: Any] = [
            "text": SpeechScript.elevenLabsText(text),
            "model_id": modelID,
            "voice_settings": [
                "stability": settings.stability,
                "similarity_boost": settings.similarityBoost,
                "style": settings.style,
                "use_speaker_boost": true,
                "speed": settings.speed,
            ],
        ]
        if let previousText, !previousText.isEmpty { body["previous_text"] = SpeechScript.plainText(previousText) }
        if let nextText, !nextText.isEmpty { body["next_text"] = SpeechScript.plainText(nextText) }
        let data = try JSONSerialization.data(withJSONObject: body)
        var components = URLComponents(url: base.appendingPathComponent("v1/text-to-speech/\(voiceID)"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "output_format", value: "mp3_44100_128")]
        var req = request("", method: "POST", body: data, accept: "audio/mpeg")
        req.url = components.url
        let audio = try await perform(req)
        guard audio.count > 512 else { throw ElevenLabsError.emptyAudio }
        return audio
    }
}
