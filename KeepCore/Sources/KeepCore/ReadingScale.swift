import Foundation

/// How large the app draws its text: a multiplier of the sizes in `Theme.Size`. 1 is the size of
/// tokens.css, and what every device starts at. A hardware keyboard moves it one step at a time
/// (⌘+ and ⌘−) and puts it back (⌘0); nothing else changes it, so a phone without a keyboard always
/// draws at 1. It is kept on this device only (`KeepStore.readingScale`).
public enum ReadingScale {
    /// The steps, smallest first. Neighbours are 10 to 15 percent apart, so one press is a change the
    /// eye sees; 1.25 is among them. Two steps below the standard, six above.
    public static let steps: [Double] = [0.8, 0.9, 1.0, 1.1, 1.25, 1.4, 1.6, 1.8, 2.0]

    public static let standard: Double = 1.0
    public static var smallest: Double { steps[0] }
    public static var largest: Double { steps[steps.count - 1] }

    /// Text in a place of fixed width (the names under the four entries, the day numbers of the large
    /// month) stops growing here, where it still fits; everything else goes on to `largest`.
    public static let fixedWidthLimit: Double = 1.5

    public enum Change: String, Sendable, CaseIterable {
        case larger, smaller, standard
    }

    /// The step nearest to `value`. What was stored may come from a build with other steps, or be no
    /// number at all: that is the standard.
    public static func nearest(_ value: Double) -> Double {
        guard value.isFinite, value > 0 else { return standard }
        return steps.min { abs($0 - value) < abs($1 - value) } ?? standard
    }

    /// `scale` after one press. At either end a further press changes nothing.
    public static func apply(_ change: Change, to scale: Double) -> Double {
        let i = steps.firstIndex(of: nearest(scale)) ?? steps.firstIndex(of: standard) ?? 0
        switch change {
        case .larger: return steps[min(i + 1, steps.count - 1)]
        case .smaller: return steps[max(i - 1, 0)]
        case .standard: return standard
        }
    }

    /// One key that changes the size, always with ⌘: the character the key types, and whether ⇧ is held.
    public struct Shortcut: Equatable, Sendable {
        public let input: String
        public let shift: Bool
        public let change: Change

        public init(input: String, shift: Bool = false, change: Change) {
            self.input = input
            self.shift = shift
            self.change = change
        }
    }

    /// Every key that changes the size. The plus sign is on the `=` key of the common keyboards and needs
    /// ⇧ there, so ⌘= and ⌘⇧= both make the text larger; a keyboard with a key of its own for `+` sends `+`
    /// without ⇧. The same press is reported either as the key's own character with ⇧ or as the shifted
    /// character, so both spellings are listed. One press matches one of them, and is one step.
    public static let shortcuts: [Shortcut] = [
        Shortcut(input: "=", change: .larger),
        Shortcut(input: "=", shift: true, change: .larger),
        Shortcut(input: "+", change: .larger),
        Shortcut(input: "+", shift: true, change: .larger),
        Shortcut(input: "-", change: .smaller),
        Shortcut(input: "0", change: .standard),
    ]

    /// What a press of `input` with ⌘ (and ⇧ when `shift`) does, or nil when it is not one of the keys.
    public static func change(input: String, shift: Bool) -> Change? {
        shortcuts.first { $0.input == input && $0.shift == shift }?.change
    }

    // MARK: kept on the device

    static let defaultsKey = "readingScale"

    /// The scale kept in `defaults`. Nothing kept is the standard.
    public static func stored(in defaults: UserDefaults) -> Double {
        (defaults.object(forKey: defaultsKey) as? Double).map(nearest) ?? standard
    }

    /// Keeps `scale` (its nearest step) in `defaults`. The standard is kept as nothing.
    public static func store(_ scale: Double, in defaults: UserDefaults) {
        let step = nearest(scale)
        if step == standard { defaults.removeObject(forKey: defaultsKey) } else { defaults.set(step, forKey: defaultsKey) }
    }
}
