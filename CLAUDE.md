# FeedHafen

App für Mac, iPhone und iPad, die Konten bei Mastodon, Pixelfed, Bluesky und Eurosky zum Lesen und Reagieren bündelt.
Arbeitsweise nach Skill `projekt-spec`, Stufe 1.

## Vor der Arbeit
- `SPEC.md`, `DECISIONS.md` und `PROGRESS.md` lesen (`PROGRESS.md` nur im privaten Repo).

## Projektregeln
- Kein App-Code, bevor die Spec als 1.0 freigegeben ist.
- Mit echten Konten nur lesen. Antworten, Teilen, Favorisieren nur nach ausdrücklicher Zustimmung.
- Zugangsdaten gibt Leif selbst ein. Sie stehen nie in Dateien, Protokollen, Tests oder im Gespräch.
- Beispielantworten für Tests anonymisieren: keine echten Namen, Kontonamen, Texte oder Adressen.

## Technik
- Swift mit SwiftUI, SwiftData, keine Fremdpakete (D-001, D-003, D-005).
- `Share/` Erweiterung für das Teilen-Menü (A30), legt nur Entwürfe ab.
- `App/` Oberfläche, `Packages/SocialCore/` alles ohne Oberfläche, mit Tests.
- `project.yml` ist die Quelle der Projektdatei: nach Änderungen oder neuen Dateien `xcodegen generate`.
- Prüfen: `scripts/check.sh` (Tests, auch optimiert, Bau für Mac und für iOS gleichzeitig). Nur Tests: `swift test --package-path Packages/SocialCore`.
- Signierung: `Config/Signing.local.xcconfig` (nicht in Git) setzt Team und Bundle-ID; ohne sie wird ad hoc gebaut. Für den iCloud-Abgleich bindet sie `Sync.xcconfig` ein.
- Aufspielen auf verbundene iPhones und iPads: `scripts/install.sh`.
- TestFlight (D-032): `scripts/testflight.sh` baut nur, mit `--upload` prüft es, erhöht die Build-Nummer, lädt zu Apple hoch und speichert die Nummer; nur auf Wunsch und erst, wenn Leif die Fassung lokal ausprobiert hat.
- `erkundung/probe.swift` ist das Testprogramm für die Dienste, nur lesend.
