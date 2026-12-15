import Foundation

/// How the Pending screen arranges wishes: a to-do list of what still needs reviewing, newest first,
/// with everything already downloaded tucked into one "Completed" section at the bottom.
///
/// Downloaded wishes can't simply be deleted to tidy the screen — they are the authoritative record
/// that a track is owned (see `AppStore.isOwned`) — so they are kept and hidden instead.
public struct PendingLayout: Equatable, Sendable {
    public enum Entry: Equatable, Sendable, Identifiable {
        /// A playlist's wishes (any order as stored).
        case group(name: String, items: [WishItem])
        /// A wish that belongs to no playlist.
        case song(WishItem)

        public var id: String {
            switch self {
            case .group(let name, _): return "g:\(name)"
            case .song(let w): return "w:\(w.id.map(String.init) ?? "\(w.title)␟\(w.artist)")"
            }
        }
        /// Newest addition, by row id (ids only grow, and wishes carry no timestamp).
        var recency: Int64 {
            switch self {
            case .group(_, let items): return items.compactMap(\.id).max() ?? 0
            case .song(let w): return w.id ?? 0
            }
        }
    }

    /// Entries with something left to review, most recently added first. Playlists and loose songs
    /// are interleaved so whatever was queued last is at the top, whichever kind it is.
    public var active: [Entry]
    /// Finished playlists and downloaded loose songs, most recently added first.
    public var completed: [Entry]
    /// Wishes not yet downloaded.
    public var toReview: Int
    /// Playlists with something left to review.
    public var activePlaylists: Int

    public static func build(_ wishes: [WishItem]) -> PendingLayout {
        var groups: [String: [WishItem]] = [:]
        var active: [Entry] = [], completed: [Entry] = []
        for w in wishes {
            if let name = w.playlistName { groups[name, default: []].append(w) }
            else if w.state == .downloaded { completed.append(.song(w)) }
            else { active.append(.song(w)) }
        }
        var activePlaylists = 0
        for (name, items) in groups {
            if items.contains(where: { $0.state != .downloaded }) {
                active.append(.group(name: name, items: items)); activePlaylists += 1
            } else {
                completed.append(.group(name: name, items: items))
            }
        }
        // Ties (no ids, e.g. sample data) fall back to the id string so the order is stable.
        let newestFirst: (Entry, Entry) -> Bool = {
            $0.recency != $1.recency ? $0.recency > $1.recency : $0.id < $1.id
        }
        return PendingLayout(active: active.sorted(by: newestFirst),
                             completed: completed.sorted(by: newestFirst),
                             toReview: wishes.filter { $0.state != .downloaded }.count,
                             activePlaylists: activePlaylists)
    }
}
