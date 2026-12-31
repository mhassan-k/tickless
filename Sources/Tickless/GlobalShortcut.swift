import AppKit
import Carbon.HIToolbox
import TicklessCore

/// One keyboard shortcut that works in every app. macOS needs no permission for this kind.
final class GlobalShortcut {
    private static let signature: OSType = 0x5443_4B4C // "TCKL"
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let pressed: @MainActor () -> Void

    /// `keyCode` and `modifiers` are Carbon values. Nil when macOS refuses the shortcut.
    init?(keyCode: Int, modifiers: Int, pressed: @escaping @MainActor () -> Void) {
        self.pressed = pressed
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { shortcut.pressed() }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard installed == noErr,
              RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: Self.signature, id: 1),
                                  GetApplicationEventTarget(), 0, &hotKey) == noErr else { return nil }
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}

/// The shortcuts offered for the quick bar.
enum QuickShortcut: String, CaseIterable, Identifiable {
    case controlCommandT, optionShiftSpace, controlShiftSpace, off
    var id: String { rawValue }

    var label: String {
        switch self {
        case .controlCommandT: return "⌃⌘T"
        case .optionShiftSpace: return "⌥⇧Space"
        case .controlShiftSpace: return "⌃⇧Space"
        case .off: return L("Off")
        }
    }

    func register(_ pressed: @escaping @MainActor () -> Void) -> GlobalShortcut? {
        switch self {
        case .controlCommandT: return GlobalShortcut(keyCode: kVK_ANSI_T, modifiers: controlKey | cmdKey, pressed: pressed)
        case .optionShiftSpace: return GlobalShortcut(keyCode: kVK_Space, modifiers: optionKey | shiftKey, pressed: pressed)
        case .controlShiftSpace: return GlobalShortcut(keyCode: kVK_Space, modifiers: controlKey | shiftKey, pressed: pressed)
        case .off: return nil
        }
    }
}
