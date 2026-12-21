import Foundation
import Testing
@testable import TicklessCore

@Suite struct AppColorsTests {
    @Test func anAppAsksForTheSameSlotEveryTime() {
        let slot = AppColors.preferredSlot(for: "com.apple.dt.Xcode", slots: 8)
        #expect(slot == AppColors.preferredSlot(for: "com.apple.dt.Xcode", slots: 8))
        #expect((0..<8).contains(slot))
        // FNV-1a of the empty string is its offset basis; this pins the hash itself.
        #expect(AppColors.stableHash("") == 0xcbf2_9ce4_8422_2325)
        #expect(AppColors.stableHash("a") == 0xaf63_dc4c_8601_ec8c)
    }

    @Test func appsOnOneDayNeverShareASlot() {
        let apps = Dictionary(uniqueKeysWithValues: (0..<8).map { ("app.\($0)", Double(100 - $0)) })
        let slots = AppColors.assign(seconds: apps, slots: 8)
        #expect(slots.count == 8)
        #expect(Set(slots.values).count == 8)
    }

    @Test func theBiggestAppKeepsItsOwnSlot() {
        let apps = ["com.apple.dt.Xcode": 5000.0, "com.apple.Safari": 900, "com.apple.mail": 60]
        let slots = AppColors.assign(seconds: apps, slots: 8)
        #expect(slots["com.apple.dt.Xcode"] == AppColors.preferredSlot(for: "com.apple.dt.Xcode", slots: 8))
    }

    @Test func smallestAppsGoWithoutWhenThereAreMoreAppsThanSlots() {
        let apps = Dictionary(uniqueKeysWithValues: (0..<11).map { ("app.\($0)", Double(1000 - $0)) })
        let slots = AppColors.assign(seconds: apps, slots: 8)
        #expect(slots.count == 8)
        #expect(slots["app.0"] != nil)
        #expect(slots["app.8"] == nil && slots["app.9"] == nil && slots["app.10"] == nil)
    }

    @Test func anAppWithoutAnIdentifierUsesItsName() {
        let named = Activity(id: 1, start: 0, end: 60, bundleID: "", app: "Preview", title: "", url: "", path: "",
                             projectID: nil, manual: false)
        let known = Activity(id: 2, start: 0, end: 60, bundleID: "com.apple.Preview", app: "Preview", title: "",
                             url: "", path: "", projectID: nil, manual: false)
        #expect(AppColors.key(for: named) == "Preview")
        #expect(AppColors.key(for: known) == "com.apple.Preview")
    }
}
