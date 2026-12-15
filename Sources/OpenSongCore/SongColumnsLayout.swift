import Foundation

/// Fits the library's song table to the width it has, so the title always stays readable.
/// When space runs out, the least useful columns step aside first (Kind, then Added), then
/// Artist and Album narrow, then Time and Album go. The column you're sorting by never hides.
public struct SongColumnsLayout: Equatable, Sendable {
    public enum Column: CaseIterable, Sendable { case artist, album, added, time, kind }

    public static let titleMin: CGFloat = 200
    public static let nameIdeal: CGFloat = 175     // artist / album
    public static let nameMin: CGFloat = 120
    public static let fixedWidths: [Column: CGFloat] = [.added: 84, .time: 50, .kind: 78]

    public var visible: Set<Column>
    public var nameWidth: CGFloat

    public func shows(_ c: Column) -> Bool { visible.contains(c) }

    /// - Parameters:
    ///   - available: room for the title and the optional columns (row width minus padding and the
    ///     dot/artwork cells).
    ///   - spacing: gap between columns.
    ///   - keep: the sorted column, if it's one of these; it stays visible.
    public static func fit(available: CGFloat, spacing: CGFloat, keep: Column? = nil) -> SongColumnsLayout {
        var layout = SongColumnsLayout(visible: Set(Column.allCases), nameWidth: nameIdeal)
        func titleRoom(_ l: SongColumnsLayout) -> CGFloat {
            l.visible.reduce(available) { room, c in
                room - spacing - ((c == .artist || c == .album) ? l.nameWidth : fixedWidths[c] ?? 0)
            }
        }
        func fits(_ l: SongColumnsLayout) -> Bool { titleRoom(l) >= titleMin }

        let steps: [(inout SongColumnsLayout) -> Void] = [
            { $0.drop(.kind, keep) },
            { $0.drop(.added, keep) },
            { l in
                // Narrow artist/album just enough (not below their minimum).
                let names = CGFloat([Column.artist, .album].filter { l.visible.contains($0) }.count)
                let short = titleMin - titleRoom(l)
                l.nameWidth = max(nameMin, l.nameWidth - short / max(names, 1))
            },
            { $0.drop(.time, keep) },
            { $0.drop(.album, keep) },
            { l in
                // Last resort: give the title what's left of artist's room.
                l.nameWidth = max(80, l.nameWidth - (titleMin - titleRoom(l)))
            },
        ]
        for step in steps where !fits(layout) { step(&layout) }
        return layout
    }

    private mutating func drop(_ c: Column, _ keep: Column?) {
        if c != keep { visible.remove(c) }
    }
}
