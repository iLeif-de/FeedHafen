---
erstellt: 2026-12-25
geändert: 2026-12-29
---
<p align="center">
  <img src="images/icon.png" width="96" alt="FeedHafen-Symbol">
</p>

# FeedHafen: Handbuch

[English](manual.md)

FeedHafen zeigt deine Konten bei Mastodon, Pixelfed, Bluesky und Eurosky in einer App, auf Mac, iPhone und iPad. Dieses Handbuch beschreibt Version 1.0. Alle Personen und Beiträge auf den Bildern sind erfunden.

**Inhalt**

1. [Konto hinzufügen](#konto-hinzufügen)
2. [Das Fenster](#das-fenster)
3. [Lesen](#lesen)
4. [Reagieren](#reagieren)
5. [Schreiben](#schreiben)
6. [Mitteilungen](#mitteilungen)
7. [Profile](#profile)
8. [Suchen und entdecken](#suchen-und-entdecken)
9. [Ordner](#ordner)
10. [Auf dem iPhone und iPad](#auf-dem-iphone-und-ipad)
11. [Mehrere Geräte](#mehrere-geräte)
12. [Einstellungen](#einstellungen)
13. [Aus anderen Apps teilen](#aus-anderen-apps-teilen)
14. [Kurzbefehle](#kurzbefehle)
15. [Tastatur](#tastatur)
16. [Wenn etwas nicht klappt](#wenn-etwas-nicht-klappt)
17. [Datenschutz](#datenschutz)

## Konto hinzufügen

Klicke in der Seitenleiste auf **Konto hinzufügen …** und wähle den Dienst. Auf dem iPhone findest du den Befehl unter **Konten**.

<img src="images/de/manual-sign-in.png" width="440" alt="Fenster „Konto hinzufügen“ mit Dienst, Kontoname und App-Passwort">

**Mastodon und Pixelfed**

1. Gib den Namen deines Servers ein, zum Beispiel `mastodon.social`.
2. Klicke auf **Im Browser fortfahren**.
3. Erlaube den Zugriff auf der Seite deines Servers. FeedHafen sieht dein Passwort nie.

**Bluesky und Eurosky**

1. Klicke auf **App-Passwort erstellen …**. Im Browser öffnet sich die Seite von Bluesky dafür. Melde dich dort an, bei Eurosky mit `eurosky.social` als Anbieter, erstelle ein App-Passwort und kopiere es.
2. Gib in FeedHafen deinen vollständigen Kontonamen ohne @ ein und dazu das App-Passwort.
3. Klicke auf **Anmelden**. Dein Hauptpasswort lehnt FeedHafen ab. Mit iCloud-Schlüsselbund gilt die Anmeldung auch auf deinen anderen Geräten.

Du kannst beliebig viele Konten hinzufügen, auch mehrere beim selben Dienst.

**Konto entfernen:** Rechtsklick auf das Konto, dann **Konto entfernen …**. Zugangsdaten und gespeicherte Beiträge werden gelöscht. Das Konto beim Dienst bleibt bestehen.

## Das Fenster

<img src="images/de/main-window.png" width="820" alt="Hauptfenster am Mac mit Seitenleiste, Timeline und Unterhaltung">

- **Links:** Startseite, Mitteilungen, Suche, Ordner und deine Konten. Eine Zahl zeigt, wie viel neu ist.
- **Mitte:** die Beiträge der gewählten Ansicht. Darüber liegen die Knöpfe **Aktualisieren** und **Neuer Beitrag**.
- **Rechts:** was du geöffnet hast, zum Beispiel eine Unterhaltung oder ein Profil. Der Pfeil führt zurück.

## Lesen

**Startseite** mischt die Beiträge aller Konten, die neuesten stehen oben. Klickst du ein Konto an, siehst du nur dessen Beiträge. Unten rechts am Beitrag steht, über welchen Dienst er kam. Kommt derselbe Beitrag über mehrere Konten, erscheint er nur einmal.

**Neue Beiträge** kommen beim Start, bei der Rückkehr zur App und alle zwei Minuten, solange sie offen ist. Du kannst auch selbst aktualisieren: mit dem Knopf oder indem du die Liste ganz oben nach unten ziehst.

**Deine Lesestelle bleibt**, wenn neue Beiträge eintreffen. Eine Linie **Neue Beiträge** trennt sie von denen, die du schon kennst. Der Knopf oben über der Liste zeigt, wo du stehst:

- **↑ 17** in Grau: 17 Beiträge stehen darüber, alle bekannt.
- **↑ 5** in Blau: 5 Beiträge stehen darüber, alle neu.
- **5 neu · ↑ 20** in Blau: 20 Beiträge stehen darüber, 5 davon sind neu.

Der erste Klick führt zum Anfang der neuen Beiträge, der nächste ganz nach oben. Beide Ziele bietet auch das Menü an: am Mac der kleine Pfeil daneben, auf iPhone und iPad hältst du den Knopf gedrückt.

Hast du beim Sprung nach oben neue Beiträge übersprungen, erscheint dort ein gebogener Pfeil. Er bringt dich zurück zu der Stelle, an der du aufgehört hast.

| Du klickst auf | Es öffnet sich |
|---|---|
| einen Beitrag | die Unterhaltung |
| einen zitierten Beitrag, eingerahmt in einem anderen | dessen Unterhaltung |
| Bild oder Name einer Person | das Profil |
| einen Hashtag | die neuesten Beiträge dazu |
| ein Bild oder Video | die große Ansicht |
| einen Link | die Webseite in der App |

**Bilder** lassen sich vergrößern, mehrere Bilder eines Beitrags durchblättern. Hat ein Bild eine Beschreibung, zeigt sie der Knopf **ALT**.

<img src="images/de/manual-picture.png" width="560" alt="Bildansicht mit Knöpfen zum Blättern, für die Beschreibung und zum Teilen">

Beiträge mit einem **Warntext** bleiben zugeklappt, bis du sie öffnest. Haben nur die Bilder oder Videos eine **Inhaltswarnung**, entscheidet die Einstellung in deinem Konto, ob sie verdeckt sind. Unter **Einstellungen > Lesen** kannst du das ändern. Beiträge der letzten sieben Tage kannst du auch ohne Netz lesen.

**Übersetzen:** Wähle im Menü **…** eines Beitrags **Übersetzen …**. Es öffnet sich die Übersetzung des Systems. Auf iPhone und iPad kannst du dafür in den Systemeinstellungen unter **Apps > Standard-Apps** eine andere App einstellen, am Mac übersetzt immer Apple.

## Reagieren

Unter jedem Beitrag stehen die Knöpfe zum **Antworten** (die Sprechblase mit der Zahl der Antworten), **Teilen** und **Favorisieren**, für das **Teilen-Menü** des Systems und **…** für weitere Befehle. Ein zweiter Klick auf Teilen oder Favorisieren nimmt es zurück.

- **Welches Konto handelt?** Das Konto, über das der Beitrag kam. Für ein anderes klickst du mit rechts auf das Symbol. Auf iPhone und iPad hältst du es gedrückt. Dort siehst du auch, wer geteilt oder favorisiert hat.
- **Zitieren …** setzt deinen eigenen Text über den Beitrag, soweit Dienst und Verfasser es erlauben.
- **Weitergeben an …** bringt einen Beitrag zu einem anderen deiner Konten, auch in das andere Netzwerk. Eigene Beiträge werden mit Text und Bildern übernommen, fremde als Karte mit Link. Du siehst vorher den Entwurf.
- **Abstimmen** kannst du bei Umfragen auf Mastodon.
- **Löschen …** gibt es bei eigenen Beiträgen.

### Stummschalten und Blockieren

Beides steht im Menü eines Beitrags und einer Person und im Profil hinter **…**. FeedHafen fragt vorher nach und nennt das Konto, das handelt. Es gilt beim Dienst, also auch in anderen Apps.

- **Stummschalten …** blendet die Beiträge der Person aus. Sie erfährt es nicht.
- **Blockieren …** wirkt in beide Richtungen. Bei Bluesky und Eurosky ist öffentlich einsehbar, wer wen blockiert.
- **Zurücknehmen** kannst du beides im Profil der Person.

Mastodon-Konten von früher musst du dafür einmal **erneut anmelden**. Lesestand und Beiträge bleiben erhalten.

Ein Rechtsklick auf Beiträge, Personen, Bilder und Konten zeigt alle Befehle, die dort möglich sind. Auf einem zitierten Beitrag kannst du so der Person folgen oder ihn im Browser öffnen.

## Schreiben

Klicke auf **Neuer Beitrag** oder drücke ⌘ N.

<img src="images/de/manual-compose.png" width="620" alt="Schreibfenster mit Text, Hashtag und Link-Vorschau">

1. **Wähle oben das Konto.** Ein neuer Beitrag geht über genau ein Konto hinaus.
2. **Schreibe deinen Text.** Unten rechts steht, wie viele Zeichen übrig sind.
3. **Füge bei Bedarf etwas ein.** Die Leiste unten bietet Bilder, Erwähnungen, Hashtags, Links und Emoji, je nach Dienst auch Inhaltswarnung und Umfrage.
4. **Klicke auf Senden** oder drücke ⌘ ↩.

- **Personen erwähnen:** Tippe @ und mindestens zwei Zeichen, dann erscheinen Vorschläge.
- **Bilder beschreiben:** So wissen auch Menschen, die das Bild nicht sehen, was darauf ist. Fehlt eine Beschreibung, erinnert dich FeedHafen vor dem Senden.
- **Links:** Zu einem Link erscheint eine Vorschau. Mit dem x entfernst du sie.
- **Pixelfed:** Ein neuer Beitrag braucht mindestens ein Bild.

### Was gilt aus deinem Konto?

FeedHafen übernimmt, was du bei deinem Dienst eingestellt hast: die Sichtbarkeit, die Inhaltswarnung für Bilder und wer antworten oder zitieren darf. Für einen einzelnen Beitrag kannst du davon abweichen. Dafür ist der Knopf mit dem Sprachkürzel da, zum Beispiel **DE**:

| Auswahl | Dienste | Bedeutung |
|---|---|---|
| **Sprache** | alle außer Pixelfed | FeedHafen erkennt sie beim Schreiben und gibt sie mit. Stimmt sie nicht, wählst du hier eine andere. |
| **Bilder verdecken** | Mastodon, Pixelfed | Andere sehen die Bilder erst nach einem Klick, auch ohne Warntext. |
| **Wer darf antworten** | Bluesky, Eurosky | alle, niemand oder bestimmte Gruppen |
| **Wer darf zitieren** | Mastodon ab Version 4.5, Bluesky, Eurosky | alle oder niemand, bei Mastodon auch nur Follower |

Eine Hand auf dem Knopf zeigt, dass nicht alle antworten oder zitieren dürfen.

FeedHafen ändert die Einstellungen in deinem Konto nicht. Das machst du auf der Webseite des Dienstes; die Links dorthin stehen unter **Einstellungen > Lesen**. Kann FeedHafen die Einstellungen eines neuen Kontos nicht abrufen, sendet es nichts und nennt den Grund.

### Wenn das Senden nicht klappt

Scheitert das Senden, bleibt dein Text erhalten. FeedHafen sendet nichts von selbst ein zweites Mal.

> **Wer kann das lesen?** Bei Mastodon wählst du die Sichtbarkeit. Bei Bluesky und Eurosky sind Beiträge **immer öffentlich**, auch wenn sie mit @Name an eine Person gerichtet sind. Private Nachrichten des Bluesky-Chats zeigt und sendet FeedHafen nicht.

## Mitteilungen

<img src="images/de/manual-notifications.png" width="620" alt="Mitteilungen aller Konten mit einer privaten Erwähnung">

Antworten, Erwähnungen, geteilte und favorisierte Beiträge und neue Follower aller Konten stehen in einer Liste. Auf Antworten und Erwähnungen kannst du gleich dort reagieren.

Eine **Private Erwähnung** von Mastodon trägt ein Schloss: Nur die Erwähnten sehen sie. Antwortest du darauf, nennt der Entwurf alle, die deine Antwort lesen können.

FeedHafen schickt keine Mitteilungen an das System. Neues siehst du an den Zahlen in der App.

### Neue Beiträge bestimmter Personen

Möchtest du nichts von jemandem verpassen, klicke im Profil auf die **Glocke**. Gefüllt heißt eingeschaltet. Dasselbe bietet **Benachrichtigen …** im Menü eines Beitrags oder einer Person. Neue Beiträge stehen dann in den Mitteilungen.

- Dein Konto muss der Person folgen. Bei Bluesky und Eurosky kann sie die Glocke einschränken oder abschalten.
- Pixelfed bietet das nicht an.
- Die Glocke gilt beim Dienst, also auch in dessen eigener App. Diese kann dir ein Banner auf den Sperrbildschirm schicken.

## Profile

<img src="images/de/manual-profile.png" width="820" alt="Profil einer Person in der rechten Spalte">

Ein Klick auf Bild oder Name öffnet das Profil. Dort kannst du der Person **folgen** oder sie **entfolgen** und siehst, ob sie dir folgt. Ein Klick auf „Folgt“ oder „Follower“ zeigt die Personen. Darunter steht, welches deiner Konten handelt.

Dein eigenes Profil öffnest du mit einem Rechtsklick auf dein Konto und **Mein Profil**.

## Suchen und entdecken

<img src="images/de/manual-search.png" width="560" alt="Suche nach „Hafen“ mit Beiträgen aus mehreren Diensten">

Öffne **Suche** in der Seitenleiste oder drücke ⌘ F, auf dem iPhone unter **Entdecken**. Gib etwas ein und bestätige mit der Eingabetaste.

- Du findest Beiträge, Personen und Hashtags, über alle Konten oder nur eines.
- Beginnt deine Eingabe mit @ oder #, erscheinen zuerst Personen oder Hashtags.
- Fügst du den Link zu einem Beitrag ein, öffnet er sich in FeedHafen.
- Nicht jeder Server von Mastodon und Pixelfed durchsucht Beiträge.

**Weitere Timelines** stehen über den Beiträgen eines einzelnen Kontos:

<img src="images/de/manual-account.png" width="620" alt="Einzelnes Konto mit Startseite, Entdecken, Server und World">

- **Mastodon und Pixelfed:** Entdecken (gerade beliebt), Server (dein Server) und World (alle bekannten Server). Ein Server kann sie abschalten.
- **Mastodon:** dazu deine eigenen Listen. In neueren Fassungen heißen sie dort „Eigene Feeds“. Du legst sie auf der Webseite deines Servers an.
- **Friendica:** deine Kreise, in denen jemand ist, und Kanäle, die du selbst angelegt hast. Eingebaute Kanäle, Gruppen und leere Kreise zeigt FeedHafen nicht.
- **Bluesky und Eurosky:** deine angehefteten Feeds und alle deine Personenlisten, auch nicht angeheftete.

Auf Mac und iPad stehen alle Listen auch direkt in der Seitenleiste, in der Gruppe **Listen** zwischen Ordnern und Konten. Du kannst sie einklappen wie die Ordner. Auf dem iPhone findest du Listen unter **Entdecken** beim Konto.

Eine neue Liste erscheint, wenn du zu FeedHafen zurückkehrst oder das Konto öffnest. Das kann eine Minute dauern.

**Liste oder Ordner?** Eine Liste sammelt Personen, gehört zu einem Konto und entsteht beim Dienst. Ein Ordner sammelt Hashtags und Server über alle Konten und entsteht in FeedHafen.

**Personen nur in der Liste lesen:** Bei Mastodon hat jede Liste den Schalter „Mitglieder auf der Startseite ausblenden“.

- Ist er an, lässt dein Server neue Beiträge dieser Personen aus der Startseite weg. Sie fehlen dann auch in der gemeinsamen Startseite von FeedHafen und stehen nur noch in der Liste.
- Beiträge, die FeedHafen schon geladen hat, können noch stehen bleiben.
- Folgst du derselben Person mit einem weiteren Konto, erscheint sie darüber weiterhin.
- Bluesky und Eurosky haben keinen solchen Schalter.

## Ordner

Ein Ordner ist eine eigene Liste neben der Startseite. Er mischt Beiträge mit bestimmten Hashtags und alles, was auf bestimmten Mastodon-Servern öffentlich geschrieben wird, neueste zuerst.

<img src="images/de/manual-folder.png" width="820" alt="Ordner „Hafen &amp; Meer“ mit Beiträgen aus mehreren Diensten">

1. Wähle **Neuer Ordner …** in der Seitenleiste, auf dem iPhone unter **Entdecken**.
2. Gib einen Namen ein, dazu Hashtags oder die Adressen von Servern.
3. **Sichern**.

- **Hashtags:** Danach werden alle deine Konten gefragt.
- **Server:** Du brauchst dort kein Konto. FeedHafen fragt den Server beim Hinzufügen, ob er seine Beiträge zeigt. Manche zeigen sie nur Angemeldeten, darunter mastodon.social; das steht dann im Fenster.
- **Reagieren:** Zum Antworten, Teilen, Favorisieren und für die Unterhaltung sucht der Server eines deiner Konten den Beitrag. Dafür brauchst du ein Konto bei Mastodon oder Pixelfed.
- **Stummgeschaltete und Blockierte:** Ein fremder Server kennt deine Liste nicht. Diese Personen können dort nach dem Neuladen wieder erscheinen.
- **Ändern oder löschen:** über den Knopf mit den Reglern oder das Kontextmenü des Ordners.
- **Auf allen Geräten:** Mit iCloud erscheinen deine Ordner überall.

Die Beiträge stehen nur im Ordner, nicht in der Startseite. Der Ordner beginnt immer oben.

## Auf dem iPhone und iPad

<img src="images/de/manual-iphone.png" width="820" alt="iPhone mit Startseite, Unterhaltung und Konten">

Auf dem **iPhone** führt die Leiste unten zu Startseite, Mitteilungen, Entdecken und Konten. Der blaue Knopf beginnt einen Beitrag. Die Einstellungen liegen unter **Konten** hinter dem Zahnrad.

Auf dem **iPad** siehst du die Spalten wie am Mac. In einem schmalen Fenster sieht FeedHafen aus wie auf dem iPhone.

Statt mit rechts zu klicken, hältst du Beiträge, Personen und Bilder gedrückt. Im geöffneten Beitrag markiert langes Drücken den Text, damit du ihn kopieren kannst. Die Befehle stehen dort unter **…**.

## Mehrere Geräte

FeedHafen gleicht Konten und Lesestellen über deine eigene iCloud ab.

- **Voraussetzung:** Alle Geräte nutzen denselben Apple Account, und der iCloud-Schlüsselbund ist eingeschaltet.
- **Konten:** Meldest du dich auf einem Gerät an, erscheint das Konto auch auf den anderen. Entfernst du es, verschwindet es überall.
- **Lesestelle:** Liest du auf einem Gerät weiter, zieht ein anderes nach, meist nach wenigen Sekunden. Wie schnell das geht, hängt von iCloud ab. Während du blätterst, springt nichts.
- **Ohne Netz:** Deine Stelle wird später weitergegeben. Es gilt die, an der zuletzt gelesen wurde.

## Einstellungen

Am Mac mit ⌘ , auf iPhone und iPad über das Zahnrad.

<img src="images/de/manual-settings.png" width="480" alt="Einstellungen für die Schriftgröße mit Vorschau">

- **Darstellung:** Schriftgröße mit Vorschau.
- **Lesen:** Webseiten in FeedHafen oder im Browser öffnen; Medien mit Inhaltswarnung **Wie im Konto**, **Immer anzeigen** oder **Immer verdecken**. Hier stehen auch die Links zu den Einstellungen deiner Konten. **Auf Kontoeinstellungen zurücksetzen** verwirft, was du in FeedHafen abweichend eingestellt hast, auch die zuletzt benutzte Sprache.
- **Vorlesen:** eine Stimme je Sprache und das Tempo.
- **Konten:** hinzufügen, erneut anmelden, entfernen.

## Aus anderen Apps teilen

Webseiten und Text gibst du über das Teilen-Menü einer anderen App an FeedHafen, zum Beispiel aus Safari oder Notizen. Ein kleines Fenster zeigt den Entwurf. **FeedHafen öffnen** bringt dich gleich dorthin. Mit **OK** bleibst du in der anderen App, und der Entwurf öffnet sich, sobald du zu FeedHafen wechselst. Dort wählst du das Konto und sendest.

- **Webseite:** Der Entwurf enthält den Link.
- **Zitat mit Quelle:** Markiere in Safari den Text und teile dann die **Seite**. Der Entwurf enthält das Zitat und den Link. Mit **Teilen …** direkt im Menü der Markierung kommt nur der Text an, denn Safari gibt dort die Adresse nicht mit.
- **FeedHafen fehlt im Teilen-Menü?** Auf iPhone und iPad steht es beim ersten Mal unter **Mehr**.

## Kurzbefehle

In Apples App **Kurzbefehle** bietet FeedHafen diese Aktionen:

- **Schreiben:** Beitrag veröffentlichen, Beitrag vorbereiten, Auf Beitrag antworten
- **Lesen:** Beiträge abrufen, Mitteilungen abrufen, Beiträge einer Person abrufen, Beiträge mit Hashtag abrufen, Beitrag zu Link finden, Beitrag als Markdown ausgeben
- **Suchen:** Beiträge suchen, Personen suchen, Hashtags suchen
- **Reagieren:** Beitrag teilen, Beitrag favorisieren, Person folgen, Über neue Beiträge benachrichtigen
- **Öffnen:** FeedHafen öffnen bei Startseite, Mitteilungen, Suche oder einem Konto

Wo eine Person verlangt wird, genügt auch ihr Kontoname als Text. Teilen, Favorisieren, Folgen und die Glocke lassen sich mit **Zurücknehmen** umkehren.

Vor dem Veröffentlichen, Antworten, Teilen und Folgen fragt der Kurzbefehl nach. Das lässt sich in der Aktion abschalten.

Beim Schreiben gelten die Einstellungen deines Kontos, solange in der Aktion **Wie im Konto** steht. Diese Felder helfen dir weiter:

- **Bildbeschreibungen:** eine Zeile je Bild, in derselben Reihenfolge wie die Bilder.
- **Warntext:** Andere sehen ihn zuerst und müssen den Beitrag öffnen. **Bilder verdecken** geht auch ohne Text.
- **Sprache:** Bleibt das Feld leer, erkennt FeedHafen sie.
- Kennt ein Dienst ein Feld nicht, nennt die Aktion das und sendet nichts.
- Als Bilder gehen zum Beispiel JPEG, PNG, HEIC, WebP und GIF, aber kein SVG.

Für einen Kurzbefehl im Teilen-Menü lässt du ihn URLs empfangen und beginnst mit **Beitrag zu Link finden**.

## Tastatur

Auf Mac und iPad mit Tastatur bewegst du dich ohne Zusatztaste durch die Spalten. Die Spalte, in der du gerade bist, zeigt einen farbigen Rahmen, die Seitenleiste einen weißen im gewählten Eintrag. Beim Start ist nichts umrahmt; Tab markiert den obersten sichtbaren Beitrag. Klickst oder tippst du irgendwo hin, geht es dort weiter.

| Tasten | Wirkung |
|---|---|
| J oder ↓ | nächster Eintrag |
| K oder ↑ | voriger Eintrag |
| Leertaste | den markierten Beitrag rechts zeigen und in der Liste bleiben |
| L, → oder Eingabe | den markierten Beitrag öffnen und nach rechts gehen |
| H oder ← | eine Seite zurück, dann eine Spalte nach links |
| Tab | nächste Spalte; rechts nacheinander zu Person, Links, Bildern, Zitat und Vorschau des Beitrags |
| ⇧ Tab | das Gleiche rückwärts |
| Escape | wieder der ganze Beitrag |
| V | vorlesen, was markiert ist; noch einmal: aufhören |

**Ein Zitat öffnen:** Beitrag mit Eingabe öffnen, Tab drücken, bis das Zitat umrahmt ist, dann Eingabe. Mit H geht es zurück. Links, Bilder und Profile öffnest du genauso. In einer Umfrage stimmst du mit Maus oder Finger ab.

Mit H kommst du bis in die Seitenleiste, dort wechseln J und K zwischen Startseite, Mitteilungen, Suche, Ordnern, Listen und Konten. In der Suche führt Tab aus dem Suchfeld zu den Treffern und ⌘ F wieder hinein. Während du schreibst, tippen diese Tasten ganz normal. Keine von ihnen sendet, teilt oder favorisiert etwas.

| Tasten | Befehl |
|---|---|
| ⌘ N | Neuer Beitrag |
| ⌘ ↩ | Senden |
| ⌘ R | Aktualisieren |
| ⌘ F | Suche |
| ⌘ ← oder ⌘ [ | Zurück |
| ⌘ + / ⌘ − / ⌘ 0 | Schrift größer, kleiner, Standardgröße |
| ⌘ 0 | Hauptfenster wieder öffnen, wenn es geschlossen ist (Mac) |
| ⌘ , | Einstellungen |

### Vorlesen

V liest den markierten Beitrag vor, ohne Markierung den rechts geöffneten: Name, Text, Bildbeschreibungen und Zitat. Hast du mit Tab nur einen Teil gewählt, etwa das Zitat, liest FeedHafen nur diesen. V oder Escape beendet es, ebenso wenn du weitergehst oder neben den Beitrag tippst oder klickst. Ohne Tastatur, auch auf dem iPhone, steht „Vorlesen“ im Menü „…“ des Beitrags.

FeedHafen erkennt die Sprache am Text und nimmt die passende Stimme. In den Einstellungen unter „Vorlesen“ wählst du je Sprache eine Stimme, hörst sie an und stellst das Tempo ein. Bessere Stimmen lädst du in den Systemeinstellungen unter „Bedienungshilfen“; die Siri-Stimmen stehen anderen Apps nicht zur Verfügung. Zugeklappte Beiträge liest FeedHafen erst, wenn du sie geöffnet hast. Alles geschieht auf dem Gerät.

### Befehle für Beiträge

Diese Befehle gelten für den markierten Beitrag, sonst für den rechts geöffneten. Sie stehen auch im Menü „Beitrag“. Teilen und Favorisieren wirken sofort, wie beim Klick; noch einmal gedrückt nehmen sie es zurück.

| Tasten | Befehl |
|---|---|
| ⇧ ⌘ R | Antworten |
| ⇧ ⌘ T | Teilen |
| ⇧ ⌘ F | Favorisieren |
| ⇧ ⌘ K | Zitieren |
| ⇧ ⌘ P | Profil zeigen |
| ⇧ ⌘ U | Übersetzen |
| ⇧ ⌘ C | Link kopieren |
| ⇧ ⌘ B | Im Browser öffnen |

## Wenn etwas nicht klappt

| Was du siehst | Was hilft |
|---|---|
| Oranges Dreieck am Konto | Zeige mit der Maus darauf, dann steht dort der Grund. Ist die Anmeldung abgelaufen: Rechtsklick, **Erneut anmelden …** |
| Ein Konto fehlt auf einem anderen Gerät | Prüfe den iCloud-Schlüsselbund auf beiden Geräten. Die Einstellungen nennen Konten, deren Anmeldung noch unterwegs ist. |
| Die Lesestelle zieht nicht nach | Prüfe, ob beide Geräte dieselbe Version und denselben Apple Account haben. |
| Ein gesendeter Beitrag fehlt | Warte einige Sekunden und aktualisiere dann. |
| „Der Server dieses Kontos findet den Beitrag nicht.“ | Reagiere mit dem Konto, über das der Beitrag kam. |
| Die Suche findet keine Beiträge | Nicht jeder Server durchsucht Beiträge. Suche über alle Konten. |

Eine kurze Hilfe steht auch in der App: am Mac im Menü **Hilfe**, auf iPhone und iPad in den Einstellungen.

## Datenschutz

- FeedHafen spricht direkt mit deinen Diensten und hat keinen eigenen Server. Es gibt keine Werbung und kein Tracking.
- Zugangsdaten liegen im Schlüsselbund, bei mehreren Geräten auch im iCloud-Schlüsselbund.
- Beiträge der letzten Tage liegen nur auf dem Gerät. Was du liest, meldet FeedHafen den Diensten nicht als gelesen.
- Für Link-Vorschauen beim Schreiben ruft FeedHafen die verlinkte Seite auf. Beim Lesen geschieht das nur bei Servern, die keine eigene Vorschau erstellen, etwa WordPress.
- Zum Übersetzen geht der Text eines Beitrags an die Übersetzung des Systems oder die dort eingestellte App, aber nur auf deinen Befehl.
- Um Unterhaltungen zu ergänzen, fragt FeedHafen auch andere Mastodon-Server, ohne deine Zugangsdaten.
