import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Varsayılan: ⌥ Space basılı tut (PLAN §3). M7'de ayarlardan değiştirilebilir.
    static let pushToTalk = Self("pushToTalk", default: .init(.space, modifiers: [.option]))
}

/// Basılı tut, konuş, bırak. Carbon hotkey kullanır; Erişilebilirlik izni istemez.
@MainActor
enum PushToTalkHotkey {
    static func install(onDown: @escaping @MainActor () -> Void, onUp: @escaping @MainActor () -> Void) {
        KeyboardShortcuts.onKeyDown(for: .pushToTalk) { onDown() }
        KeyboardShortcuts.onKeyUp(for: .pushToTalk) { onUp() }
    }
}
