---
erstellt: 2026-12-22
geändert: 2027-01-01
---
# Spec FeedHafen
Version 13.2.1 · Stand 2027-01-01

## Ziel
Eine App für Mac, iPhone und iPad bündelt mehrere Konten bei Mastodon und kompatiblen Diensten (A36), Pixelfed, Bluesky und Eurosky: Beiträge aller
Konten in einer gemeinsamen Timeline lesen, darauf reagieren, selbst posten, Profile ansehen, Personen folgen,
suchen und alle Mitteilungen an einer Stelle sehen.
Sie ist zuerst für Leif gedacht, später für andere.

## Nicht-Ziele
Nicht in Version 1, später möglich:
- Threads; Videos und bewegte GIFs senden; Beiträge planen oder bearbeiten.
- Einstellungen und Wortfilter der Konten ändern (D-057); Listen der Stummgeschalteten und Blockierten, Beiträge melden; Direktnachrichten.
- Eigene Schriftarten und Farbthemes.
- AppleScript am Mac (T42); ein eigenes Programm für die Befehlszeile; weitere Aktionen für Kurzbefehle: planen, Listen verwalten, blockieren.
- Dienste mit eigener Schnittstelle: Lemmy, PeerTube, Loops, Misskey (D-060).
- Verteilung über den App Store (D-032).
- Push-Mitteilungen.

Grundsätzlich nicht:
- Ein eigener Server.
- Konten oder private Daten fest im Code.

## Sprachen
- Oberfläche: Englisch (Grundsprache) und Deutsch
- Englische Texte in amerikanischer Schreibweise (favorite, color, harbor)
- Meldungen von Skripten: Englisch
- README: `README.md` (englisch) und `README.de.md` (deutsch)
- Arbeitsunterlagen (SPEC, DECISIONS, PROGRESS): Deutsch

## Voraussetzungen
- macOS 27, iOS 27 oder iPadOS 27, jeweils oder neuer
- Verteilung über TestFlight, auch an externe Tester, einzeln oder über einen öffentlichen Link (D-032, D-033, D-053); die Datenschutzdatei der App nennt, was sie nutzt: kein Tracking, keine Daten an den Entwickler
- Für den Abgleich (A20): dieselbe Apple-ID auf allen Geräten, iCloud-Schlüsselbund eingeschaltet

## Glossar
| Begriff | Bedeutung |
|---|---|
| Netzwerk | ActivityPub (Mastodon, Pixelfed) oder ATProto (Bluesky, Eurosky) |
| Konto | Ein angemeldetes Benutzerkonto bei einem Dienst |
| Gemeinsame Timeline | Die zeitlich sortierte Liste der Beiträge aller Konten, in der App unter „Startseite“ |
| Timeline | Die gemeinsame Timeline oder die eines einzelnen Kontos |
| Empfangendes Konto | Das Konto, in dessen Startseite ein Beitrag ankam |
| Teilen | „Boost“ bei Mastodon, „Repost“ bei Bluesky |
| Server-Timeline | Öffentliche Beiträge vom eigenen Server (Mastodon, Pixelfed) |
| World-Timeline | Öffentliche Beiträge aller Server, die der eigene kennt (Mastodon, Pixelfed) |
| Feed | Von Bluesky angebotene Zusammenstellung, z. B. „Discover“ |
| Lesestand | Die zuletzt gelesene Stelle einer Timeline |

## Anforderungen

### A1 Konten verwalten
Die App verwaltet beliebig viele Konten der vier Dienste.
- Wenn ein Konto hinzugefügt wird, dann erscheint es in der Seitenleiste und seine Beiträge in der gemeinsamen Timeline.
- Wenn ein Konto bei Bluesky oder Eurosky angemeldet wird, dann öffnet ein Knopf im Anmeldefenster die Seite für App-Passwörter im Browser; das Fenster bleibt dabei offen.
- Wenn die Anmeldung scheitert, dann nennt die App den Grund und speichert nichts.
- Wenn die Anmeldung eines Kontos abläuft, dann bekommt es ein Warnzeichen und lässt sich neu anmelden; Lesestand und gespeicherte Beiträge bleiben erhalten.
- Wenn ein Konto entfernt wird, dann werden seine Zugangsdaten und die nur über dieses Konto empfangenen Beiträge gelöscht.
- Wenn ein Konto entfernt wird, dann meldet die App es beim Dienst ab; geht das nicht (Pixelfed), nennt sie den Weg über die Kontoeinstellungen.
- Zugangsdaten liegen nur im Schlüsselbund, für den Abgleich (A20) auch im iCloud-Schlüsselbund, nie in Dateien oder Protokollen.

### A2 Gemeinsame Timeline
Die App zeigt die Startseiten aller Konten in einer Timeline, neueste Beiträge oben.
- Wenn ein einzelnes Konto gewählt wird, dann zeigt die Timeline nur dessen Beiträge.
- Wenn ein Beitrag geteilt wurde, dann zählt der Zeitpunkt des Teilens, und die teilende Person ist genannt.
- Wenn die Kontenliste, die Ordnerliste (A31) oder die Gruppe „Listen“ (A12) in der Seitenleiste eingeklappt wird, dann bleibt sie es auch nach einem Neustart; die Tasten (A28) überspringen sie dann.
- Wenn ein geteilter Beitrag erscheint, dann stehen Bild und Name der teilenden Person deutlich darüber, auch in der Unterhaltung; ein Klick öffnet ihr Profil.
- Wenn exakt derselbe Beitrag über mehrere Konten ankommt, dann erscheint er einmal und nennt diese Konten.
- Wenn ähnliche Beiträge aus verschiedenen Netzwerken kommen, dann bleiben sie getrennt.
- Wenn weiter zurückgeblättert wird, dann reicht die gemeinsame Timeline nur so weit zurück, wie alle erreichbaren Konten geladen sind; ältere Beiträge rutschen nicht nachträglich dazwischen.
- Wenn ein Dienst ausfällt, dann bekommt das Konto ein Warnzeichen, und die anderen laden weiter.

### A3 Beitrag anzeigen
Jeder Beitrag zeigt Verfasser, Netzwerk, empfangendes Konto, Zeit, Text, Bilder und Zähler.
- Wenn ein Beitrag eine Inhaltswarnung hat, dann bleiben Text und Medien zugeklappt, bis man sie öffnet.
- Wenn nur die Erwähnten einen Beitrag sehen (Mastodon: private Erwähnung), dann ist er mit Schloss und „Private Erwähnung“ gekennzeichnet; der Knopf für das Teilen-Menü fehlt.
- Wenn ein Bild einen Alternativtext hat, dann ist er sichtbar abrufbar und für VoiceOver hinterlegt.
- Wenn ein Beitrag Bilder hat, dann erscheinen sie vollständig und in ihrer Form, mehrere in Reihen gleicher Höhe.
- Wenn ein Beitrag eine Umfrage hat, dann zeigt er Antworten und Ende; nach dem Abstimmen oder dem Ende die Ergebnisse.
- Wenn der Platz knapp ist, immer aber auf dem iPhone, dann steht als empfangendes Konto nur der Dienst da, bei mehreren Konten desselben Dienstes mit dem Kontonamen ohne Server.
- Wenn Medien eine Inhaltswarnung haben, dann entscheidet die Einstellung aus A33, ob sie verdeckt sind; Beiträge mit einer Warnung im Text bleiben immer zugeklappt.
- Die Zahl der Antworten steht neben einer Sprechblase; ein Klick darauf antwortet.
- Wenn ein Beitrag in einer Timeline oder im Profil selbst eine Antwort ist, dann steht über dem Verfasser „Antwort“.
- Wenn ein Inhalt nicht dargestellt werden kann, dann steht dort ein Hinweis mit Link zum Original.
- Wenn der Server eines Kontos selbst keine Link-Vorschau erstellt (WordPress), dann erstellt die App sie beim Lesen, für Beiträge mit Link ohne Bilder und Zitat (D-030). Bei allen anderen Servern ruft sie beim Lesen keine verlinkten Seiten ab.
- Wenn ein Beitrag einen anderen zitiert, dann steht dieser verkleinert darin, mit Text, Bildern und Link-Vorschau. Bild und Name öffnen das Profil. Ein Rechtsklick (iPhone und iPad: gedrückt halten) bietet Profil, Folgen, Kopieren und Öffnen im Browser für den zitierten Beitrag.
- Wenn eine Link-Vorschau denselben Link zeigt, der am Ende des Textes oder allein in einer Zeile steht, dann blendet die App ihn im Text aus. Kopieren und Markdown behalten ihn.

### A4 Unterhaltung
- Wenn ein Beitrag gewählt wird, dann zeigt die rechte Spalte seine Unterhaltung.
- Wenn ein zitierter Beitrag angeklickt wird, dann zeigt sie dessen Unterhaltung, mit den echten Zählern und allen Knöpfen, sobald sie geladen ist.
- Wenn ein öffentlicher Beitrag von einem anderen Mastodon-Server stammt, dann ergänzt die App dort bekannte Antworten, ohne Zugangsdaten (D-010).
- Wenn Teile der Unterhaltung fehlen oder gelöscht sind, dann wird das kenntlich gemacht.
- Wenn ein Beitrag gewählt ist, dann ist er in der mittleren Spalte farbig hinterlegt, in der rechten nicht.

### A5 Reagieren
Antworten, Teilen und Favorisieren gehen direkt aus Timeline, Unterhaltung und Mitteilungen.
- Wenn ein Beitrag über ein Konto ankam, dann handelt dieses Konto, und es ist vor dem Senden sichtbar.
- Wenn er über mehrere Konten ankam, dann ist das handelnde Konto wählbar.
- Wenn das Symbol zum Teilen oder Favorisieren geklickt wird, dann handelt sofort das Konto, über das der Beitrag kam.
- Wenn das Symbol mit rechts geklickt wird, dann erscheint ein Menü mit allen Konten desselben Netzwerks, auch solchen, über die der Beitrag nicht kam, und mit dem Weg zur Personenliste (A9).
- Wenn der Server eines gewählten Kontos den Beitrag nicht findet, dann sagt die App das und ändert nichts.
- Wenn Teilen oder Favorisieren erneut geklickt wird, dann wird es zurückgenommen.
- Wenn Teilen oder Favorisieren scheitert, dann springt die Anzeige zurück, und eine Meldung erscheint.
- Wenn der Antworttext die Grenze des Dienstes überschreitet, dann ist Senden gesperrt.
- Wenn das Senden scheitert oder unklar bleibt, dann bleibt der Text erhalten; die App sendet nicht von selbst erneut.
- Wenn auf einen nicht öffentlichen Beitrag geantwortet wird, dann ist die Antwort nicht öffentlicher als dieser.
- Wenn ein Entwurf nur für Erwähnte sichtbar ist, dann nennt er alle, die ihn sehen werden, und folgt dabei dem Text. Ist niemand erwähnt, sagt er das. Eine solche Antwort heißt „Private Antwort“.
- Wenn ein Beitrag zitiert wird, dann erscheint er im Entwurf unter dem eigenen Text. Angeboten wird es nur, wo der Dienst und der Verfasser es erlauben; muss der Verfasser noch zustimmen, steht das im Beitrag.
- Wenn eine Umfrage läuft, dann lässt sich einmal abstimmen, mit eigenem Knopf nach der Auswahl.
- Wenn ein eigener Beitrag gelöscht wird, dann fragt die App vorher nach. Er verschwindet erst, wenn der Dienst ihn gelöscht hat.

### A6 Gemeinsame Mitteilungen
Erwähnungen, Antworten, Teilungen, Favoriten, neue Follower und neue Beiträge ausgewählter Personen (A29) aller Konten stehen in einer Liste.
- Wenn eine Mitteilung zu einem Beitrag gehört, dann öffnet sie dessen Unterhaltung.
- Wenn neue Mitteilungen da sind, dann zeigt die Seitenleiste ihre Zahl.
- Wenn eine Art von Mitteilung unbekannt ist, dann erscheint sie allgemein statt gar nicht.
- Wenn die Mitteilung eine Person betrifft (neuer Follower), dann öffnet sie deren Profil.
- Wenn Bild oder Name der Person geklickt wird, dann öffnet sich ihr Profil, auch wenn die Mitteilung zu einem Beitrag gehört.
- Wenn jemand antwortet, erwähnt oder zitiert, dann steht der ganze Beitrag in der Liste und lässt sich dort beantworten, teilen und favorisieren.
- Wenn die Liste geöffnet wird, dann beginnt sie oben, und alle gelten als gesehen; neue bleiben markiert, bis man sie verlässt. Das merkt sich nur dieses Gerät, der Dienst erfährt es nicht.
- Wenn ein Konto zum ersten Mal geladen wird, dann zählt nichts davon als neu.
- Geladen wird beim Start, mit dem Knopf in der Liste und zusammen mit der gemeinsamen Timeline (A7).
- Wenn ein Konto nicht antwortet, dann nennt die Liste es mit Grund und zeigt die übrigen.
- Wenn keine Verbindung besteht, dann sind die Mitteilungen der letzten Tage lesbar.

### A7 Abholen, Lesestand und Offline-Lesen
Neue Beiträge kommen beim Programmstart, bei der Rückkehr zur App, alle zwei Minuten bei offener App und auf Wunsch (D-027, D-035). Jede Timeline hat ihren eigenen Lesestand und Zähler.
- Knöpfe in der Leiste behalten ihren Platz, auch wenn der Zähler erscheint oder rechts kein Beitrag offen ist.
- In der Ansicht mit Spalten steht „Neuer Beitrag“ in der Leiste der mittleren Spalte ganz rechts, auf Mac und iPad, auch bei geschlossener Seitenleiste.
- Wenn die App startet, dann holt sie einmal die neuen Beiträge aller Konten.
- Wenn die App aus dem Hintergrund nach vorne kommt, dann holt sie neue Beiträge und Mitteilungen aller Konten, ohne dass sich die Anzeige bewegt, außer ein anderes Gerät hat weitergelesen (A20). Liegt der letzte Abruf keine Minute zurück, geschieht nichts.
- Wenn die App offen bleibt, dann holt sie alle zwei Minuten neue Beiträge und Mitteilungen, ohne dass sich die Anzeige bewegt. Im Hintergrund auf iPhone und iPad, im Ruhezustand des Macs und ohne offenes Fenster ruht das.
- Wenn die Liste am oberen Ende nach unten gezogen wird, dann holt die App neue Beiträge dieser Timeline. Mitteilungen und weitere Timelines lassen sich genauso aktualisieren.
- Wenn Beiträge eintreffen, während die Liste bewegt wird, dann erscheinen sie erst beim Stillstand.
- Wenn bei der Rückkehr die Mitteilungen ganz oben stehen, dann rücken die neuen sichtbar nach; weiter unten bleibt die Stelle.
- Wenn der Knopf geklickt wird, dann geschieht dasselbe, auch wenn man nicht ganz oben ist.
- Wenn neue Beiträge eintreffen, dann bleibt die Anzeige an ihrer Stelle.
- Wenn Beiträge über der aktuellen Stelle stehen, dann zeigt ein Knopf in der Leiste über der Liste ihre Zahl, blau, solange nicht erreichte neue darunter sind, sonst grau. Sind nur einige davon neu, dann nennt er beide Zahlen: die neuen und alle darüber.
- Wenn der Knopf geklickt wird und die neuen Beiträge weiter oben anfangen, dann führt er zum ältesten neuen; steht man dort oder darüber, nach ganz oben. Der kleine Pfeil daneben (iPhone und iPad: gedrückt halten) bietet beide Ziele an.
- Wenn neue Beiträge eintreffen, dann trennt eine Linie „Neue Beiträge“ sie von den bekannten.
- Wenn der Sprung nach ganz oben neue Beiträge überspringt, dann rückt die Linie an die Stelle, an der man aufgehört hat, und bleibt dort, bis man zurückgekehrt ist. So lange bietet der Knopf oben den Rückweg an; treffen weitere Beiträge ein, steht der Rückweg in seinem Menü.
- Die Zahl in der Seitenleiste und der Leiste unten zählt nur neue. Sie sinkt mit jedem erreichten Beitrag und steigt beim Zurückblättern nicht wieder.
- Wenn die App geöffnet oder die Timeline gewechselt wird, dann steht sie an der zuletzt gelesenen Stelle.
- Wenn keine Verbindung besteht, dann sind die gespeicherten Beiträge der letzten Tage lesbar, und Reagieren ist gesperrt.
- Wenn die Beiträge am Lesestand schon entfernt sind, dann beginnt die Timeline beim ältesten gespeicherten Beitrag.

### A8 Gelöschte Beiträge
- Wenn die App erfährt, dass ein Beitrag gelöscht wurde, dann entfernt sie ihn auch aus dem Speicher.

### A9 Wer geteilt oder favorisiert hat
- Wenn im Menü des Symbols „Teilende anzeigen“ oder „Favorisierende anzeigen“ gewählt wird, dann erscheint rechts die Liste der Personen, soweit der Dienst sie herausgibt.
- Wenn ein öffentlicher Beitrag von einem anderen Mastodon-Server stammt, dann ergänzt die App die Liste dort, ohne Zugangsdaten (D-010).
- Wenn die Liste kürzer ist als die Zahl, dann sagt ein Hinweis, dass der Dienst nicht alle kennt.

### A10 Profile
- Wenn Bild oder Name einer Person geklickt wird, dann öffnet die rechte Spalte ihr Profil: Bild, Name, Beschreibung, Zahlen und Beiträge.
- Wenn das eigene Profil geöffnet wird, dann zeigt es die eigenen Beiträge („Meine Timeline“).
- Wenn „Folgt“ oder „Follower“ geklickt wird, dann erscheint die Liste der Personen; ein Klick darin öffnet deren Profil.
- Wenn das Profil einer anderen Person offen ist, dann steht dort, ob sie mir folgt.
- Wenn das Profil über ein Konto geöffnet wurde, dann ist sichtbar, welches Konto handelt.

### A11 Folgen und Entfolgen
- Wenn „Folgen“ geklickt wird, dann folgt das handelnde Konto dieser Person.
- Wenn die Person Anfragen erst bestätigen muss, dann steht dort „Angefragt“.
- Wenn „Entfolgen“ gewählt wird, dann fragt die App nach.
- Wenn dem Konto das Recht dazu fehlt, dann bittet die App um erneute Anmeldung; Lesen geht weiter.

### A12 Weitere Timelines
- Wenn ein Mastodon- oder Pixelfed-Konto gewählt ist, dann lassen sich Startseite, Entdecken, Server und World umschalten.
- Wenn „Entdecken“ gewählt wird, dann erscheinen die Beiträge, die der Server gerade als beliebt nennt.
- Wenn ein Bluesky- oder Eurosky-Konto gewählt ist, dann stehen dort die angehefteten Feeds und Listen, danach die übrigen eigenen Personenlisten, auch nicht angeheftete. Listen zum Stummschalten oder Blockieren gehören nicht dazu.
- Wenn bei einem Konto von Mastodon oder einem kompatiblen Dienst (A36) eigene Listen angelegt sind, dann stehen sie neben diesen Timelines. Angelegt und geändert werden sie beim Dienst. Pixelfed bietet keine Timeline dazu. Mastodon nennt sie in neueren Fassungen „Eigene Feeds“; Handbuch und Hilfe nennen beide Namen.
- Wenn das Konto bei Friendica ist, dann gelten als Listen nur Kreise mit mindestens einer Person und selbst angelegte Kanäle. Eingebaute Kanäle, Gruppen und leere Kreise liefert der Dienst mit, die App lässt sie weg. Lässt sich nicht klären, ob ein Kreis leer ist, dann steht er da.
- Wenn es bei mindestens einem Konto Listen gibt, dann stehen sie auf Mac und iPad auch in der Seitenleiste, in einer eigenen Gruppe zwischen Ordnern und Konten, mit dem Konto darunter und in der Reihenfolge der Konten. Angeheftete Feeds stehen nur beim Konto. Auf dem iPhone stehen Listen unter „Entdecken“ beim Konto.
- Wenn eine Liste beim Dienst angelegt, umbenannt oder gelöscht wurde, dann zeigt die App das nach der Rückkehr zu ihr oder beim nächsten Öffnen des Kontos, ohne Neustart, höchstens einmal je Minute. Gibt es die gerade gezeigte nicht mehr, dann erscheint die Startseite des Kontos.
- Wenn bei Mastodon „Mitglieder auf der Startseite ausblenden“ eingeschaltet ist, dann lässt der Server neue Beiträge dieser Personen aus der Startseite des Kontos weg, und damit fehlen sie auch in der gemeinsamen Timeline. Folgt ein anderes eigenes Konto derselben Person, dann kommen sie über dieses weiterhin.
- Wenn der Server eine Timeline abgeschaltet hat, dann sagt die App das.
- Diese Timelines fließen nicht in die gemeinsame Timeline. Sie beginnen oben und werden auf Wunsch neu geladen; einen gemerkten Lesestand haben sie nicht.

### A13 Posten
Text und Bilder über genau ein Konto; dasselbe Fenster dient auch dem Antworten (A5).
- Wenn geschrieben wird, dann sieht der Entwurf aus wie der fertige Beitrag: Verfasser, Text mit farbigen Links, Erwähnungen und Hashtags, Bilder in echter Form.
- Wenn etwas eingefügt werden soll, dann bietet eine Werkzeugleiste Bild, Erwähnung (mit Personensuche), Hashtag, Link, Emoji und Inhaltswarnung an, je nach Dienst. Eingefügt wird an der Schreibmarke.
- Wenn „@“ und mindestens zwei Zeichen getippt sind, dann erscheinen passende Personen; Pfeiltasten und Eingabe wählen, Escape schließt die Liste.
- Wenn ein Entwurf für Mastodon, Bluesky oder Eurosky einen Link und keine Bilder hat, dann zeigt die App eine Vorschau der Seite (D-012, D-028). Liefert die Seite nichts, geht der Beitrag ohne Vorschau hinaus.
- Bei Bluesky und Eurosky hängt die App die Vorschau an. Steht der Link am Ende oder allein in einer Zeile, nimmt sie ihn aus dem Text, sobald er fertig getippt ist. Wird die Vorschau entfernt, ein Bild ergänzt oder das Konto gewechselt, kehrt er zurück.
- Bei Mastodon bleibt der Link im Text, denn der Server macht die Karte daraus selbst. Bei WordPress macht sie die App (A3). Nach dem Senden erscheint sie im geöffneten Beitrag, sobald der Server sie fertig hat.
- Wenn das Konto bei Mastodon liegt, dann lässt sich eine Umfrage anlegen: Antworten, Dauer, eine oder mehrere Stimmen, in den Grenzen des Servers. Umfrage und Bilder schließen sich aus (D-011).
- Wenn ein Bild in der Zwischenablage liegt, dann hängt Einsetzen es an.
- Wenn das Fenster offen ist, dann ist das Konto sichtbar und bei neuen Beiträgen wählbar.
- Wenn ein Bild angehängt wird, dann lässt sich ein Alternativtext eingeben; fehlt er, erinnert die App vor dem Senden daran.
- Wenn das Konto bei Pixelfed liegt, dann ist mindestens ein Bild nötig.
- Wenn Text oder Bilder die Grenzen des Dienstes überschreiten, dann ist Senden gesperrt, und der Grund steht dabei. Zu große Bilder verkleinert die App.
- Wenn ein Bild gesendet wird, dann ohne versteckte Angaben wie den Aufnahmeort. Bewegte Bilder werden dabei zu Standbildern.
- Wenn der Dienst Sichtbarkeit oder Inhaltswarnung anbietet, dann sind sie wählbar.
- Sprache, Inhaltswarnung für Medien und wer antworten oder zitieren darf richten sich nach dem Konto und sind je Beitrag änderbar (A33).
- Wenn ein Beitrag gesendet ist, dann holt die App die Timeline dieses Kontos und fragt einige Male nach, bis er darin steht. Stand die Liste ganz oben und ist nur er neu, dann ist er gleich zu sehen; sonst bleibt die Stelle (D-035).
- Wenn das Senden scheitert oder unklar bleibt, dann bleibt alles erhalten; die App sendet nicht von selbst erneut.
- Wenn das Fenster mit Inhalt geschlossen wird, dann fragt die App nach.

### A14 Weitergeben an ein anderes Konto
Ein Beitrag wird bei einem anderen eigenen Konto ein neuer Beitrag, im selben oder im anderen Netz (D-014, D-015).
- Wenn der Beitrag von jemand anderem ist, dann entsteht eine Karte mit Verfasser, Textanfang und Link. Bei Mastodon steht der Link im Text, die Karte macht der Server.
- Wenn der Beitrag ein eigener ist, dann werden Text und Bilder mit Beschreibungen übernommen.
- Wenn Pixelfed das Ziel ist, dann geht das nur mit eigenen Beiträgen, die ein Bild haben.
- Wenn ein eigener Beitrag Personen erwähnt, dann steht ihr vollständiger Name im Entwurf, damit niemand Falsches gemeint ist.
- Wenn etwas nicht mitkommt (Video, Umfrage, Zitat, Inhaltswarnung), dann steht das im Entwurf.
- Wenn ein Beitrag nicht öffentlich ist, dann wird das Weitergeben nicht angeboten.
- Gesendet wird erst nach Ansicht des Entwurfs.

### A15 Einstellungen
Ein eigenes Fenster (Cmd-Komma) mit den Bereichen Darstellung, Lesen, Vorlesen (A32) und Konten.
- Wenn „Lesen“ geöffnet wird, dann lässt sich wählen, ob Webseiten in der App oder im Browser öffnen (A22), ob Medien mit Inhaltswarnung verdeckt sind (A33) und ob die Wortfilter gelten (A34).
- Wenn die Schriftgröße geändert wird, dann ändern sich Beiträge, Seitenleiste und Schreibfenster sofort; eine Vorschau zeigt sie. Ab Werk ist sie größer als die Systemschrift.
- Wenn Cmd-Plus, Cmd-Minus oder Cmd-0 gedrückt wird, dann ändert sich die Schriftgröße auch ohne das Fenster.
- Wenn am Mac das Hauptfenster geschlossen ist, dann öffnet Cmd-0 es wieder. Derselbe Befehl steht immer im Menü „Fenster“ und holt ein offenes Hauptfenster nach vorn.
- Wenn die App neu startet, dann gilt die gewählte Größe weiter.
- Wenn die Konten geöffnet werden, dann steht bei jedem, ob es angemeldet ist oder eine neue Anmeldung braucht; Hinzufügen, neu Anmelden und Entfernen gehen dort wie in der Seitenleiste (A1).

### A16 Kontextmenüs
Ein Rechtsklick bietet die Befehle, die zum Objekt passen. Das Teilen- und das Favoritensymbol behalten ihr Menü zur Kontenwahl (A5).
- Beitrag, auch über den Knopf „…“: Antworten, Teilen, Favorisieren, Zitieren, Weitergeben, Profil zeigen, neue Beiträge melden (A29), Übersetzen (A26), Vorlesen (A32), Stummschalten und Blockieren (A27), Link kopieren, Text kopieren, im Browser öffnen, eigene löschen.
- Unter jedem Beitrag mit Webadresse öffnet ein eigener Knopf dasselbe Teilen-Menü.
- Beitrag, Person, Konto, Link und Bild: „Mit App teilen …“ öffnet das Teilen-Menü des Systems, auch mit Kurzbefehlen. Es übergibt den Link, beim geöffneten Bild das Bild.
- Text des geöffneten Beitrags in der rechten Spalte: Wörter markieren und kopieren. Auf iPhone und iPad markiert langes Drücken dort den Text; die Befehle des Beitrags stehen dann nur unter „…“.
- Person (Bild oder Name): Profil zeigen, Folgen oder Entfolgen, neue Beiträge melden (A29), Stummschalten, Blockieren (A27), Erwähnen, Kontoname kopieren, Profillink kopieren, im Browser öffnen.
- Bild: kopieren, sichern, Beschreibung kopieren, im Browser öffnen.
- Link-Vorschau: öffnen, Link kopieren, Beitrag mit diesem Link schreiben.
- Mitteilung: Unterhaltung zeigen, Profil zeigen, dazu die Befehle des Beitrags.
- Konto in der Seitenleiste: neuer Beitrag mit diesem Konto, aktualisieren, eigenes Profil, Profillink kopieren, neu anmelden, entfernen.
- Wenn „Folgen oder Entfolgen“ gewählt wird, dann fragt die App erst den Dienst nach dem Stand und dann, ob gefolgt oder entfolgt werden soll; das handelnde Konto steht dabei.
- Wenn ein Bild gesichert wird, dann bestimmt der Speichern-Dialog den Ort. Kann es nicht geladen werden, sagt die App das.
- Wenn ein Befehl nicht möglich ist, dann ist er ausgegraut oder fehlt.

### A17 App-Icon
Das Icon gehört erkennbar zu Leifs anderen Apps: Indigo-Kachel, weißer Umriss, Mint und Koralle.
- Es zeigt eine Sprechblase, in der mehrere Linien zu einem Punkt zusammenlaufen: viele Konten, eine Timeline.
- Wenn es sehr klein erscheint (16 und 32 Pixel), dann zeigt es eine vereinfachte, kräftigere Zeichnung.

### A18 Infofenster
„Über FeedHafen“ im App-Menü öffnet ein eigenes Fenster nach der gemeinsamen Vorlage von Leifs Apps.
- Es zeigt Icon, Name, Version, Kurzbeschreibung, Urheber und Lizenzhinweis, in den Farben des Icons.
- Wenn es noch keine Webseite und keinen öffentlichen Quellcode gibt, dann fehlen die Links.
- Es nennt den Urheberrechtshinweis „Alle Rechte vorbehalten“ (D-056).
- Wenn der Lizenztext aufgeklappt wird, dann erscheint er im Fenster.

### A19 iPhone und iPad
Dieselbe App mit denselben Funktionen (A1–A18), an Finger und Bildschirm angepasst.
- Wenn die App auf dem iPad läuft, dann zeigt sie die drei Spalten wie am Mac.
- Wenn die App auf dem iPhone oder in einem schmalen iPad-Fenster läuft, dann führt eine Leiste unten zu Startseite, Mitteilungen, Entdecken und Konten; ein Knopf unten rechts beginnt einen Beitrag.
- Wenn dort ein Beitrag oder Profil geöffnet wird, dann schiebt es sich über die Liste; Zurück führt Schritt für Schritt an die alte Stelle.
- Wenn „Entdecken“ geöffnet wird, dann stehen dort die öffentlichen Timelines und Feeds aller Konten (A12).
- Wenn ein Beitrag, eine Person oder ein Bild lange gedrückt wird, dann erscheint das Kontextmenü (A16).
- Wenn ein Bild gesichert wird, dann landet es in der Fotos-App.
- Wenn noch keine Schriftgröße gewählt ist, dann gilt die des Systems (A15). Einstellungen und Infofenster liegen im Bereich Konten, auf dem iPad in der Seitenleiste.
- Wenn die App in den Hintergrund geht, dann ist der Lesestand gesichert.
- Wenn ein Konto angemeldet, neu angemeldet oder verwaltet wird, dann sind die Befehle auch hier als Knöpfe mit Fläche und Abstand zu erkennen.

### A20 Abgleich zwischen den Geräten
Über das iCloud der angemeldeten Apple-ID, ohne eigenen Server (D-019).
- Wenn ein Konto auf einem Gerät angemeldet wird, dann erscheint es auf den anderen, ohne dass man sich dort anmeldet.
- Wenn ein Konto auf einem Gerät entfernt wird, dann verschwindet es auch auf den anderen.
- Wenn das Blättern auf einem Gerät gut zwei Sekunden ruht oder die App in den Hintergrund geht oder endet, dann gibt es seine Lesestelle weiter (D-034).
- Wenn die Lesestelle eines anderen Geräts eintrifft, dann zieht eine offene App von selbst nach; beim Start und bei der Rückkehr sieht sie zusätzlich nach. Wie schnell iCloud liefert, bestimmt Apple.
- Wenn auf diesem Gerät in den letzten 10 Sekunden geblättert wurde, dann springt nichts. Danach gilt die Stelle, an der zuletzt gelesen wurde, egal auf welchem Gerät.
- Wenn die Stelle bei einem Beitrag liegt, der hier noch fehlt, dann holt die App die Beiträge, neue höchstens einmal je Minute. Gibt es ihn nicht mehr, gilt der nächstältere.
- Wenn ein Gerät ohne Verbindung war, dann gibt es seine Stelle danach weiter; hat inzwischen ein anderes später gelesen, dann gilt dessen Stelle.
- Wenn iCloud nicht verfügbar ist, dann arbeitet jedes Gerät für sich weiter.
- Wenn ein Konto bekannt ist, seine Anmeldung aber noch nicht aus dem iCloud-Schlüsselbund angekommen ist, dann nennen die Einstellungen es als wartend; man kann sich auch dort anmelden.
- Wenn ein Bluesky- oder Eurosky-Konto noch ohne gespeichertes App-Passwort angemeldet ist, dann bleibt es auf diesem Gerät, und die Einstellungen sagen, wie es auf die anderen kommt.

### A21 Hilfe
Eine kurze Anleitung in der App: Konten, Lesen, Reagieren, Schreiben, Entdecken, Datenschutz, Tastenkürzel.
- Wenn am Mac „FeedHafen-Hilfe“ im Hilfe-Menü gewählt wird, dann öffnet sie sich in einem eigenen Fenster, auch ohne Netz.
- Wenn die App auf iPhone oder iPad läuft, dann steht sie in den Einstellungen.
- Ausführlicher und mit Bildern erklärt ein Handbuch die App, englisch und deutsch (`docs/manual.md`, `docs/manual.de.md`). Die Bilder zeigen nur erfundene Personen. Ändert sich die Bedienung, wird es mitgeändert.

### A22 Bilder und Webseiten in der App
- Wenn ein Bild geklickt wird, dann öffnet es sich groß in der App, am Mac in einem eigenen Fenster. Es lässt sich vergrößern; mehrere Bilder eines Beitrags lassen sich durchblättern.
- Wenn das Bild eine Beschreibung hat, dann ist sie dort abrufbar.
- Wenn ein Video oder Ton geklickt wird, dann spielt die App es ab.
- Wenn sich ein Medium nicht laden lässt, dann steht dort ein Hinweis mit Link zum Original.
- Wenn ein Link geklickt wird, dann öffnet sich die Webseite ab Werk in der App: auf iPhone und iPad in Apples Safari-Ansicht, am Mac in einem eigenen Fenster mit Knopf zum Browser (D-025).
- Wenn eine Seite unverschlüsselt ist (http), dann öffnet der Mac sie im Browser, weil das System sie im eigenen Fenster blockiert.
- Wenn „Im Browser“ eingestellt ist, dann öffnen Links dort. Der Befehl „Im Browser öffnen“ und Seiten zur Anmeldung nutzen immer den Browser.

### A23 Hashtags
- Wenn ein Hashtag geklickt wird, dann zeigt die rechte Spalte die neuesten Beiträge mit diesem Tag, so wie das empfangende Konto sie findet; auf dem iPhone schiebt sich die Seite über die Liste.
- Wenn der Dienst keine Tag-Suche erlaubt, dann sagt die App das.
- Diese Beiträge fließen nicht in die gemeinsame Timeline.

### A24 Kurzbefehle
Aktionen für die Kurzbefehle-App auf Mac, iPhone und iPad (D-026).
- Beitrag veröffentlichen: Text, Konto, Bilder mit Beschreibungen, Warntext, „Bilder verdecken“, Sprache, Sichtbarkeit, wer antworten und wer zitieren darf; Ergebnis ist der Beitrag.
- Beitrag an mehrere Konten veröffentlichen (A35): fragt einmal nach und nennt dabei alle Konten; Ergebnis ist je Konto der Beitrag.
- Die Bildbeschreibungen gehören der Reihe nach zu den Bildern; der Name des Feldes sagt das.
- Wenn Bilder ausgewählt werden, dann sind nur Formate wählbar, die die App lesen kann, also kein SVG. Kommt über eine Variable doch ein anderes an, dann nennt die Aktion die Datei und sendet nichts.
- Beitrag vorbereiten: öffnet den Entwurf in der App; gesendet wird dort.
- Beiträge abrufen und Mitteilungen abrufen: aus allen Konten oder einem, neueste zuerst, mit wählbarer Anzahl.
- Beiträge, Personen oder Hashtags suchen (A25); Beiträge einer Person oder zu einem Hashtag abrufen. Text wie „@name@server“ genügt, wo eine Person verlangt wird.
- Auf Beitrag antworten: Es antwortet das Konto, über das der Beitrag kam; Erwähnungen, Inhaltswarnung und Sichtbarkeit wie in der App (A13).
- Person folgen oder entfolgen; Glocke ein- oder ausschalten (A29). Ist der gewünschte Zustand schon da, geschieht nichts. Die Glocke folgt niemandem.
- FeedHafen öffnen bei Startseite, Mitteilungen, Suche oder einem Konto.
- Beitrag zu Link finden; Beitrag teilen oder favorisieren, auch zurücknehmen; Beitrag als Markdown ausgeben.
- Wenn veröffentlicht, geantwortet, geteilt, gefolgt oder entfolgt wird, dann fragt die Aktion vorher nach, mit Konto und Text oder Person; das lässt sich je Aktion abschalten.
- Wenn ein Beitrag die Regeln des Dienstes verletzt (A13), dann nennt die Aktion den Grund und sendet nichts.
- Wenn veröffentlicht, geantwortet oder ein Beitrag vorbereitet wird, dann gelten die Vorgaben des Kontos wie in der App (A33); jedes Feld dafür steht ab Werk auf „Wie im Konto“. Beim Antworten und Vorbereiten gibt es die Felder, soweit sie passen.
- Wenn ein Feld gesetzt ist, das der Dienst nicht kennt, dann nennt die Aktion das und sendet nichts.
- Wenn Aktionen neue Felder bekommen, dann laufen schon gespeicherte Kurzbefehle unverändert weiter.
- Wenn das Senden unklar bleibt, dann sagt die Aktion das und wiederholt nichts.
- Wenn Beiträge abgerufen werden, dann ändern sich Timeline, Lesestand und Zähler der App nicht.
- Wenn ein Konto nicht antwortet, dann kommen die Beiträge der übrigen; antwortet keines, nennt die Aktion den Grund.
- Beiträge und Mitteilungen haben einzelne Felder: Text, Verfasser, Kontoname, Link, Datum, Dienst, Zähler.

### A25 Suche
Findet Beiträge, Personen und Hashtags über alle Konten oder ein gewähltes (D-031).
- Wenn die Suche geöffnet wird, dann steht sie auf Mac und iPad in der Seitenleiste (auch mit Befehl-F), auf dem iPhone unter „Entdecken“.
- Wenn die Eingabe bestätigt wird, dann fragt die App die Dienste. Beim Tippen geht nichts hinaus.
- Wenn mehrere Konten dasselbe finden, dann erscheint es einmal; Beiträge stehen neueste zuerst, Personen und Hashtags in der Reihenfolge der Dienste.
- Wenn ein Konto nicht antwortet, dann erscheinen die Treffer der übrigen, und die App nennt das Konto und den Grund.
- Wenn ein Mastodon- oder Pixelfed-Konto keine Beiträge findet, dann sagt die App, dass nicht jeder Server Beiträge durchsucht.
- Wenn die Eingabe mit # oder @ beginnt, dann zeigt die App zuerst Hashtags oder Personen.
- Wenn ein einzelnes Wort gesucht wird, dann steht es selbst als Hashtag in der Liste, auch wenn der Dienst keine Hashtags auflistet.
- Wenn ein gefundener Hashtag gewählt wird, dann erscheinen die neuesten Beiträge damit aus allen befragten Konten in einer Liste.
- Wenn ein Link zu einem Beitrag eingegeben wird, dann öffnet sich der Beitrag; ein Link zu einem Profil führt zur Person.
- Treffer fließen nicht in die gemeinsame Timeline. Sie bleiben, solange die App läuft; gespeichert wird keine Suche.

### A26 Beiträge übersetzen
Die App zeigt das Übersetzungsfenster des Systems (D-037).
- Wenn „Übersetzen …“ im Menü eines Beitrags oder eines zitierten Beitrags gewählt wird, dann öffnet sich dieses Fenster mit dem Text; bei einer Inhaltswarnung steht sie davor.
- Wenn auf iPhone oder iPad eine andere App als Standard für Übersetzungen eingestellt ist, dann entscheidet das System, welche es öffnet.
- Wenn ein Beitrag keinen Text hat, dann fehlt der Befehl.
- Die App übersetzt nie von selbst und ändert den angezeigten Beitrag nicht.

### A27 Stummschalten und Blockieren
Beides gilt beim Dienst, also auch in anderen Apps (D-040).
- Wenn „Stummschalten …“ oder „Blockieren …“ im Menü eines fremden Beitrags oder einer Person gewählt wird, dann fragt die App erst den Dienst nach dem Stand und dann nach; die Frage nennt das handelnde Konto und die Folgen.
- Wenn die Person schon stummgeschaltet oder blockiert ist, dann bietet die Frage an, das aufzuheben.
- Wenn der Dienst zugestimmt hat, dann verschwinden Beiträge, Geteiltes und Mitteilungen dieser Person bei diesem Konto sofort. Andere Konten bleiben unberührt.
- Wenn der Dienst ablehnt, dann ändert sich nichts, und eine Meldung erscheint.
- Wenn das Profil einer stummgeschalteten oder blockierten Person geöffnet wird, dann steht das dort und lässt sich zurücknehmen.
- Wenn einem Mastodon-Konto das Recht dazu fehlt, dann bittet die App um erneute Anmeldung; alles andere geht weiter.
- Bei Bluesky und Eurosky weist die Frage darauf hin, dass Blockierungen öffentlich einsehbar sind.

### A28 Bedienung mit der Tastatur
Auf Mac und iPad führen Tasten ohne Zusatztaste durch die Spalten (D-039, D-048). Buchstaben und Pfeile tun überall dasselbe, und auf dem iPad mit Tastatur gilt alles genau wie am Mac.
- Wenn die App startet, dann ist nichts umrahmt. Der erste Druck auf Tab markiert den obersten sichtbaren Beitrag der Liste.
- Wenn in eine Spalte geklickt oder getippt wird, dann wirken die Tasten dort weiter. Die Spalte, in der sie wirken, ist am farbigen Rahmen zu erkennen, in der Seitenleiste am weißen Rahmen im gewählten Eintrag.
- Der gewählte Eintrag der Seitenleiste ist immer mit der Akzentfarbe gefüllt, gleich ob mit Maus, Finger oder Tasten gewählt und wo die Tasten gerade wirken.
- Wenn J oder Pfeil unten gedrückt wird, dann wird der nächste Eintrag markiert und sichtbar, bei K oder Pfeil oben der vorige. Ohne Markierung beginnt es beim obersten sichtbaren.
- Wenn L, Pfeil rechts oder die Eingabetaste gedrückt wird, dann öffnet sich der markierte Eintrag, und die Tasten wirken in der rechten Spalte.
- Wenn H oder Pfeil links gedrückt wird, dann geht es eine Seite zurück, sonst eine Spalte nach links, bis zur Seitenleiste, falls sie zu sehen ist. Dort wechseln J und K den Eintrag; ist der gewählte eingeklappt, geht es beim nächsten sichtbaren weiter.
- Wenn die Leertaste in der Liste gedrückt wird, dann erscheint der markierte Eintrag rechts, und die Tasten bleiben in der Liste.
- Wenn Tab in Seitenleiste oder Liste gedrückt wird, dann geht es zur nächsten Spalte. Ist in der Liste nichts markiert oder die Markierung aus dem Bild gescrollt, dann markiert Tab zuerst dort den obersten sichtbaren Eintrag. In der rechten Spalte führt Tab durch die Teile des markierten Beitrags: Person, Inhaltswarnung, Links, Medien, Zitat, Vorschau; im Kopf eines Profils durch Folgen, Links und Zahlen. Nach dem letzten Teil ist wieder der ganze Beitrag markiert. Umschalt-Tab geht zurück, vom ganzen Beitrag in die Spalte links.
- Wenn Eingabe, Leertaste oder L auf einem Teil gedrückt wird, dann öffnet er sich wie mit einem Klick; Folgen fragt vorher nach. Escape führt zurück zum ganzen Beitrag. Umfragen sind so nicht erreichbar.
- Wenn im Suchfeld Tab oder Escape gedrückt wird, dann geht es zu den Ergebnissen, ohne Ergebnisse zur Seitenleiste. Cmd-F führt jederzeit ins Suchfeld.
- Das Menü „Beitrag“ enthält die Befehle des Beitragsmenüs (A16) mit Cmd-Kürzeln. Sie gelten dem markierten Beitrag, ohne sichtbare Markierung dem rechts geöffneten. Gibt es keinen, ist er aus dem Bild gescrollt oder ist ein Dialog offen, dann sind sie ausgegraut.
- Wenn Cmd-Pfeil-links gedrückt wird, dann geht es in der rechten Spalte zurück, wie mit Cmd-[.
- Wenn in ein Feld geschrieben wird oder ein Dialog oder Menü offen ist, dann wirken diese Tasten nicht. Danach wirken sie ohne weiteres Zutun wieder, auch wenn vorher Text markiert oder ein Knopf angetippt wurde.
- Keine Taste ohne Cmd löst etwas aus, das andere sehen.

### A29 Neue Beiträge bestimmter Personen melden
Die Glocke gilt beim Dienst, also auch in anderen Apps (D-041). Sie setzt voraus, dass das handelnde Konto der Person folgt.
- Wenn die Glocke im Profil geklickt wird, dann schaltet sie ohne Rückfrage um; gefüllt heißt eingeschaltet. Ist sie nicht möglich, dann fehlt sie.
- Wenn „Benachrichtigen …“ im Menü eines fremden Beitrags oder einer Person gewählt wird, dann fragt die App erst den Dienst nach dem Stand und bietet dann das Ein- oder Ausschalten an; das handelnde Konto steht dabei.
- Wenn es nicht möglich ist, dann nennt sie dort den Grund: nicht gefolgt, von der Person nicht erlaubt, oder vom Dienst nicht angeboten (Pixelfed).
- Wenn eine solche Person etwas schreibt, dann steht das in den Mitteilungen (A6). Bei Bluesky und Eurosky zählen Antworten nicht dazu.
- Wenn das Konto der Person entfolgt, dann enden auch die Meldungen.
- Wenn der Dienst ablehnt, dann ändert sich nichts, und eine Meldung erscheint.
- Die App zeigt keine Meldungen des Systems (D-029).

### A30 Aus anderen Apps teilen
FeedHafen steht auf Mac, iPhone und iPad im Teilen-Menü anderer Apps, für Webseiten und Text (D-042).
- Wenn eine Webseite geteilt wird, dann entsteht ein Entwurf mit ihrem Link.
- Wenn eine Webseite geteilt wird, während dort Text markiert ist, dann steht die Markierung in Anführungszeichen im Entwurf, darunter der Link der Seite.
- Wenn „Teilen“ direkt im Menü der Markierung gewählt wird, dann steht nur der Text im Entwurf: Safari gibt dort auf iPhone und iPad die Adresse nicht mit (gemessen 2026-12-27). Gibt eine App Text und Link mit, dann stehen beide im Entwurf.
- Wenn Text geteilt wird, zum Beispiel aus Notizen, dann steht er unverändert im Entwurf.
- Wenn geteilt wurde, dann zeigt ein kleines Fenster den Entwurf und sagt, dass er in FeedHafen wartet. Gesendet wird nichts.
- Wenn in diesem Fenster „FeedHafen öffnen“ gewählt wird, dann schließt es sich, und FeedHafen kommt mit dem Entwurf nach vorn (D-044). Verweigert das System den Wechsel, dann sagt das Fenster es, und der Entwurf wartet weiter.
- Wenn FeedHafen das nächste Mal nach vorn kommt, dann öffnet sich der Entwurf. Mehrere kommen nacheinander, der älteste zuerst.
- Wenn schon ein Beitrag geschrieben wird oder kein Konto angemeldet ist, dann wartet der Entwurf.
- Wenn die App endet, während der Entwurf offen ist, dann erscheint er beim nächsten Mal wieder wie geteilt. Senden oder Verwerfen entfernt ihn; vor dem Verwerfen fragt die App auch dann, wenn er unverändert ist.
- Wenn nichts Brauchbares ankommt oder das Ablegen scheitert, dann sagt das Fenster es.

### A31 Ordner
Eigene Listen neben der gemeinsamen Timeline, gemischt aus Hashtags und den lokalen Beiträgen beliebiger Mastodon-Server (D-045, D-046). Künftig auch aus Listen der eigenen Konten (D-061).
- Wenn eine Liste (A12) in einen Ordner aufgenommen wird, dann stehen ihre Beiträge dort gemischt mit den übrigen Quellen, auch aus mehreren Konten und Netzwerken. Zur Auswahl stehen die Listen aller Konten; bestehende Ordner bleiben unverändert.
- Wenn die Liste beim Dienst gelöscht oder ihr Konto entfernt wurde, dann nennt der Ordner sie als nicht verfügbar und zeigt die übrigen Quellen.
- Wenn ein Gerät mit älterer Fassung denselben Ordner abgleicht, dann gehen die Listen darin nicht verloren.
- Wenn ein Ordner angelegt wird, dann bekommt er einen Namen und mindestens einen Hashtag, einen Server oder eine Liste. Server werden mit ihrer Adresse eingetippt; die eigenen schlägt die App nicht vor, ihre Timeline steht schon beim Konto (A12).
- Wenn ein Server hinzugefügt wird, dann fragt die App ihn sofort ohne Anmeldung nach seinen lokalen Beiträgen. Gibt er sie nicht heraus, ist er nicht erreichbar oder passt er nicht, dann sagt das Fenster den Grund und nimmt ihn nicht auf. Besteht dort ein eigenes Konto, dann fragt die App über dieses.
- Von einem Server erscheinen nur Beiträge, die dort geschrieben wurden. An den Beiträgen steht sein Name.
- Wenn auf einen Beitrag eines fremden Servers reagiert oder seine Unterhaltung geöffnet wird, dann sucht ihn der Server eines eigenen Mastodon- oder Pixelfed-Kontos über seine Adresse. Findet er ihn nicht, dann sagt die App es; lesbar bleibt der Beitrag.
- Ein fremder Server weiß nicht, wen man stummgeschaltet oder blockiert hat. Diese Personen können dort nach dem Neuladen wieder erscheinen.
- Wenn ein Ordner geöffnet wird, dann stehen die Beiträge aller seiner Hashtags und Server in einer Liste, neueste zuerst, derselbe Beitrag nur einmal. Nach Hashtags fragt die App alle Konten.
- Wenn weitergeblättert wird, dann bleibt die zeitliche Reihenfolge erhalten: Ältere Beiträge erscheinen erst, wenn alle Quellen so weit geladen sind.
- Wenn eine Quelle nicht antwortet oder abgeschaltet ist, dann nennt die Liste sie mit Grund und zeigt die übrigen.
- Wenn es kein Mastodon- oder Pixelfed-Konto gibt, dann lassen sich keine Server hinzufügen, und ein Ordner mit Servern sagt, dass eines fehlt. Der Ordner bleibt.
- Ordner stehen auf Mac und iPad in der Seitenleiste, auf dem iPhone unter „Entdecken“, nach Namen sortiert. Sie lassen sich ändern und nach Rückfrage löschen.
- Wenn der Abgleich eingeschaltet ist (A20), dann erscheinen Ordner auf allen Geräten; bei zwei Änderungen gilt die spätere. Ohne ihn bleiben sie auf dem Gerät.
- Diese Beiträge fließen nicht in die gemeinsame Timeline. Die Liste beginnt oben, wird auf Wunsch neu geladen und merkt sich keine Lesestelle.

### A32 Vorlesen
Das System liest vor, was den Fokus hat, ohne Netz und ohne fremden Dienst (D-049).
- Wenn auf Mac oder iPad V gedrückt wird, dann wird der markierte Eintrag vorgelesen, ohne Markierung der rechts geöffnete Beitrag. Ist mit Tab ein Teil gewählt, dann nur dieser. Auch Personen, Hashtags, Mitteilungen, der Kopf eines Profils und die Seitenleiste lassen sich vorlesen.
- Bei einem ganzen Beitrag folgen aufeinander: Name, Text, Bildbeschreibungen, Antworten einer Umfrage, Titel der Link-Vorschau und das Zitat. Webadressen werden zu „Link“, bei Kontonamen entfällt der Server.
- Wenn ein Beitrag oder seine Medien wegen einer Inhaltswarnung oder eines Wortfilters (A34) zugeklappt sind, dann wird nur die Warnung oder der Name des Filters vorgelesen, nicht der Inhalt.
- Wenn der Text lang genug ist, dann bestimmt er die Sprache; sonst gilt die Angabe des Dienstes. Zitat und Bildbeschreibungen haben ihre eigene Sprache. Namen und Zwischentexte spricht die Stimme der App-Sprache.
- Wenn während des Vorlesens V oder Escape gedrückt, mit den Tasten weitergegangen, ein anderer Beitrag geöffnet oder ein Beitrag geschrieben wird, dann stoppt es. Es geht nicht von selbst zum nächsten Beitrag weiter. Den vorgelesenen Beitrag zu öffnen unterbricht es nicht.
- Wenn während des Vorlesens neben den vorgelesenen Beitrag getippt oder geklickt wird, dann stoppt es, auf iPhone, iPad und Mac. Scrollen, Tippen auf den Beitrag selbst und das Bedienen eines Menüs stoppen es nicht. Wird nur ein Teil oder ein Zitat vorgelesen, dann stoppt jedes Tippen.
- „Vorlesen“ und „Vorlesen beenden“ stehen auch im Menü des Beitrags und des Zitats (A16), so geht es ohne Tastatur und auf dem iPhone.
- In den Einstellungen lässt sich je Sprache eine Stimme wählen und probehören, dazu das Tempo. Ohne Wahl gilt die Stimme des Systems; fehlt eine gewählte Stimme auf dem Gerät, ebenso. Die Wahl gilt nur auf diesem Gerät.

### A33 Kontoeinstellungen
Was beim Dienst eingestellt ist, gilt auch in FeedHafen. Die App liest es nur und ändert es nie (D-057).

| Beim Schreiben | Vorgabe | Je Beitrag wählbar |
|---|---|---|
| Sichtbarkeit | Konto | je nach Dienst (A13) |
| Sprache | am Text erkannt; ist er zu kurz, die Kontosprache (Mastodon), sonst die zuletzt benutzte, sonst die des Systems | jede Sprache |
| Medien mit Inhaltswarnung | Mastodon: Konto; Pixelfed: aus | ein oder aus, auch ohne Warntext |
| Wer darf antworten (Bluesky, Eurosky) | Konto | alle, niemand oder eine Auswahl aus Erwähnten, Followern und Gefolgten |
| Wer darf zitieren (Mastodon ab 4.5, Bluesky, Eurosky) | Konto | Mastodon: alle, Follower, niemand; Bluesky und Eurosky: erlaubt oder nicht |

- Wenn die Sprache von Hand gewählt ist, dann ändert weiteres Tippen sie nicht mehr.
- Wenn das Konto im Schreibfenster gewechselt wird, dann gelten die Vorgaben des neuen Kontos; eine gewählte Sprache bleibt.
- Wenn der Beitrag eine Antwort ist, dann entfällt „Wer darf antworten“; darüber bestimmt der Anfang der Unterhaltung.
- Wenn die Vorgabe bei Bluesky eine Liste nennt, dann bleibt sie erhalten und heißt „Wie im Konto“.
- Wenn die Vorgaben eines Kontos noch nicht bekannt sind, dann holt die App sie vor dem Senden. Misslingt das, sendet sie nichts und nennt den Grund.
- Wenn ein Beitrag bei Bluesky oder Eurosky Rechte einschränkt, dann gehen Beitrag und Rechte in einem Schritt hinaus, sodass er nie ohne sie erscheint.
- Wenn Medien eine Inhaltswarnung haben, dann gilt beim Lesen „Wie im Konto“ (ab Werk), „Immer anzeigen“ oder „Immer verdecken“. Legt das Konto nichts fest, sind sie verdeckt.
- Wenn der frühere Schalter „immer anzeigen“ eingeschaltet war, dann gilt „Immer anzeigen“ weiter.
- Wenn „Auf Kontoeinstellungen zurücksetzen“ gewählt wird, dann gelten wieder „Wie im Konto“ und die Wortfilter (A34), und die zuletzt benutzte Sprache ist vergessen. Beim Dienst ändert sich nichts.
- Je Konto führt ein Link zur Einstellungsseite des Dienstes.
- Die App holt die Einstellungen beim Start und bei der Rückkehr, höchstens alle 15 Minuten. Ohne Netz gelten die zuletzt geholten.

### A34 Wortfilter
Wortfilter von Mastodon und stummgeschaltete Wörter von Bluesky und Eurosky gelten für alle Konten und Ordner (D-058). Angelegt und geändert werden sie beim Dienst.
- Wenn ein Filter auf einen Beitrag passt, dann geschieht, was der Dienst dafür vorsieht. Mastodon: ausblenden, zuklappen oder nur Medien verdecken. Bluesky und Eurosky: in Listen ausblenden, in Unterhaltungen zuklappen.
- Wenn mehrere Filter passen, dann gilt der strengste.
- Wenn ein Beitrag zugeklappt ist, dann steht dort „Ausgeblendet durch Filter“ mit dessen Namen und „Anzeigen“.
- Geprüft werden Warnung, Text, Hashtags, Umfrage und Bildbeschreibungen, auch im zitierten Beitrag, nach den Wortregeln des Dienstes, von dem der Filter stammt.
- Wenn ein Filter abgelaufen ist, nur für bestimmte Bereiche gilt oder Gefolgte ausnimmt, dann richtet sich die App danach.
- Eigene Beiträge und der gerade geöffnete Beitrag werden nie gefiltert.
- Wenn ein Beitrag ausgeblendet ist, dann zählt er nicht als neu, und die Lesestelle springt nicht.
- Wenn sich die Filter ändern oder in den Einstellungen abgeschaltet werden, dann wirkt das sofort, auch auf schon geladene Beiträge; wieder Erscheinendes zählt nicht als neu.
- Wenn ein Server keine Wortfilter kennt, dann läuft alles ohne Fehlermeldung weiter.

### A35 An mehrere Konten posten
Ein Text geht als eigenständiger Beitrag an mehrere eigene Konten (D-059).
- Wenn im Kontomenü des Schreibfensters „Mehrere Konten …“ oder im Menü „Neuer Beitrag an mehrere Konten“ gewählt wird, dann lassen sich die Konten ankreuzen. Jeder neue Entwurf beginnt wieder mit einem Konto.
- Wenn mehrere Konten gewählt sind, dann gilt für Zeichen, Bilder und Bildbeschreibungen die strengste Grenze, und die App nennt das Konto, das sie setzt. Ist Pixelfed dabei, ist ein Bild nötig.
- Wenn ein gewähltes Konto eine Inhaltswarnung oder eingeschränkte Sichtbarkeit nicht kennt (Bluesky, Eurosky), dann ist das Senden gesperrt, und der Grund steht dabei. Nichts fällt still weg.
- Eine Umfrage ist nur möglich, wenn alle gewählten Konten sie anbieten.
- Wenn jemand erwähnt ist, dann weist die App darauf hin, dass die Erwähnung nur im Netz der Person wirkt.
- Antworten und Zitate gehen weiter über genau ein Konto; das Weitergeben (A14) bleibt.
- Für jedes Konto gelten seine eigenen Vorgaben (A33); eine Wahl im Entwurf gilt für alle Konten, die sie kennen.
- Wenn das Senden bei einem Konto scheitert, dann sind die anderen trotzdem gesendet. Das Fenster bleibt offen, zeigt je Konto „gesendet“, „nicht gesendet“ oder „unklar“ und sendet auf Wunsch nur an die übrigen.
- Die Beiträge bleiben danach getrennt: Antworten, Favoriten und Löschen gelten je Beitrag.

### A36 Weitere Dienste
Dienste mit der Schnittstelle von Mastodon lassen sich wie ein Mastodon-Konto hinzufügen (D-060).
- Wenn der Server GoToSocial, Friendica, Akkoma, Hollo oder Sharkey ist, dann steht dieser Name am Konto. Andere heißen „Mastodon-kompatibel“.
- Wenn ein Server etwas nicht anbietet (Friendica etwa das Abstimmen), dann bietet die App es dort nicht an.
- Wenn ein Server seine Zeichengrenze in einem älteren Feld nennt (Akkoma), dann gilt diese.
- Wenn ältere Fassungen der App dieselben Konten abgleichen, dann bleiben sie dort lesbar und heißen „Mastodon“.
- Das Handbuch sagt, welche Dienste mit einem echten Konto geprüft sind und welche nicht.

## Abnahmekriterien
Fertig ist die erste Version, wenn:
1. je ein Konto aller vier Dienste angemeldet ist und in der gemeinsamen Timeline erscheint (A1, A2)
2. Timeline und Unterhaltung nach einem Neustart an der gemerkten Stelle lesbar sind, auch ohne Netz (A4, A7)
3. Antworten, Teilen und Favorisieren bei allen vier Diensten gelingen, soweit der Dienst es anbietet (A5)
4. Mitteilungen aller Konten in einer Liste stehen (A6)
5. ein ausgefallenes Konto die anderen nicht behindert (A2)
6. die Oberfläche vollständig auf Englisch und Deutsch vorliegt
7. Profile, Folgen und Posten mit Text und Bild bei allen vier Diensten gelingen (A10, A11, A13)
8. Server-, World-Timeline und Feeds erscheinen, soweit der Dienst sie anbietet (A12)
9. A19 auf einem iPhone und einem iPad gilt und A20 zwischen Mac und iPhone gelingt
10. Bilder, Webseiten und Hashtags sich in der App öffnen (A22, A23) und ein Kurzbefehl einen Beitrag abruft und einen veröffentlicht (A24)
11. die Suche Beiträge, Personen und Hashtags findet, soweit der Dienst es anbietet (A25)
12. Leif einen Tag lang ohne die einzelnen Apps lesen und reagieren konnte

## Offene Fragen
Keine.

## Änderungen
- 13.2.1 Friendica: nur selbst angelegte, gefüllte Listen (A12) (2027-01-01)
- 13.2 Listen als eigene, einklappbare Gruppe in der Seitenleiste (A2, A12) (2027-01-01)
- 13.1 Listen: bei Bluesky auch nicht angeheftete, Änderungen ohne Neustart, ausgeblendete Mitglieder erklärt (A12); Listen in Ordnern (A31, D-061) (2027-01-01)
- 13.0.1 Kurzbefehle bieten nur lesbare Bildformate an (A24) (2027-01-01)
- 13.0 Ein Beitrag an mehrere Konten (A35, D-059), Mastodon-kompatible Dienste (A36, D-060), eigene Listen (A12), weitere Felder in Kurzbefehlen (A24); ein Nicht-Ziel entfällt (2027-01-01)
- 12.0 Vorgaben der Konten gelten auch in der App (A33, D-057), Wortfilter (A34, D-058), Antwortrechte und Sprache je Beitrag (A13), „Inhaltswarnung“ statt „heikel“; zwei Nicht-Ziele entfallen (2027-01-01)
- 11.13 Alle Rechte vorbehalten, Quellcode zum Lesen veröffentlicht (A18, D-056) (2026-12-31)
- 11.11.2 Englische Texte in amerikanischer Schreibweise (2026-12-30)
- 11.11.1 „Timeline“ statt „Strom“, nur das Wort (2026-12-30)
- 11.11 Öffentlicher Test über einen TestFlight-Link (D-053) (2026-12-29)
- 11.9 Der gewählte Eintrag der Seitenleiste zeigt immer die Akzentfarbe (A28) (2026-12-29)
- 11.8 Beim Start ist nichts umrahmt, das erste Tab markiert den obersten sichtbaren Beitrag (A28); Wegtippen stoppt das Vorlesen (A32) (2026-12-29)
- 11.7 Tastatur am iPad wie am Mac, auch nach dem Antippen; die Tasten beginnen bei „Startseite“ (A28) (2026-12-29)
- 11.6 Vorlesen mit wählbarer Stimme je Sprache (A32, D-049) (2026-12-29)
- 11.5 Ganz mit der Tastatur bedienbar: Leertaste, Eingabe, Tab, Escape und Menü „Beitrag“ (A28, D-048) (2026-12-29)
- 11.4 Auch die Ordner in der Seitenleiste einklappbar (A2, A31) (2026-12-29)
- 11.3 Cmd-0 öffnet am Mac das geschlossene Hauptfenster (A15) (2026-12-28)
- 11.2 Ordner nehmen fremde Server auf statt der eigenen (A31, D-046); Kontenliste in der Seitenleiste einklappbar (A2) (2026-12-27)
- 11.1 Ordner aus Hashtags und Server-Timelines (A31, D-045); „FeedHafen öffnen“ im Fenster des Teilen-Menüs (A30, D-044) (2026-12-27)
- 11.0 Weitere Aktionen für Kurzbefehle: suchen, antworten, Personen und Hashtags, folgen, Glocke, öffnen (A24, D-043); Suchen war bisher Nicht-Ziel (2026-12-27)
- 10.2 FeedHafen als Ziel im Teilen-Menü (A30, D-042) (2026-12-27)
- 10.1.1 Text im geöffneten Beitrag auch auf iPhone und iPad markieren (A16) (2026-12-27)
- 10.1 Neue Beiträge bestimmter Personen melden (A29, D-041) (2026-12-27)
- 10.0 Stummschalten und Blockieren (A27, D-040), bisher Nicht-Ziel; Bedienung mit der Tastatur (A28, D-039); Sprechblase und Hinweis „Antwort“ (A3) (2026-12-26)
- 9.6.1 Knopf zur Seite für App-Passwörter (A1), App-Passwort bleibt (D-038) (2026-12-26)
- 9.6 Beiträge übersetzen (A26, D-037), Knöpfe in der Anmeldung auf iPhone und iPad (A19) (2026-12-26)
- 9.5 Zum Anfang der neuen Beiträge springen, Trennlinie, zwei Zahlen (A7, D-036) (2026-12-25)
- 9.4 Zitierte Beiträge öffnen, ihrem Verfasser folgen, Link-Vorschau im Zitat (A3, A4) (2026-12-25)
- 9.3 Handbuch mit Bildern (A21) (2026-12-25)
- 9.2 Abholen alle zwei Minuten bei offener App (A7), gesendete Beiträge gleich im Strom (A13), D-035 (2026-12-25)
- 9.1 Lesestelle zieht laufend nach (A20, D-034) (2026-12-24)
- 9.0 Externe Tester über TestFlight (D-033), bisher Nicht-Ziel (2026-12-24)
- 8.0 Verteilung über TestFlight (D-032), bisher Nicht-Ziel (2026-12-24)
- 7.0 Suche (A25, D-031), bisher Nicht-Ziel; Befehlszeile als Nicht-Ziel (2026-12-23)
- 6.4 Link-Vorschau für Server, die keine erstellen (A3, D-030) (2026-12-23)
- 6.3 Private Erwähnungen gekennzeichnet, Leser privater Antworten genannt (A3, A5) (2026-12-23)
- 6.2.1 „Neuer Beitrag“ in der mittleren Spalte (A7) (2026-12-23)
- 6.2 Link und Vorschau nicht mehr doppelt, Vorschau auch bei Mastodon (A3, A13, D-028), ruhige Leiste (A7) (2026-12-23)
- 6.1 Abholen bei der Rückkehr zur App (A7, D-027), Knopf für das Teilen-Menü (A16) (2026-12-23)
- 6.0 Kurzbefehle (A24, D-026), bisher Nicht-Ziel (2026-12-23)
- 5.2 Bilder und Webseiten in der App (A22, D-025), Hashtags (A23), Teilen-Menü (A16), heikle Medien (A3, A15), Zähler über der Liste (A7), kurze Kontoangabe (A3) (2026-12-23)
- 5.1.3 Name und App-Kennung: FeedHafen, vorher PostStream (D-023) (2026-12-23)
- 5.1.2 Fälle zum Abgleich ergänzt (A20) (2026-12-23)
- 5.1.1 Auch App-Kennung und interne Namen heißen PostStream (D-022) (2026-12-23)
- 5.1 Hilfe in der App (A21) (2026-12-23)
- 5.0 iPhone und iPad (A19), Abgleich über iCloud (A20), D-019 bis D-021 (2026-12-23)
- 4.6 Infofenster (A18) (2026-12-23)
- 4.5.1 Name der App: PostStream, vorher mysocial (D-018) (2026-12-23)
- 4.5 App-Icon (A17, D-017) (2026-12-23)
- 4.4 Kontextmenüs (A16), gewählter Beitrag rechts ohne Hintergrundfarbe (A4) (2026-12-23)
- 4.3 Einstellungen mit Schriftgröße und Konten (A15), Profile aus Mitteilungen (A6); Themes später (2026-12-23)
- 4.2 Gemeinsame Mitteilungen ausgearbeitet (A6) (2026-12-23)
- 4.1 Weitergeben zwischen allen eigenen Konten (A14, D-015) (2026-12-23)
- 4.0 Zitieren, Abstimmen, eigene Beiträge löschen (A3, A5, D-013), Weitergeben in das andere Netz (A14, D-014) (2026-12-23)
- 3.0 Umfragen senden (D-011), Link-Vorschau (D-012), Vorschläge beim Tippen einer Erwähnung (A13) (2026-12-23)
