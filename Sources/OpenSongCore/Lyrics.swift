import Foundation

// MARK: - Model

/// The lyrics we hold for one song (keyed by its identity id), saved to disk so they work offline.
///
/// `none` is a real, saved answer — "LRCLIB has nothing for this" — so the background fill doesn't
/// ask again on every launch. A network failure is *not* saved: that song is simply retried later.
public struct LyricsRecord: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case synced, plain, instrumental, none }
    public enum Source: String, Codable, Sendable { case lrclib, user }

    public var kind: Kind
    /// LRC text (`[mm:ss.xx] line`) when `kind == .synced`.
    public var synced: String?
    /// Untimed text; present for `.plain` and usually alongside `.synced` too.
    public var plain: String?
    public var source: Source
    /// LRCLIB's record id, when it came from there (lets the finder mark the current choice).
    public var lrclibID: Int?
    public var fetchedAt: Double

    public init(kind: Kind, synced: String? = nil, plain: String? = nil, source: Source = .lrclib,
                lrclibID: Int? = nil, fetchedAt: Double = Date().timeIntervalSince1970) {
        self.kind = kind; self.synced = synced; self.plain = plain; self.source = source
        self.lrclibID = lrclibID; self.fetchedAt = fetchedAt
    }

    public static let notFound = LyricsRecord(kind: .none)

    /// Timed lines, for `.synced` records (empty otherwise).
    public var lines: [LyricLine] { kind == .synced ? LRC.parse(synced ?? "") : [] }
}

public struct LyricLine: Equatable, Sendable {
    public var time: Double      // seconds
    public var text: String
    public init(time: Double, text: String) { self.time = time; self.text = text }
}

// MARK: - LRC

public enum LRC {
    /// Parse LRC text into time-ordered lines. Handles several stamps on one line
    /// (`[00:12.00][01:30.00]chorus`), `[mm:ss]`, `[mm:ss.x]`/`.xx`/`.xxx`, the `[offset:±ms]` tag,
    /// strips enhanced word stamps (`<00:12.34>`), and ignores metadata tags (`[ar:…]`).
    public static func parse(_ text: String) -> [LyricLine] {
        var offset = 0.0
        var out: [LyricLine] = []
        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var rest = Substring(raw).drop(while: { $0 == "\u{FEFF}" || $0 == " " })
            var stamps: [Double] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let t = timestamp(tag) { stamps.append(t) }
                else if tag.lowercased().hasPrefix("offset:"),
                        let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                }
                rest = rest[rest.index(after: close)...]
            }
            guard !stamps.isEmpty else { continue }
            let lyric = stripWordStamps(String(rest)).trimmingCharacters(in: .whitespaces)
            // A positive offset means "lyrics come earlier" in the LRC convention.
            for s in stamps { out.append(LyricLine(time: max(0, s - offset), text: lyric)) }
        }
        return out.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
                  .map(\.element)
    }

    private static func timestamp(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]),
              parts[0].allSatisfy(\.isNumber) else { return nil }
        return m * 60 + s
    }

    private static func stripWordStamps(_ s: String) -> String {
        s.replacingOccurrences(of: #"<\d+:\d+(\.\d+)?>"#, with: "", options: .regularExpression)
    }

    /// Index of the line playing at `time`, or nil before the first line.
    public static func currentIndex(_ lines: [LyricLine], at time: Double) -> Int? {
        // Binary search for the last line whose time <= now.
        var lo = 0, hi = lines.count - 1, found: Int? = nil
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= time { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return found
    }

    /// Does this text look like LRC (at least a couple of timed lines)? Used for pasted lyrics.
    public static func looksTimed(_ text: String) -> Bool { parse(text).count >= 2 }

    /// The device copy: UTF-8 with a BOM and CRLF line endings — what Sony's guide means by
    /// "save as UTF-8" (Windows Notepad's form) — keeping only timed lines, under the player's
    /// 1,024-line limit.
    public static func deviceData(_ text: String) -> Data {
        let lines = parse(text).prefix(1024).map { line -> String in
            let m = Int(line.time) / 60
            let s = line.time - Double(m * 60)
            return String(format: "[%02d:%05.2f]%@", m, s, line.text)
        }
        return Data([0xEF, 0xBB, 0xBF]) + Data(lines.joined(separator: "\r\n").utf8)
    }
}

// MARK: - Storage

/// One JSON file per song under the given directory (`<identityID>.json`).
public struct LyricsLibrary: Sendable {
    public let dir: URL
    public init(dir: URL) {
        self.dir = dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func url(_ id: Int64) -> URL { dir.appendingPathComponent("\(id).json") }

    public func load(_ id: Int64) -> LyricsRecord? {
        guard let data = try? Data(contentsOf: url(id)) else { return nil }
        return try? JSONDecoder().decode(LyricsRecord.self, from: data)
    }

    public func save(_ record: LyricsRecord, for id: Int64) throws {
        try JSONEncoder().encode(record).write(to: url(id), options: .atomic)
    }

    public func remove(_ id: Int64) { try? FileManager.default.removeItem(at: url(id)) }

    /// Identity ids that have any saved answer (including "none").
    public func storedIDs() -> Set<Int64> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return Set(names.compactMap { $0.hasSuffix(".json") ? Int64($0.dropLast(5)) : nil })
    }
}

// MARK: - LRCLIB

/// One LRCLIB entry.
public struct LRCLibResult: Equatable, Sendable, Identifiable {
    public var id: Int
    public var title: String
    public var artist: String
    public var album: String
    public var durationSec: Double
    public var instrumental: Bool
    public var synced: String?
    public var plain: String?

    public var record: LyricsRecord {
        let kind: LyricsRecord.Kind = instrumental ? .instrumental
            : (synced?.isEmpty == false ? .synced : (plain?.isEmpty == false ? .plain : .none))
        return LyricsRecord(kind: kind, synced: synced, plain: plain, source: .lrclib, lrclibID: id)
    }

    public init(id: Int, title: String, artist: String, album: String, durationSec: Double,
                instrumental: Bool = false, synced: String? = nil, plain: String? = nil) {
        self.id = id; self.title = title; self.artist = artist; self.album = album
        self.durationSec = durationSec; self.instrumental = instrumental
        self.synced = synced; self.plain = plain
    }

    init?(_ json: [String: Any]) {
        guard let id = json["id"] as? Int else { return nil }
        self.id = id
        title = json["trackName"] as? String ?? json["name"] as? String ?? ""
        artist = json["artistName"] as? String ?? ""
        album = json["albumName"] as? String ?? ""
        durationSec = (json["duration"] as? Double) ?? Double(json["duration"] as? Int ?? 0)
        instrumental = json["instrumental"] as? Bool ?? false
        synced = (json["syncedLyrics"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        plain = (json["plainLyrics"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// lrclib.net — free, open, keyless. Exact lookup by title/artist/album/length first, then a
/// title+artist search accepting only results within `tolerance` seconds of the song's length
/// (the guard against a live take or an extended mix with different timing).
public struct LRCLibClient: Sendable {
    public var http: HTTPClient
    public var base = URL(string: "https://lrclib.net/api")!
    public var tolerance: Double = 3
    /// Backoff before retrying a rate-limited request (LRCLIB answers 429 with `retry-after: 1`).
    public var rateLimitDelay: Double = 1.5
    public init(http: HTTPClient) { self.http = http }

    public enum LookupError: Error { case network(Error) }

    /// The best lyrics for a song: a record (possibly `.none` = definitively nothing), or a thrown
    /// `.network` error when LRCLIB couldn't be reached (don't save anything then).
    public func lookup(title: String, artist: String, album: String, durationSec: Double) async throws -> LyricsRecord {
        if durationSec > 0, let exact = try await get(title: title, artist: artist, album: album,
                                                      durationSec: durationSec),
           exact.record.kind != .none {
            return exact.record
        }
        let found = try await search(title: title, artist: artist)
        let near = found.filter { durationSec <= 0 || abs($0.durationSec - durationSec) <= tolerance }
            .filter { $0.record.kind != .none }
            .sorted { a, b in
                // Prefer timed lyrics, then the closest length.
                let sa = a.synced != nil, sb = b.synced != nil
                if sa != sb { return sa }
                return abs(a.durationSec - durationSec) < abs(b.durationSec - durationSec)
            }
        return near.first?.record ?? .notFound
    }

    func get(title: String, artist: String, album: String, durationSec: Double) async throws -> LRCLibResult? {
        var c = URLComponents(url: base.appendingPathComponent("get"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "track_name", value: title), .init(name: "artist_name", value: artist),
                        .init(name: "album_name", value: album),
                        .init(name: "duration", value: String(Int(durationSec.rounded())))]
        guard let data = try await fetch(c.url!) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]).flatMap(LRCLibResult.init)
    }

    /// Free-text search, for the "Find Lyrics" sheet as well as the fallback above.
    public func search(title: String, artist: String) async throws -> [LRCLibResult] {
        var c = URLComponents(url: base.appendingPathComponent("search"), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name: "track_name", value: title)]
        if !artist.isEmpty { c.queryItems!.append(.init(name: "artist_name", value: artist)) }
        guard let data = try await fetch(c.url!) else { return [] }
        let arr = (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
        return arr.compactMap(LRCLibResult.init)
    }

    /// nil for a 404 (LRCLIB's "no such track"); throws `.network` for anything else that failed.
    /// LRCLIB rate-limits per IP (429, `retry-after: 1`) — a library-wide fill hits that within a
    /// few dozen requests, so back off and retry rather than writing the song off.
    private func fetch(_ url: URL) async throws -> Data? {
        var req = URLRequest(url: url)
        req.setValue("lyrics-client/1.0", forHTTPHeaderField: "User-Agent")
        var attempt = 0
        while true {
            do { return try await http.send(req) }
            catch let e as NSError where e.domain == "HTTPClient" && e.code == 404 { return nil }
            catch let e as NSError where e.domain == "HTTPClient" && e.code == 429 && attempt < 5 {
                attempt += 1
                try? await Task.sleep(nanoseconds: UInt64(rateLimitDelay * Double(attempt) * 1e9))
            }
            catch { throw LookupError.network(error) }
        }
    }
}

// MARK: - Walkman

/// Puts `.lrc` files beside the songs OpenSong manages on a Walkman (same folder, same name — how
/// the player finds them), or takes them away. Only siblings of OpenSong-managed tracks are ever
/// touched, so lyrics the user put there for their own files are left alone.
public enum LyricsDeviceSync {
    public struct Track: Sendable {
        public var audioFile: URL
        public var lrc: String?          // synced LRC to write, nil = should have none
        public init(audioFile: URL, lrc: String?) { self.audioFile = audioFile; self.lrc = lrc }
    }

    /// The path as it exists on disk: FAT32 keeps decomposed (NFD) names, so a composed path for
    /// "Café.mp3" may not resolve. nil when neither form exists.
    public static func resolve(_ url: URL) -> URL? {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { return url }
        let alt = URL(fileURLWithPath: url.path.decomposedStringWithCanonicalMapping)
        return fm.fileExists(atPath: alt.path) ? alt : nil
    }

    public static func lrcURL(for audio: URL) -> URL {
        audio.deletingPathExtension().appendingPathExtension("lrc")
    }

    /// Bring the device in line: write (or rewrite, when changed) wanted files and delete the rest.
    /// Returns (written, removed). Idempotent.
    @discardableResult
    public static func reconcile(_ tracks: [Track], enabled: Bool) -> (written: Int, removed: Int) {
        var written = 0, removed = 0
        let fm = FileManager.default
        for t in tracks {
            let audio = resolve(t.audioFile)
            let dest = lrcURL(for: audio ?? t.audioFile)
            if enabled, let lrc = t.lrc, audio != nil {
                let data = LRC.deviceData(lrc)
                if (try? Data(contentsOf: dest)) != data, (try? data.write(to: dest)) != nil { written += 1 }
            } else if fm.fileExists(atPath: dest.path) {
                if (try? fm.removeItem(at: dest)) != nil { removed += 1 }
            }
        }
        return (written, removed)
    }

    /// Space the lyrics take (or would take) on a volume: each file occupies whole clusters.
    public static func diskBytes(_ tracks: [Track], clusterBytes: Int) -> Int64 {
        let cluster = Int64(max(512, clusterBytes))
        return tracks.reduce(0) { sum, t in
            guard let lrc = t.lrc else { return sum }
            let n = Int64(LRC.deviceData(lrc).count)
            return sum + ((n + cluster - 1) / cluster) * cluster
        }
    }

    /// The volume's allocation unit (FAT32 cluster), falling back to 32 KB — the largest FAT32
    /// default, so an unknown volume is never under-estimated.
    public static func clusterBytes(of volume: URL) -> Int {
        var s = statfs()
        guard statfs(volume.path, &s) == 0, s.f_bsize > 0 else { return 32 * 1024 }
        return Int(s.f_bsize)
    }
}
