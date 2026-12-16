import Foundation

/// Reading and writing playlists as extended M3U, and finding their entries in the library.
///
/// Navidrome cannot import a file through the Subsonic API, so an import matches each entry to a
/// track the library already has and creates an ordinary playlist from the matches.
public enum M3U {
    /// One entry of a playlist file.
    public struct Entry: Sendable, Hashable {
        /// The location line as written in the file (a `file://` URL is turned into its path).
        public var location: String
        /// Seconds from `#EXTINF`; `nil` without one or when the file says `-1`.
        public var duration: Int?
        /// From `#EXTINF:<seconds>,<artist> - <title>`; `nil` when the text has no “ - ”.
        public var artist: String?
        /// The text after the comma of `#EXTINF` (without the artist, if there was one).
        public var title: String?

        public init(location: String, duration: Int? = nil, artist: String? = nil, title: String? = nil) {
            self.location = location
            self.duration = duration
            self.artist = artist
            self.title = title
        }
    }

    /// Entries matched to library tracks.
    public struct Match: Sendable, Hashable {
        /// IDs of the matched tracks in the order of the file. A track can appear more than once.
        public var trackIDs: [String]
        /// Entries for which no track was found.
        public var unmatched: [Entry]

        public init(trackIDs: [String], unmatched: [Entry]) {
            self.trackIDs = trackIDs
            self.unmatched = unmatched
        }
    }

    // MARK: - Reading

    /// Reads a file's bytes: UTF-8 (with or without a byte order mark), otherwise Windows Latin-1,
    /// which older `.m3u` files often use.
    public static func parse(_ data: Data) -> [Entry] {
        if let text = String(data: data, encoding: .utf8) {
            return parse(text)
        }
        if let text = String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1) {
            return parse(text)
        }
        return []
    }

    /// Reads the entries of an M3U or M3U8 text. Comment lines other than `#EXTINF` are skipped;
    /// an `#EXTINF` line describes the location line that follows it.
    public static func parse(_ text: String) -> [Entry] {
        var entries: [Entry] = []
        var pending: (duration: Int?, artist: String?, title: String?)?
        // "\r\n" is a single Character in Swift, so this handles Windows line endings too.
        for rawLine in text.split(whereSeparator: \.isNewline) {
            var line = String(rawLine)
            if line.hasPrefix("\u{FEFF}") { line.removeFirst() }
            line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#") {
                if line.uppercased().hasPrefix("#EXTINF:") {
                    pending = info(String(line.dropFirst("#EXTINF:".count)))
                }
                continue
            }
            entries.append(Entry(
                location: location(line), duration: pending?.duration, artist: pending?.artist, title: pending?.title
            ))
            pending = nil
        }
        return entries
    }

    /// `123,Artist - Title` or `123 tvg-id="x",Title`.
    private static func info(_ text: String) -> (duration: Int?, artist: String?, title: String?) {
        guard let comma = text.firstIndex(of: ",") else {
            return (seconds(text), nil, nil)
        }
        let head = text[..<comma]
        let display = text[text.index(after: comma)...].trimmingCharacters(in: .whitespaces)
        let durationText = head.split(separator: " ").first.map(String.init) ?? ""
        let duration = seconds(durationText)
        guard !display.isEmpty else { return (duration, nil, nil) }
        if let dash = display.range(of: " - ") {
            let artist = display[..<dash.lowerBound].trimmingCharacters(in: .whitespaces)
            let title = display[dash.upperBound...].trimmingCharacters(in: .whitespaces)
            if !artist.isEmpty, !title.isEmpty { return (duration, artist, title) }
        }
        return (duration, nil, display)
    }

    private static func seconds(_ text: String) -> Int? {
        guard let value = Double(text.trimmingCharacters(in: .whitespaces)), value >= 0 else { return nil }
        return Int(value.rounded())
    }

    private static func location(_ line: String) -> String {
        if line.lowercased().hasPrefix("file://"), let url = URL(string: line), url.isFileURL {
            return url.path(percentEncoded: false)
        }
        return line
    }

    // MARK: - Writing

    /// An extended M3U8 text (UTF-8, `\n` line endings): `#EXTM3U`, then per track
    /// `#EXTINF:<seconds>,<artist> - <title>` and the path on the server.
    public static func write(_ tracks: [TrackRow]) -> String {
        var lines = ["#EXTM3U"]
        lines.reserveCapacity(tracks.count * 2 + 1)
        for track in tracks {
            lines.append("#EXTINF:\(max(track.duration, 0)),\(singleLine(track.artist)) - \(singleLine(track.title))")
            lines.append(singleLine(serverPath(of: track)))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The track's path; without one (some servers hide it) the layout Navidrome uses for made-up paths.
    static func serverPath(of track: TrackRow) -> String {
        if let path = track.path, !path.isEmpty { return path }
        let name = track.suffix.isEmpty ? track.title : track.title + "." + track.suffix
        return [track.albumArtist, track.album, name]
            .map { $0.replacingOccurrences(of: "/", with: "_") }
            .joined(separator: "/")
    }

    private static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    // MARK: - Matching

    /// Finds a library track for every entry.
    ///
    /// In this order: the exact path; then the path whose trailing folders and file name agree with
    /// the entry's (paths in a file usually start at another root, or are relative); then artist and
    /// title from `#EXTINF`, with the duration within `tolerance` seconds when the file gives one.
    public static func match(_ entries: [Entry], in tracks: [TrackRow], tolerance: Int = 2) -> Match {
        let index = MatchIndex(tracks)
        var ids: [String] = []
        var unmatched: [Entry] = []
        for entry in entries {
            if let position = index.find(entry, tolerance: tolerance) {
                ids.append(tracks[position].id)
            } else {
                unmatched.append(entry)
            }
        }
        return Match(trackIDs: ids, unmatched: unmatched)
    }

    /// Path components without empty, `.` and `..` parts; `\` counts as a separator too.
    static func components(_ path: String) -> [String] {
        path.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/")
            .map(String.init)
            .filter { $0 != "." && $0 != ".." }
    }

    private struct MatchIndex {
        let tracks: [TrackRow]
        /// Normalized path → positions.
        var exact: [String: [Int]] = [:]
        /// Folded file name → positions with their folded path components.
        var byFileName: [String: [(position: Int, components: [String])]] = [:]
        /// Folded artist and title → positions.
        var byArtistTitle: [String: [Int]] = [:]
        /// Folded title → positions, for entries whose text names no artist.
        var byTitle: [String: [Int]] = [:]

        init(_ tracks: [TrackRow]) {
            self.tracks = tracks
            for (position, track) in tracks.enumerated() {
                if let path = track.path, !path.isEmpty {
                    let parts = M3U.components(path)
                    exact[parts.joined(separator: "/"), default: []].append(position)
                    let folded = parts.map(SortKey.fold)
                    if let name = folded.last {
                        byFileName[name, default: []].append((position, folded))
                    }
                }
                byArtistTitle[Self.key(track.artist, track.title), default: []].append(position)
                if track.albumArtist != track.artist {
                    byArtistTitle[Self.key(track.albumArtist, track.title), default: []].append(position)
                }
                byTitle[SortKey.fold(track.title), default: []].append(position)
            }
        }

        static func key(_ artist: String, _ title: String) -> String {
            SortKey.fold(artist) + "\u{1F}" + SortKey.fold(title)
        }

        func find(_ entry: Entry, tolerance: Int) -> Int? {
            let parts = M3U.components(entry.location)
            if !parts.isEmpty {
                if let hit = exact[parts.joined(separator: "/")]?.first { return hit }
                if let hit = bySuffix(parts.map(SortKey.fold), entry: entry, tolerance: tolerance) { return hit }
            }
            guard let title = entry.title, !title.isEmpty else { return nil }
            if let artist = entry.artist {
                let candidates = byArtistTitle[Self.key(artist, title)] ?? []
                if let hit = closest(candidates, to: entry.duration, tolerance: tolerance) { return hit }
                // "Artist - Title" may also be a title that contains " - ".
                let whole = artist + " - " + title
                return closest(byTitle[SortKey.fold(whole)] ?? [], to: entry.duration, tolerance: tolerance, requireDuration: true)
            }
            // Without an artist the title alone is too weak a hint unless the duration agrees as well.
            return closest(byTitle[SortKey.fold(title)] ?? [], to: entry.duration, tolerance: tolerance, requireDuration: true)
        }

        /// The track whose path shares the most trailing components with the entry's, at least the file name.
        /// A tie is resolved by artist, title and duration; if that doesn't help, the entry stays open.
        private func bySuffix(_ parts: [String], entry: Entry, tolerance: Int) -> Int? {
            guard let name = parts.last, let candidates = byFileName[name] else { return nil }
            var best = 0
            var tied: [Int] = []
            for candidate in candidates {
                let shared = Self.sharedSuffix(parts, candidate.components)
                if shared > best {
                    best = shared
                    tied = [candidate.position]
                } else if shared == best, shared > 0 {
                    tied.append(candidate.position)
                }
            }
            if tied.count == 1 { return tied[0] }
            guard tied.count > 1, let title = entry.title else { return nil }
            let fitting = tied.filter { position in
                let track = tracks[position]
                guard SortKey.fold(track.title) == SortKey.fold(title) else { return false }
                if let artist = entry.artist, SortKey.fold(track.artist) != SortKey.fold(artist) { return false }
                return true
            }
            return closest(fitting, to: entry.duration, tolerance: tolerance)
        }

        static func sharedSuffix(_ a: [String], _ b: [String]) -> Int {
            var count = 0
            while count < a.count, count < b.count, a[a.count - 1 - count] == b[b.count - 1 - count] {
                count += 1
            }
            return count
        }

        /// The candidate whose duration is closest to `duration`, within the tolerance; the first one without a duration.
        private func closest(_ candidates: [Int], to duration: Int?, tolerance: Int, requireDuration: Bool = false) -> Int? {
            guard let duration else { return requireDuration ? nil : candidates.first }
            var best: Int?
            var bestDistance = Int.max
            for position in candidates {
                let distance = abs(tracks[position].duration - duration)
                if distance <= tolerance, distance < bestDistance {
                    best = position
                    bestDistance = distance
                }
            }
            return best
        }
    }
}
