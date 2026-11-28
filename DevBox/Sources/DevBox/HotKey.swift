import AppKit
import Carbon

final class HotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var action: (() -> Void)?
    private(set) var shortcut: String?
    private let signature: OSType = 0x44564258 // DVBX

    init() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            var identifier = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard status == noErr, identifier.signature == manager.signature else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { manager.action?() }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
    }

    @discardableResult
    func start(shortcut: String = "<ctrl>+<alt>+<cmd>+i", action: @escaping () -> Void) -> Bool {
        guard let parsed = Self.parse(shortcut) else { return false }
        var reference: EventHotKeyRef?
        let identifier = EventHotKeyID(signature: signature, id: 1)
        let status = RegisterEventHotKey(parsed.keyCode, parsed.modifiers, identifier, GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else { return false }
        hotKeyRef = reference
        self.action = action
        self.shortcut = shortcut
        return true
    }

    @discardableResult
    func restart(shortcut: String, action: @escaping () -> Void) -> Bool {
        if self.shortcut == shortcut { self.action = action; return true }
        let oldShortcut = self.shortcut
        let oldAction = self.action
        stop()
        if start(shortcut: shortcut, action: action) { return true }
        if let oldShortcut, let oldAction { _ = start(shortcut: oldShortcut, action: oldAction) }
        return false
    }

    func stop() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
        shortcut = nil
    }

    deinit {
        stop()
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }

    private static func parse(_ shortcut: String) -> (keyCode: UInt32, modifiers: UInt32)? {
        let parts = shortcut.lowercased().replacingOccurrences(of: "<", with: "").replacingOccurrences(of: ">", with: "").split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let keyName = parts.last, let keyCode = keyCodes[keyName] else { return nil }
        var modifiers: UInt32 = 0
        if parts.contains("ctrl") || parts.contains("control") { modifiers |= UInt32(controlKey) }
        if parts.contains("alt") || parts.contains("option") { modifiers |= UInt32(optionKey) }
        if parts.contains("cmd") || parts.contains("command") { modifiers |= UInt32(cmdKey) }
        if parts.contains("shift") { modifiers |= UInt32(shiftKey) }
        return (UInt32(keyCode), modifiers)
    }

    private static let keyCodes: [String: Int] = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
        "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
        "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
        "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
        "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
        "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "space": kVK_Space, "return": kVK_Return, "enter": kVK_Return,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
        "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12
    ]
}
