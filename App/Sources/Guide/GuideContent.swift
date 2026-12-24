import Foundation
import MariaCore

struct GuideArticle: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let body: String
    var isExtra = false
}

/// The in-app tutorial. "Extras" explain features that were added on top of the brief – and why.
enum GuideContent {
    static let basics: [GuideArticle] = [
        // tr() instead of the string catalogue: the tab list changed with Mind (no catalogue entry to keep in step).
        GuideArticle(id: "start", title: String(localized: "Getting started"), symbol: "sparkles", body: tr("""
        **Today** suggests what fits the moment (mornings → arrival, work hours → breaks, nights → sleep) and holds your quick actions, the focus cycle and your progress.

        **Rituals** keeps your morning routine, your prayers and incantations and the focus cycle one tap away.

        **Library** has everything: meditations, breathwork, breaks, prayers, anchors, timers. Filter with the glass chips, sort and group with the ⧩ menu, switch between cards and a list, and select several at once to favorite, prioritise, plan or export them. **Anchors** inside it answer “how are you right now?”.

        **Mind** holds your two numbers Mind and Soul, your journal and Maria as a coach. **History** (inside Mind, on the Mac in the sidebar) shows streaks, minutes, moods and every session – also from other apps.
        """, """
        **Heute** schlägt vor, was gerade passt (morgens → Ankommen, während der Arbeit → Pausen, abends → Schlaf), und bündelt deine Schnellaktionen, den Fokuszyklus und deinen Fortschritt.

        **Rituale** hält deine Morgenroutine, deine Gebete und Incantations und den Fokuszyklus einen Tipp entfernt.

        **Bibliothek** enthält alles: Meditationen, Atemübungen, Pausen, Gebete, Anker, Timer. Filtere mit den Glas-Schaltflächen, sortiere und gruppiere über das ⧩-Menü, wechsle zwischen Karten und Liste und wähle mehrere gleichzeitig aus, um sie zu favorisieren, zu priorisieren, zu planen oder zu exportieren. Die **Anker** darin beantworten „Wie geht’s dir gerade?“.

        **Mind** zeigt deine zwei Werte Mind und Soul, dein Tagebuch und Maria als Coach. **Verlauf** (in Mind, auf dem Mac in der Seitenleiste) zeigt Serien, Minuten, Stimmungen und jede Sitzung – auch aus anderen Apps.
        """)),
        GuideArticle(id: "mind", title: "Mind & Soul", symbol: "brain.head.profile", body: tr("""
        **Mind and Soul** are two numbers from 0 to 100 that Maria works out on this device from what you record: check-ins, sessions and your mood after them, the morning routine, your goals, the journal and the weekly check. **Mind** is your head – mood, calm, energy, practice, goals. **Soul** is your heart – meaning, connection, gratitude, values, stillness. Both look at the last seven days. With too little data there is no number, never a zero. They are an estimate, not a diagnosis, and health values like your heart rate don’t count.

        **Journal:** write freely or answer a question. After each entry Maria asks what she may read. Every part starts private, and Maria never gets the private ones. You can change it later on the entry.

        **Weekly check:** eight short statements about your week, about one minute. They make both numbers more accurate.

        **Maria as a coach:** a chat with Maria, an AI. She is there on hard days and pushes you towards your goals – honest, never shaming. You need your own Anthropic API key, in Settings under “Maria coach (AI)”. She only gets what you allow, and she only proposes: a practice, a question, a goal – you decide. She doesn’t replace therapy. In a crisis, call the numbers shown in the chat.

        **Your base:** paste what another AI knows about you (Mind → Your base & goals). It stays on this device; Maria reads it only if you allow it.

        Journal, base and chat stay on each device and are not synced. Hera only gets the two daily numbers, when sharing with Thalia and Hera is on.
        """, """
        **Mind und Soul** sind zwei Werte von 0 bis 100, die Maria auf diesem Gerät aus dem berechnet, was du festhältst: Check-ins, Sitzungen und deine Stimmung danach, die Morgenroutine, deine Ziele, das Tagebuch und den Wochen-Check. **Mind** ist dein Kopf – Stimmung, Ruhe, Energie, Übung, Ziele. **Soul** ist dein Herz – Sinn, Verbundenheit, Dankbarkeit, Werte, Stille. Beide schauen auf die letzten sieben Tage. Bei zu wenig Daten gibt es keine Zahl – nie eine Null. Sie sind ein Schätzwert, keine Diagnose, und Health-Werte wie die Herzfrequenz zählen nicht mit.

        **Tagebuch:** Schreib frei oder beantworte eine Frage. Nach jedem Eintrag fragt Maria, was sie lesen darf. Jeder Teil ist zuerst privat, und private Teile bekommt Maria nie. Du kannst das später beim Eintrag ändern.

        **Wochen-Check:** acht kurze Aussagen über deine Woche, etwa eine Minute. Sie machen beide Werte genauer.

        **Maria als Coach:** ein Chat mit Maria, einer KI. Sie ist an schweren Tagen da und bringt dich deinen Zielen näher – ehrlich, nie beschämend. Du brauchst einen eigenen Anthropic-API-Schlüssel, in den Einstellungen unter „Maria-Coach (KI)“. Sie bekommt nur, was du freigibst, und sie schlägt nur vor: eine Übung, eine Frage, ein Ziel – du entscheidest. Sie ersetzt keine Therapie. In einer Krise ruf die Nummern an, die im Chat stehen.

        **Deine Basis:** Füg ein, was eine andere KI über dich weiß (Mind → Deine Basis & Ziele). Sie bleibt auf diesem Gerät; Maria liest sie nur, wenn du es erlaubst.

        Tagebuch, Basis und Chat bleiben auf dem jeweiligen Gerät und werden nicht abgeglichen. Hera bekommt nur die zwei Tageswerte, wenn das Teilen mit Thalia und Hera eingeschaltet ist.
        """)),
        GuideArticle(id: "ultra-rest", title: "Ultra-Rest", symbol: "cup.and.saucer", body: String(localized: """
        Your protocol is built in twice: **Short Break** (8 min, after 50 min of work) and **Long Break** (16 min, after 100 min).

        Each starts with 15 s to write the next step of your task on paper, then the phases exactly as in the PDF – release, passive awareness (or body scan, do nothing, defuse), simply rest – and the workout with a bell, halfway call and “back to work”.

        Gentle reminders like “Watch the river – don’t swim in it” come in as cues. “No ‘me’”, “Label, don’t follow” and “Wander, don’t ruminate” are in the field notes on the practice page.

        Phone face down: audio keeps running with the screen locked, and the screen dims itself after 25 s.
        """)),
        GuideArticle(id: "voices", title: String(localized: "Voices (ElevenLabs & Apple)"), symbol: "waveform", body: String(localized: """
        1. Create an API key at elevenlabs.io → Settings → API Keys.
        2. In Maria: Settings → Voice → paste the key.
        3. Maria loads your voices and picks **Dallin** as main voice if he is in your library, plus a female voice as second voice. Change both any time.

        Each line is generated once and cached, so the next time it’s instant and offline. Tap **Download voice for offline use** on a practice to prepare it in advance.

        In the player (⚙ slider icon) you can switch voice and **style** live: meditative, calm, neutral, motivational, prayerful, sleepy. Without a key, Maria uses the best Apple voice on your device.

        Write pauses into any text with **[pause 2s]**.
        """)),
        GuideArticle(id: "ai", title: String(localized: "Create anything with an AI"), symbol: "wand.and.stars", body: String(localized: """
        1. Tap **Ask an AI**, choose a preset (e.g. “Turn a document into a session”) and describe what you want.
        2. **Copy prompt** and paste it into ChatGPT, Claude or Gemini – attach your PDF or notes there.
        3. Copy the CSV it answers with, come back and tap **Paste**.
        4. Check the preview (errors and timing notes are shown) and **Import**. Maria builds the practices, timelines, cues, notes, anchors, reminders and journal entries – and can generate the voice right away.

        Re-importing the same practice_id updates it instead of duplicating it. The format is documented in the repo under docs/CSV_FORMAT.md.
        """)),
        GuideArticle(id: "anchors", title: String(localized: "Anchors for situations"), symbol: "lifepreserver", body: String(localized: """
        An anchor links a recurring situation (“Before a hard conversation”, “Anger spike”) to practices that help. Pick the tone – calm or motivational – and the same practice is spoken that way.

        Let an AI write them: Anchors → **Create with AI** lists your situations and asks for a calm and a motivational version of each.
        """)),
        GuideArticle(id: "breaks", title: String(localized: "Break protocols"), symbol: "timer", body: String(localized: """
        Create → **Break protocol** starts with a template (arrive · rest · move). Add segments (guided, breathe, rest, activity, prayer, silent), set each length, write what the voice says, add bells.

        **Fit to X min** scales the whole protocol to a new length while keeping the proportions – a 16-min protocol becomes a 10-min one in one tap.
        """)),
        GuideArticle(id: "gestures", title: String(localized: "Gestures & shortcuts"), symbol: "hand.tap", body: String(localized: """
        **Player:** tap the orb or halo to pause · swipe left/right to skip parts · swipe down to minimise · double-tap for eyes-closed mode · hold the controls to end · tap the timeline to jump.

        **Library:** swipe right to favorite or pin · swipe left to play or delete · long-press for the full menu (priority, plan, collections, share as CSV).

        **Mac:** space = play/pause · ←/→ = previous/next part · esc = minimise · ⌘N new · ⌘I import · ⌘1/⌘2 short/long break · ⌘B breathe. The menu bar icon runs the focus cycle while you work.

        **Siri & Shortcuts:** “Start a short break in Maria”, “Breathe with Maria”, “Start a focus block in Maria”.
        """)),
        GuideArticle(id: "watch", title: "Apple Watch", symbol: "applewatch", body: String(localized: """
        The watch app syncs through iCloud. It starts Ultra-Rest short/long, breathing patterns and silent timers with haptic guidance (works wrist-down), shows today’s minutes and streak, and logs sessions from anywhere: kind, minutes with the Digital Crown, source and mood.
        """)),
    ]

    static let extras: [GuideArticle] = [
        GuideArticle(id: "x-focus", title: String(localized: "Focus cycle"), symbol: "scope", body: String(localized: """
        **What:** a 50-minute work timer that hands over to the right Ultra-Rest break – short after each block, long after every second block – with a notification when it’s time.

        **Why:** your protocol is built around work blocks (“after 50 min”, “after 100 min”). Without a timer the break is the first thing that gets skipped.
        """), isExtra: true),
        GuideArticle(id: "x-mood", title: String(localized: "Mood check-ins"), symbol: "sun.max", body: String(localized: """
        **What:** one tap before and after a session (heavy → bright). The Journal shows your average “mood lift”.

        **Why:** it shows which practices actually help you in which situations – useful data for choosing anchors and for asking an AI to improve them.
        """), isExtra: true),
        GuideArticle(id: "x-health", title: String(localized: "Apple Health mindful minutes"), symbol: "heart.text.square", body: String(localized: """
        **What:** finished sessions (and manual logs) are saved as mindful minutes.

        **Why:** Health becomes the shared place for all your apps (Insight Timer, Calm and Maria write there), and your watch rings see it.
        """), isExtra: true),
        GuideArticle(id: "x-journal", title: String(localized: "One journal for every app"), symbol: "book.closed", body: String(localized: """
        **What:** log sessions from Insight Timer, Calm, The Breathing App or freestyle sits in seconds (also on the watch), or let an AI convert an export into log rows.

        **Why:** you use several apps. Streaks and insights only mean something if everything is in one place.
        """), isExtra: true),
        GuideArticle(id: "x-eyes", title: String(localized: "Eyes-closed mode"), symbol: "moon", body: String(localized: """
        **What:** after 25 s the screen fades to black with only a tiny breathing dot; double-tap toggles it.

        **Why:** Ultra-Rest says “eyes off the screen”. A bright UI during rest works against that.
        """), isExtra: true),
        GuideArticle(id: "x-sound", title: String(localized: "Generated soundscapes & bells"), symbol: "cloud.rain", body: String(localized: """
        **What:** rain, ocean, wind, summer night, warm drone, singing bowls, brown and pink noise – synthesized live on the device, plus real-sounding bowl strikes.

        **Why:** endless and seamless (no loop you start to recognise), no licences, no downloads, tiny app size. Your protocol says “no music with lyrics” – these never have any.
        """), isExtra: true),
        GuideArticle(id: "x-breath", title: String(localized: "Spoken breath cues"), symbol: "wind", body: String(localized: """
        **What:** for the first breaths of a breathing segment the voice says “breathe in … hold … and out”, then lets you continue with the orb, soft chimes and haptics.

        **Why:** you learn the rhythm with guidance, then the voice gets out of the way – like a good teacher.
        """), isExtra: true),
        GuideArticle(id: "x-plan", title: String(localized: "Priority, plans & pins"), symbol: "calendar.badge.plus", body: String(localized: """
        **What:** give practices a priority, plan them for a time (“tomorrow 07:00”) or pin them to Today. Overdue plans glow orange in “Up next”.

        **Why:** the brief asked for task-app-level organisation – priority and deadline translate to “what matters most” and “when I want to do it”.
        """), isExtra: true),
        GuideArticle(id: "x-mac", title: String(localized: "Mac menu bar & Now Playing"), symbol: "menubar.rectangle", body: String(localized: """
        **What:** on the Mac a menu bar icon shows the work block countdown and starts breaks; on every device the lock screen, Control Center and AirPods can pause and skip.

        **Why:** breaks happen at the desk – they should be one click away, not a window away.
        """), isExtra: true),
    ]
}
