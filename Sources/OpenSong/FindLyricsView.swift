import SwiftUI
import OpenSongCore

/// Replace a song's lyrics — the lyrics counterpart of "Replace artwork…". Search LRCLIB with
/// editable terms and preview a result before using it, or paste your own (timed LRC is detected
/// and stays synced).
struct FindLyricsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    let songID: Int64

    enum Mode: String, CaseIterable { case search = "Search LRCLIB", paste = "Paste" }
    @State private var mode: Mode = .search
    @State private var title = ""
    @State private var artist = ""
    @State private var selected: Int? = nil
    @State private var pasted = ""

    private var song: SongRow? { store.song(songID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Find lyrics").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.text)
                    if let song {
                        Text("For “\(song.title)” · \(song.artist) · \(timeLabel(song.durationSec))")
                            .font(.system(size: 12)).foregroundStyle(theme.text3).lineLimit(1)
                    }
                }
                Spacer()
                SegmentedControl(options: Mode.allCases.map { ($0.rawValue, $0) }, selection: $mode)
            }
            if mode == .search { searchPane } else { pastePane }
            HStack {
                if let current = song.flatMap({ store.lyrics(for: $0) }) {
                    Text("Now: \(describe(current))").font(.system(size: 11)).foregroundStyle(theme.text3)
                }
                Spacer()
                Button("Cancel") { store.openSheet = nil }.buttonStyle(SoftButton())
                if mode == .search {
                    Button("Use These Lyrics") {
                        if let r = chosen { store.setLyrics(r.record, forSong: songID); store.openSheet = nil }
                    }.buttonStyle(AccentButton()).disabled(chosen == nil)
                } else {
                    Button(LRC.looksTimed(pasted) ? "Save Synced Lyrics" : "Save Lyrics") {
                        store.setPastedLyrics(pasted, forSong: songID); store.openSheet = nil
                    }.buttonStyle(AccentButton())
                     .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(22).frame(width: 720, height: 520)
        .background(theme.sheet)
        .onAppear {
            if let song, title.isEmpty { title = song.title; artist = song.artist }
            if selected == nil { selected = store.lyricsFinderResults.first?.id }
        }
        .onChange(of: store.lyricsFinderResults) { _, results in selected = results.first?.id }
    }

    private var chosen: LRCLibResult? {
        store.lyricsFinderResults.first { $0.id == selected }
    }

    // MARK: search

    private var searchPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 8) {
                field("Title", $title)
                field("Artist", $artist)
                Button(store.lyricsFinderLoading ? "Searching…" : "Search") {
                    store.searchLyrics(title: title, artist: artist)
                }.buttonStyle(SoftButton()).disabled(store.lyricsFinderLoading || title.isEmpty)
                 .keyboardShortcut(.defaultAction)
            }
            HStack(alignment: .top, spacing: 12) {
                results.frame(width: 300)
                preview.frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder private var results: some View {
        if store.lyricsFinderLoading && store.lyricsFinderResults.isEmpty {
            box { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
        } else if let err = store.lyricsFinderError {
            box {
                Text(err).font(.system(size: 12)).foregroundStyle(theme.text3).multilineTextAlignment(.center)
                    .padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            box {
                ScrollOrStack(alignment: .leading) {
                    ForEach(store.lyricsFinderResults) { r in resultRow(r) }
                }
            }
        }
    }

    private func resultRow(_ r: LRCLibResult) -> some View {
        let on = r.id == selected
        let delta = r.durationSec - (song?.durationSec ?? 0)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    .foregroundStyle(on ? theme.selText : theme.text)
                Text([r.artist, r.album].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 10)).lineLimit(1)
                    .foregroundStyle(on ? theme.selText.opacity(0.8) : theme.text3)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                badge(r)
                Text(abs(delta) < 1 ? timeLabel(r.durationSec) : String(format: "%@ (%+.0fs)", timeLabel(r.durationSec), delta))
                    .font(.system(size: 10)).monospacedDigit()
                    .foregroundStyle(on ? theme.selText.opacity(0.8) : (abs(delta) > 3 ? theme.amber : theme.text3))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(on ? theme.accent : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { selected = r.id }
    }

    private func badge(_ r: LRCLibResult) -> some View {
        let (label, color): (String, Color) = r.instrumental ? ("Instrumental", theme.text3)
            : (r.synced != nil ? ("Synced", theme.green) : ("Plain", theme.amber))
        return Text(label).font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
    }

    private var preview: some View {
        box {
            ScrollOrStack(alignment: .leading) {
                Group {
                    if let r = chosen {
                        if r.instrumental {
                            Text("Instrumental — no words.").foregroundStyle(theme.text3)
                        } else if r.synced != nil {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(Array(LRC.parse(r.synced ?? "").enumerated()), id: \.offset) { _, l in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(timeLabel(l.time)).font(.system(size: 10)).monospacedDigit()
                                            .foregroundStyle(theme.text3).frame(width: 34, alignment: .trailing)
                                        Text(l.text.isEmpty ? "♪" : l.text).foregroundStyle(theme.text)
                                    }
                                }
                            }
                        } else {
                            Text(r.plain ?? "").foregroundStyle(theme.text)
                        }
                    } else {
                        Text("Pick a result to preview it.").foregroundStyle(theme.text3)
                    }
                }
                .font(.system(size: 12))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
        }
    }

    // MARK: paste

    private var pastePane: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LRC.looksTimed(pasted)
                 ? "Timed lyrics detected — they'll follow the song."
                 : "Paste LRC (lines like “[00:12.34] words”) to keep them in time with the song, or plain text.")
                .font(.system(size: 11))
                .foregroundStyle(LRC.looksTimed(pasted) ? theme.green : theme.text3)
            TextEditor(text: $pasted)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(theme.field, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(theme.fieldBorder, lineWidth: 1))
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: bits

    private func box<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().frame(maxHeight: .infinity)
            .background(theme.field, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.fieldBorder, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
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

    private func timeLabel(_ s: Double) -> String {
        let t = Int(s.rounded()); return String(format: "%d:%02d", t / 60, t % 60)
    }

    private func describe(_ r: LyricsRecord) -> String {
        switch r.kind {
        case .synced: return r.source == .user ? "your synced lyrics" : "synced lyrics"
        case .plain: return r.source == .user ? "your lyrics (not synced)" : "lyrics (not synced)"
        case .instrumental: return "marked instrumental"
        case .none: return "no lyrics"
        }
    }
}
