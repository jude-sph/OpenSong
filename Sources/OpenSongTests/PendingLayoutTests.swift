import Foundation
import OpenSongCore

func registerPendingLayoutTests() {
    func wish(_ id: Int64, _ title: String, group: String? = nil, done: Bool = false) -> WishItem {
        WishItem(id: id, title: title, artist: "A", state: done ? .downloaded : .wishlist, playlistName: group)
    }
    t.test("pending layout: finished work moves to Completed, the rest newest-first") {
        let layout = PendingLayout.build([
            wish(1, "old", group: "Road Trip"), wish(2, "old done", group: "Road Trip", done: true),
            wish(3, "a", group: "Finished", done: true), wish(4, "b", group: "Finished", done: true),
            wish(5, "loose done", done: true),
            wish(6, "loose todo"),
            wish(7, "new", group: "Gym"),
        ])
        try t.expectEqual(layout.active.map(\.id), ["g:Gym", "w:6", "g:Road Trip"], "active newest first, interleaved")
        try t.expectEqual(layout.completed.map(\.id), ["w:5", "g:Finished"], "completed newest first")
        try t.expectEqual(layout.toReview, 3, "three not downloaded")
        try t.expectEqual(layout.activePlaylists, 2, "two playlists still in progress")
    }
    t.test("pending layout: a group's recency is its newest wish") {
        let layout = PendingLayout.build([wish(1, "x", group: "Old"), wish(2, "y", group: "New"),
                                          wish(3, "z", group: "Old")])
        try t.expectEqual(layout.active.map(\.id), ["g:Old", "g:New"], "Old gained a track last")
    }
    t.test("play history appends every play and drops the oldest past its cap") {
        var h = PlayHistory<String>(limit: 3)
        for s in ["a", "b", "a", "c", "d"] { h.record(s) }
        try t.expectEqual(h.items, ["a", "c", "d"], "capped, repeats kept")
    }
}
