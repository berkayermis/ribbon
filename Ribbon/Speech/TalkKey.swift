import AppKit
import CoreGraphics

/// Bas-konuş tuşu. Kullanıcı Ayarlar'dan seçer; varsayılan Shift.
/// - `modifier`: tek başına basılı tutulan bir değiştirici (Shift, Option, Control, Command, fn).
/// - `key`: tek başına basılı tutulan normal bir tuş (ör. F5).
/// Tuş durumu `CGEventSource` ile okunur; hangi harflerin yazıldığı okunmaz.
struct TalkKey: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case modifier, key }

    var kind: Kind
    var keyCode: UInt16
    /// Sadece `modifier` için: `CGEventFlags` ham değeri.
    var flag: UInt64

    static let shift = TalkKey(kind: .modifier, keyCode: 56, flag: CGEventFlags.maskShift.rawValue)

    /// Kindle'da sayfa çeviren veya Ribbon'ın kullandığı tuşlar seçilemez.
    /// Space 49, Return 36, Tab 48, Delete 51, Esc 53, oklar 123–126, Enter (keypad) 76.
    static let reservedKeyCodes: Set<UInt16> = [49, 36, 48, 51, 53, 76, 123, 124, 125, 126]

    /// Değiştirici tuş kodları → bayrak. Sol ve sağ tuş aynı bayrağı paylaşır.
    static let modifierFlags: [UInt16: CGEventFlags] = [
        56: .maskShift, 60: .maskShift,
        59: .maskControl, 62: .maskControl,
        58: .maskAlternate, 61: .maskAlternate,
        55: .maskCommand, 54: .maskCommand,
        63: .maskSecondaryFn,
    ]

    static let allModifiers: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn]

    /// Kayıt sırasında basılan tuştan bir `TalkKey` üretir. Seçilemeyen tuşta `nil`.
    static func from(keyCode: UInt16, isModifierEvent: Bool) -> TalkKey? {
        if let flag = modifierFlags[keyCode] {
            return TalkKey(kind: .modifier, keyCode: keyCode, flag: flag.rawValue)
        }
        guard !isModifierEvent, !reservedKeyCodes.contains(keyCode) else { return nil }
        return TalkKey(kind: .key, keyCode: keyCode, flag: 0)
    }

    var displayName: String {
        switch kind {
        case .modifier:
            switch CGEventFlags(rawValue: flag) {
            case .maskShift: return "⇧ Shift"
            case .maskControl: return "⌃ Control"
            case .maskAlternate: return "⌥ Option"
            case .maskCommand: return "⌘ Command"
            case .maskSecondaryFn: return "fn"
            default: return "?"
            }
        case .key:
            return Self.keyNames[keyCode] ?? Self.characterName(keyCode) ?? "Key \(keyCode)"
        }
    }

    /// Kısa ad: "Shift", "F5". Cümle içinde kullanılır.
    var shortName: String {
        displayName.split(separator: " ").last.map(String.init) ?? displayName
    }

    // MARK: - Durum

    enum State: Equatable { case alone, withOthers, released }

    /// Birim testli saf karar: tuş tek başına mı basılı?
    func evaluate(flags: CGEventFlags, keyIsDown: Bool) -> State {
        let relevant = flags.intersection(Self.allModifiers)
        switch kind {
        case .modifier:
            let mine = CGEventFlags(rawValue: flag)
            guard relevant.contains(mine) else { return .released }
            return relevant.subtracting(mine).isEmpty ? .alone : .withOthers
        case .key:
            guard keyIsDown else { return .released }
            return relevant.isEmpty ? .alone : .withOthers
        }
    }

    // MARK: - Adlar

    private static let keyNames: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        50: "`", 10: "§", 117: "⌦", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down",
    ]

    /// Klavye düzenine göre tuşun karakteri (ör. "Q").
    private static func characterName(_ keyCode: UInt16) -> String? {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let ns = NSEvent(cgEvent: event),
              let chars = ns.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines),
              !chars.isEmpty else { return nil }
        return chars.uppercased()
    }
}
