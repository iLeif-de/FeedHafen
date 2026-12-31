<p align="center">
  <img src="docs/images/icon.png" width="128" alt="FeedHafen-Symbol">
</p>

<h1 align="center">FeedHafen</h1>

<p align="center">
  Mastodon, Pixelfed, Bluesky und Eurosky in einer ruhigen Timeline, auf Mac, iPhone und iPad.<br>
  <a href="README.md">English</a>
</p>

---

<p align="center">
  <img src="docs/images/de/main-window.png" width="820" alt="FeedHafen am Mac: links die Konten, in der Mitte die gemeinsame Timeline, rechts eine Unterhaltung">
</p>

Wer in mehreren Netzwerken unterwegs ist, wechselt sonst ständig die App. FeedHafen führt die Startseiten aller Konten zusammen und merkt sich, wo du aufgehört hast. Die App spricht direkt mit deinen Diensten, ohne eigenen Server.

Die App ist in Entwicklung (Version 1.0). Ausprobieren kannst du sie in einem kostenlosen Test über TestFlight, siehe [feedhafen.ileif.de](https://feedhafen.ileif.de).

## Funktionen

- **Eine gemeinsame Timeline.** Die Beiträge aller Konten, die neuesten oben. Zu jedem Beitrag steht, über welches Konto er kam; kommt er über mehrere an, erscheint er nur einmal. Jedes Konto lässt sich auch für sich lesen.
- **Die Lesestelle bleibt.** Neue Beiträge kommen beim Start, alle zwei Minuten bei offener App und wenn du aktualisierst, ohne dass sich die Anzeige beim Lesen bewegt. Ein Zähler zeigt, wie viele neue darüber stehen. Beiträge der letzten Tage sind auch ohne Netz lesbar.
- **Reagieren.** Antworten, teilen, favorisieren und zitieren, bei Mastodon auch abstimmen. Du bestimmst, welches deiner Konten handelt.
- **Schreiben.** Beiträge mit Bildern, Bildbeschreibungen, Erwähnungen, Hashtags und Links, bei Mastodon auch Umfragen.
- **Weitergeben.** Bring einen Beitrag zu einem anderen deiner Konten: eigene vollständig, fremde als Karte mit Link.
- **Mitteilungen** aller Konten in einer Liste, **Profile** mit Folgen und Entfolgen, dazu die **Server-Timelines und Feeds**, die der jeweilige Dienst anbietet.
- **Suchen.** Beiträge, Personen und Hashtags über alle Konten zugleich oder eines davon, soweit der Dienst es anbietet. Ein eingefügter Link öffnet den Beitrag.
- **Bilder und Webseiten in der App.** Bilder, Videos und Links öffnen sich, ohne dass du FeedHafen verlässt; für Webseiten kannst du stattdessen den Browser wählen. Ein Klick auf einen Hashtag zeigt dessen neueste Beiträge.
- **Ordner.** Eigene Listen, gemischt aus Hashtags und den lokalen Beiträgen beliebiger Mastodon-Server, auf allen Geräten.
- **Aus anderen Apps.** FeedHafen steht im Teilen-Menü für Webseiten und Text; eine Markierung in Safari bringt ihre Quelle mit.
- **Kurzbefehle.** Beiträge veröffentlichen oder vorbereiten, antworten, Beiträge und Mitteilungen abrufen, Beiträge, Personen und Hashtags suchen, Personen folgen, einen Beitrag zu einem Link finden, teilen, favorisieren oder als Markdown ausgeben.
- **Mehrere Geräte.** Konten und Lesestellen werden über deine eigene iCloud abgeglichen.
- **Zugänglich.** Einstellbare Schriftgröße, Bildbeschreibungen und Beschriftungen für VoiceOver. Die Oberfläche gibt es auf Deutsch und Englisch.

<p align="center">
  <img src="docs/images/de/iphone-ipad.png" width="720" alt="FeedHafen auf dem iPhone mit der gemeinsamen Timeline und auf dem iPad mit Timeline und Unterhaltung">
</p>

Alle Personen und Beiträge auf den Bildern sind erfunden.

Wie alles geht, steht im **[Handbuch](docs/manual.de.md)**.

## Voraussetzungen

- macOS 27, iOS 27 oder iPadOS 27, jeweils oder neuer
- Zum Bauen: Xcode 27 und [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Für den Abgleich zwischen Geräten: ein bezahltes Apple-Entwicklerkonto zum Signieren, derselbe Apple Account auf allen Geräten und ein eingeschalteter iCloud-Schlüsselbund

## Bauen

Lade den Quellcode und gib in seinem Ordner ein:

```sh
xcodegen generate
open FeedHafen.xcodeproj
```

Wähle **My Mac** oder einen Simulator und dann **Product ▸ Run** (⌘R). Das geht ohne Entwicklerteam; jedes Gerät behält seine Konten dann für sich.

**Signierung:** Für iPhone und iPad und für iCloud legst du `Config/Signing.local.xcconfig` an (wird von Git ignoriert), mit deiner Team-ID und einer eigenen Kennung:

```
DEVELOPMENT_TEAM = DEINETEAMID
APP_BUNDLE_ID = de.deinname.feedhafen
CODE_SIGN_IDENTITY = Apple Development
CODE_SIGNING_REQUIRED = YES
#include "Sync.xcconfig"
```

Ohne bezahltes Konto lässt du die letzte Zeile weg, denn iCloud setzt eines voraus. FeedHafen kann dann nichts aus dem Teilen-Menü annehmen.

| Skript | Zweck |
|---|---|
| `scripts/check.sh` | führt die Tests aus und baut für Mac und iOS |
| `scripts/install.sh` | baut die App und spielt sie auf alle verbundenen iPhones und iPads auf |
| `scripts/testflight.sh` | baut die Archive für iOS und macOS; mit `--upload` prüft es vorher alles, erhöht die Build-Nummer und lädt beide zu App Store Connect hoch |
| `scripts/export-icon.sh` | erzeugt das App-Icon aus `Design/` (braucht `rsvg-convert` und ImageMagick) |

## Anmelden

- **Mastodon und Pixelfed:** Gib den Namen deines Servers ein und erlaube den Zugriff auf dessen Seite im Browser. FeedHafen sieht dein Passwort nie.
- **Bluesky und Eurosky:** Nimm deinen Kontonamen und ein App-Passwort, das du in den Kontoeinstellungen des Dienstes erstellst. Dein Hauptpasswort lehnt FeedHafen ab.

## Datenschutz

- Kein eigener Server, keine Werbung, kein Tracking.
- Zugangsdaten liegen nur im Schlüsselbund, bei mehreren Geräten auch in deinem iCloud-Schlüsselbund.
- Kontenliste und Lesestellen liegen im iCloud-Speicher der App, Beiträge der letzten Tage nur auf dem Gerät.
- Um eine Unterhaltung zu ergänzen, fragt die App die öffentliche Schnittstelle des Mastodon-Servers, von dem ein Beitrag stammt, ohne Zugangsdaten. Für eine Link-Vorschau ruft sie die verlinkte Seite auf: beim Schreiben, und beim Lesen nur für Konten, deren Server keine Vorschau erstellt, etwa WordPress. Diese Server sehen deine IP-Adresse, wie bei einem Besuch im Browser.

## Aufbau

Swift 6 und SwiftUI, ohne Fremdpakete.

| Ordner | Inhalt |
|---|---|
| `App/` | die Oberfläche für Mac, iPhone und iPad |
| `Packages/SocialCore/` | alles ohne Oberfläche: Dienste, Timeline, Speicher, Abgleich, mit Tests |
| `project.yml` | Quelle des Xcode-Projekts, das nicht mitgespeichert wird |
| `SPEC.md`, `DECISIONS.md` | Anforderungen und Entscheidungen; Kommentare im Code verweisen darauf, etwa A28 oder D-048 |

## Fehlermeldungen und Ideen

Fehlermeldungen und Ideen sind willkommen. Pull Requests nehme ich derzeit nicht an.

## Ohne Gewähr

FeedHafen wird so bereitgestellt, wie es ist, ohne Gewähr: Ich sage weder Fehlerfreiheit noch Weiterentwicklung zu, und auch nicht auf jede Meldung oder Frage eine Antwort. Die Nutzung erfolgt auf eigene Gefahr.

## Lizenz

© 2026 Leif Jensen-Pistorius. Alle Rechte vorbehalten.

Der Quellcode ist zum Lesen veröffentlicht. Du darfst ihn für dich selbst bauen und ausprobieren. Weitergeben oder verkaufen darfst du ihn nicht, weder verändert noch unverändert. Der vollständige Text steht auf Englisch in [LICENSE](LICENSE).

FeedHafen ist ein unabhängiges Projekt und steht in keiner Verbindung zu Mastodon, Pixelfed, Bluesky oder Eurosky.
