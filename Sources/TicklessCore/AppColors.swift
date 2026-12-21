import Foundation

/// Which colour slot each app gets on the timeline.
///
/// An app asks for the same slot every day, worked out from its identifier, so Xcode is the
/// same colour on Monday and on Friday. Two apps that ask for the same slot on one day are
/// kept apart: the one with more time keeps it and the other moves to the next free slot.
/// When the day has more apps than slots, the smallest ones get none and are drawn neutral.
public enum AppColors {
    /// What stands for an app: its bundle identifier, or its name when it has none.
    public static func key(for activity: Activity) -> String {
        activity.bundleID.isEmpty ? activity.app : activity.bundleID
    }

    /// FNV-1a. Swift's own hashing changes on every launch, and a colour must not.
    static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// The slot an app asks for before anyone else is considered.
    public static func preferredSlot(for key: String, slots: Int) -> Int {
        Int(stableHash(key) % UInt64(max(1, slots)))
    }

    /// Slots for one day's apps, given the seconds each was in front.
    public static func assign(seconds: [String: Double], slots: Int) -> [String: Int] {
        guard slots > 0 else { return [:] }
        var taken = Set<Int>()
        var out: [String: Int] = [:]
        let ranked = seconds.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        for (key, _) in ranked where taken.count < slots {
            var slot = preferredSlot(for: key, slots: slots)
            while taken.contains(slot) { slot = (slot + 1) % slots }
            taken.insert(slot)
            out[key] = slot
        }
        return out
    }
}
