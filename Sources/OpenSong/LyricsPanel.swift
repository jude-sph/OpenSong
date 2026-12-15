import SwiftUI
import OpenSongCore

/// The lyrics panel on the right of the window, toggled from the player bar. It stays open while
/// you move around the app (it's part of the layout, not a popover), and sits on a blurred,
/// darkened copy of the cover — so the text is always light-on-dark, whatever the theme.
struct LyricsPanel: View {
    @Environment(AppStore.self) private var store
    let model: PreviewPlayerModel
    static let width: CGFloat = 330
    @State private var unreachable: Int64? = nil     // identity whose lookup couldn't connect
    @State private var attempt = 0

    var body: some View {
        let song = model.current
        ZStack {
            background(song)
            VStack(spacing: 0) {
                header(song)
                content(song)
            }
        }
        .frame(width: Self.width)
        .clipped()
        .contentShape(Rectangle())
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func background(_ song: SongRow?) -> some View {
        if let song {
            FillArtwork(path: song.path, seed: song.album, contentMode: .fill)
                .frame(width: Self.width)
                .scaleEffect(1.4)
                .blur(radius: 60)
                .overlay(Color.black.opacity(0.52))
                // Drawn far larger than the panel (fill + scale) and only visually cropped; without
                // this its invisible overhang swallowed clicks and scrolling in the content area.
                .allowsHitTesting(false)
                .id(song.path)                       // crossfade between songs
                .transition(.opacity.animation(.easeInOut(duration: 0.6)))
        } else {
            Color(hex: 0x1b1b1f)
        }
    }

    private func header(_ song: SongRow?) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Lyrics").font(.system(size: 11, weight: .semibold)).tracking(0.5)
                    .foregroundStyle(.white.opacity(0.55)).textCase(.uppercase)
                if let song {
                    Text(song.title).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
            }
            Spacer()
            if let song {
                Menu {
                    Button("Find Lyrics…") { store.openLyricsFinder(song) }
                    Button("Remove Lyrics") { store.setLyrics(LyricsRecord(kind: .none, source: .user), forSong: song.id) }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 14)).foregroundStyle(.white.opacity(0.7))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Find or replace this song's lyrics")
            }
            Button { store.setLyricsOpen(false) } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            }.buttonStyle(.plain).help("Hide lyrics")
        }
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
    }

    @ViewBuilder private func content(_ song: SongRow?) -> some View {
        if let song {
            let record = store.lyrics(for: song)
            Group {
                switch record?.kind {
                case nil where unreachable == song.identityID:
                    VStack(spacing: 12) {
                        message(icon: "wifi.slash", "Couldn't reach the lyrics service")
                        Button("Retry") { unreachable = nil; attempt += 1 }.buttonStyle(GlassButton())
                    }.frame(maxHeight: .infinity)
                case nil:
                    message(icon: nil, "Looking for lyrics…", spinner: true)
                case .some(.synced):
                    SyncedLyricsView(model: model, lines: record!.lines)
                        .id("\(song.id)-\(store.lyricsVersion)")
                case .some(.plain):
                    PlainLyricsView(text: record?.plain ?? "")
                case .some(.instrumental):
                    message(icon: "music.note", "Instrumental")
                case .some(.none):
                    VStack(spacing: 12) {
                        message(icon: "text.quote", "No lyrics found")
                        Button("Search…") { store.openLyricsFinder(song) }
                            .buttonStyle(GlassButton())
                    }.frame(maxHeight: .infinity)
                }
            }
            .task(id: "\(song.identityID)#\(attempt)") {
                if !(await store.fetchLyricsIfMissing(song)) { unreachable = song.identityID }
            }
        } else {
            message(icon: "quote.bubble", "Play something to see its lyrics")
        }
    }

    private func message(icon: String?, _ text: String, spinner: Bool = false) -> some View {
        VStack(spacing: 10) {
            if spinner { ProgressView().controlSize(.small) }
            if let icon { Image(systemName: icon).font(.system(size: 26)).foregroundStyle(.white.opacity(0.45)) }
            Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Timed lyrics that follow the song: the current line bright with a soft glow, the rest dimmed
/// (and, further away, very slightly blurred) — click a line to jump there.
///
/// Not a ScrollView: asking the Mac's scroll view to scroll to a line ignores SwiftUI animation and
/// snaps. Instead the lines are one column moved by an animated offset, so following the song is a
/// spring glide. Scrolling by hand (trackpad or wheel) moves the column directly; a few seconds
/// after you stop, it glides back to the line being sung.
private struct SyncedLyricsView: View {
    let model: PreviewPlayerModel
    let lines: [LyricLine]
    @State private var current: Int? = nil
    @State private var frames: [Int: CGRect] = [:]     // each line's place in the column (from heights)
    private static let spacing: CGFloat = 18
    @State private var anchorY: CGFloat = 0             // column y that sits at the reading line
    @State private var manualOffset: CGFloat = 0        // how far the reader has scrolled away
    @State private var manual = false
    @State private var manualUntil: Date = .distantPast

    /// Where the sung line sits, as a fraction of the panel's height.
    private static let readingLine: CGFloat = 0.36
    private static let glide = Animation.spring(response: 0.75, dampingFraction: 0.9)

    /// A gap worth showing the breathing dots for: an empty line, or a long intro.
    private var introGap: Bool { (lines.first?.time ?? 0) > 3 }

    var body: some View {
        if renderMode {
            // The offscreen renderer can't draw a ScrollView: lay the lines out flat, mid-song.
            VStack(alignment: .leading, spacing: 18) {
                Color.clear.frame(height: 40)
                ForEach(lines.indices, id: \.self) { i in line(i) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        } else {
            live
        }
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            if introGap {
                BreathingDots(active: current == nil).modifier(MeasureLine(index: -1))
            }
            ForEach(lines.indices, id: \.self) { i in
                line(i).modifier(MeasureLine(index: i))
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var live: some View {
        GeometryReader { geo in
            let shift = geo.size.height * Self.readingLine - anchorY + manualOffset
            column
                .offset(y: shift)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                // The column hangs far outside the panel; only this viewport-sized layer takes clicks.
                .allowsHitTesting(false)
                .overlay {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .local) { p in tap(atColumnY: p.y - shift) }
                }
        }
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                                     .init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .background(ScrollWheelCatcher { scrolled(by: $0) })
        .onPreferenceChange(LineHeightsKey.self) { h in
            Task { @MainActor in measured(h) }
        }
        .onChange(of: current) { _, idx in follow(idx) }
        .onAppear { current = LRC.currentIndex(lines, at: model.audioTime) }
        // Poll the true playhead (the bar's 4×/s tick is too coarse to land a line on the beat),
        // but only touch state when the line actually changes.
        .task(id: lines.count) {
            while !Task.isCancelled {
                let idx = LRC.currentIndex(lines, at: model.audioTime + 0.15)   // a hair early reads as on time
                if idx != current { current = idx }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
        // A few seconds after the reader stops scrolling, glide back to the sung line.
        .task(id: manualUntil) {
            guard manual else { return }
            let wait = manualUntil.timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 1.0, dampingFraction: 1)) { manualOffset = 0; manual = false }
        }
    }

    private func targetY(_ idx: Int?) -> CGFloat? { frames[idx ?? (introGap ? -1 : 0)]?.midY }

    /// Layout changed (first appearance, a resize, a line rewrapping): re-pin without animating.
    private func measured(_ heights: [Int: CGFloat]) {
        // Stack the heights in column order (intro dots, then lines) to get each line's place.
        var f: [Int: CGRect] = [:], top: CGFloat = 0
        for k in heights.keys.sorted() {
            let h = heights[k]!
            f[k] = CGRect(x: 0, y: top, width: 1, height: h)
            top += h + Self.spacing
        }
        guard f != frames else { return }
        frames = f
        if let y = targetY(current) {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) {
                if manual { manualOffset += y - anchorY }
                anchorY = y
            }
        }
    }

    private func follow(_ idx: Int?) {
        guard let y = targetY(idx) else { return }
        if manual {
            // Hold still while they're reading elsewhere; the glide home happens on its own.
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { manualOffset += y - anchorY; anchorY = y }
        } else {
            withAnimation(Self.glide) { anchorY = y }
        }
    }

    private func scrolled(by dy: CGFloat) {
        guard let lo = frames.values.map(\.midY).min(), let hi = frames.values.map(\.midY).max() else { return }
        manual = true
        manualUntil = Date().addingTimeInterval(3.5)
        // Keep some line within reach of the reading line: no scrolling off into empty space.
        manualOffset = min(max(manualOffset + dy, anchorY - hi), anchorY - lo)
    }

    private func tap(atColumnY y: CGFloat) {
        guard let i = frames.filter({ $0.key >= 0 && ($0.value.minY - 9 ... $0.value.maxY + 9).contains(y) })
                .map(\.key).first else { return }
        seek(to: lines[i].time)
    }

    @ViewBuilder private func line(_ i: Int) -> some View {
        let text = lines[i].text
        let now = renderMode ? 3 : current     // render: a fixed mid-song moment
        let isCurrent = now == i
        if text.isEmpty {
            // An instrumental break inside the song.
            BreathingDots(active: isCurrent)
        } else {
            let distance = abs(i - (now ?? -1))
            Text(text)
                .font(.system(size: 23, weight: .bold, design: .rounded))
                .foregroundStyle(.white.opacity(isCurrent ? 1 : (i < (now ?? -1) ? 0.30 : 0.42)))
                // The little joy: the sung line glows softly, like light through the letters.
                .shadow(color: .white.opacity(isCurrent ? 0.55 : 0), radius: isCurrent ? 9 : 0)
                .shadow(color: .white.opacity(isCurrent ? 0.25 : 0), radius: isCurrent ? 22 : 0)
                // Depth while following; crisp while you're reading by hand.
                .blur(radius: manual ? 0 : (distance >= 3 ? 1.2 : (distance == 2 ? 0.5 : 0)))
                .scaleEffect(isCurrent ? 1 : 0.95, anchor: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: isCurrent)
                .animation(.easeOut(duration: 0.4), value: distance)
        }
    }

    private func seek(to time: Double) {
        guard model.duration > 0 else { return }
        // A click means "take me there", so follow again from wherever they'd scrolled to.
        manualUntil = .distantPast
        withAnimation(Self.glide) { manual = false; manualOffset = 0 }
        model.seek(toFraction: time / model.duration)
        current = LRC.currentIndex(lines, at: time + 0.15)
    }
}

/// Three dots that breathe in sequence while the music has no words — and sit dim otherwise.
private struct BreathingDots: View {
    let active: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 9) {
                ForEach(0..<3, id: \.self) { k in
                    let phase = active ? (sin(t * 3 - Double(k) * 0.7) + 1) / 2 : 0
                    Circle().fill(.white.opacity(active ? 0.45 + 0.55 * phase : 0.3))
                        .frame(width: 9, height: 9)
                        .scaleEffect(active ? 0.8 + 0.35 * phase : 0.8)
                        .shadow(color: .white.opacity(active ? 0.5 * phase : 0), radius: 6)
                }
            }
        }
        .frame(height: 26)
        .padding(.vertical, 4)
    }
}

/// Untimed lyrics: just the words, comfortably set, with a note that they won't follow along.
private struct PlainLyricsView: View {
    let text: String
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                Label("Not synced to the song", systemImage: "clock.badge.xmark")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                Text(text)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineSpacing(6)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
    }
}

/// Reports a lyric line's height. Only sizes: a frame in the column's coordinate space is reported
/// mid-animation (it moves with the glide), and re-pinning to it fought the glide — a visible jolt.
private struct MeasureLine: ViewModifier {
    let index: Int
    func body(content: Content) -> some View {
        content.background(GeometryReader { g in
            Color.clear.preference(key: LineHeightsKey.self, value: [index: g.size.height])
        })
    }
}

private struct LineHeightsKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Hands trackpad / mouse-wheel scrolling over the view it sits behind to `onScroll` (points;
/// positive moves the content down). It never takes clicks itself.
private struct ScrollWheelCatcher: NSViewRepresentable {
    let onScroll: (CGFloat) -> Void
    func makeNSView(context: Context) -> CatcherView {
        let v = CatcherView(); v.onScroll = onScroll; return v
    }
    func updateNSView(_ v: CatcherView, context: Context) { v.onScroll = onScroll }

    final class CatcherView: NSView {
        var onScroll: ((CGFloat) -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                let inside = e.window != nil && e.window === self?.window
                    && (self.map { $0.bounds.contains($0.convert(e.locationInWindow, from: nil)) } ?? false)
                guard inside else { return e }
                // Trackpads report points; a clicky wheel reports lines.
                let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 16
                MainActor.assumeIsolated { self?.onScroll?(dy) }
                return nil
            }
        }
    }
}

/// A translucent button for use over the blurred cover.
struct GlassButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(.white.opacity(configuration.isPressed ? 0.28 : 0.16), in: Capsule())
    }
}
