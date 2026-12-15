# Ribbon güvenlik kuralları

Varsayılan karar **reddet**. Ribbon sadece Kindle sayfasını görür. Başka hiçbir şeyi görmez, okumaz, göndermez.

## 1. Ekran yakalama (`Capture/CaptureGuard.swift`)
- Sadece tek bir pencere yakalanır: `SCContentFilter(desktopIndependentWindow:)`. Ekranın geri kalanı görüntüye girmez.
- Pencerenin uygulaması `CaptureGuard.isAllowedKindle` kontrolünden geçmelidir:
  - Uygulama adı "Kindle" içermeli.
  - Bundle id `com.amazon.` ile başlamalı.
  - Bundle id reddedilenler listesinde olmamalı.
- Reddedilenler listesi (adı "Kindle" olsa bile): Passwords, Keychain Access, System Settings, 1Password (7 ve 8), Bitwarden, Dashlane, LastPass, KeePassXC, KeePassium, Enpass, Proton Pass, NordPass, RoboForm, Keeper.
- Ekran görüntüleri diske yazılmaz ve hiçbir yere gönderilmez.

### Sadece Kindle for Mac (2026-12-14 kullanıcı kararı)
- Kindle web desteği kaldırıldı. Ribbon hiçbir tarayıcı penceresini yakalamaz ve tarayıcılarla AppleScript ile konuşmaz.
- Ribbon'ın gördüğü tek görüntü Kindle for Mac penceresinin içeriğidir. Paradev, IDE'ler, terminaller, tarayıcılar, editörler ve diğer tüm pencereler görüntüye girmez. Kindle penceresinin üstünde başka bir pencere olsa bile o pencere görüntüye girmez (`desktopIndependentWindow`).
- Pencere listesi (`SCShareableContent`) sistemden tüm pencerelerle gelir. Liste hemen uygulamaya göre süzülür. Kindle dışındaki pencerelerin başlığı okunmaz, saklanmaz.
- Yakalamadan hemen önce pencerenin sahibi `CaptureGuard` ile bir kez daha denetlenir.
- Daha önce verilen tarayıcı otomasyon izni `tccutil reset AppleEvents` ile geri alındı.

## 2. Claude çağrıları (`Claude/ClaudeCLI.swift`)
- Claude'a sadece OCR ile okunan sayfa metni gider.
- `claude` süreci boş bir dizinde çalışır: `~/Library/Application Support/Ribbon/claude-cwd`.
- Bayraklar (hepsi `claude --help` ile doğrulandı):
  - `--safe-mode`: CLAUDE.md, hook, plugin, skill, MCP kapalı.
  - `--setting-sources ""`: ayar dosyaları yüklenmez.
  - `--strict-mcp-config` + boş `--mcp-config`: MCP yok.
  - `--tools ""`: hiçbir araç yok. Claude dosya okuyamaz, komut çalıştıramaz, web'e çıkamaz.
  - `--permission-prompts none`: izin isteyen her şey otomatik reddedilir.
  - `--no-session-persistence`: oturum diske yazılmaz.
- Alt sürecin ortamından `CLAUDECODE` ve `CLAUDE_CODE_*` değişkenleri silinir.

## 3. Sonraki aşamalarda uygulanacak kurallar
- **M1/M4 — gizli bilgi süzgeci:** OCR metninde şifre, API anahtarı (`sk-…`, `AKIA…`, `ghp_…`), özel anahtar (`BEGIN … PRIVATE KEY`), kart numarası gibi kalıplar varsa o sayfa Claude'a **gönderilmez**. Sadece yerel alt çizgi çalışır.
- **M6 — önbellek:** Önbelleğe sadece Claude cevabı ve sayfa hash'i yazılır. Ham ekran görüntüsü yazılmaz.
- Loglara sayfa metni, transkript veya kişisel bilgi yazılmaz (`privacy: .private`).

## 4. Geliştirme ortamı (`.claude/settings.json`)
Bu projede çalışan Claude Code oturumları için `permissions.deny` kuralları:
- `.env`, credential, secret, password, `.pem`, `.key`, `.p12`, `.p8`, SSH anahtarları okunamaz.
- `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.netrc`, `~/.npmrc`, `~/.config/gh`, Claude kimlik dosyaları okunamaz.
- Keychain, 1Password, Passwords ve Bitwarden veri klasörleri okunamaz.
- `security find-*-password`, `security dump-keychain`, `op`, `bw`, `printenv`, `env` komutları çalışmaz.
- Gmail ve Slack MCP araçları bu projede kapalı.

### Kart görünürlüğü (2026-12-14)
Başka bir uygulama odağı alınca kart hemen gizlenmez. Ribbon, Kindle penceresinin üstündeki
pencerelerin sadece **katmanını, sahip PID'sini ve çerçevesini** okur. Başlık, ad ve içerik okunmaz.
Kindle'ın %25'inden fazlası örtülüyse kart ve vurgu gizlenir. Yakalama kuralı değişmedi: görüntü
yine sadece Kindle penceresinden alınır.

### Harita (M5, 2026-12-15)
Soru bir yer hakkındaysa Ribbon Apple Haritalar'a (`MKLocalSearch`) sadece Claude'un döndürdüğü yer adını gönderir, örneğin "Las Vegas, Nevada, USA". Sayfa metni, soru ve görüntü gönderilmez. Sonuç bellekte önbelleklenir, diske yazılmaz.

### Kart numarası kuralı (2026-12-15)
Rakam dizilerinde 13–19 haneli her pencere Luhn ile denenir (şüphede engelle). Kart ağına bakılmaz, yani bilinmeyen ağlar da yakalanır. Sadece iki muafiyet var: pencerenin en az (uzunluk − 3) hanesi 4 haneli yıl gruplarından geliyorsa (grafik ekseni: "$0 2000 2005 2010 2015") ve 978/979 ile başlayan 13 haneli pencere (ISBN-13). Sebep: kitaptaki bir grafiğin yıl ekseni gizli bilgi sanılıyordu. Önce denenen "kart başlangıcı (IIN) iste" kuralı otomatik güvenlik incelemesinde reddedildi, çünkü Maestro, Mir, UATP ve Troy kartlarını kaçırıyordu.

### Ekran kayıtlarında görünürlük (2026-12-15)
Ribbon panelleri varsayılan olarak `sharingType = .none` ile başka uygulamaların ekran kayıtlarından ve ekran paylaşımından gizlidir. Kullanıcı Ayarlar'dan "Show Ribbon in screen recordings" seçeneğini açarsa `.readOnly` olur (tanıtım videosu için). Ribbon'ın kendi Kindle yakalaması bu ayardan etkilenmez: `SCContentFilter(desktopIndependentWindow:)` yalnızca Kindle penceresini alır.
