import Foundation

/// Arayüz yazıları kodda İngilizce yazılır. Türkçe çeviriler `tr.lproj/Localizable.strings` içindedir.
/// Ribbon macOS'un dilini izler: sistem İngilizceyse İngilizce, Türkçeyse Türkçe görünür.
func L(_ value: String.LocalizationValue) -> String {
    String(localized: value)
}
