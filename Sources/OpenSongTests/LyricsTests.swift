import Foundation
import OpenSongCore

/// Answers by URL path ("get" / "search"); a path mapped to nil answers 404, an unmapped one fails
/// like a dropped connection.
private struct RoutedHTTP: HTTPClient {
    var routes: [String: String?]
    func get(_ url: URL) async throws -> Data { try await send(URLRequest(url: url)) }
    func send(_ request: URLRequest) async throws -> Data {
        let key = request.url!.lastPathComponent
        guard let entry = routes[key] else { throw URLError(.notConnectedToInternet) }
        guard let body = entry else { throw NSError(domain: "HTTPClient", code: 404) }
        return Data(body.utf8)
    }
}

/// Rate-limits the first `limited` requests (429), then answers like `RoutedHTTP`.
private final class RateLimitedHTTP: HTTPClient, @unchecked Sendable {
    var limited: Int
    let inner: RoutedHTTP
    init(limited: Int, inner: RoutedHTTP) { self.limited = limited; self.inner = inner }
    func get(_ url: URL) async throws -> Data { try await send(URLRequest(url: url)) }
    func send(_ request: URLRequest) async throws -> Data {
        if limited > 0 { limited -= 1; throw NSError(domain: "HTTPClient", code: 429) }
        return try await inner.send(request)
    }
}

func registerLyricsTests() {
    t.test("LRCLIB: a rate-limited request is retried, not written off") {
        var client = LRCLibClient(http: RateLimitedHTTP(limited: 2, inner: RoutedHTTP(routes: [
            "get": #"{"id":7,"duration":200,"syncedLyrics":"[00:01.00]x"}"#])))
        client.rateLimitDelay = 0.01
        let r = try await client.lookup(title: "T", artist: "A", album: "B", durationSec: 200)
        try t.expectEqual(r.kind, .synced, "succeeded after two 429s")
    }
    t.test("LRC: stamps, multi-stamp lines, offset, word stamps, metadata") {
        let lrc = """
        [ar:Someone]
        [offset:+500]
        [00:01.00]first
        [00:10.50][00:20]chorus <00:11.00>word
        [00:05.250]middle
        not a lyric line
        """
        let lines = LRC.parse(lrc)
        try t.expectEqual(lines.map(\.text), ["first", "middle", "chorus word", "chorus word"], "ordered, stamps stripped")
        try t.expect(abs(lines[0].time - 0.5) < 0.001, "offset applied (+500ms = earlier)")
        try t.expect(abs(lines[1].time - 4.75) < 0.001, "3-digit fraction")
        try t.expectEqual(LRC.currentIndex(lines, at: 0.1), nil, "before first line")
        try t.expectEqual(LRC.currentIndex(lines, at: 6), 1, "mid-song")
        try t.expectEqual(LRC.currentIndex(lines, at: 999), 3, "after last")
        try t.expect(LRC.looksTimed(lrc), "timed")
        try t.expect(!LRC.looksTimed("just\nwords"), "plain")
    }
    t.test("LRC device copy: BOM + CRLF, timed lines only") {
        let data = LRC.deviceData("[00:01.00]a\nuntimed\n[01:02.50]b")
        try t.expectEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF], "UTF-8 BOM")
        try t.expectEqual(String(decoding: data.dropFirst(3), as: UTF8.self), "[00:01.00]a\r\n[01:02.50]b", "CRLF")
    }
    t.test("LRCLIB: exact hit wins") {
        let client = LRCLibClient(http: RoutedHTTP(routes: [
            "get": #"{"id":7,"trackName":"T","artistName":"A","albumName":"B","duration":200,"instrumental":false,"plainLyrics":"x","syncedLyrics":"[00:01.00]x"}"#,
        ]))
        let r = try await client.lookup(title: "T", artist: "A", album: "B", durationSec: 200)
        try t.expectEqual(r.kind, .synced, "synced"); try t.expectEqual(r.lrclibID, 7, "id kept")
    }
    t.test("LRCLIB: falls back to search, only within the length tolerance, prefers synced") {
        let client = LRCLibClient(http: RoutedHTTP(routes: [
            "get": nil,
            "search": #"[{"id":1,"trackName":"T","artistName":"A","duration":260,"syncedLyrics":"[00:01.00]live"},{"id":2,"trackName":"T","artistName":"A","duration":201,"plainLyrics":"plain"},{"id":3,"trackName":"T","artistName":"A","duration":202,"syncedLyrics":"[00:01.00]studio"}]"#,
        ]))
        let r = try await client.lookup(title: "T", artist: "A", album: "", durationSec: 200)
        try t.expectEqual(r.lrclibID, 3, "synced within 3s beats plain, live take (60s off) excluded")
    }
    t.test("LRCLIB: nothing found is a saved answer; offline is an error") {
        let none = LRCLibClient(http: RoutedHTTP(routes: ["get": nil, "search": "[]"]))
        try t.expectEqual(try await none.lookup(title: "T", artist: "A", album: "", durationSec: 100).kind, .none, "none")
        let offline = LRCLibClient(http: RoutedHTTP(routes: [:]))
        var threw = false
        do { _ = try await offline.lookup(title: "T", artist: "A", album: "", durationSec: 100) } catch { threw = true }
        try t.expect(threw, "network failure throws (so nothing is saved)")
    }
    t.test("lyrics library: save, load, list, remove") {
        let lib = LyricsLibrary(dir: try TestSupport.tempDir("lyrics"))
        try lib.save(LyricsRecord(kind: .plain, plain: "hi"), for: 5)
        try lib.save(.notFound, for: 9)
        try t.expectEqual(lib.load(5)?.plain, "hi", "round-trips")
        try t.expectEqual(lib.storedIDs(), [5, 9], "lists ids incl. none")
        lib.remove(5)
        try t.expectEqual(lib.storedIDs(), [9], "removed")
    }
    t.test("Walkman lyrics: write beside the song, idempotent, removed when off or gone") {
        let dir = try TestSupport.tempDir("lrc-dev")
        let song = dir.appendingPathComponent("Song.mp3"); try Data("x".utf8).write(to: song)
        let other = dir.appendingPathComponent("Other.mp3"); try Data("x".utf8).write(to: other)
        // A stale lyrics file beside a song that no longer has any.
        try Data("old".utf8).write(to: LyricsDeviceSync.lrcURL(for: other))
        let tracks = [LyricsDeviceSync.Track(audioFile: song, lrc: "[00:01.00]hello"),
                      LyricsDeviceSync.Track(audioFile: other, lrc: nil)]
        let first = LyricsDeviceSync.reconcile(tracks, enabled: true)
        try t.expectEqual(first.written, 1, "one written"); try t.expectEqual(first.removed, 1, "stale removed")
        try t.expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Song.lrc").path), "Song.lrc")
        try t.expectEqual(LyricsDeviceSync.reconcile(tracks, enabled: true).written, 0, "idempotent")
        try t.expectEqual(LyricsDeviceSync.reconcile(tracks, enabled: false).removed, 1, "off removes")
        try t.expectEqual(LyricsDeviceSync.diskBytes(tracks, clusterBytes: 4096), 4096, "one cluster")
    }
}
