import SwiftUI

@main
struct GlossmarkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Arayüz çentik panelidir (NotchController). Menü çubuğu ve Dock ikonu yok.
        // Ayarlar ekranı M7'de buraya gelecek.
        SwiftUI.Settings { EmptyView() }
    }
}
