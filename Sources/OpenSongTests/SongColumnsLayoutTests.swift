import Foundation
import OpenSongCore

func registerSongColumnsLayoutTests() {
    typealias L = SongColumnsLayout
    t.test("song columns: everything shows when there's room") {
        let l = L.fit(available: 1200, spacing: 10)
        try t.expectEqual(l.visible, Set(L.Column.allCases), "all visible")
        try t.expectEqual(l.nameWidth, 175, "full width names")
    }
    t.test("song columns: kind then added step aside before names narrow") {
        // all columns: 175+175+84+50+78 + 5*10 = 612; title needs 200 → 812 fits everything.
        try t.expect(!L.fit(available: 800, spacing: 10).shows(.kind), "kind goes first")
        let l = L.fit(available: 720, spacing: 10)
        try t.expect(!l.shows(.kind) && !l.shows(.added) && l.shows(.time), "then added; time stays")
        try t.expectEqual(l.nameWidth, 175, "names untouched while dropping is enough")
    }
    t.test("song columns: the sorted column never hides") {
        let l = L.fit(available: 700, spacing: 10, keep: .added)
        try t.expect(l.shows(.added), "added kept because it's sorted")
        try t.expect(!l.shows(.kind), "kind still goes")
    }
    t.test("song columns: tight spaces keep the title at least its minimum") {
        for w in stride(from: 380.0, through: 900.0, by: 20.0) {
            let l = L.fit(available: w, spacing: 10)
            var used = 0.0
            for c in l.visible {
                used += 10 + ((c == .artist || c == .album) ? l.nameWidth : L.fixedWidths[c]!)
            }
            try t.expect(w - used >= L.titleMin - 0.5, "title room at \(w): \(w - used)")
        }
    }
}
