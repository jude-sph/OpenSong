import SwiftUI

/// True when rendering screens offscreen (OPENSONG_RENDER=1). ImageRenderer can't
/// rasterize ScrollView content or AppKit-backed controls, so those fall back to
/// static equivalents while rendering. The real app uses the interactive versions.
let renderMode = ProcessInfo.processInfo.environment["OPENSONG_RENDER"] == "1"

/// ScrollView in the app; a plain stack while rendering (so content rasterizes).
struct ScrollOrStack<C: View>: View {
    var alignment: HorizontalAlignment = .center
    @ViewBuilder var content: C
    var body: some View {
        if renderMode {
            // Trailing spacer so render-mode content top-aligns like the real ScrollView
            // (otherwise a maxHeight frame vertically-centers it → spurious gaps).
            VStack(alignment: alignment, spacing: 0) { content; Spacer(minLength: 0) }
        } else {
            // LazyVStack so off-screen rows don't run their artwork-extraction .task.
            ScrollView { LazyVStack(alignment: alignment, spacing: 0) { content } }
        }
    }
}

/// A `ScrollOrStack` whose scroll position lives outside the view (in the store), so a list that is
/// torn down when you open one of its rows comes back scrolled to where you left it. The content's
/// ForEach ids must be the same type as `position`.
struct RememberedScrollList<C: View>: View {
    @Binding var position: String?
    @ViewBuilder var content: C
    var body: some View {
        if renderMode {
            VStack(alignment: .leading, spacing: 0) { content; Spacer(minLength: 0) }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { content }.scrollTargetLayout()
            }
            .scrollPosition(id: $position, anchor: .top)
        }
    }
}

/// The trailing status of a playlist row in the Apple Music / Spotify lists. Tracks already in
/// Pending are still "missing" (not owned yet), so the button must count only what's left to add —
/// otherwise it keeps offering "Add N" after you've clicked it and looks like it did nothing.
struct CollectionPendingStatus: View {
    let missing: Int          // not owned
    let pending: Int          // of those, already in Pending
    let add: () -> Void
    @Environment(\.theme) private var theme
    var body: some View {
        if missing == 0 {
            Label("Complete", systemImage: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(theme.green)
        } else if pending < missing {
            Button(pending == 0 ? "Add \(missing) to Pending" : "Add \(missing - pending) more to Pending", action: add)
                .buttonStyle(AccentButton())
        } else {
            Label("\(pending) in Pending", systemImage: "clock.fill").font(.system(size: 12)).foregroundStyle(theme.amber)
        }
    }
}

/// Custom segmented control (matches the design; renders offscreen unlike Picker).
struct SegmentedControl<T: Hashable>: View {
    let options: [(label: String, value: T)]
    @Binding var selection: T
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { opt in
                let on = opt.value == selection
                Button { selection = opt.value } label: {
                    Text(opt.label)
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).frame(height: 22)
                        .background(on ? theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(on ? theme.accentText : theme.text2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(theme.chip, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Custom switch (Toggle(.switch) renders as a placeholder offscreen; also matches
/// the design's 38×22 track / 18px knob).
struct SwitchToggle: View {
    @Binding var isOn: Bool
    @Environment(\.theme) private var theme
    var body: some View {
        Button { isOn.toggle() } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? theme.accent : theme.track).frame(width: 38, height: 22)
                Circle().fill(.white).frame(width: 18, height: 18).padding(2)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A labeled setting row with a trailing switch.
struct ToggleRow: View {
    let label: String
    @Binding var isOn: Bool
    @Environment(\.theme) private var theme
    var body: some View {
        HStack {
            Text(label).font(.system(size: 12.5)).foregroundStyle(theme.text)
            Spacer()
            SwitchToggle(isOn: $isOn)
        }
    }
}

/// A draggable bar (scrubber / volume). Custom so it works live AND renders offscreen.
struct DragBar: View {
    var value: Double            // 0...1
    var onChange: (Double) -> Void
    var height: CGFloat = 4
    var knob: Bool = true
    @Environment(\.theme) private var theme
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let frac = max(0, min(1, value))
            ZStack(alignment: .leading) {
                Capsule().fill(theme.track).frame(height: height)
                Capsule().fill(theme.accent).frame(width: frac * w, height: height)
                if knob {
                    Circle().fill(.white).frame(width: height * 2.6, height: height * 2.6)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                        .offset(x: frac * w - height * 1.3)
                }
            }
            .frame(height: max(height * 2.6, 12))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                onChange(min(1, max(0, g.location.x / max(1, w))))
            })
        }
        .frame(height: max(height * 2.6, 12))
    }
}

/// Custom progress bar (ProgressView renders as a placeholder offscreen).
struct ProgressBar: View {
    var value: Double
    @Environment(\.theme) private var theme
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.track)
                Capsule().fill(theme.accent).frame(width: max(0, min(1, value)) * geo.size.width)
            }
        }
        .frame(height: 4)
    }
}

/// "Replacing" pill for a track marked to be swapped for a new version — on its library row and
/// its Pending row. One line, never squeezed: the title beside it truncates instead.
struct ReplacingTag: View {
    var onAccent = false          // on a selected (accent-filled) row
    /// Icon only — for the library's narrow title column, where words would crowd out the title.
    var compact = false
    @Environment(\.theme) private var theme
    var body: some View {
        let fg = onAccent ? theme.selText : (theme.dark ? theme.green : theme.accent)
        if compact {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(fg)
                .frame(width: 18, height: 18)
                .background(fg.opacity(onAccent ? 0.22 : 0.14), in: Circle())
                .fixedSize()
        } else {
            full(fg)
        }
    }

    private func full(_ fg: Color) -> some View {
        Label("Replacing", systemImage: "arrow.triangle.2.circlepath")
            .labelStyle(TightLabel())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(fg.opacity(onAccent ? 0.22 : 0.13), in: Capsule())
            .fixedSize()
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title }
    }
}
