# Glossmark güvenlik kuralları

Varsayılan karar **reddet**. Glossmark sadece Kindle sayfasını görür. Başka hiçbir şeyi görmez, okumaz, göndermez.

## 1. Ekran yakalama (`Capture/CaptureGuard.swift`)
- Sadece tek bir pencere yakalanır: `SCContentFilter(desktopIndependentWindow:)`. Ekranın geri kalanı görüntüye girmez.
- Pencerenin uygulaması `CaptureGuard.isAllowedKindle` kontrolünden geçmelidir:
  - Uygulama adı "Kindle" içermeli.
  - Bundle id `com.amazon.` ile başlamalı.
  - Bundle id reddedilenler listesinde olmamalı.
- Reddedilenler listesi (adı "Kindle" olsa bile): Passwords, Keychain Access, System Settings, 1Password (7 ve 8), Bitwarden, Dashlane, LastPass, KeePassXC, KeePassium, Enpass, Proton Pass, NordPass, RoboForm, Keeper.
- Ekran görüntüleri diske yazılmaz ve hiçbir yere gönderilmez.

### Kindle web (tarayıcı)
- Desteklenen tarayıcılar: Safari, Chrome, Brave, Edge. Firefox desteklenmez (sekme adresi vermez). Arc desteklenmez (sekme başlıkları kenar çubuğunda, kırpılamaz).
- Pencere kimliği çerçeveyle eşleşir. Aynı tarayıcıda aynı çerçevede birden fazla pencere varsa yakalama yapılmaz (fail closed). Yakalamadan sonra da aynı kontrol tekrarlanır.
- Tarayıcı arayüzünün sınırı bulunamazsa (kırpma yok ve adres satırı yok) OCR sonucu atılır (fail closed).
- Sadece çalışan tarayıcılara sorulur. Kapalı tarayıcı başlatılmaz.
- AppleScript sadece pencerelerin **görünen sekme adresine** bakar. Adres `https://read.amazon.` ile başlamıyorsa hiçbir şey döndürmez. Başka sekmelerin adresi, başlığı veya içeriği tarayıcıdan çıkmaz. Sayfada JavaScript çalıştırılmaz.
- `KindleURLPolicy`: `https` şart, alan adı listede tam eşleşmeli (`read.amazon.com`, `read.amazon.co.uk`, …). Alt alan adı, port, kullanıcı adı/şifre içeren adres reddedilir. `read.amazon.com.evil.com` reddedilir.
- Adres yolunda veya sorgusunda giriş/hesap işareti (`signin`, `login`, `/ap/`, `auth`, `password`, `account`, `otp`, `verify`, …) varsa sekme yakalanmaz, alan adı doğru olsa bile.
- OCR metninde giriş sayfası işareti ("password", "şifre", "verification code", "sign in … email/account") veya gizli bilgi kalıbı varsa sayfanın metni ve kutuları hemen silinir. Bellekte sadece "gizli bilgi algılandı" işareti kalır. (2026-12-14: Kindle web giriş sayfası `read.amazon.*` altında açıldı ve "Show password" açıkken okundu. Metin loglanmadı, diske yazılmadı, gönderilmedi; bu iki kural o olaydan sonra eklendi.)
- **M1 kuralı:** Web penceresinde her yakalamadan önce ve sonra sekme adresi yeniden denetlenir. Kullanıcı arada sekme değiştirdiyse görüntü atılır, OCR çalışmaz.

## 2. Claude çağrıları (`Claude/ClaudeCLI.swift`)
- Claude'a sadece OCR ile okunan sayfa metni gider.
- `claude` süreci boş bir dizinde çalışır: `~/Library/Application Support/Glossmark/claude-cwd`.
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
