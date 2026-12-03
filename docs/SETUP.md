# Setup – from repo to TestFlight

Everything Claude can’t do for you, in order. Values in `code` are copy-paste ready.

| | |
|---|---|
| App Store name | `Maria - Your Meditation Buddy` |
| Home-screen name | `Maria` |
| Bundle ID (iOS + macOS) | `at.binisoft.maria` |
| Watch bundle ID | `at.binisoft.maria.watchkitapp` |
| SKU | `at.binisoft.maria` |
| Own iCloud container | `iCloud.at.binisoft.maria` |
| Shared iCloud container (exists) | `iCloud.at.binisoft.shared` |
| Shared App Group (exists) | `group.at.binisoft.shared` |

## 0 · Make the repository public
The session could only create it as private. Public = free macOS CI minutes.
GitHub → [Binisoft-at/maria → Settings](https://github.com/Binisoft-at/maria/settings) → *Danger Zone* → **Change visibility** → **Public**.
Nothing secret is in the repo: no keys, certificates or profiles; the ElevenLabs key lives only in your Keychain.

Then **Settings → General → Default branch** → switch to `main`, and delete the old `wip/core` branch on the [Branches](https://github.com/Binisoft-at/maria/branches) page. (GitHub made `wip/core` the default because it was pushed first; it only contains the early core package.)

## 1 · Apple Developer portal
[developer.apple.com/account/resources/identifiers/list](https://developer.apple.com/account/resources/identifiers/list)

1. **+** → **iCloud Containers** → Continue → Description `Maria`, Identifier `iCloud.at.binisoft.maria` → Continue → Register.
2. **+** → **App IDs** → **App** → Continue →
   - Description `Maria`, **Explicit** Bundle ID `at.binisoft.maria`
   - Capabilities: **App Groups**, **iCloud** (select *Include CloudKit support*), **Push Notifications**, **HealthKit**
   - Continue → Register.
3. Open **Maria (at.binisoft.maria)** →
   - App Groups → **Configure** → tick `group.at.binisoft.shared` → Continue → Save
   - iCloud → **Configure/Edit** → tick `iCloud.at.binisoft.maria` **and** `iCloud.at.binisoft.shared` → Continue → Save → confirm.
4. **+** → **App IDs** → **App** → Description `Maria Watch`, Explicit `at.binisoft.maria.watchkitapp`, same four capabilities → Register → configure App Groups (`group.at.binisoft.shared`) and iCloud (both containers) exactly like step 3.

## 2 · App Store Connect
[appstoreconnect.apple.com/apps](https://appstoreconnect.apple.com/apps) → **+** → **New App**
- Platforms: **iOS** and **macOS**
- Name `Maria - Your Meditation Buddy` · Primary language English (U.S.)
- Bundle ID `at.binisoft.maria` · SKU `at.binisoft.maria` · User Access **Full Access** → Create.

Then in the app: **TestFlight** → Internal Testing → **+** → group `Binisoft Team` → enable **automatic distribution** → add yourself.

## 3 · GitHub repository secrets
[github.com/Binisoft-at/maria/settings/secrets/actions](https://github.com/Binisoft-at/maria/settings/secrets/actions) → **New repository secret** – the same “Binisoft CI” (Admin) key as the other apps:

| Name | Value |
|---|---|
| `APPLE_TEAM_ID` | Team ID ([Membership details](https://developer.apple.com/account#MembershipDetailsCard)) |
| `ASC_KEY_ID` | Key ID of “Binisoft CI” ([Users and Access → Integrations](https://appstoreconnect.apple.com/access/integrations/api)) |
| `ASC_ISSUER_ID` | Issuer ID (same page, above the key list) |
| `ASC_KEY_P8` | Full content of `AuthKey_<KeyID>.p8`, including the BEGIN/END lines (base64 also works) |

## 4 · First TestFlight build
[Actions → TestFlight](https://github.com/Binisoft-at/maria/actions/workflows/testflight.yml) → **Run workflow** → pick branch `main` in the dropdown. Every later push to `main` uploads automatically; the build number is the workflow run number. Builds show up in TestFlight after Apple’s processing (5–30 min).

## 5 · CloudKit schema (once, before relying on sync in TestFlight)
TestFlight uses the CloudKit **Production** environment, which only knows record types that were deployed from **Development**. Development stays empty until a development build of Maria has run, so there is nothing to deploy before this:
1. In Terminal (replace the Team ID):
   ```bash
   git clone -b main https://github.com/Binisoft-at/maria.git && cd maria
   echo 'DEVELOPMENT_TEAM = ABCDE12345' > Config/Local.xcconfig
   brew install xcodegen   # once
   make open
   ```
2. In Xcode choose the **Maria-macOS** scheme and **My Mac**, press ⌘R. On a signing error: project → target Maria-macOS → Signing & Capabilities → Team. The Mac must be signed into iCloud.
3. In the running app: **Maria → Settings… (⌘,) → About → Initialize iCloud schema (development)**. This creates all five record types (CD_Practice, CD_PracticeCollection, CD_Situation, CD_SessionLog, CD_Reminder) in Development.
4. [CloudKit Console](https://icloud.developer.apple.com/dashboard) → `iCloud.at.binisoft.maria` → **Deploy Schema Changes…** → Deploy to Production.

## 6 · Voice (in the app)
1. [elevenlabs.io → Voice Library](https://elevenlabs.io/app/voice-library) → find **Dallin** → *Add to my voices* (and one female voice you like).
2. [elevenlabs.io → API Keys](https://elevenlabs.io/app/settings/api-keys) → Create key with *Text to Speech*, *Voices (read)* and *User (read)* access.
3. Maria → Settings → Voice → paste the key → Save. Maria picks Dallin as main voice automatically.
