# Buddy design v1.0 – developer note

Maria's calm working layer and the Maria figure. Adopted from the owner-approved buddy design v1.0 handoff,
only the parts this app needs. The handoff documents themselves are not part of the repository.

## What was adopted

- **Tokens** (`Shared/Theme/BuddyTokens.swift`): semantic colours for light and dark, spacing, corners, motion.
  Page backgrounds, cards and text use them. Session and morning-routine *runs* keep their vivid colour worlds,
  giant timer and edge glow; practice artwork (`PracticeArt`) stays as content illustration on cards and heroes.
  Text always sits on a solid surface.
- **Type**: the native system font for the interface. `Font.display…`, `displayFont(_:)` keep their names but are
  SF now (no New York). Timers stay rounded with monospaced digits.
- **Figure**: a static Maria, editorial texts and deterministic reactions to *confirmed* local events (a session
  that was saved, a reflection that was added). Everywhere outside the coach chat this stays stage 1: no generated
  text, no AI claims.
- **Stage 2 – the coach chat** (`docs/MIND.md`): the only place where Maria speaks with generated text. It is opt-in
  (the person adds their own API key and gives consent), every answer is labelled "Maria · KI" / "Maria · AI", the
  figure appears only in the empty chat (rows use the small avatar), and the AI only proposes – practices, journal
  questions, goals and notes become cards the person confirms. Safety questions (emergency, crisis, medication) are
  answered by fixed text with help numbers before anything is sent.
- **Presence** (`BuddyPresence`, Settings, `UserDefaults` key `buddy.presence`): `full` (larger figure on welcome
  and explanation screens), `compact` (default: one small figure per screen where it helps), `quiet` (no figure,
  no hints). One visible buddy anchor per screen at most.
- **Motion**: 160 ms (small UI), 240 ms (cards, sheet content), 600 ms (one gesture), 900 ms max for a confirmed
  success, 6 s idle period for an optional swell on a hero figure. Reduce Motion = static pose; nothing loops in
  the background or while the app is not in front.
- **Accessibility**: the figure is decorative and hidden from VoiceOver; whatever it expresses is also in text.
  At accessibility text sizes the figure shrinks first (64 pt at most) and cards stack. Colour is never the only
  signal (status has a symbol and words).
- **Domain boundaries**: no therapeutic promises; discomfort or dizziness ends a session at once, without
  persuasion to continue; spiritual content only when chosen; no shame and no daily-streak pressure; no surprise
  voice or success sounds that break silence; success texts only after the operation really succeeded.

## Colour tokens (`Tone`)

| Token | Light | Dark |
|---|---|---|
| background | #F8F7F4 | #111727 |
| surface | #FFFFFF | #1B2438 |
| surfaceRaised | #EFEEE9 | #25314A |
| textPrimary | #17213B | #F5F7FC |
| textSecondary | #526078 | #B8C2D6 |
| divider (decorative) | #D8DDE5 | #3C4860 |
| controlBorder | #6D7890 | #9AA9C2 |
| focus | #2459AE | #A8C8FF |
| successText / warningText / errorText | #17653F / #825500 / #AD2636 | #8DDAB0 / #F1CD79 / #FFABB4 |
| brand (marks, not text) | #8D53B7 | #8D53B7 |
| accentText | #70418F | #D5B3F5 |
| actionFill / actionForeground | #70418F / #FFFFFF | #D5B3F5 / #17213B |
| subtleSurface / onSubtle | #F0ECEF / #17213B | #25314A / #F5F7FC |

Figure colours (illustration only, never text or buttons): body #B38BDE, highlight #DEC5F4, shadow #825BB0,
face #17213B. The watch always uses the dark values. The app's `AccentColor` is #70418F / #D5B3F5,
`LaunchBackground` #F8F7F4 / #111727.

## API

```swift
// Shared (iOS, macOS, watchOS)
enum Tone   { background, surface, surfaceRaised, textPrimary, textSecondary, divider, controlBorder, focus,
              successText, warningText, errorText, brand, accentText, actionFill, actionForeground,
              subtleSurface, onSubtle, buddyBody, buddyHighlight, buddyShadow, buddyFace: Color }
enum Gap    { xxs 4, xs 8, s 12, m 16, l 20, xl 24, xxl 32, xxxl 40; page 20, cardPadding 20 }
enum Corner { card 24, small 16, button 16 }
enum Pace   { fast 0.16, standard 0.24, gesture 0.6, celebrationMax 0.9, idlePeriod 6.0; ui, fastUI: Animation }

enum BuddyPose: String { idle, happy, explaining }          // stage 1: every pose shows "MariaBuddyTile"
enum BuddyPresence: String { full, compact, quiet; storageKey, current, title, detail }
BuddyFigure(pose: .idle, size: 96, halo: true, breathing: false)
BuddyAvatar(size: 32)
view.buddyNod(trigger: value)                                // one nod per change, nothing under Reduce Motion

// App (iOS, macOS)
BuddyCard(eyebrow:title:message:pose:presence:) { primary and/or secondary Button }
BuddyEmptyState(title:message:pose:) { one Button }
CompletionNote(title:message:)
.buttonStyle(.primaryAction) / .buttonStyle(.secondaryAction)
view.surfaceCard(padding:) / view.pageBackground()
```

Debug review: `-MariaScreenshot buddy-gallery` (figure, avatar), `buddy-components` (cards, buttons) and
`buddy-tokens` (colours, empty state, completion) open `App/Sources/Root/BuddyGalleryScreen.swift`; the screenshot
workflow shoots them as `39-…`, `39b-…`, `39c-…`.

## Assets

Stage 1 uses the approved original artwork – the same image as the app icon – for the figure and the avatar:
`MariaBuddyTile` (Maria on her purple tile with the warm arc, square, opaque), shown with the icon's continuous
rounding (`BuddyPose.cornerRadius(for:)`). Sizes: app 600 px, watch 300 px, iOS widgets 240 px, watch widgets
160 px (`Widgets/iOS/Resources/Assets.xcassets`, `WatchWidgets/Resources/Assets.xcassets`). The source art is about
300 px wide, so the figure looks best up to about 100 pt on 3x screens and 150 pt on 2x screens; keep heroes in that
range. Identity locks for any future artwork: one round lilac body, closed arc eyes and a tiny U smile, two mitten
hands open to the sides, purple sitting legs, three large light lotus petals in front, an optional warm thin arc
above the head (not a religious symbol).

App icon: iPhone/iPad and Apple Watch use the delivered 1024 px artwork unchanged (no separately designed dark or
tinted variant exists, so the system derives those); the Mac sizes place the same art in the macOS tile layout
(824 px rounded tile at 100 px, soft shadow).
