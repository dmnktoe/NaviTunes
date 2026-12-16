import AudioEngine
import Foundation
import LibraryStore
import NavidromeKit
import Observation
import OSLog

/// Die Wiedergabe, wie die App sie sieht: was läuft, an welcher Stelle, was als Nächstes kommt.
///
/// Verbindet die Warteschlange (`PlayQueue`) mit dem Player (`AudioPlayer`): Sie entscheidet, welcher
/// Titel geladen wird, und der Player spielt ihn. Kurz vor dem Ende eines Titels nennt sie dem Player den
/// nächsten, damit er lückenlos anschließt oder überblendet. Außerdem meldet sie Wiedergaben an Navidrome.
@Observable
final class Playback {
    enum Status: Equatable {
        case stopped
        /// Soll spielen, aber es ist noch kein Ton da (Titel lädt, Spulen, langsames Netz).
        case loading
        case playing
        case paused
    }

    /// Navidrome hat einen eigenen Typ gleichen Namens (die auf dem Server gesicherte Warteschlange).
    typealias Queue = AudioEngine.PlayQueue

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Wiedergabe")

    private(set) var status: Status = .stopped
    /// Der geladene Titel, sonst `nil`.
    private(set) var track: TrackRow?
    /// Sekunden seit Titelanfang.
    private(set) var position: TimeInterval = 0
    /// Anteil des Titels, der schon geladen ist; `nil`, wenn unbekannt.
    private(set) var downloaded: Double?
    private(set) var queue = Queue()
    /// Kurze Meldung für das LCD, wenn ein Titel sich nicht abspielen ließ. Verschwindet von selbst.
    private(set) var notice: String?
    /// Stellung des Lautstärkereglers, 0 bis 1.
    private(set) var volume: Double
    private(set) var equalizer: Equalizer

    /// Was „Wiedergabe“ startet, solange nichts läuft: die Titel der sichtbaren Liste und, wenn einer
    /// ausgewählt ist, dessen Platz darin.
    @ObservationIgnored var startList: (() -> (trackIDs: [String], start: Int?))?

    /// Der Knopf zeigt „Pause“: Es läuft etwas oder soll gleich laufen.
    var isPlaying: Bool { status == .playing || status == .loading }
    var duration: TimeInterval { Double(track?.duration ?? 0) }
    var isShuffled: Bool { queue.isShuffled }
    var repeatMode: Queue.RepeatMode { queue.repeatMode }

    private let client: SubsonicClient
    private let library: Library
    private let content: LibraryContent
    private let defaults: UserDefaults
    private let player = AudioPlayer()
    private let commands: AsyncStream<@Sendable (AudioPlayer) async -> Void>.Continuation
    @ObservationIgnored private var nowPlaying: NowPlayingCenter?
    @ObservationIgnored private var publishedPosition: TimeInterval = 0
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    /// Kennung des geladenen Titels gegenüber dem Player; Meldungen zu älteren zählen nicht mehr.
    @ObservationIgnored private var token = 0
    @ObservationIgnored private var lastToken = 0

    /// Ein Titel, den der Player schon als nächsten kennt und lädt.
    private struct Preloaded {
        var token: Int
        var entry: Queue.Entry
        var row: TrackRow
        var isTranscoded: Bool
        var transition: AudioPlayer.Transition
    }

    /// So viele Sekunden vor dem Ende (zuzüglich der Blende) erfährt der Player den nächsten Titel.
    private static let preloadLead: TimeInterval = 30
    @ObservationIgnored private var preloaded: Preloaded?
    /// Alles, was dem Player seit dem letzten Laden angekündigt wurde, nach Kennung.
    @ObservationIgnored private var announced: [Int: Preloaded] = [:]
    /// Platz, dessen Vorladen scheiterte. Der Fehler zeigt sich, wenn der Titel an der Reihe ist.
    @ObservationIgnored private var unpreloadable: Queue.Entry?
    @ObservationIgnored private var quietestPeak: Float = 1
    @ObservationIgnored private var lastPeakAt = ContinuousClock.now
    /// Zählt bei jedem Befehl an den Player hoch. Ein Stand, der davor abgefragt wurde, ist überholt.
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var isTranscoded = false
    @ObservationIgnored private var consecutiveFailures = 0
    /// Nach mehreren Fehlern hintereinander angehalten: Der Player hat nichts geladen, „Wiedergabe“ lädt neu.
    @ObservationIgnored private var needsReload = false
    /// Gehörte Titel, die der Server noch nicht kennt.
    private let scrobbles: ScrobbleBacklog
    @ObservationIgnored private var noticeSerial = 0

    // Melden an Navidrome
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var listened: Duration = .zero
    @ObservationIgnored private var lastTick: ContinuousClock.Instant?
    @ObservationIgnored private var didSubmit = false
    @ObservationIgnored private var lastLog = ContinuousClock.now

    init(client: SubsonicClient, library: Library, content: LibraryContent, covers: CoverArtCache, defaults: UserDefaults = AppProfile.defaults) {
        self.client = client
        self.library = library
        self.content = content
        self.defaults = defaults
        scrobbles = ScrobbleBacklog(location: library.location)
        // Befehle gehen der Reihe nach an den Player, in der Reihenfolge, in der sie gegeben wurden.
        let (stream, continuation) = AsyncStream<@Sendable (AudioPlayer) async -> Void>.makeStream()
        commands = continuation
        defaults.register(defaults: [
            SettingsKey.volume: SettingsKey.defaultVolume, SettingsKey.crossfadeSeconds: SettingsKey.defaultCrossfadeSeconds,
        ])
        volume = min(max(defaults.double(forKey: SettingsKey.volume), 0), 1)
        equalizer = defaults.data(forKey: SettingsKey.equalizer)
            .flatMap { try? JSONDecoder().decode(Equalizer.self, from: $0) } ?? Equalizer()
        queue.repeatMode = defaults.string(forKey: SettingsKey.repeatMode).flatMap(Queue.RepeatMode.init) ?? .off
        queue.setShuffled(defaults.bool(forKey: SettingsKey.shuffle))

        let player = player
        tasks.append(Task {
            for await command in stream { await command(player) }
        })
        tasks.append(Task { [weak self] in
            for await event in player.events { self?.handle(event) }
        })
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                self.poll()
            }
        })

        let gain = Self.gain(volume)
        let metering = AppProfile.logsAudio
        let equalizer = equalizer
        continuation.yield { player in
            await player.setVolume(gain)
            await player.setEqualizer(equalizer)
            if metering { await player.setMetering(true) }
        }
        nowPlaying = NowPlayingCenter(covers: covers) { [weak self] command in
            self?.handle(command)
        }
    }

    /// Beendet Wiedergabe und Hintergrundarbeit (beim Abmelden).
    func shutdown() {
        stop()
        nowPlaying?.unregister()
        nowPlaying = nil
        commands.finish()
        for task in tasks.dropFirst() { task.cancel() }
        tasks = []
    }

    // MARK: - Steuern

    /// Ersetzt die Warteschlange und spielt los.
    /// - Parameter index: dieser Titel zuerst; `nil` beginnt vorn (bei Zufallswiedergabe mit irgendeinem).
    func play(trackIDs: [String], startAt index: Int? = nil) {
        guard !trackIDs.isEmpty else { return }
        queue.replace(with: trackIDs, startAt: index)
        consecutiveFailures = 0
        start(queue.current, playing: true)
    }

    /// Alle Titel eines Albums in dessen Reihenfolge.
    func albumTrackIDs(_ albumID: String) -> [String] {
        content.tracks
            .filter { $0.albumID == albumID }
            .sorted { ($0.discNumber, $0.trackNumber, $0.sortTitle) < ($1.discNumber, $1.trackNumber, $1.sortTitle) }
            .map(\.id)
    }

    func togglePlayPause() {
        switch status {
        case .playing, .loading:
            pause()
        case .paused:
            resume()
        case .stopped:
            startFromVisibleList()
        }
    }

    func pause() {
        guard track != nil, isPlaying else { return }
        status = .paused
        send { await $0.pause() }
        publish()
    }

    func resume() {
        guard let track, status == .paused else {
            if status == .stopped { startFromVisibleList() }
            return
        }
        status = .loading
        lastTick = nil
        if needsReload {
            // Nach dem Aufgeben hat der Player nichts mehr: an derselben Stelle neu laden.
            needsReload = false
            consecutiveFailures = 0
            token = newToken()
            load(track, at: position, playing: true)
        } else {
            send { await $0.resume() }
        }
        publish()
    }

    /// Nächster Titel. In der Pause bleibt es bei der Pause.
    func next() {
        guard track != nil else { return }
        start(queue.advance(manually: true), playing: status != .paused)
    }

    /// Zum Titelanfang; ganz am Anfang zum vorigen Titel.
    func previous() {
        guard track != nil else { return }
        if position > 3 {
            seek(to: 0)
        } else {
            start(queue.goBack(), playing: status != .paused)
        }
    }

    func seek(to seconds: TimeInterval) {
        guard track != nil else { return }
        let target = min(max(seconds, 0), max(duration, 0))
        position = target
        // Nichts geladen: Die Stelle gilt beim nächsten Start.
        if needsReload {
            publish()
            return
        }
        if status == .playing { status = .loading }
        lastTick = nil
        send { await $0.seek(to: target) }
        publish()
    }

    /// Beendet die Wiedergabe und leert die Warteschlange.
    func stop() {
        queue.removeAll()
        halt()
    }

    func setVolume(_ value: Double) {
        volume = min(max(value, 0), 1)
        defaults.set(volume, forKey: SettingsKey.volume)
        let gain = Self.gain(volume)
        commands.yield { await $0.setVolume(gain) }
    }

    /// Der Regler wirkt quadratisch: So entspricht die Mitte etwa „halb so laut“.
    private static func gain(_ volume: Double) -> Float { Float(volume * volume) }

    func setShuffled(_ shuffled: Bool) {
        queue.setShuffled(shuffled)
        defaults.set(shuffled, forKey: SettingsKey.shuffle)
        planNext()
    }

    func setRepeatMode(_ mode: Queue.RepeatMode) {
        queue.repeatMode = mode
        defaults.set(mode.rawValue, forKey: SettingsKey.repeatMode)
        planNext()
    }

    func setEqualizer(_ value: Equalizer) {
        guard value != equalizer else { return }
        equalizer = value
        defaults.set(try? JSONEncoder().encode(value), forKey: SettingsKey.equalizer)
        commands.yield { await $0.setEqualizer(value) }
    }

    /// Überblenden oder Lautstärkeanpassung wurden in den Einstellungen geändert.
    func playbackSettingsChanged() {
        if let track {
            let (gain, token) = (gain(for: track), token)
            commands.yield { await $0.setGain(gain, token: token) }
        }
        if let preloaded {
            let (gain, token) = (gain(for: preloaded.row), preloaded.token)
            commands.yield { await $0.setGain(gain, token: token) }
        }
        planNext()
    }

    /// Aus → Alle → Titel → Aus, wie der Knopf in iTunes.
    func cycleRepeatMode() {
        switch queue.repeatMode {
        case .off: setRepeatMode(.all)
        case .all: setRepeatMode(.one)
        case .one: setRepeatMode(.off)
        }
    }

    // MARK: - Warteschlange

    /// Spielt die Titel direkt nach dem laufenden. Läuft nichts, beginnen sie sofort.
    func playNext(_ trackIDs: [String]) {
        guard !trackIDs.isEmpty else { return }
        if track == nil {
            play(trackIDs: trackIDs, startAt: 0)
        } else {
            queue.insertNext(trackIDs)
            planNext()
        }
    }

    /// Hängt die Titel ans Ende der Warteschlange. Läuft nichts, beginnen sie sofort.
    func enqueue(_ trackIDs: [String]) {
        guard !trackIDs.isEmpty else { return }
        if track == nil {
            play(trackIDs: trackIDs, startAt: 0)
        } else {
            queue.append(trackIDs)
            planNext()
        }
    }

    func jump(to entryID: Int) {
        guard let entry = queue.jump(to: entryID) else { return }
        start(entry, playing: true)
    }

    func removeFromQueue(_ entryIDs: Set<Int>) {
        queue.remove(entryIDs)
        planNext()
    }

    func clearUpcoming() {
        queue.removeUpcoming()
        planNext()
    }

    // MARK: - Laden

    private func startFromVisibleList() {
        if let list = startList?(), !list.trackIDs.isEmpty {
            play(trackIDs: list.trackIDs, startAt: list.start)
            return
        }
        // Keine Liste zu sehen: die ganze Mediathek, Interpret für Interpret und Album für Album.
        let tracks = content.tracks
        Task {
            let ids = await Self.libraryOrder(tracks)
            if status == .stopped { play(trackIDs: ids) }
        }
    }

    @concurrent
    private nonisolated static func libraryOrder(_ tracks: [TrackRow]) async -> [String] {
        tracks.sorted(using: TrackSort(.albumArtist)).map(\.id)
    }

    private func send(_ command: @escaping @Sendable (AudioPlayer) async -> Void) {
        epoch += 1
        commands.yield(command)
    }

    /// Lädt den Titel an diesem Platz der Warteschlange; `nil` beendet die Wiedergabe.
    private func start(_ entry: Queue.Entry?, playing: Bool) {
        guard let entry else {
            stop()
            return
        }
        guard let row = content.rows(for: [entry.trackID]).first else {
            // Den Titel gibt es in der Mediathek nicht mehr.
            skipAfterFailure(playing: playing)
            return
        }
        if let preloaded, preloaded.entry == entry, preloaded.row.id == row.id {
            // Der Player lädt diesen Titel schon: Mit derselben Kennung macht er damit weiter.
            token = preloaded.token
            isTranscoded = preloaded.isTranscoded
        } else {
            token = newToken()
            isTranscoded = Self.needsTranscoding(row)
        }
        track = row
        needsReload = false
        position = 0
        downloaded = nil
        status = playing ? .loading : .paused
        startedAt = Date()
        listened = .zero
        lastTick = nil
        didSubmit = false
        load(row, at: 0, playing: playing)
        publish()
        if playing { announce(row) }
    }

    private func newToken() -> Int {
        lastToken += 1
        return lastToken
    }

    /// Was macOS nicht selbst liest, wandelt der Server um.
    private static func needsTranscoding(_ row: TrackRow) -> Bool {
        !AudioFormats.isPlayable(fileExtension: row.suffix) && !AppProfile.assumedPlayable.contains(row.suffix.lowercased())
    }

    private func item(for row: TrackRow, transcoded: Bool) -> AudioPlayer.Item {
        let url = transcoded
            ? client.streamURL(songID: row.id, format: .transcoded("mp3"), maxBitRate: 320)
            : client.streamURL(songID: row.id, format: .original)
        return AudioPlayer.Item(
            source: .remote(URLRequest(url: url)), fileExtension: transcoded ? "mp3" : row.suffix, gain: gain(for: row)
        )
    }

    /// Verstärkung des Titels nach der Einstellung „Lautstärke anpassen“.
    private func gain(for row: TrackRow) -> Float {
        let mode = defaults.string(forKey: SettingsKey.volumeAdjustment).flatMap(VolumeAdjustment.Mode.init) ?? .off
        return VolumeAdjustment.factor(
            mode: mode, trackGain: row.trackGain, albumGain: row.albumGain, trackPeak: row.trackPeak, albumPeak: row.albumPeak
        )
    }

    private func load(_ row: TrackRow, at position: TimeInterval, playing: Bool) {
        let item = item(for: row, transcoded: isTranscoded)
        let token = token
        // Mit dem Laden vergisst der Player, was ihm als Nächstes angekündigt war.
        preloaded = nil
        announced = [:]
        unpreloadable = nil
        Self.log.info("Lade „\(row.title, privacy: .public)“ (\(row.suffix, privacy: .public)\(self.isTranscoded ? ", umgewandelt in mp3" : "", privacy: .public))")
        send { await $0.load(item, token: token, at: position, playing: playing) }
    }

    /// Hält den Player an, lässt die Warteschlange aber stehen.
    private func halt() {
        token = newToken()
        preloaded = nil
        announced = [:]
        unpreloadable = nil
        track = nil
        needsReload = false
        position = 0
        downloaded = nil
        status = .stopped
        send { await $0.stop() }
        publish()
    }

    /// Hält nach Fehlern an, ohne etwas zu vergessen: Warteschlange, Titel und Stelle bleiben, und
    /// „Wiedergabe“ versucht es dort noch einmal (etwa wenn die Verbindung wieder da ist).
    private func giveUp() {
        token = newToken()
        preloaded = nil
        announced = [:]
        unpreloadable = nil
        needsReload = true
        downloaded = nil
        status = track == nil ? .stopped : .paused
        lastTick = nil
        send { await $0.stop() }
        publish()
    }

    // MARK: - Meldungen des Players

    private func handle(_ event: AudioPlayer.Event) {
        switch event {
        case .changed:
            poll()

        case .finished(let finished):
            guard finished == token, let track else { return }
            // Ganz gehört: zählt in jedem Fall.
            listened += .seconds(0.5)
            submitIfListened(track)
            consecutiveFailures = 0
            let wasPaused = status == .paused
            start(queue.advance(manually: false), playing: !wasPaused)

        case .advanced(let advanced):
            advance(to: advanced)

        case .failed(let failed, let failure):
            if let next = preloaded, failed == next.token {
                preloaded = nil
                if failure.isUnsupportedFormat, !next.isTranscoded {
                    preload(next.entry, next.row, transition: next.transition, transcoded: true)
                } else {
                    Self.log.error("Vorladen von „\(next.row.title, privacy: .public)“ gescheitert: \(failure.message, privacy: .public)")
                    unpreloadable = next.entry
                }
                return
            }
            guard failed == token, let track else { return }
            if failure.isUnsupportedFormat, !isTranscoded {
                // Die Endung versprach mehr, als macOS kann: dieselbe Stelle noch einmal, vom Server umgewandelt.
                Self.log.info("„\(track.title, privacy: .public)“ lässt sich nicht direkt lesen, zweiter Versuch umgewandelt")
                isTranscoded = true
                load(track, at: position, playing: status != .paused)
                return
            }
            Self.log.error("„\(track.title, privacy: .public)“ nicht abspielbar: \(failure.message, privacy: .public)")
            show(notice: "„\(track.title)“ lässt sich nicht abspielen. \(failure.message)")
            skipAfterFailure(playing: status != .paused)
        }
    }

    // MARK: - Der nächste Titel

    /// Nennt dem Player rechtzeitig vor dem Ende, was als Nächstes kommt, und hält das aktuell, wenn sich
    /// Warteschlange oder Einstellungen ändern.
    private func planNext() {
        guard let track, status != .stopped else { return }
        let fade = defaults.bool(forKey: SettingsKey.crossfade)
            ? min(max(defaults.double(forKey: SettingsKey.crossfadeSeconds), 1), 12) : 0
        let isDue = duration <= 0 || duration - position <= Self.preloadLead + fade
        guard isDue || preloaded != nil else { return }

        // Schauen, ohne weiterzuschalten. Steht dabei die Folge der nächsten Zufallsrunde fest, gilt sie.
        var peek = queue
        let entry = peek.peekNext()
        if peek != queue { queue = peek }
        guard let entry, entry != unpreloadable, let row = content.rows(for: [entry.trackID]).first else {
            if preloaded != nil {
                preloaded = nil
                commands.yield { await $0.setNext(nil, token: 0) }
            }
            return
        }
        // Ein Album, das durchläuft, wird nie überblendet.
        let transition: AudioPlayer.Transition = fade > 0 && !Self.continuesAlbum(track, row) ? .crossfade(fade) : .gapless
        if let preloaded, preloaded.entry == entry, preloaded.row.id == row.id, preloaded.transition == transition { return }
        preload(entry, row, transition: transition, transcoded: Self.needsTranscoding(row))
    }

    private func preload(_ entry: Queue.Entry, _ row: TrackRow, transition: AudioPlayer.Transition, transcoded: Bool) {
        let next = Preloaded(token: newToken(), entry: entry, row: row, isTranscoded: transcoded, transition: transition)
        preloaded = next
        announced[next.token] = next
        let item = item(for: row, transcoded: transcoded)
        let kind = if case .crossfade(let seconds) = transition { "Überblenden \(Int(seconds)) s" } else { "lückenlos" }
        Self.log.info("Als Nächstes „\(row.title, privacy: .public)“ (\(kind, privacy: .public), Verstärkung \(item.gain, format: .fixed(precision: 3))\(transcoded ? ", umgewandelt in mp3" : "", privacy: .public))")
        commands.yield { await $0.setNext(item, token: next.token, transition: transition) }
    }

    /// `next` ist der Titel, der auf dem Album direkt auf `current` folgt.
    private static func continuesAlbum(_ current: TrackRow, _ next: TrackRow) -> Bool {
        guard let album = current.albumID, album == next.albumID else { return false }
        if next.discNumber == current.discNumber { return next.trackNumber == current.trackNumber + 1 }
        return next.discNumber == current.discNumber + 1 && next.trackNumber <= 1
    }

    /// Der Player ist von selbst zum angekündigten Titel übergegangen.
    private func advance(to advanced: Int) {
        guard let next = announced[advanced], let previous = track else { return }
        announced = [:]
        if preloaded?.token == advanced { preloaded = nil }
        // Ganz gehört: zählt in jedem Fall.
        listened += .seconds(0.5)
        submitIfListened(previous)
        consecutiveFailures = 0

        var peek = queue
        if peek.peekNext() == next.entry {
            queue.advance(manually: false)
        } else if queue.jump(to: next.entry.id) == nil {
            // Den Platz gibt es nicht mehr: Es gilt, was die Warteschlange jetzt sagt.
            start(queue.advance(manually: false), playing: status != .paused)
            return
        }
        Self.log.info("Übergang ohne Unterbrechung zu „\(next.row.title, privacy: .public)“ nach \(self.position, format: .fixed(precision: 1)) s")
        token = next.token
        track = next.row
        isTranscoded = next.isTranscoded
        unpreloadable = nil
        position = 0
        downloaded = nil
        startedAt = Date()
        listened = .zero
        lastTick = nil
        didSubmit = false
        epoch += 1
        publish()
        announce(next.row)
        poll()
    }

    /// Nach einem Fehler geht es mit dem nächsten Titel weiter. Scheitern mehrere nacheinander (etwa ohne
    /// Verbindung) oder kommt nichts mehr, hält die Wiedergabe an, statt die ganze Warteschlange
    /// durchzuprobieren. Die Warteschlange bleibt dabei erhalten.
    private func skipAfterFailure(playing: Bool) {
        consecutiveFailures += 1
        if consecutiveFailures >= 3 || !queue.hasNext {
            if consecutiveFailures >= 3 {
                show(notice: "Wiedergabe angehalten: Mehrere Titel ließen sich nacheinander nicht abspielen.")
            }
            giveUp()
        } else {
            start(queue.advance(manually: true), playing: playing)
        }
    }

    private func show(notice text: String) {
        noticeSerial += 1
        let serial = noticeSerial
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(8))
            if noticeSerial == serial { notice = nil }
        }
    }

    /// Fragt den Stand des Players ab. Die Abfrage reiht sich hinter die Befehle ein.
    private func poll() {
        guard status != .stopped else { return }
        let epoch = epoch
        commands.yield { [weak self] player in
            let snapshot = await player.snapshot()
            await self?.apply(snapshot, epoch: epoch)
        }
    }

    private func apply(_ snapshot: AudioPlayer.Snapshot, epoch: Int) {
        // Seit der Abfrage kam ein neuer Befehl: Der Stand ist überholt, die nächste Abfrage folgt gleich.
        guard epoch == self.epoch, snapshot.token == token, let track, status != .stopped else { return }
        let now = ContinuousClock.now
        let previous = status
        switch snapshot.phase {
        case .playing:
            if status != .playing { status = .playing }
            consecutiveFailures = 0
            if let lastTick { listened += min(now - lastTick, .seconds(1)) }
            lastTick = now
        case .loading:
            if status != .loading { status = .loading }
            lastTick = nil
        case .paused:
            if status != .paused { status = .paused }
            lastTick = nil
        case .idle:
            // Zu Ende oder gescheitert; die Meldung dazu folgt.
            lastTick = nil
        }
        // Nur schreiben, was sich geändert hat: Jede Zuweisung lässt alle Ansichten neu rechnen, die mitlesen.
        if position != snapshot.position { position = snapshot.position }
        if downloaded != snapshot.downloaded { downloaded = snapshot.downloaded }
        // In der Pause steht die Zeit: Dem System die genaue Stelle nachreichen, falls sie beim Anhalten noch alt war.
        if status != previous || (status == .paused && abs(position - publishedPosition) > 0.05) { publish() }
        submitIfListened(track)
        planNext()

        guard AppProfile.logsAudio else { return }
        let peak = snapshot.peak ?? 0
        // Zwei Abfragen kurz nacheinander: Dazwischen hat der Pegelmesser noch nichts Neues gesehen.
        if now - lastPeakAt >= .milliseconds(220) { quietestPeak = min(quietestPeak, peak) }
        lastPeakAt = now
        if now - lastLog >= .seconds(1) {
            lastLog = now
            let loaded = snapshot.downloaded.map { "\(Int($0 * 100)) %" } ?? "?"
            // „leisester“: der kleinste Pegel aller Abfragen seit der letzten Zeile. Eine Lücke fiele hier auf.
            Self.log.info(
                "Stand: \(String(describing: self.status), privacy: .public) \(snapshot.position, format: .fixed(precision: 1)) s, Pegel \(peak, format: .fixed(precision: 3)), leisester \(self.quietestPeak, format: .fixed(precision: 3)), geladen \(loaded, privacy: .public), „\(track.title, privacy: .public)“"
            )
            quietestPeak = 1
        }
    }

    // MARK: - Melden an Navidrome

    /// „Läuft gerade“: erscheint bei anderen Geräten und in der Aktivität des Servers.
    private func announce(_ row: TrackRow) {
        guard AppProfile.demoTrackCount == nil else { return }
        let client = client
        Task {
            do {
                try await client.scrobble(songID: row.id, submission: false)
            } catch {
                Self.log.error("„Läuft gerade“ nicht gemeldet: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Ein Titel gilt als gehört nach der Hälfte seiner Dauer, spätestens nach vier Minuten.
    ///
    /// Gezählt wird sofort auf dem Gerät. Gemeldet wird über `ScrobbleBacklog`: Ohne Verbindung bleibt die
    /// Wiedergabe liegen und geht später mit ihrer ursprünglichen Uhrzeit hinaus.
    private func submitIfListened(_ row: TrackRow) {
        guard !didSubmit else { return }
        let threshold = row.duration > 0 ? min(Double(row.duration) / 2, 240) : 240
        guard listened >= .seconds(threshold) else { return }
        didSubmit = true
        let (client, library, content, scrobbles, startedAt) = (client, library, content, scrobbles, startedAt)
        content.recordPlay(trackID: row.id, at: startedAt)
        Task {
            do {
                try await library.recordPlay(trackID: row.id, at: startedAt)
            } catch {
                Self.log.error("Wiedergabe nicht gezählt: \(String(describing: error), privacy: .public)")
            }
            // Vorführdaten gibt es auf keinem Server.
            guard AppProfile.demoTrackCount == nil else { return }
            let sent = await scrobbles.submit(trackID: row.id, playedAt: startedAt, using: client)
            if !sent { Self.log.info("Wiedergabe vorgemerkt, der Server ist gerade nicht erreichbar") }
        }
    }

    /// Meldet Wiedergaben, die ohne Verbindung liegen geblieben sind (nach einem gelungenen Abgleich).
    func flushPendingScrobbles() {
        guard AppProfile.demoTrackCount == nil else { return }
        let (client, scrobbles) = (client, scrobbles)
        Task { await scrobbles.flush(using: client) }
    }

    // MARK: - Medientasten und Kontrollzentrum

    private func publish() {
        publishedPosition = position
        nowPlaying?.update(track: track, status: status, position: position)
    }

    private func handle(_ command: NowPlayingCenter.Command) {
        switch command {
        case .play: resume()
        case .pause: pause()
        case .toggle: togglePlayPause()
        case .next: next()
        case .previous: previous()
        case .seek(let seconds): seek(to: seconds)
        }
    }
}
