# NaviTunes

Nativer macOS-Client für [Navidrome](https://www.navidrome.org) im Stil von iTunes 9/10, gebaut mit aktuellen macOS-APIs (macOS 27, SwiftUI, Swift 6).

## Entscheidungen

- **Look:** Hybrid. Toolbar, Seitenleiste und Controls im Systemlook; iTunes-Elemente (LCD-Anzeige, Albumraster, Statusleiste, „Now Playing“-Cover) selbst gezeichnet.
- **Audio:** eigene Engine auf AVAudioEngine (lückenlos, Überblenden, Equalizer, ReplayGain).
- **Verteilung:** nur privat, lokaler Build ohne Sandbox und Notarisierung.
- **Nach Version 1:** Cover Flow, Mixes und iTunes DJ, Offline-Downloads, Smart-Listen, Internetradio, Liedtexte.

## Aufbau

| Ort | Inhalt |
|---|---|
| `App/` | SwiftUI-App: `Model` (Konto, Sitzung, Abgleich, Mediathek im Speicher, Wiedergabe), `Main` (Fenster, Seitenleiste, Toolbar, LCD mit Spulbalken, Warteschlange, Equalizer), `Library` (Titelliste, Spaltenbrowser, Albumraster, Cover Flow), `Server`, `Settings` |
| `Packages/NavidromeKit` | Subsonic-/OpenSubsonic-Client: Anmeldung, Endpunkte, Modelle, Fehler, Passwort-Ablage im Schlüsselbund |
| `Packages/LibraryStore` | Lokaler Spiegel der Mediathek in SwiftData, Abgleich mit dem Server, Cover-Cache, Zeilen für die Ansichten samt Sortierung, Suche und Filter, Bewertungen und Favoriten |
| `Packages/AudioEngine` | Wiedergabe: Laden während des Abspielens, Dekodieren über Core Audio, Mischpult für lückenlose Übergänge und Überblenden, Player auf AVAudioEngine mit Equalizer, Lautstärkeanpassung, Warteschlange mit Zufall und Wiederholen |
| `DevServer/` | Lokaler Navidrome-Testserver mit generierter Testmusik |
| `project.yml` | Quelle für das Xcode-Projekt (XcodeGen) |

## Entwickeln

Voraussetzungen: Xcode 27, `brew install xcodegen navidrome ffmpeg`.

```bash
xcodegen generate            # erzeugt NaviTunes.xcodeproj
DevServer/run.sh             # Testserver auf http://127.0.0.1:45330 (erzeugt Musik und Zugangsdaten)
```

Tests ohne Netzwerk (gegen aufgezeichnete Antworten bzw. einen simulierten Server):

```bash
swift test --package-path Packages/NavidromeKit
swift test --package-path Packages/LibraryStore
swift test --package-path Packages/AudioEngine
```

Zusätzlich gegen den laufenden Testserver:

```bash
set -a; source DevServer/dev.env; set +a; swift test --package-path Packages/NavidromeKit
set -a; source DevServer/dev.env; set +a; swift test --package-path Packages/LibraryStore
set -a; source DevServer/dev.env; set +a; swift test --package-path Packages/AudioEngine
```

Die Player-Tests spielen stumm über das echte Ausgabegerät und laufen deshalb nur auf Wunsch (etwa eine Minute):

```bash
NAVITUNES_AUDIO_DEVICE_TESTS=1 swift test --package-path Packages/AudioEngine --filter PlayerTests
```

Tempo-Messung mit 50.000 erzeugten Titeln (dauert etwa eine Minute):

```bash
NAVITUNES_PERF=1 swift test --package-path Packages/LibraryStore --filter PerformanceTests
```

App gegen den Testserver starten, ohne das eigene Konto zu berühren (eigenes Profil für Einstellungen und Schlüsselbund, Anmeldefelder vorbelegt):

```bash
set -a; source DevServer/dev.env; set +a; open -g -n --env NAVITUNES_PROFILE=dev --env NAVIDROME_TEST_URL="$NAVIDROME_TEST_URL" --env NAVIDROME_TEST_USER="$NAVIDROME_TEST_USER" --env NAVIDROME_TEST_PASSWORD="$NAVIDROME_TEST_PASSWORD" build/Build/Products/Debug/NaviTunes.app
```

Weitere Schalter für denselben Aufruf (nur Debug-Build):

- `--env NAVITUNES_DEMO_TRACKS=50000` zeigt statt der echten Mediathek so viele erzeugte Titel. Damit lässt sich die Oberfläche mit einer großen Mediathek prüfen.
- `--env NAVITUNES_HITCH_LOG=1` schreibt ins Protokoll, wenn die Oberfläche 100 ms oder länger nicht reagiert (Kategorie „Hänger“; im Vorführmodus immer an). Lesen mit `/usr/bin/log show --last 5m --info --predicate 'subsystem == "local.navitunes.NaviTunes"'`.
- `--env NAVITUNES_AUDIO_LOG=1` schreibt jede Sekunde Zustand, Stelle, Pegel (auch den leisesten seit der letzten Zeile) und Ladestand der Wiedergabe ins Protokoll (Kategorie „Wiedergabe“), dazu jeden vorgeladenen Titel, jeden Übergang und jede Meldung ans System. Damit lässt sich die Wiedergabe auch stumm prüfen: vorher `defaults write local.navitunes.NaviTunes.dev volume -float 0`.
- `--env NAVITUNES_ASSUME_PLAYABLE=wv` lässt die App Dateien mit dieser Endung direkt versuchen, obwohl macOS sie nicht lesen kann. So lässt sich der Rückfall auf die Umwandlung durch den Server prüfen.

Fixtures neu aufzeichnen (z. B. nach einem Navidrome-Update): `DevServer/record-fixtures.py`

## Stand

- [x] Phase 0: Projekt-Setup, Testserver
- [x] Phase 1: NavidromeKit
- [x] Phase 2: Mediathek-Sync
- [x] Phase 3: App-Gerüst
- [x] Phase 4: Mediathek-Ansichten
- [x] Phase 5: Wiedergabe Basis
- [x] Phase 6: Lückenlos, Überblenden, Equalizer, ReplayGain
- [x] Phase 7: Wiedergabelisten (offen: Prüfung von „Neue Liste aus Auswahl“, Löschen mit Rückfrage, Serverwechsel)
- [x] Phase 8: Titelansicht (Albumliste mit Covern, Feinschliff der Zeilen), Kopfleiste in Liquid Glass, Seitenleiste
  - Darstellungsoptionen (⌘J): Zeilenhöhe, Schrift, Streifen, Trennlinien, Spalten; Regler für die Covergröße in der Statusleiste
- [x] Phase 9: App-Icon aus Icon Composer (`App/AppIcon.icon`: ein Stapel aus drei Glaskarten mit weißer Note auf Blau, vier Glasgruppen; Vorschau in `docs/`), Akzentfarbe Blau
- [x] Phase 10: Mini-Player, Tastenkürzel, Fensterzustand
  - Mini-Player als eigenes Fenster (`App/Main/MiniPlayer.swift`): Cover, Titel, Spulbalken, Steuerung, Lautstärke; auf Wunsch immer im Vordergrund; ⇧⌘M wechselt zwischen beiden Fenstern, ⌃⌘M blendet ihn ein und aus
  - Menü „Steuerung“ mit den Kürzeln von iTunes, „Mediathek“ mit ⌘1 bis ⌘4, Dock-Menü mit Titel und Steuerung
  - Die App läuft weiter, wenn das Hauptfenster zu ist (⌘0 holt es zurück), und merkt sich je Profil die letzte Ansicht und ob der Mini-Player offen war
- [x] Phase 11: Cover Flow
  - Vierte Ansicht von „Musik“ (⌥⌘6): Alben als gekippte Cover mit Spiegelung auf dunkler Bühne, darunter die Titel des mittleren Albums; die Höhe der Bühne lässt sich an der Trennlinie ziehen
  - Blättern mit Wischen oder Mausrad, Ziehen, ← und →, dem Regler oder einem Klick auf ein Cover; Doppelklick oder Eingabetaste spielt das Album
  - Die Bühne startet beim laufenden Album, sonst beim zuletzt gezeigten; „Album anzeigen“ und ⌘L fahren in dieser Ansicht zum Album
  - Ansichtsumschalter in der Kopfleiste als eine Gruppe mit gleitender Markierung; das Albumraster füllt die Breite in ganzen Spalten und folgt dem Größenregler weich
- [ ] Phase 12: Sparkle-Updates, öffentliches Repository, Release-CI (vorerst ohne Notarisierung)
  - [x] Sparkle eingebaut (`App/Updates/AppUpdater.swift`): „Nach Updates suchen …“ im App-Menü, Abschnitt „Updates“ in den Einstellungen
  - [x] `.github/workflows/ci.yml` (Tests und Build) und `release.yml` (Release bei einem Tag wie `v1.2.0`); lokal durchgespielt bis zum unterschriebenen Appcast
  - [x] Öffentliches Repository, MIT-Lizenz, Schlüsselpaar für Updates (privater Schlüssel im Schlüsselbund unter dem Konto „NaviTunes“ und als Secret im Repository)
  - [ ] Erstes Release (Tag `v1.0.0` pushen)

## Updates und Releases

NaviTunes aktualisiert sich über [Sparkle](https://sparkle-project.org). Der Updater ist nur in Builds aktiv, die eine Feed-Adresse und den öffentlichen Schlüssel mitbringen; ein lokaler Build sucht nie nach Updates.

Ein Release entsteht, sobald ein Tag wie `v1.2.0` gepusht wird. Die CI baut die App, packt sie als DMG (zum Laden) und ZIP (für Sparkle), unterschreibt das ZIP und hängt beides samt `appcast.xml` an ein GitHub-Release. Die App liest den Feed immer vom neuesten Release.

Einmal einzurichten:

1. Schlüsselpaar erzeugen: `generate_keys --account NaviTunes` aus dem Sparkle-Paket legt den privaten Schlüssel im Schlüsselbund ab und zeigt den öffentlichen.
2. Im Repository unter „Secrets and variables → Actions“ das Secret `SPARKLE_PRIVATE_KEY` (aus `generate_keys --account NaviTunes -x datei`) und die Variable `SPARKLE_PUBLIC_KEY` anlegen.

Die Releases sind vorerst ad hoc signiert und nicht notarisiert: Beim ersten Start muss man die App in den Systemeinstellungen unter „Datenschutz & Sicherheit“ freigeben. Sobald die Secrets für Developer ID und Notarisierung gesetzt sind (Namen stehen oben in `release.yml`), signiert und notarisiert derselbe Workflow.

## Lokale Mediathek

Die App spiegelt die Metadaten des Servers in eine SwiftData-Datenbank und liest nur daraus.

- Ablage je Server und Benutzer: `~/Library/Application Support/NaviTunes/Libraries/<Kennung>/v<Schema>/`, Cover unter `~/Library/Caches/NaviTunes/<Kennung>/Covers/`. Der Spiegel ist ein Cache: Bei geändertem Schema (`LibraryLocation.schemaVersion`) oder beschädigter Datei wird er verworfen und neu geladen.
- Abgleich: Die Mediathek wird nur neu geladen, wenn der Server seit dem letzten Mal gescannt hat (`getScanStatus.lastScan`). Wiedergabelisten und Favoriten werden jedes Mal abgeglichen. Gelöscht wird erst, nachdem alles vollständig geladen ist.
- Die Modelle sind flach (keine Beziehungen); Titel tragen Album- und Interpretennamen samt Sortierschlüsseln selbst.

Messwerte mit 50.000 Titeln und 5.000 Alben (Debug-Build, ohne Netzwerk, M-Mac):

| Vorgang | Zeit |
|---|---|
| Erster Abgleich | 17 s |
| Abgleich ohne Scan | 0,07 s |
| Abgleich nach Scan ohne Änderungen | 8 s |
| Erste 100 Titel sortiert, Suche, Titel eines Albums oder Genres | 1 bis 27 ms |
| Alle 5.000 Alben sortiert laden | 70 ms |
| Alle 50.000 Titel auf einmal laden | 1,4 s und rund 400 MB |

## Mediathek-Ansichten

- **Daten:** Die Ansichten arbeiten nicht mit SwiftData-Objekten. Nach dem Öffnen und nach jedem Abgleich mit Änderungen liest `LibraryReader` die ganze Mediathek einmal im Hintergrund in einfache Werte (`TrackRow`, `AlbumRow`), in mehreren Bereichen gleichzeitig. `LibraryContent` hält sie; sortiert, gesucht und gefiltert wird im Speicher (`TrackSort`, `TrackFilter`, `ColumnBrowser`), ebenfalls im Hintergrund.
- **Titelliste:** `TrackTable` ist eine `NSTableView` in einer SwiftUI-Hülle. Die SwiftUI-`Table` war mit 50.000 Zeilen nicht brauchbar: Beim Umsortieren und Suchen stand die Oberfläche 0,5 bis 2,4 s. Spaltenbreite, -reihenfolge und -sichtbarkeit merkt sich die Tabelle selbst; Spalten ein- und ausblenden per Rechtsklick auf den Tabellenkopf.
- **Sortierung** wie in iTunes: Die gewählte Spalte entscheidet, bei Gleichstand bleiben Alben in Titelreihenfolge zusammen. „Absteigend“ dreht nur die gewählte Spalte um.
- **Bewertung und Favorit** gehen zuerst an den Server, dann in den Spiegel; die Liste zeigt sie sofort. Schlägt das Speichern fehl, wird der alte Stand wiederhergestellt und ein Hinweis gezeigt.
- **Menüs:** „Titel“ (Wiedergeben, Einreihen, Bewertung, Favorit, Album oder Interpret anzeigen) und „Darstellung“ (Titelliste ⌥⌘3, Albumraster ⌥⌘5, Cover Flow ⌥⌘6, Spaltenbrowser ⌘B, Sortierung) bieten dasselbe wie Kontextmenü und Tabellenkopf.

Messwerte mit 50.000 Titeln und 5.000 Alben (Debug-Build):

| Vorgang | Zeit |
|---|---|
| Alle Titel aus dem Spiegel als Zeilen lesen | 1,1 s |
| Alle Alben als Zeilen lesen | 0,13 s |
| Umsortieren (im Hintergrund) | 0,03 bis 0,26 s |
| Suche mit zwei Wörtern | 0,07 bis 0,12 s |
| Auswahl im Spaltenbrowser | 0,01 bis 0,03 s |
| Oberfläche blockiert beim Sortieren, Suchen, Filtern, im Albumraster | nicht messbar (unter 0,1 s) |
| Oberfläche blockiert beim Anmelden und beim Wechsel zurück zur Titelliste | 0,15 bis 0,25 s |

## Wiedergabe

- **Laden:** `ProgressiveDownload` lädt den Titel von vorn in eine Zwischendatei, die Wiedergabe beginnt, sobald der Anfang da ist. Spult man hinter das Geladene, holt eine zweite Anfrage (`Range`) den Rest ab dieser Stelle. Die Zwischendatei verschwindet mit dem Titel.
- **Dekodieren:** `AudioDecoder` liest über Core Audio alles, was macOS kann (auf macOS 27 unter anderem MP3, AAC, ALAC, FLAC, WAV, AIFF, Ogg mit Opus oder Vorbis). Formate, die macOS nicht liest (zum Beispiel WavPack), wandelt der Server in MP3 mit 320 kbit/s um. Das entscheidet zuerst die Dateiendung; scheitert das Öffnen trotzdem, folgt ein zweiter Versuch mit Umwandlung.
- **Deck:** Zu jedem geladenen Titel gehört ein `Deck`: Download, Decoder und ein Thread, der bis zu 15 s voraus dekodiert. So ist das Ende eines Titels bekannt, bevor es zu hören ist.
- **Mischpult:** `Mixdown` macht aus dem laufenden und dem angekündigten Titel einen durchgehenden Audiostrom in der Abtastrate des Ausgabegeräts. Es ist reine Rechnung ohne Audiogerät und deshalb Wert für Wert testbar.
  - *Lückenlos:* Hat der nächste Titel dasselbe Format, läuft er im selben Strang weiter, auch durch die Umrechnung der Abtastrate hindurch. Zwei Teile einer Aufnahme ergeben damit genau die ungeteilte Aufnahme. Bei anderem Format folgt er ebenfalls ohne Pause, nur mit eigener Umrechnung.
  - *Überblenden:* Der alte Titel blendet mit gleicher Leistung aus, während der neue einblendet (1 bis 12 s). Die Blende beginnt, wenn vom alten Titel genau ihre Länge übrig ist; ist ein Titel kürzer, wird sie kürzer. Aufeinanderfolgende Titel eines Albums werden nie überblendet.
  - *Lautstärkeanpassung:* Je Titel ein Faktor aus den ReplayGain-Angaben (`VolumeAdjustment`): Titel- oder Albumwert, ersatzweise der andere, nie über den Spitzenpegel hinaus.
- **Player:** `AudioPlayer` ist ein Actor mit einer `AVAudioEngine`: Player-Knoten → Equalizer (`AVAudioUnitEQ`, zehn Bänder und Vorverstärker, die Voreinstellungen von iTunes) → Lautstärke. Ein Thread holt den Strom in Häppchen von 0,25 s vom Mischpult und hält rund 1,5 s beim Knoten vor. Die Stelle im Titel kommt aus der Abtastzeit des Knotens und einer Liste, ab welchem Frame welcher Titel läuft. Wechselt das Ausgabegerät, wird an derselben Stelle mit dessen Abtastrate neu aufgesetzt.
- **App:** `Playback` hält Warteschlange und Zustand für die Oberfläche und schickt Befehle der Reihe nach an den Player. 30 s vor dem Ende (zuzüglich der Blende) nennt sie ihm den nächsten Titel und hält das aktuell, wenn sich Warteschlange, Zufall, Wiederholen oder Einstellungen ändern. „Weiter“ zu einem schon vorgeladenen Titel beginnt ohne Ladezeit. Lautstärke, Zufall, Wiederholen, Überblenden, Lautstärkeanpassung und Equalizer bleiben über Neustarts erhalten.
- **Einstellen:** Überblenden und „Lautstärke anpassen“ (Aus, je Titel, je Album) stehen in den Einstellungen unter „Wiedergabe“, der Equalizer hat ein eigenes Fenster („Fenster > Equalizer“, ⌥⌘E).
- **Warteschlange:** Doppelklick spielt ab der Stelle weiter durch die gerade sichtbare Liste (mit Sortierung, Suche und Filter). „Als Nächstes spielen“ und „Zur Warteschlange hinzufügen“ reihen ein, ohne die laufende Liste zu ersetzen. Am Ende der Warteschlange stoppt die Wiedergabe.
- **Melden an Navidrome:** Beim Start als „läuft gerade“, nach der Hälfte des Titels (spätestens nach vier Minuten) als gespielt. Danach zählt die Spalte „Wiedergaben“ sofort mit.
- **System:** Medientasten, Kontrollzentrum und Kopfhörertasten laufen über `MPRemoteCommandCenter` und `MPNowPlayingInfoCenter` (`NowPlayingCenter`).
- **Fehler:** Lässt sich ein Titel nicht abspielen, erscheint der Grund im LCD und es geht mit dem nächsten weiter. Nach drei Fehlschlägen in Folge (etwa ohne Verbindung) stoppt die Wiedergabe.
- **Tasten:** Leertaste Wiedergabe/Pause, Eingabetaste spielt die Auswahl, ⌘. stoppt, ⌘→ und ⌘← wechseln den Titel, ⌥⌘→ und ⌥⌘← spulen zehn Sekunden, ⌘↑ und ⌘↓ regeln die Lautstärke, ⌘L zeigt den laufenden Titel, ⌘F springt ins Suchfeld. In Textfeldern behalten Leertaste und ⌘ mit Pfeil ihre übliche Bedeutung, dafür sorgt `SpaceKeyGuard`.
- **Fenster:** Schließt man das Hauptfenster, spielt die Musik weiter. Wird die App im Mini-Player-Modus hart beendet, merkt sich macOS das Hauptfenster als geschlossen und würde ohne Fenster starten; `AppDelegate` öffnet es dann selbst.

Bekannte Grenzen:

- Ogg-Dateien und vom Server umgewandelte Titel starten erst, wenn sie ganz geladen sind: Core Audio durchsucht Ogg beim Öffnen komplett, und umgewandelte Datenströme haben keine bekannte Länge.
- MP3- und AAC-Dateien schließen nur dann lückenlos an, wenn sie ihre Füllstücke am Anfang und Ende angeben (wie es LAME und die üblichen AAC-Encoder tun). Vom Server umgewandelte Titel tun das nicht.
- Überblendet wird nur am Ende eines Titels, nicht beim Weiterschalten von Hand.
- Die Lautstärkeanpassung begrenzt nach dem Spitzenpegel aus den Dateiangaben; einen Limiter gibt es nicht. Der Equalizer kann bei starker Anhebung übersteuern, dann hilft der Vorverstärker.
- Ist der Server beim Melden nicht erreichbar, geht diese eine Meldung verloren.
- In Wiedergabelisten zeigt noch kein Lautsprecher den laufenden Titel (Phase 7).

## Konto und Schlüsselbund

- Adresse und Benutzer stehen in den Einstellungen der App, das Passwort im Anmelde-Schlüsselbund (Eintrag „NaviTunes (<Server>)“).
- Die App ist nur lokal signiert. Nach jedem neuen Build hält macOS sie für ein anderes Programm und fragt beim ersten Lesen des Passworts nach. Abhilfe wäre, mit einem festen Entwicklerzertifikat zu signieren (`CODE_SIGN_IDENTITY` in `project.yml`).
- Ist der Server beim Start nicht erreichbar, zeigt die App den zuletzt geladenen Stand. Lehnt der Server das Passwort ab, lässt es sich unter „Server“ in der Seitenleiste neu eingeben.
