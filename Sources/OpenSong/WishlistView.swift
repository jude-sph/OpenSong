import SwiftUI
import OpenSongCore

struct WishlistView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var store = store
        let layout = PendingLayout.build(store.wishItems)
        return VStack(spacing: 0) {
            ContentHeader(title: "Pending", subtitle: subtitle(layout)) {
                HStack(spacing: 8) {
                    Button { store.openSheet = .addURL } label: {
                        Label("Paste URL", systemImage: "link")
                    }.buttonStyle(AccentButton())
                    Button { store.openSheet = .addWish } label: {
                        Label("Custom Item", systemImage: "plus")
                    }.buttonStyle(SoftButton())
                }
            }
            Divider().overlay(theme.sep)
            if store.wishItems.isEmpty {
                emptyState(icon: "bookmark", title: "Nothing pending",
                           detail: "Add a custom item to find and download it from YouTube.")
            } else {
                RememberedScrollList(position: $store.pendingScrollID) {
                    if layout.active.isEmpty {
                        allCaughtUp.id("caught-up")
                    }
                    ForEach(layout.active) { entry in entryView(entry) }
                    if !layout.completed.isEmpty {
                        completedHeader(layout.completed.count).id("completed")
                        if store.pendingShowCompleted {
                            ForEach(layout.completed) { entry in entryView(entry) }
                        }
                    }
                }
            }
        }
    }

    private func subtitle(_ layout: PendingLayout) -> String {
        if layout.toReview == 0 { return "Nothing to review" }
        let lists = layout.activePlaylists
        return "\(layout.toReview) to review" + (lists == 0 ? "" : " · \(lists) playlist\(lists == 1 ? "" : "s")")
    }

    private func emptyState(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: icon).font(.system(size: 34)).foregroundStyle(theme.text3)
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text)
            Text(detail).font(.system(size: 12)).foregroundStyle(theme.text3)
            Spacer()
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var allCaughtUp: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle").font(.system(size: 26)).foregroundStyle(theme.green)
            Text("All caught up").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.text)
            Text("Everything you've queued is downloaded.").font(.system(size: 12)).foregroundStyle(theme.text3)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 28)
    }

    @ViewBuilder private func entryView(_ entry: PendingLayout.Entry) -> some View {
        switch entry {
        case .group(let name, let items):
            let expanded = store.pendingExpanded.contains(name)
            groupHeader(name, items, expanded: expanded).id(entry.id)
            if expanded {
                ForEach(items, id: \.id) { wish in row(wish, indented: true).id("w:\(wish.id ?? 0)") }
            }
        case .song(let wish):
            row(wish).id(entry.id)
        }
    }

    /// The bottom line that holds everything finished. Closed by default: finished work isn't a
    /// to-do, but downloaded wishes must stay (they prove ownership), so they're folded away here.
    private func completedHeader(_ count: Int) -> some View {
        let open = store.pendingShowCompleted
        return HStack(spacing: 10) {
            Image(systemName: open ? "chevron.down" : "chevron.right")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.text3).frame(width: 16)
            Text("Completed").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.text2)
            Text("\(count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.text3)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(theme.stripe, in: Capsule())
            Spacer()
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Divider().overlay(theme.sep) }
        .contentShape(Rectangle())
        .onTapGesture { store.pendingShowCompleted.toggle() }
    }

    /// One line per playlist, closed by default: progress, what's left, and Review. Click to open.
    private func groupHeader(_ name: String, _ items: [WishItem], expanded: Bool) -> some View {
        let downloaded = items.filter { $0.state == .downloaded }.count
        let pending = items.filter { $0.state != .downloaded }
        return HStack(spacing: 10) {
            Image(systemName: expanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.text3).frame(width: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                Text(pending.isEmpty ? "\(items.count) tracks · all downloaded"
                                     : "\(downloaded) of \(items.count) · \(pending.count) to review")
                    .font(.system(size: 11)).foregroundStyle(theme.text3)
                ProgressBar(value: items.isEmpty ? 0 : Double(downloaded) / Double(items.count)).frame(width: 220)
            }
            Spacer()
            if let first = pending.first, let id = first.id {
                Button("Review \(pending.count)") { store.beginMatch(id) }.buttonStyle(SoftButton())
            } else {
                Label("Complete", systemImage: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(theme.green)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if expanded { store.pendingExpanded.remove(name) } else { store.pendingExpanded.insert(name) }
        }
    }

    private func row(_ wish: WishItem, indented: Bool = false) -> some View {
        let error = wish.id.flatMap { store.downloadErrors[$0] }
        return HStack(spacing: 12) {
            if indented { Color.clear.frame(width: 16) }
            if let error {
                Label("Error", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.red)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(theme.red.opacity(0.14), in: Capsule())
                    .frame(width: 92, alignment: .leading)
                    .help(error)
            } else {
                statePill(wish.state)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(wish.title).font(.system(size: 13)).foregroundStyle(theme.text).lineLimit(1)
                    // A replacement looks like any other pending item, so say which it is: choosing
                    // a version here discards the copy already in the library.
                    if wish.isReplacement {
                        Text("replacing")
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(theme.accent)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().stroke(theme.accent, lineWidth: 1))
                            .help("The version you pick replaces the file already in your library.")
                    }
                }
                if let error {
                    Text(error).font(.system(size: 11)).foregroundStyle(theme.red).lineLimit(1)
                } else {
                    Text(wish.artist).font(.system(size: 11)).foregroundStyle(theme.text3).lineLimit(1)
                }
            }
            Spacer()
            sourceBadge(wish.source)
            switch wish.state {
            case .wishlist, .matching:
                Button(error == nil ? "Review" : "Retry") { if let id = wish.id { store.beginMatch(id) } }.buttonStyle(AccentButton())
            case .downloaded:
                Label("Verified", systemImage: "checkmark.seal.fill").font(.system(size: 12)).foregroundStyle(theme.green)
            }
            Button { if let id = wish.id { store.deleteWish(id) } } label: {
                Image(systemName: "trash").font(.system(size: 12))
            }.buttonStyle(.plain).foregroundStyle(theme.text3)
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
    }

    private func statePill(_ state: WishState) -> some View {
        let (label, color): (String, Color) = {
            switch state {
            case .wishlist: return ("Wishlist", theme.text3)
            case .matching: return ("Matching", theme.amber)
            case .downloaded: return ("Downloaded", theme.green)
            }
        }()
        return Text(label).font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
            .frame(width: 92, alignment: .leading)
    }

    private func sourceBadge(_ source: WishSource) -> some View {
        let (label, color): (String, Color) = source == .appleMusic
            ? ("Apple Music", Color(hex: 0x2e7bd6)) : ("Custom", theme.text3)
        return Text(label).font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule()).foregroundStyle(color)
    }
}

/// Paste a YouTube or SoundCloud link to download a single track directly (skips the search), with a chance to
/// tidy the metadata first.
struct AddURLView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var url = ""
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var fetching = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add from a link").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.text)
            Text("Paste a YouTube or SoundCloud track link to grab it directly — then tidy the title/artist below before it downloads.")
                .font(.system(size: 12)).foregroundStyle(theme.text3)
            HStack(alignment: .bottom, spacing: 8) {
                field("YouTube or SoundCloud link", $url)
                Button(fetching ? "Fetching…" : "Fetch info") { fetch() }
                    .buttonStyle(SoftButton()).disabled(url.isEmpty || fetching)
            }
            field("Title", $title)
            field("Artist", $artist)
            field("Album (optional)", $album)
            HStack {
                Spacer()
                Button("Cancel") { store.openSheet = nil }.buttonStyle(SoftButton())
                Button("Download") {
                    store.addFromURL(urlString: url, title: title, artist: artist, album: album)
                    store.openSheet = nil
                }.buttonStyle(AccentButton()).disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22).frame(width: 480)
        .background(theme.sheet)
    }

    private func fetch() {
        fetching = true
        Task {
            if let m = await store.fetchURLMetadata(url) {
                title = m.title; artist = m.artist
            }
            fetching = false
        }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 11)).foregroundStyle(theme.text3)
            TextField("", text: text).textFieldStyle(.plain).font(.system(size: 13))
                .padding(.horizontal, 8).frame(height: 28).frame(maxWidth: .infinity)
                .background(theme.field, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(theme.fieldBorder, lineWidth: 1))
        }
    }
}

struct AddWishView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add Custom Item").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.text)
            field("Title", $title)
            field("Artist", $artist)
            field("Album (optional)", $album)
            HStack {
                Spacer()
                Button("Cancel") { store.openSheet = nil }.buttonStyle(SoftButton())
                Button("Add") {
                    store.addCustomWish(title: title, artist: artist, album: album)
                    store.openSheet = nil
                }.buttonStyle(AccentButton())
            }
        }
        .padding(22).frame(width: 420)
        .background(theme.sheet)
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 11)).foregroundStyle(theme.text3)
            TextField("", text: text).textFieldStyle(.plain).font(.system(size: 13))
                .padding(.horizontal, 8).frame(height: 28)
                .background(theme.field, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(theme.fieldBorder, lineWidth: 1))
        }
    }
}
