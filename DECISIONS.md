---
erstellt: 2026-12-22
geändert: 2026-12-23
---
# Entscheidungen

Einträge werden nie umgeschrieben, nur ergänzt. Ändert sich eine Entscheidung, kommt ein neuer Eintrag
hinzu; der alte erhält den Vermerk *ersetzt durch D-xxx*.
Ein Eintrag mit dem Status **vorgeschlagen** ist offen. Leif entscheidet; danach wird nur der Status
mit Datum ergänzt.

## D-001 Programmiersprache und Oberfläche
2026-12-22 · **akzeptiert** (2026-12-22)

**Kontext** Zuerst macOS, später iOS und iPadOS.
**Optionen** (a) Swift mit SwiftUI
**Empfehlung** (a): fühlt sich wie eine Mac-App an, der größte Teil ist auf iPhone und iPad wiederverwendbar.
**Entscheidung** (a)
**Konsequenzen** Nur Apple-Geräte. AppKit nur, wo SwiftUI nicht reicht, und getrennt vom gemeinsamen Teil.

## D-002 Aufbau der Anbindungen
2026-12-22 · **akzeptiert** (2026-12-22)

**Kontext** Vier Dienste, aber nur zwei Schnittstellen-Familien.
**Optionen** (a) zwei Anbindungen (Mastodon-Schnittstelle, ATProto) mit gemeinsamem Beitragsmodell (b) je Dienst eine Anbindung (c) alles über einen vermittelnden Server
**Empfehlung** (a): wenig doppelter Code; Abweichungen von Pixelfed werden als Ausnahmen behandelt.
**Entscheidung** (a)
**Konsequenzen** Der ATProto-Server wird aus dem Kontonamen ermittelt, nie fest eingetragen; sonst liefe Eurosky nicht. Besonderheiten einzelner Dienste passen nicht immer ins gemeinsame Modell.

## D-003 Fremdpakete
2026-12-22 · **akzeptiert** (2026-12-22)

**Kontext** Für beide Schnittstellen gibt es fertige Pakete.
**Optionen** (a) keine Fremdpakete (b) fertige Pakete für die Schnittstellen
**Empfehlung** (a): Version 1 braucht nur wenige Abfragen; keine Abhängigkeit von fremder Pflege.
**Entscheidung** (a)
**Konsequenzen** Mehr eigener Code, vor allem bei einer späteren Browser-Anmeldung für ATProto. Dann neu abwägen.

## D-004 Anmeldung
2026-12-22 · **akzeptiert** (2026-12-22), *für Bluesky und Eurosky ersetzt durch D-038*

**Kontext** Mastodon meldet im Browser an. ATProto kennt App-Passwörter und die Browser-Anmeldung; diese braucht eine öffentlich erreichbare Beschreibungsdatei der App.
**Optionen** (a) Mastodon/Pixelfed im Browser, Bluesky/Eurosky zunächst per App-Passwort (b) überall sofort im Browser
**Empfehlung** (a): schneller nutzbar; die Browser-Anmeldung folgt vor einer Veröffentlichung.
**Entscheidung** (a)
**Konsequenzen** App-Passwörter erzeugt man selbst in den Kontoeinstellungen; sie sind einzeln widerrufbar. Alle Zugangsdaten liegen nur im Schlüsselbund.

## D-005 Zwischenspeicher
2026-12-22 · **akzeptiert** (2026-12-22)

**Kontext** Lesestand und Beiträge der letzten Tage sollen offline verfügbar sein.
**Optionen** (a) SwiftData, 7 Tage (b) SQLite direkt, 7 Tage (c) einfache Dateien
**Empfehlung** (a): am wenigsten eigener Code, läuft auch auf iOS.
**Entscheidung** (a)
**Konsequenzen** Ältere Beiträge verschwinden vom Mac, nicht beim Dienst. Der Speicher liegt hinter einer eigenen Schicht und bleibt austauschbar.

## D-006 Neue Beiträge abholen
2026-12-22 · **akzeptiert** (2026-12-22) · *ersetzt durch D-007*

**Kontext** Push bräuchte einen eigenen Server, der ist ausgeschlossen.
**Optionen** (a) regelmäßig abrufen, solange die App läuft, und auf Knopfdruck (b) nur auf Knopfdruck (c) Dauerverbindung je Dienst
**Empfehlung** (a) alle paar Minuten: genügt zum Lesen und schont die Server.
**Entscheidung** (a)
**Konsequenzen** Mitteilungen kommen mit kurzer Verzögerung und nur bei laufender App. Bei Abfragegrenzen wartet die App.

## D-007 Zeitpunkte zum Abholen neuer Beiträge
2026-12-22 · **akzeptiert** (2026-12-22), Vorgabe von Leif, ersetzt D-006 · *ersetzt durch D-027*

**Kontext** Der regelmäßige Abruf aus D-006 passt nicht zur Lesegewohnheit: weiterlesen, wo man war, und erst oben Neues holen.
**Optionen** (a) beim Programmstart und auf Wunsch (Knopf oder Ziehen der Liste am oberen Ende) (b) weiter alle paar Minuten
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Zwischen den Abrufen erscheint nichts Neues, auch keine Mitteilung. Jede Timeline (Startseite und jedes Konto) hat eigenen Lesestand, eigenen Zähler und eigenen Abruf. Ein neu angemeldetes Konto wird einmal sofort geladen, sonst bliebe es leer. Das Ziehen braucht Trackpad oder Magic Mouse; mit anderen Mäusen bleibt der Knopf.

## D-008 Umfang von Version 1
2026-12-23 · **akzeptiert** (2026-12-23), Vorgabe von Leif

**Kontext** Posten und Folgen waren als Nicht-Ziele für Version 1 festgelegt. Leif möchte zuerst alle Grundfunktionen, vor Einstellungen und Feinheiten.
**Optionen** (a) Posten (Text und Bilder, ein Konto), Folgen, Profile, Personenlisten, weitere Timelines aufnehmen (b) beim Lesen und Reagieren bleiben
**Empfehlung** (a)
**Entscheidung** (a). „Meine Timeline“ sind die eigenen Beiträge im eigenen Profil. Bluesky und Eurosky zeigen statt Server und World die angehefteten Feeds.
**Konsequenzen** Version 1 wird später fertig. Einstellungen folgen danach.

## D-009 Rechte bei Mastodon und Pixelfed
2026-12-23 · **akzeptiert** (2026-12-23), folgt aus D-008

**Kontext** Folgen und Bilder senden brauchen Rechte, um die die App bisher nicht gebeten hat.
**Optionen** (a) einmal neu anmelden, nur mit den nötigen Zusatzrechten (b) alle Rechte pauschal anfordern
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Vor D-008 angemeldete Mastodon- und Pixelfed-Konten müssen sich einmal neu anmelden. Lesen, Teilen und Favorisieren gehen bis dahin weiter. Pixelfed kennt nur grobe Rechte.

## D-010 Direkte Anfragen an fremde Server
2026-12-23 · **akzeptiert** (2026-12-23)

**Kontext** Der eigene Server kennt nur die Teilenden und Favorisierenden, von denen er erfahren hat. Der Ursprungsserver des Beitrags nennt alle öffentlich. Andere Apps fragen dort nach.
**Optionen** (a) beim Öffnen von Personenlisten und Unterhaltungen beim Ursprungsserver nachfragen, ohne Zugangsdaten (b) nur für Personenlisten (c) nur den eigenen Server fragen und auf Lücken hinweisen
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Der fremde Server sieht die IP-Adresse des Macs und nach welchem Beitrag gefragt wird. Bilder ergänzter Antworten kommen ebenfalls von fremden Servern. Es geschieht nur, wenn eine Liste oder Unterhaltung geöffnet wird, nie beim Lesen des Stroms. Server, die keine öffentlichen Anfragen erlauben, liefern weiterhin nichts.

## D-011 Umfragen in Version 1
2026-12-23 · **akzeptiert** (2026-12-23), ändert D-008

**Kontext** Umfragen senden war ein Nicht-Ziel. Leif möchte sie in der Werkzeugleiste.
**Optionen** (a) Umfragen senden, nur bei Mastodon (b) erst nach Version 1
**Empfehlung** keine, als Möglichkeit angeboten
**Entscheidung** (a)
**Konsequenzen** Pixelfed, Bluesky und Eurosky bieten keine Umfragen an. Abstimmen und Ergebnisse zeigen gehören nicht dazu; in Strom und Unterhaltung bleibt es beim Hinweis mit Link.

## D-012 Vorschau verlinkter Seiten
2026-12-23 · **akzeptiert** (2026-12-23)

**Kontext** Bei Bluesky und Eurosky erstellt nicht der Server die Link-Vorschau, sondern die App.
**Optionen** (a) die App ruft die Seite selbst ab, ohne Zugangsdaten (b) ohne Vorschau
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Die verlinkte Seite sieht beim Schreiben die IP-Adresse des Macs. Abgerufen werden nur öffentliche Server, höchstens 1 MB je Seite und 8 MB je Bild.

## D-013 Zitieren, Abstimmen und Löschen in Version 1
2026-12-23 · **akzeptiert** (2026-12-23), ergänzt D-011

**Kontext** Umfragen ließen sich senden, aber nicht beantworten; einen Tippfehler konnte man nur auf der Webseite beheben.
**Optionen** (a) Zitieren, Abstimmen und Löschen jetzt (b) erst nach Version 1
**Empfehlung** (a)
**Entscheidung** (a). Threads, Videos und GIFs, „Wer darf antworten“ und geplante Beiträge kommen auf die Liste für später.
**Konsequenzen** Zitieren braucht bei Mastodon Version 4.5 und die Erlaubnis des Verfassers; Pixelfed kann es nicht.

## D-014 Weitergeben zwischen den Netzen
2026-12-23 · **akzeptiert** (2026-12-23)

**Kontext** Teilen über die Netzgrenze gibt es nicht, es entsteht immer ein neuer Beitrag des eigenen Kontos.
**Optionen** (a) alle als Karte (b) fremde als Karte, eigene vollständig (c) bei eigenen jedes Mal wählen
**Empfehlung** (a)
**Entscheidung** (b)
**Konsequenzen** Fremde Texte und Bilder erscheinen nicht als eigene. Die App lädt eigene Bilder ohne Zugangsdaten vom Server des Originals. Zu lange Texte muss man selbst kürzen.

## D-015 Weitergeben zwischen allen Konten
2026-12-23 · **akzeptiert** (2026-12-23), erweitert D-014

**Kontext** D-014 galt nur zwischen den Netzen. Leif möchte zwischen allen eigenen Konten weitergeben.
**Optionen** (a) alle Konten außer dem, das den Beitrag geschrieben hat (b) nur zwischen den Netzen
**Entscheidung** (a), Inhalt wie in D-014
**Konsequenzen** Im selben Netz gibt es für fremde Beiträge nun drei Wege: Teilen, Zitieren und Weitergeben. Pixelfed nimmt nur eigene Beiträge mit Bild an.

## D-016 Umfang der Einstellungen in Version 1
2026-12-23 · **akzeptiert** (2026-12-23)

**Kontext** Die Schrift ist Leif zu klein; Einstellungen für Konten, Mitteilungen, Schrift und Themes waren angedacht.
**Optionen** (a) Schriftgröße und Konten (b) zusätzlich Arten von Mitteilungen wählen (c) zusätzlich Themes
**Empfehlung** (a)
**Entscheidung** (a). Themes kommen später.
**Konsequenzen** Alle Mitteilungsarten erscheinen. Farben folgen vorerst dem System.

## D-017 Motiv des App-Icons
2026-12-23 · **akzeptiert** (2026-12-23)

**Kontext** Das Icon soll zu den anderen Apps von Leif passen.
**Optionen** (a) Linien laufen in einer Sprechblase zusammen (b) Beitragskarte mit Stapel (c) zwei überlappende Sprechblasen
**Empfehlung** (c), klein am besten erkennbar
**Entscheidung** (a)
**Konsequenzen** Für 16 und 32 Pixel gibt es eine eigene, kräftigere Zeichnung. Quelle sind die Dateien in `Design/`.

## D-018 Name der App
2026-12-23 · **akzeptiert** (2026-12-23), interne Namen *ersetzt durch D-022*, Name *ersetzt durch D-023*

**Kontext** „mysocial“ war der Arbeitstitel, ist leicht zu verwechseln und passt nicht zu VaultSearch und PresentInk.
**Optionen** (a) PostStream (b) FeedBraid (c) mysocial behalten
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Alles Sichtbare heißt PostStream. App-Kennung, Speicherordner, Schlüsselbund und Rücksprungadresse behalten den alten Namen, damit Anmeldungen und Lesestand bleiben. Früher angemeldete Konten führen die App beim Dienst bis zur nächsten Anmeldung als „mysocial“. Geprüft ist der Name nur mit einer kurzen Websuche; vor einer Veröffentlichung ist eine Markenprüfung nötig.

## D-019 Abgleich zwischen den Geräten
2026-12-23 · **akzeptiert** (2026-12-23)

**Kontext** Mit iPhone und iPad gibt es mehrere Geräte je Person. Ein eigener Server bleibt ausgeschlossen.
**Optionen** (a) kein Abgleich (b) Lesestand (c) Lesestand und Anmeldungen
**Empfehlung** (a) für den schnellsten Start, Abgleich später
**Entscheidung** (c)
**Konsequenzen** Zugangsdaten liegen im iCloud-Schlüsselbund, Lesestand und Kontenliste im iCloud-Speicher der App. Ein Erneuerungsschlüssel von Bluesky und Eurosky gilt nur einmal, zwei Geräte könnten sich gegenseitig abmelden. Deshalb wird dort das App-Passwort abgeglichen, und jedes Gerät eröffnet damit seine eigene Sitzung. Bisher speichert die App es nicht; diese Konten müssen einmal neu angemeldet werden. Der Abgleich braucht eine Signatur mit Entwicklerkonto.

## D-020 Verteilung auf iPhone und iPad
2026-12-23 · **akzeptiert** (2026-12-23), *ersetzt durch D-032*

**Kontext** Leif hat nun ein Apple-Entwicklerkonto.
**Optionen** (a) TestFlight nur für Leif (b) direkt per Xcode (c) App Store vorbereiten
**Empfehlung** (a)
**Entscheidung** (b)
**Konsequenzen** Nichts wird zu Apple hochgeladen. Neue Fassungen spielt der Mac auf, spätestens nach Ablauf des Profils etwa jährlich. Die Browser-Anmeldung für Bluesky und Eurosky (D-004) bleibt bis zu einer Veröffentlichung offen.

## D-021 Aufbau für mehrere Plattformen
2026-12-23 · **akzeptiert** (2026-12-23), Leiste unten von Leif gewählt

**Kontext** Der gemeinsame Teil baut unverändert für iOS. An den Mac gebunden sind Textfeld, Zwischenablage, Sichern und Fenster.
**Optionen** (a) ein App-Ziel für alle Plattformen, iPhone mit Leiste unten (b) iPhone mit Seitenleiste als Startseite (c) getrennte Apps
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Alle Ansichten bleiben gemeinsam; Unterschiede stehen in wenigen Dateien hinter `#if os(…)`. Entscheidend für die Leiste ist die Breite, nicht das Gerät.

## D-022 App-Kennung und interne Namen
2026-12-23 · **akzeptiert** (2026-12-23), *ersetzt durch D-023*, Vorgabe von Leif, ersetzt den Teil von D-018 über interne Namen

**Kontext** Mit iPhone und iPad wird die App-Kennung bei Apple registriert; nach einer Veröffentlichung lässt sie sich nicht mehr ändern.
**Optionen** (a) alles auf „poststream“ umstellen (b) alte interne Namen behalten
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Für macOS ist es eine neue App: Konten einmal neu anmelden, Lesestand und Schriftgröße beginnen von vorn. Die alten Daten am Mac bleiben liegen, bis Leif sie löschen lässt.

## D-023 Neuer Name und neue App-Kennung
2026-12-23 · **akzeptiert** (2026-12-23), ersetzt D-018 und D-022

**Kontext** PostStream ist im App Store vergeben. Vor dem ersten Hochladen lässt sich die App-Kennung noch ändern.
**Optionen** (a) FeedHafen (b) PostStreamer (c) PostHarbor; PostBraid entfiel, weil der Begriff in der Haarpflege üblich ist
**Empfehlung** (a) samt neuer App-Kennung
**Entscheidung** (a), Vorschlag von Leif
**Konsequenzen** Alles heißt FeedHafen, auch Kennung `de.ileif.feedhafen`, Speicherordner, Schlüsselbund und Rücksprungadresse. Für die Geräte ist es eine neue App: Konten einmal auf einem Gerät neu anmelden, Lesestellen beginnen von vorn. Der Name ist nur über App-Store- und Websuche geprüft; vor einer Veröffentlichung ist eine Markenprüfung nötig.

## D-025 Webseiten in der App
2026-12-23 · **akzeptiert** (2026-12-23)

**Kontext** Links und Bilder führten bisher in den Browser und damit aus der App.
**Optionen** (a) ab Werk in der App, umstellbar (b) ab Werk im Browser, umstellbar (c) mobil in der App, am Mac im Browser
**Empfehlung** (a)
**Entscheidung** (a); Bilder öffnen immer in der App
**Konsequenzen** iPhone und iPad nutzen Apples Safari-Ansicht. Am Mac ist es ein eigenes Fenster ohne gespeicherte Cookies: Anmeldungen und Erweiterungen des Browsers gelten dort nicht.

## D-026 Automatisierung
2026-12-23 · **akzeptiert** (2026-12-23)

**Kontext** Leifs Entwurf beschreibt Kurzbefehle, AppleScript, URL-Schema und Befehlszeile, darunter Funktionen, die FeedHafen selbst noch nicht hat.
**Optionen** (a) Kurzbefehle mit Kernaktionen, AppleScript danach (b) beides zugleich (c) zuerst nur als Anforderung
**Empfehlung** (a), Veröffentlichen mit abschaltbarer Rückfrage
**Entscheidung** (a), mit abschaltbarer Rückfrage
**Konsequenzen** Alle Aktionen gehen über eine gemeinsame Schnittstelle in `SocialCore`, die AppleScript später ebenfalls nutzt. Statt JSON liefern die Aktionen Beiträge mit Feldern, die Kurzbefehle direkt auswertet.

## D-027 Abholen auch bei der Rückkehr zur App
2026-12-23 · **akzeptiert** (2026-12-23), Vorgabe von Leif, ersetzt D-007

**Kontext** Auf iPhone und iPad startet die App selten neu, sie kommt meist aus dem Hintergrund zurück. Nach D-007 holte sie dabei nichts Neues.
**Optionen** (a) beim Start, bei der Rückkehr und auf Wunsch, mit fester Leseposition (b) wie D-007
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Alles Übrige aus D-007 gilt weiter. Damit häufiges Wechseln zwischen Programmen die Dienste nicht belastet, holt die Rückkehr höchstens einmal je Minute.

## D-028 Link und Vorschau nicht doppelt
2026-12-23 · **akzeptiert** (2026-12-23), ergänzt D-012

**Kontext** Bei Bluesky standen Link und Vorschau untereinander, bei Mastodon beim Schreiben nur der Link.
**Optionen** (a) die Vorschau ersetzt den Link, wenn er am Ende oder allein steht; bei Mastodon Vorschau zusätzlich zum Link (b) nur beim Lesen ausblenden, gesendet wird weiter beides (c) wie bisher
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Bei Bluesky und Eurosky sehen auch andere nur noch die Karte. Mastodon braucht den Link im Text. Die verlinkte Seite wird nun auch beim Schreiben für Mastodon abgerufen und sieht dabei die IP-Adresse (D-012).

## D-029 Mitteilungszentrale und Zahl am App-Symbol
2026-12-23 · **akzeptiert** (2026-12-23)

**Kontext** Neues ist nur in der App zu sehen. Echte Push-Mitteilungen bräuchten einen eigenen Server und sind ausgeschlossen.
**Optionen** (a) Mitteilungen ohne Server durch Abrufen im Hintergrund, dazu die Zahl am Symbol (b) nur die Zahl am Symbol (c) keins von beiden
**Empfehlung** (a)
**Entscheidung** (c)
**Konsequenzen** Die App ruft im Hintergrund nichts ab und braucht keine Erlaubnis für Mitteilungen. Zahlen stehen weiter nur in Seitenleiste und Leiste unten.

## D-030 Fehlende Link-Vorschau selbst erstellen
2026-12-23 · **akzeptiert** (2026-12-23), ergänzt D-012 und D-028

**Kontext** WordPress spricht über ein Plugin die Mastodon-Schnittstelle, erstellt aber keine Link-Karten. In der Timeline stand dort nur der Link.
**Optionen** (a) die App erstellt die Karte, wenn der Server eines Kontos keine liefert (b) nur für eigene Beiträge, aus der Vorschau beim Schreiben (c) ohne Karte, dann auch ohne Vorschau beim Schreiben
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Erkannt wird der Server an seiner Versionsangabe. Verlinkte Seiten sehen beim Lesen dieser Konten die IP-Adresse. Fertige Karten bleiben 30 Tage auf dem Gerät. Andere Server ohne Karten lassen sich später ergänzen.

## D-031 Suche in Version 1
2026-12-23 · **akzeptiert** (2026-12-23)

**Kontext** Die Suche war ein Nicht-Ziel; Leif möchte sie in Version 1. Bluesky und Eurosky durchsuchen Beiträge, bei Mastodon hängt es vom Server ab.
**Optionen** Umfang: (a) Beiträge, Personen, Hashtags und Links (b) nur Personen und Hashtags (c) nur geladene Beiträge. Konten: (d) alle zugleich, einzeln wählbar (e) immer nur eines
**Empfehlung** (a) und (d)
**Entscheidung** (a) und (d)
**Konsequenzen** Das Suchwort geht an alle Dienste, solange kein Konto gewählt ist, aber erst nach dem Bestätigen. Hashtags aus der Suche zeigen Beiträge aller befragten Konten, Hashtags in Beiträgen weiter die des empfangenden Kontos (A23). Ein eigenes Programm für die Befehlszeile entfällt: Kurzbefehle lassen sich dort schon starten.

## D-032 Verteilung über TestFlight
2026-12-24 · **akzeptiert** (2026-12-24), Vorgabe von Leif, ersetzt D-020, *ergänzt durch D-033*

**Kontext** Leif möchte eine fertige Fassung der App. Bisher ging nichts an Apple, neue Fassungen spielte der Mac auf.
**Optionen** (a) notarisierte Mac-App als Datei (b) TestFlight für iPhone, iPad und Mac (c) weiter direkt per Xcode
**Empfehlung** (a), solange es nur um den Mac ging
**Entscheidung** (b)
**Konsequenzen** Jede Fassung wird zu Apple hochgeladen und läuft dort 90 Tage. Die App braucht einen Eintrag in App Store Connect; der Name wird damit belegt. Zuerst testet nur Leif, das geht ohne Prüfung durch Apple. Andere Personen einzuladen, ist ein eigener Schritt: mit Prüfung durch Apple und vorher mit der Browser-Anmeldung (D-004). Der App Store bleibt ein Nicht-Ziel. `scripts/install.sh` bleibt für schnelle Versuche.

## D-033 Externe Tester schon vor der Browser-Anmeldung
2026-12-24 · **akzeptiert** (2026-12-24), ergänzt D-032 und D-004

**Kontext** D-032 sah andere Tester erst nach der Browser-Anmeldung für Bluesky und Eurosky vor.
**Optionen** (a) externe Tester jetzt, mit App-Passwort (b) erst nach der Browser-Anmeldung
**Empfehlung** (b); (a) bei einzelnen vertrauten Personen
**Entscheidung** (a)
**Konsequenzen** Externe Tester melden sich bei Bluesky und Eurosky mit einem App-Passwort an. Die erste externe Fassung prüft Apple. Welche Fassung extern verteilt wird, gibt Leif in App Store Connect frei. Die Browser-Anmeldung bleibt vor einer Veröffentlichung nötig.

## D-034 Lesestelle laufend abgleichen
2026-12-24 · **akzeptiert** (2026-12-24), Vorgabe von Leif, ergänzt D-019 und D-027

**Kontext** Eine offene App übernahm die Lesestelle eines anderen Geräts nur in den ersten 15 Sekunden nach dem Start. Leif kennt es von Reeder so, dass andere Geräte nach einigen Sekunden nachziehen.
**Optionen** (a) laufend nachziehen (b) beim Zurückkehren hinspringen (c) einen Knopf anbieten (d) nur beim Start
**Empfehlung** (b), bevor der Wunsch nach (a) bekannt war
**Entscheidung** (a)
**Konsequenzen** Die Anzeige bewegt sich auch ohne eigenes Zutun, aber nie kurz nach eigenem Blättern. Jede Stelle trägt den Zeitpunkt des Lesens, der späteste gilt; so überschreibt ein Gerät, das offline war, nichts Neueres. Es bleibt beim einfachen iCloud-Speicher: Er liefert meist rasch, aber ohne Zusage. Reicht das nicht, wäre CloudKit der nächste Schritt.

## D-035 Abholen auch während die App offen ist
2026-12-25 · **akzeptiert** (2026-12-25), ergänzt D-027

**Kontext** Eigene und fremde Beiträge erschienen bei offener App erst nach dem Aktualisieren, später als in anderen Apps.
**Optionen** (a) gesendete Beiträge gleich zeigen (b) dazu alle zwei Minuten abholen, solange die App offen ist (c) wie bisher
**Empfehlung** (b)
**Entscheidung** (b)
**Konsequenzen** Etwas mehr Abrufe und Akkuverbrauch. Die Anzeige bewegt sich dadurch nicht, nur der Zähler steigt. Im Hintergrund holt die App weiter nichts ab (D-029). Gesendete Beiträge kommen vom Dienst und werden nicht selbst eingesetzt, sonst könnte die App Lücken im Strom übersehen.

## D-036 Zwei Sprungziele in der Timeline
2026-12-25 · **akzeptiert** (2026-12-25), ergänzt D-007

**Kontext** Der Knopf über der Liste führte immer nach ganz oben. Wer weiter unten stand, fand den Anfang der neuen Beiträge nicht, und nach dem Sprung galten alle übersprungenen als erreicht.
**Optionen** (a) ein Knopf in zwei Schritten: erst zum Anfang der neuen, dann nach oben, beide auch im Menü (b) zwei Knöpfe (c) nur ein Eintrag im Menü
**Empfehlung** (a)
**Entscheidung** (a), dazu eine Trennlinie, ein Rückweg und beide Zahlen: neue Beiträge und alle über der eigenen Stelle
**Konsequenzen** Der erste Klick führt nicht immer nach ganz oben. Die Trennlinie gilt je Gerät, abgeglichen wird weiter nur die Lesestelle.

## D-037 Übersetzen mit dem Fenster des Systems
2026-12-26 · **akzeptiert** (2026-12-26), Vorgabe von Leif

**Kontext** Beiträge in fremden Sprachen ließen sich nicht übersetzen. Benutzt werden soll der Übersetzer, der im System eingestellt ist.
**Optionen** (a) Übersetzungsfenster des Systems (b) Text mit Apples Übersetzung direkt im Beitrag ersetzen (c) Übersetzung des Mastodon-Servers
**Empfehlung** (a); (b) würde eine andere eingestellte App übergehen, (c) gibt es nicht bei allen Servern und nicht bei Bluesky
**Entscheidung** (a)
**Konsequenzen** Die Übersetzung steht in einem eigenen Fenster, nicht im Beitrag. Eine andere Standard-App gibt es nur auf iPhone und iPad; am Mac übersetzt Apple. Der Text geht an den gewählten Übersetzer, aber erst auf Befehl.

## D-038 Bluesky und Eurosky bleiben beim App-Passwort
2026-12-26 · **akzeptiert** (2026-12-26), Vorgabe von Leif, ersetzt für diese Dienste D-004 und die Bedingung in D-020, D-032 und D-033

**Kontext** Die Browser-Anmeldung war vor einer Veröffentlichung vorgesehen. Ihre Zugangsdaten gelten je Gerät und lassen sich nicht abgleichen; das App-Passwort wandert über den iCloud-Schlüsselbund auf alle Geräte (D-019).
**Optionen** (a) App-Passwort behalten, dazu ein Knopf zur Seite, auf der man es erstellt (b) Browser-Anmeldung, auf jedem Gerät einzeln (c) beides anbieten
**Entscheidung** (a)
**Konsequenzen** Eine Anmeldung genügt für alle Geräte, und die App braucht keine Beschreibungsdatei auf einer Webseite. Das App-Passwort erlaubt mehr als eine Browser-Anmeldung mit begrenzten Rechten. Die Entwickler des Protokolls empfehlen für Apps die Browser-Anmeldung; würden App-Passwörter abgeschafft, wäre neu zu entscheiden.

## D-039 Tasten zum Bewegen
2026-12-26 · **akzeptiert** (2026-12-26)

**Kontext** Cmd-[ ist auf deutschen Tastaturen schlecht zu erreichen. Gewünscht ist die Bedienung mit H, J, K und L.
**Optionen** (a) bewegen und dazu Buchstaben für Antworten, Favorisieren und Teilen (b) nur bewegen (c) Tasten in den Einstellungen änderbar
**Empfehlung** (a)
**Entscheidung** (b), dazu die Pfeiltasten und Cmd-Pfeil-links für „Zurück“
**Konsequenzen** Kein versehentlicher Tastendruck löst etwas Sichtbares aus. Der markierte Beitrag rückt an den oberen Rand und wird damit zur Lesestelle.

## D-040 Stummschalten und Blockieren
2026-12-26 · **akzeptiert** (2026-12-26)

**Kontext** Beides fehlte, Stummschalten war für Version 1 ausgeschlossen.
**Optionen** (a) beides mit Rücknahme im Profil (b) dazu Listen in den Einstellungen und Melden (c) nur Stummschalten
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Es gilt beim Dienst, die App führt keine eigene Liste. Mastodon braucht zwei weitere Rechte; vorhandene Konten melden sich dafür einmal neu an, alles andere geht auch ohne.

## D-041 Neue Beiträge bestimmter Personen melden
2026-12-27 · **akzeptiert** (2026-12-27), D-029 bleibt gültig

**Kontext** Jemand möchte Bescheid bekommen, wenn ausgewählte Personen etwas schreiben. Mastodon, Bluesky und Eurosky bieten dafür eine Glocke je Person, Pixelfed nicht.
**Optionen** (a) die Glocke in der App schalten, Meldungen nur in der App (b) dazu Meldungen des Systems durch Abrufen im Hintergrund, auf iPhone und iPad oft verspätet (c) echte Push-Mitteilungen mit eigenem Server
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Kein Abruf im Hintergrund, keine neue Anmeldung. Wer ein Banner möchte, bekommt es über die App des Dienstes, denn dort gilt dieselbe Glocke.

## D-042 FeedHafen als Ziel im Teilen-Menü
2026-12-27 · **akzeptiert** (2026-12-27)

**Kontext** Webseiten aus Safari und Texte aus Notizen sollen sich direkt an FeedHafen teilen lassen. Laut Berichten von Entwicklern kann eine Teilen-Erweiterung auf iPhone und iPad ihre App nicht verlässlich öffnen.
**Optionen** (a) kleines Fenster im Teilen-Menü, in dem man Text und Konto wählt und gleich sendet (b) das Teilen-Menü legt einen Entwurf ab, den FeedHafen beim nächsten Öffnen zeigt (c) keine Erweiterung, sondern ein Kurzbefehl mit „Beitrag vorbereiten“
**Empfehlung** (a)
**Entscheidung** (b). Zusätzlich: Wird eine Markierung geteilt, kommt ihre Quelle mit; wird die Seite geteilt, nur der Link.
**Konsequenzen** Das volle Schreibfenster steht bereit, dafür öffnet man FeedHafen selbst. Erweiterung und App brauchen einen gemeinsamen Ablageort (App-Gruppe) und damit ein Entwicklerteam; ohne Team fehlt die Funktion. Die Erweiterung sieht weder Konten noch Zugangsdaten und geht nicht ins Netz.

## D-043 Weitere Aktionen für Kurzbefehle
2026-12-27 · **akzeptiert** (2026-12-27), ergänzt D-026

**Kontext** Die ersten acht Aktionen decken Suchen, Antworten und Personen nicht ab. AppleScript (T42) ist noch offen.
**Optionen** (a) erst mehr Aktionen, AppleScript zurückstellen (b) erst AppleScript (c) andere Funktionen zuerst, etwa Threads oder Filter
**Empfehlung** (a)
**Entscheidung** (a)
**Konsequenzen** Die Aktionen gelten auf Mac, iPhone und iPad. AppleScript kommt erst, wenn ein Skript fehlt, das mit Kurzbefehlen nicht geht.

## D-044 Teilen-Fenster: gleich senden oder nur öffnen
2026-12-27 · **akzeptiert** (2026-12-27), ergänzt D-042

**Kontext** Nach dem Teilen muss man FeedHafen selbst öffnen, um den Entwurf zu senden.
**Optionen** (a) Text, Konto und „Senden“ im Teilen-Fenster (b) Fenster wie bisher, dazu ein Knopf, der FeedHafen öffnet
**Empfehlung** (a)
**Entscheidung** (b)
**Konsequenzen** Die Erweiterung sieht weiterhin weder Konten noch Zugangsdaten. Apple sieht das Öffnen der App aus einer Teilen-Erweiterung auf iPhone und iPad nicht vor; eine spätere Systemfassung kann es verhindern, dann wartet der Entwurf wie bisher.

## D-045 Ordner
2026-12-27 · **akzeptiert** (2026-12-27), Server: *ersetzt durch D-046*

**Kontext** Neben dem Strom sollen eigene Listen mit bestimmten Hashtags und lokalen Timelines stehen.
**Optionen** Aufbau: (2a) ein Ordner ist eine gemischte Liste (2b) ein Ordner gruppiert einzelne Listen. Server: (3a) beliebige, ohne Anmeldung abgefragt (3b) nur solche, bei denen ein Konto besteht
**Empfehlung** (2a) und (3a)
**Entscheidung** (2a) und (3b)
**Konsequenzen** Keine Anfragen an Server ohne Konto. Je Hashtag und Konto entsteht eine Anfrage, viele Hashtags bei vielen Konten laden also langsamer.

## D-046 Fremde Server in Ordnern
2026-12-27 · **akzeptiert** (2026-12-27), ersetzt den Server-Teil von D-045

**Kontext** Die lokalen Beiträge der eigenen Server stehen schon beim Konto. Gebraucht werden die von Servern ohne eigenes Konto, etwa pkm.social.
**Optionen** (a) beliebige Server, ohne Anmeldung abgefragt (b) nur Server mit eigenem Konto
**Entscheidung** (a)
**Konsequenzen** Diese Server sehen die IP-Adresse und dass FeedHafen fragt, aber kein Konto. Viele große Server (geprüft: mastodon.social) und Pixelfed (geprüft: pixelfed.de) geben ihre Beiträge nur Angemeldeten; sie lassen sich dann nicht aufnehmen. Vorhandene Ordner mit eigenen Servern laufen weiter.

## D-047 Wann die App Version 1.0 heißt
2026-12-29 · **akzeptiert** (2026-12-29): (b), mit Build 14; Tastatur und Vorlesen sind noch dabei

**Kontext** Der geplante Umfang ist gebaut, die App heißt noch 0.1. Die Abnahme mit echten Konten (T18, Abnahmekriterien der Spec) ist offen. Verteilt wird über TestFlight; der App Store ist ein Nicht-Ziel.
**Optionen** (a) erst die Abnahme, bis dahin nur Fehler beheben, danach 1.0 (b) die nächste Fassung sofort 1.0 nennen, Abnahme danach (c) 1.0 erst mit einer Veröffentlichung im App Store
**Empfehlung** (a): Die letzten Fehler (Ordner-Fenster, Videos) fielen erst beim Benutzen auf.

## D-048 FeedHafen ganz mit der Tastatur bedienen
2026-12-29 · **akzeptiert** (2026-12-29): Bewegen wie beschrieben, Aktionen nach (a)

**Kontext** Die Tasten aus D-039 bewegen nur durch Listen. Zitate, Links, Bilder und Personen in einem Beitrag sowie Antworten, Teilen und Favorisieren gehen nur mit der Maus. Nach einem Klick in die Seitenleiste wirken Pfeile und Buchstaben verschieden, und dort ist nicht zu sehen, dass die Tasten dort wirken.
**Bewegen** Buchstaben und Pfeile tun überall dasselbe, und die aktive Spalte ist immer zu erkennen. Leertaste zeigt den markierten Beitrag rechts, die Tasten bleiben in der Liste; Eingabe öffnet ihn wie L. Tab geht zur nächsten Spalte und rechts durch die Teile des markierten Beitrags (Person, Links, Bilder, Zitat, Vorschau); Eingabe öffnet den Teil, Umschalt-Tab geht zurück, Escape zum ganzen Beitrag.
**Optionen für Aktionen** (a) Menü „Beitrag“ in der Menüleiste mit Cmd-Kürzeln für den markierten Beitrag (b) einzelne Buchstaben wie R und F (c) weiter nur mit der Maus
**Empfehlung** (a): Alles ist erreichbar und im Menü nachzulesen, und ohne Cmd löst weiter keine Taste etwas aus, das andere sehen (D-039).

## D-049 Beiträge vorlesen
2026-12-29 · **akzeptiert** (2026-12-29): (a) beim Weitergehen, noch vor Version 1.0

**Kontext** Leif möchte auf Tastendruck vorgelesen bekommen, was den Fokus hat, mit wählbarer Stimme und erkannter Sprache. macOS und iOS bringen Stimmen und Spracherkennung mit, beides arbeitet auf dem Gerät.
**Umsetzung** Taste V ohne Cmd, weil andere davon nichts sehen (D-039). Eine Stimme je Sprache, weil eine einzige fremde Sprachen falsch ausspricht.
**Optionen beim Weitergehen** (a) es stoppt, V liest den nächsten (b) es liest gleich den nächsten (c) es läuft von selbst durch die Liste
**Optionen für den Zeitpunkt** erst 1.0, dann Vorlesen (Empfehlung) oder noch in 1.0 (gewählt)
**Folgen** Version 1.0 (D-047) wartet auf das Vorlesen. Die Siri-Stimmen gibt Apple für andere Apps nicht frei.

D-024 und D-050 bis D-055 betreffen Lizenz, Vertrieb und Website und stehen nicht in diesem Repository.

## D-056 Quellcode zum Lesen, alle Rechte vorbehalten
2026-12-31 · **akzeptiert** (2026-12-31), Wunsch von Leif: (a)

**Kontext** Der Quellcode soll sichtbar sein. Ob andere ihn weiterverwenden dürfen, lässt sich später noch erlauben, aber nicht zurücknehmen.
**Optionen** (a) zum Lesen veröffentlichen, alle Rechte vorbehalten (b) MIT-Lizenz
**Empfehlung** (a), solange die Zukunft der App offen ist
**Konsequenzen** Wer möchte, darf die App für sich selbst bauen und ausprobieren, aber nicht weitergeben oder verkaufen. „Open Source“ ist das nicht. Fehlermeldungen und Ideen sind willkommen, Pull Requests derzeit nicht. Öffentlich ist ein eigenes Repo mit ausgewählten Dateien.

## D-057 Kontoeinstellungen lesen, nicht ändern
2027-01-01 · **akzeptiert** (2027-01-01): (a)

**Kontext** FeedHafen übergeht einen Teil dessen, was im Konto eingestellt ist: die Inhaltswarnung für alle eigenen Medien (Mastodon) und wer antworten oder zitieren darf (Bluesky, Eurosky). Andere Apps lösen das verschieden: Tusky schreibt Vorgaben fürs Posten ins Konto zurück, Ice Cubes lässt zwischen Server und eigenen Werten wählen.
**Optionen** (a) lesen und beachten, je Beitrag abweichen (b) auch ins Konto zurückschreiben (c) eigene Vorgaben nur in der App
**Empfehlung** (a): Nichts ändert sich unbemerkt für andere Apps, und es gibt keine zweite Stelle, die widerspricht.
**Konsequenzen** Die vorhandenen Anmelderechte reichen. Dauerhaft ändert man Vorgaben beim Dienst; die App verlinkt dorthin. Abweichen lässt sich in der App nur bei der Anzeige von Medien mit Inhaltswarnung und beim Anwenden der Wortfilter, mit einem Knopf zum Zurücksetzen. Im Deutschen heißt es „Inhaltswarnung“ wie bei Mastodon und Bluesky, nicht mehr „heikel“.

## D-058 Wortfilter der Konten gelten überall
2027-01-01 · **akzeptiert** (2027-01-01): (a)

**Kontext** Wortfilter aus den Konten wirken in FeedHafen nicht, sie waren ein Nicht-Ziel. Mastodon meldet passende Filter je Beitrag, aber nur für das eigene Konto; Bluesky überlässt das Filtern der App.
**Optionen** (a) Filter aller Konten gelten für alle Beiträge, auch in Ordnern (b) jeder Filter nur im eigenen Konto
**Empfehlung** (a): passt zur gemeinsamen Timeline, ein Wort legt man nur einmal an.
**Konsequenzen** Die App vergleicht selbst auf dem Gerät, auch gespeicherte Beiträge. Die Wortregeln beider Dienste müssen nachgebaut und gepflegt werden. Ein Filter kann in einem anderen Netz mehr ausblenden als erwartet; dafür gibt es den Schalter und bei zugeklappten Beiträgen den Namen des Filters.

## D-059 Ein Beitrag an mehrere Konten
2027-01-01 · **akzeptiert** (2027-01-01), Wunsch von Leif: (b)

**Kontext** Derselbe Beitrag soll über mehrere eigene Konten hinausgehen. Die Dienste erlauben unterschiedlich viel: Bluesky 300 Zeichen, Mastodon meist 500, Pixelfed nur mit Bild.
**Optionen** (a) ein Text, je Konto anpassbar (b) ein Text für alle, die strengste Grenze gilt
**Empfehlung** (a)
**Entscheidung** (b)
**Konsequenzen** Einfacher zu bedienen und zu bauen; ist Bluesky dabei, wird auch der Mastodon-Beitrag kurz. Was ein Dienst nicht kennt, sperrt das Senden, statt still zu entfallen. Es entstehen getrennte Beiträge, in der Timeline stehen sie einzeln (A2).

## D-060 Weitere Dienste im Fediverse
2027-01-01 · **akzeptiert** (2027-01-01): (a)

**Kontext** Am 2027-01-01 ohne Anmeldung an je ein bis zwei öffentlichen Servern geprüft: GoToSocial, Friendica, Akkoma, Hollo und Sharkey beantworten die Abfrage, mit der die App Mastodon erkennt, und kennen Startseite, Mitteilungen und eigene Listen. Die Wortfilter in der neuen Form kennen nur GoToSocial und Friendica. Lemmy, PeerTube, Loops und Misskey haben eigene Schnittstellen.
**Optionen** (a) nur Mastodon-kompatible Dienste (b) dazu Dienste mit eigener Schnittstelle (c) keine weiteren
**Empfehlung** (a): Eine Schnittstelle deckt alle ab; jede eigene wäre fast so viel Arbeit wie Bluesky.
**Konsequenzen** Nicht jeder Dienst bekommt ein eigenes Testkonto. Geprüft wird mit nachgebauten Antworten, mit Leifs Friendica-Konto und durch Testende; was niemand ausprobiert hat, nennt das Handbuch ungeprüft. Der Name des Dienstes wird zusätzlich gespeichert, nicht als neuer Dienst, weil ältere Fassungen ihn sonst nicht lesen könnten.

## D-061 Listen der Konten in Ordnern
2027-01-01 · **akzeptiert** (2027-01-01): (b)

**Kontext** Listen (bei Mastodon neu „Eigene Feeds“) sammeln Personen, gelten aber nur für ein Konto. Ordner sammeln Hashtags und Server über alle Konten. Leif erwartet, dass beides zusammengeht. Bluesky-Listen waren zudem nur angeheftet zu sehen.
**Optionen** (a) Listen nur beim Konto zeigen, auch nicht angeheftete (b) dazu Listen als weitere Quelle in Ordnern (c) alles lassen, nur erklären
**Empfehlung** (b)
**Konsequenzen** Ordner bleiben, wie sie sind, und bekommen eine Quelle dazu. Listen werden weiter beim Dienst gepflegt (D-057). Der Abgleich muss mit älteren Fassungen verträglich bleiben. Das Zeigen nicht angehefteter Listen kommt in Build 17, die Ordner in den nächsten.
