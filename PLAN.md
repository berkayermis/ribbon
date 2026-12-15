# Ribbon — Kindle için ekran üstü okuma asistanı (macOS)

> Ürün adı: **Ribbon** (gloss + bookmark). "Gloss", bir metindeki kelimenin kenar boşluğuna yazılan açıklamasıdır.
> Bundle id önerisi: `com.<senin-alanın>.ribbon`. Xcode target ve modül adı: `Ribbon`.
> Bu dosya, uygulamayı sıfırdan yazacak geliştiriciye (insan veya agent) yazıldı.
> Örnek sayfa: `fixtures/sample-page.png`. Kindle for Mac görünümünde, metni bu proje için yazılmış sahte bir sayfa. `tools/make-fixtures.swift` üretir. (İlk sürümde gerçek bir kitap sayfası kullanılıyordu; telif sebebiyle değiştirildi.)

---

## 1. Ürün tanımı

Kullanıcı Kindle for Mac'te İngilizce kitap okur. Ribbon arka planda çalışır.

1. Ribbon, Kindle penceresini sürekli okur. Her kelimeyi ve kelimenin ekrandaki yerini bilir.
2. Kullanıcı bir tuşu basılı tutar ve soru sorar. Örnek: *"What is DraftKings?"*
3. Ribbon, sayfadaki ilgili kelimenin altını hemen çizer.
4. Kindle'ın boş kenarında bir kart açılır. Kartta açıklama yazar.
5. Soru bir yer hakkındaysa kartta harita da gösterilir. Örnek: *"Where is Las Vegas located?"*
6. Kullanıcı sormasa da Ribbon her sayfadaki kişileri, yerleri, şirketleri ve kavramları bulur. Bunları ince noktalı çizgiyle işaretler.

Cevapları Claude üretir. Claude'a kullanıcının **kendi Claude aboneliği** ile erişilir, API anahtarı kullanılmaz (bkz. §5).

### v1 kapsamı
- Sadece macOS. Native Swift.
- Sadece Kindle for Mac. (Kindle web desteği 2026-12-14'te eklendi, aynı gün güvenlik nedeniyle kaldırıldı: Ribbon Kindle for Mac dışında hiçbir pencereyi görmez.)
- Ses girişi var, **ses çıkışı yok**. Cevaplar sadece yazı olarak gösterilir.
- Dinleme modu: **push-to-talk** (tuşa basılı tut, konuş, bırak).

### v1 dışında
- Sesli cevap (TTS), Windows, başka okuyucu uygulamaları (Books, PDF), Kindle web (tarayıcı), web araması, çok kullanıcılı dağıtım.

---

## 2. Teknoloji kararları

| Konu | Karar | Neden |
|---|---|---|
| Dil / UI | Swift 6, SwiftUI + AppKit | OCR, ses, harita ve overlay pencereleri Apple'ın kendi kütüphaneleri |
| Min. macOS | 14.0 (Sonoma) | `SCScreenshotManager` macOS 14 ile geldi |
| Ekran yakalama | ScreenCaptureKit (`SCShareableContent`, `SCContentFilter(desktopIndependentWindow:)`, `SCScreenshotManager.captureImage`) | Sadece Kindle penceresini yakalar. Ribbon'un kendi overlay'i görüntüye girmez |
| OCR | Vision `VNRecognizeTextRequest` (`.accurate`, dil `en-US`) | Kelime başına bounding box verir (`VNRecognizedText.boundingBox(for:)`) |
| Ses → metin | `SFSpeechRecognizer` + `AVAudioEngine`, `requiresOnDeviceRecognition = true` | Ücretsiz, cihaz üstü, hızlı. macOS 26+ varsa `SpeechAnalyzer`/`SpeechTranscriber` sonraki adımda denenebilir |
| Global kısayol | [`sindresorhus/KeyboardShortcuts`](https://github.com/sindresorhus/KeyboardShortcuts) (`onKeyDown` / `onKeyUp`) | Basılı tutma için keyDown/keyUp verir. Carbon hotkey kullanır, Accessibility izni istemez |
| Harita | MapKit: `MKLocalSearch` (yer adı → koordinat) + SwiftUI `Map` | Ücretsiz. Koordinatı LLM'den alma |
| Claude | Yerel `claude` CLI (Claude Code), kalıcı süreç, stream-json | Kullanıcının aboneliğini kullanır |
| Önbellek | SQLite (GRDB) veya `Application Support/Ribbon/` altında JSON | Aynı sayfa için Claude'a ikinci kez gitme |
| Dağıtım | Sandbox **kapalı**, Developer ID veya sabit dev sertifikası ile imza | Sandbox, `claude` sürecini başlatmayı engeller |

---

## 3. Mimari

```
┌──────────────────────── Ribbon.app (çentik paneli, Dock ikonu yok) ───────────────────────┐
│                                                                                           │
│  KindleWindowTracker ──► PageCapture ──► OCRService ──► PageModel (kelimeler + kutular)  │
│        │ (pencere frame)       │ (her ~700ms)              │                              │
│        │                       └─ görüntü değişmediyse OCR atla                           │
│        ▼                                                   ▼                              │
│  OverlayController ◄──────────────────────────── PageChangeDetector ──► Annotator        │
│   ├─ UnderlineLayer (click-through panel)                         (proaktif terimler)    │
│   └─ CardPanel (etkileşimli, non-activating panel)                        │              │
│        ▲                                                                  ▼              │
│        │                                                         ClaudeBridge (CLI)      │
│  QueryCoordinator ◄── SpeechService ◄── PushToTalkHotkey                  ▲              │
│        │  1) yerel eşleştirme → anında altı çiz                           │              │
│        └─ 2) Claude'a sor ───────────────────────────────────────────────┘              │
│           3) yer ise MapKit ile koordinat bul                                            │
│                                                                                           │
│  Cache (kitap + sayfa hash) · Settings · PermissionsOnboarding                           │
└───────────────────────────────────────────────────────────────────────────────────────────┘
```

### Modüller

**`NotchController`** (2026-12-14 kullanıcı kararı: menü çubuğu ikonu yerine)
- Ribbon'ın tek arayüzü MacBook ekranının çentiğine oturan siyah paneldir. Menü çubuğu ikonu yoktur.
- Kapalıyken çentik biçimindedir. Sağda küçük kitap simgesi durumu gösterir. Fareyle üstüne gelince çentikten sarı bir ayraç şerit sarkar: sayfa numarası ve kitapta ilerleme. Sorun olunca şerit turuncu olur. Şeride tıklayınca menü açılır (Kurulum, kelime kutuları, çıkış). (2026-12-15 kullanıcı kararı: "Ayraç şerit" konsepti.)
- Fareyle üstüne gelince açılır: Kindle durumu, claude durumu, eksik izinler, Kurulum / Yeniden ara / Çık.
- Sadece çentikli yerleşik ekranda görünür. Harici monitörde sahte çentik yoktur.
- M2'de dinleme göstergesi ve canlı transkript de bu panelde gösterilir.

**`KindleWindowTracker`**
- `SCShareableContent.excludingDesktopWindows(...)` ile pencereleri listele.
- Kindle'ı `owningApplication.applicationName` içinde "Kindle" arayarak bul. Bundle id'yi ilk çalıştırmada logla ve ayarlara kaydet. Bundle id'yi koda sabit yazma, sürüme göre değişebilir.
- Pencere frame'ini her yakalamada güncelle. Pencere taşınırsa veya boyutu değişirse overlay de taşınır.
- Kindle öne gelmediyse veya simge durumundaysa overlay'i gizle (`NSWorkspace.didActivateApplicationNotification`).

**`PageCapture`**
- `SCContentFilter(desktopIndependentWindow: kindleWindow)` + `SCStreamConfiguration` (genişlik/yükseklik = frame × backingScaleFactor).
- Aralık: ~700 ms. Ayrıca push-to-talk tuşuna basılınca hemen bir yakalama yap.
  - **M1 uygulaması:** 350 ms (Kindle bulunamazsa 2 sn). "Sayfa çevrilince 1 sn içinde" hedefi için: 350 ms bekleme + ~40 ms yakalama + ~320 ms OCR.
- Ucuz değişiklik kontrolü: görüntüyü 64×64 gri tona küçült, önceki ile fark al. Fark eşiğin altındaysa OCR çalıştırma.

**`OCRService`**
- `VNRecognizeTextRequest`, `recognitionLevel = .accurate`, `usesLanguageCorrection = false`, `recognitionLanguages = ["en-US"]`.
  - M1 ölçümü (fixture): dil düzeltmesi açık 830 ms, kapalı 318 ms. Anahtar terimler ikisinde de tam okunuyor. Bu yüzden kapalı.
- Her `VNRecognizedTextObservation` bir satırdır. Satırı kelimelere böl. Her kelime için `boundingBox(for: range)` al.
- Çıktı: `PageModel { words: [Word], lines: [Line], textBlockRect, fullText, hash }`.
  - `Word { index, text, normalized, rect (ekran koordinatı, AppKit), lineIndex }`.
- Üst başlık ("THE LONG BET") ve alt bilgi satırlarını ("Page 2 of 560", "mins left") ayır. Başlık → kitap adı. Alt bilgi → sayfa numarası. Ana metin bloğu = geri kalan satırlar.

**Koordinat dönüşümü (ilk hata kaynağı burası)**
- Vision kutuları normalize edilmiştir (0–1) ve orijini **sol alttadır**.
- `SCWindow.frame` global ekran koordinatıdır ve orijini **sol üstte**dir (CG).
- AppKit pencereleri orijini **ana ekranın sol altında** olan koordinat kullanır.
- Tek bir `CoordinateMapper` yaz. Retina ölçeğini ve çoklu monitörü test et.

**`PageChangeDetector`**
- `PageModel.hash` = normalize edilmiş ana metnin SHA-256 değeri. Hash değişince yeni sayfa olayı yayınla.
- Sayfa değişince: alt çizgileri temizle, açık kartı kapat (ayar ile değiştirilebilir), `Annotator`'ı tetikle.

**`PushToTalkHotkey` + `SpeechService`**
- Varsayılan kısayol: ~~⌥ Space~~ → **Shift'i tek başına basılı tut** (2026-12-14 kullanıcı kararı: Space Kindle'da sayfa çeviriyor, fn/globe dolu). 0,25 sn eşik; sadece Kindle öndeyken. `CGEventSource.flagsState` ile okunur, izin gerekmez. KeyboardShortcuts paketi şimdilik kullanılmıyor. Ayarlardan değiştirilebilir (M7).
- keyDown → mikrofonu aç, çentik panelinde "dinliyorum" göstergesi göster, canlı transkripti orada yaz.
- keyUp → 300 ms daha dinle (son kelime kesilmesin), sonra son transkripti `QueryCoordinator`'a ver.
- Transkript boşsa hiçbir şey yapma.
- Tanıma isteğine sayfadaki özel isimleri `contextualStrings` olarak ver. Bu, "DraftKings" gibi kelimelerin doğru tanınmasını sağlar.

**`QueryCoordinator`** (ana akış, §4'te ayrıntılı)

**`ClaudeBridge`** (§5)

**`Annotator`** (§6)

**`OverlayController`**
- `UnderlineLayer`: Kindle penceresiyle aynı frame'de, kenarlıksız `NSPanel`.
  - `ignoresMouseEvents = true`, `backgroundColor = .clear`, `level = .floating`.
  - `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]`. Kindle tam ekranda da çalışmalı (örnek ekran görüntüsü tam ekran).
  - İki çizim stili var: soru cevabı için kalın ve renkli alt çizgi, proaktif terimler için ince noktalı çizgi.
  - Çok satıra bölünen ifadeler için her satıra ayrı bir dikdörtgen çiz.
- `CardPanel`: `NSPanel`, stil `.nonactivatingPanel`. Kart açılınca Kindle odağı kaybetmemeli. Ok tuşuyla sayfa çevirme çalışmaya devam etmeli.
  - Yerleşim: metin bloğunun solundaki ve sağındaki boşluğu hesapla, geniş olanı seç. Kartı alt çizginin hizasına koy ve ekrandan taşırma.
  - Kartın üstünde ince bir çizgi altı çizili kelimeye bağlanır (isteğe bağlı, cilalama aşaması).
  - Kapatma: Esc, × düğmesi, sayfa değişimi veya yeni soru. (Sapma, 2026-12-14: kart dışına tıklama kartı kapatmaz. Kindle'a tıklayıp odağı geri almak kartı yok ediyordu.)
  - Görünüm ve yer (2026-12-15 kullanıcı kararı, "Ayraçtan inen"): kart sarı, çentikteki ayracın ucunda, ekranın ortasında asılı durur. Çentik yoksa menü çubuğunun altında. Kart açıkken çentiğe gelmek ayrıca ayraç açmaz.
  - Boşluk yoksa (küçük pencere) kart Kindle penceresinin üstüne biner. Bu kabul edilebilir.

---

## 4. Soru akışı (en önemli akış)

Hedef: alt çizgi **< 300 ms**, kart içeriği **2–4 sn** içinde görünsün.

```
keyUp
 │
 ├─► (a) Yerel eşleştirme  ─────────────────────────────► altını hemen çiz, kartı "yükleniyor" ile aç
 │      transkriptten aday ifadeleri çıkar
 │      ("what is DraftKings" → "DraftKings")
 │      sayfadaki kelimelerle bulanık eşleştir
 │
 ├─► (b) Claude'a sor (paralel) ──► JSON cevap ──► anchor'ı doğrula/düzelt ──► kartı doldur
 │
 └─► (c) kind == place ise ──► MKLocalSearch(place_query) ──► karta harita ekle
```

### (a) Yerel eşleştirme
- Soru kalıplarını temizle: `who is / who was / what is / what are / where is / where's / tell me about / explain / what does ... mean`.
- Kalan ifadeyi normalize et (küçük harf, noktalama ve tırnak işaretlerini kaldır, `’` → `'`, `—` → boşluk).
- Sayfadaki kelime dizisinde en iyi pencereyi bul. Token düzeyinde, Levenshtein ≤ 1 veya ≤ 2 olacak şekilde eşleştir. Örnek: "Nash" → "Nash equilibria". "the river" → büyük harfle yazılmış "the River".
- Satır sonunda tireyle bölünmüş kelimeleri birleştir ("sports-" + "books").
- Eşleşme bulunamazsa alt çizgi çizme ve Claude'u bekle.

### (b) Claude isteği
Gönderilen içerik:
- Kitap adı ve sayfa numarası (varsa).
- Sayfa metni. Satırlar numaralı olsun, böylece Claude tam ifadeyi verebilir.
- Kullanıcının sorusu (transkript).

Beklenen JSON (şemayı doğrula, geçersizse bir kez yeniden iste):

```json
{
  "anchor": "DraftKings",
  "anchor_found_on_page": true,
  "kind": "org",
  "title": "DraftKings",
  "summary": "2–4 cümle, sade İngilizce.",
  "in_this_book": "Bu terimin bu sayfadaki bağlamda neden geçtiği, 1–2 cümle.",
  "place_query": null
}
```

- `kind`: `person | place | org | concept | event | work | other`.
- `anchor`: sayfadaki metinden **birebir** alınmış ifade. Sayfada yoksa `anchor_found_on_page: false` olur ve kart "Bu sayfada geçmiyor" etiketiyle açılır.
- `place_query`: sadece `kind == place` ise dolu olur. Örnek: `"Las Vegas, Nevada, USA"`.
- Cevap dili: v1'de İngilizce. Ayarlara "açıklama dili" seçeneği eklenecek (TR/EN).
- Arayüz dili (2026-12-15): macOS'un dilini izler. Ana dil İngilizce; Türkçe çeviri `Ribbon/tr.lproj` içinde. Koddaki yazılar `L("…")` ile İngilizce yazılır.
- Claude'un anchor'ı (a) adımındaki yerel eşleşmeden farklıysa Claude'unkini kullan ve alt çizgiyi taşı.

### (c) Harita
- `MKLocalSearch.Request(naturalLanguageQuery: place_query)` → ilk sonucun koordinatı.
- Kartta 280×180 boyutunda bir SwiftUI `Map` göster. Yakınlaştırma yer türüne göre belirlenir: şehir için ~50 km, ülke için daha geniş.
- Sonuç gelmezse haritayı gösterme ve hata verme.

---

## 5. ClaudeBridge — abonelik ile Claude

### Yaklaşım
Ribbon, kullanıcının makinesindeki `claude` CLI'ını alt süreç olarak çalıştırır. CLI zaten kullanıcının Claude aboneliği ile giriş yapmıştır. Ribbon API anahtarı saklamaz.

> **Uyarı:** Anthropic, üçüncü parti ürünlerin claude.ai girişini kullanmasına izin vermiyor. Bu araç sadece kullanıcının kendi bilgisayarında, kişisel kullanım için tasarlandı. Başkalarına dağıtılacaksa API anahtarı moduna geçilmeli. Bu yüzden `ClaudeBridge` bir protokol olsun: `CLIBridge` (v1) ve ileride `APIBridge`.

### Uygulama ayrıntıları
1. **`claude` binary'sini bul.** GUI uygulamaları shell PATH'ini almaz. Önce ayarlardaki yolu dene, sonra `/bin/zsh -lc 'command -v claude'` çalıştır, sonra bilinen yolları dene (`~/.local/bin`, `/opt/homebrew/bin`, `~/.claude/local`).
2. **Kalıcı süreç.** Her soruda yeni süreç başlatmak birkaç saniye kaybettirir. Bunun yerine tek bir süreç açık tutulur:
   ```
   claude -p --input-format stream-json --output-format stream-json --verbose \
          --model <haiku|sonnet> --append-system-prompt "<Ribbon sistem promptu>" ...
   ```
   Soruları stdin'e JSON satırı olarak yaz. stdout'tan stream-json olaylarını oku ve `result` olayında cevabı al.
   - **M4 uygulaması (claude 2.1.346 ile doğrulandı):** `--system-prompt` (Claude Code'un varsayılan promptunun tamamen yerine geçer; `--append-system-prompt`'tan daha sıkı izolasyon), `--json-schema` (cevap `result` olayının `structured_output` alanında), `--effort low`. İzolasyon: `--safe-mode --setting-sources "" --strict-mcp-config --mcp-config '{"mcpServers":{}}' --tools "" --permission-prompts none --no-session-persistence`. `--bare` kullanılmaz: abonelik girişini (OAuth) kapatır.
3. **Kullanıcının Claude Code ayarlarını izole et.** Bu çok önemli. Kullanıcının global `CLAUDE.md` dosyası, hook'ları (ör. her cevabın sonuna durum satırı ekleyen bir Stop hook'u var) ve çok sayıda MCP sunucusu var. Bunlar yüklenirse JSON bozulur ve başlangıç yavaşlar. Yapılacaklar:
   - Süreci boş, Ribbon'a ait bir çalışma dizininde başlat (`~/Library/Application Support/Ribbon/claude-cwd`).
   - Kullanıcı ayarlarını, hook'ları ve MCP'yi yüklemeyen bayrakları kullan. `claude --help` çıktısıyla doğrula. Aday bayraklar: `--setting-sources`, `--strict-mcp-config` + boş `--mcp-config`, araçları kapatan bayrak (`--tools` / `--disallowedTools`).
   - Varsa yapılandırılmış çıktı bayrağını kullan (`--json-schema`). Yoksa prompt ile JSON iste ve doğrula.
   - **Kabul testi:** Ribbon'dan gelen bir cevapta kullanıcının hook çıktısı veya CLAUDE.md etkisi görünmemeli.
4. **Bağlam büyümesi.** Kalıcı oturum her soruyla büyür. Her sayfa değişiminde veya 10 sorudan sonra süreci yeniden başlat. Yeniden başlatmayı arka planda yap (yedek bir süreci önceden ısıt), böylece kullanıcı beklemez.
5. **İki ayrı kanal.** `ask` kanalı kullanıcının sorularına, `annotate` kanalı proaktif terimlere ayrılır. Bir soru, devam eden bir annotate işinin arkasında beklememeli.
6. **Model.** Varsayılan: `ask` = Haiku (hız), `annotate` = Haiku. Ayarlarda `ask` için Sonnet seçeneği olsun.
7. **Hata durumları.** CLI yoksa, giriş yapılmamışsa veya limit dolduysa kartta açık bir mesaj göster (ör. "Terminalde `claude` çalıştırıp giriş yap"). Zaman aşımı 20 sn olsun.
8. **Gizlilik.** Claude'a sadece sayfa metni gider. Ekran görüntüleri diske yazılmaz ve gönderilmez.

### Sistem promptu taslağı
```
You are Ribbon, a reading companion. The user is reading a book in Kindle.
You receive the current page text (numbered lines) and either a spoken question
or an annotation request. Answer ONLY with JSON matching the schema.
- "anchor" must be copied verbatim from the page text. Prefer the shortest span
  that names the thing (e.g. "Nash equilibria", not the whole sentence).
- Keep "summary" to 2–4 plain sentences for a curious general reader.
- "in_this_book": explain why it appears here, using the page context.
- If you are unsure about a fact, say so briefly instead of guessing.
```

---

## 6. Annotator — kullanıcı sormadan terim bulma

- Yeni sayfa olayı geldiğinde sayfa metnini `annotate` kanalına gönder.
- İstek: "Bu sayfadaki, ortalama bir okurun bakmak isteyebileceği kişileri, yerleri, kurumları, kavramları ve terimleri listele. En fazla 12 tane."
- Cevap: `[{anchor, kind, title, summary, in_this_book, place_query}]`. Soru cevabıyla aynı şema kullanılır, böylece kart bileşeni ikisinde de çalışır.
- Her anchor için ince noktalı alt çizgi çiz. Renk `kind`'a göre değişir: kişi, yer, kurum, kavram.
- Etkileşim:
  - Fare ile terimin üstüne gelmek kartı açar. Bunun için `UnderlineLayer` tıklamaları geçirmeye devam eder. Fare konumu `NSEvent.addGlobalMonitorForEvents(.mouseMoved)` ile izlenir. Bu izleme Accessibility izni isteyebilir. İzin verilmediyse hover özelliği kapanır.
  - Kullanıcı sesli sorduğunda cevap önbellekte varsa Claude'a gitmeden anında gösterilir.
- Önbellek anahtarı: `kitapAdı + sayfaMetniHash`. Önbellek kalıcıdır. Kitap tekrar okunduğunda Claude'a gidilmez.
- Ön yükleme (sonraki aşama): Kindle "sonraki sayfayı" vermediği için ileri okuma yapılamaz. Bu yüzden sadece geçerli sayfa işlenir.
- Ayarlardan kapatılabilir. Abonelik limitini korumak için varsayılan: **açık**, sayfa başına tek istek.

---

## 7. İzinler ve ilk açılış

| İzin | Neden | Nasıl |
|---|---|---|
| Screen Recording | Kindle penceresini yakalamak | İlk `SCShareableContent` çağrısı sistem diyaloğunu açar |
| Microphone | Push-to-talk | `NSMicrophoneUsageDescription` |
| Speech Recognition | Ses → metin | `NSSpeechRecognitionUsageDescription` |
| Accessibility (isteğe bağlı) | Sadece hover ile kart açma | Onboarding'de "isteğe bağlı" olarak sor |

- Onboarding ekranı her izni sırayla istemeli, durumu göstermeli ve "Sistem Ayarları'nı aç" butonu sunmalı.
- `claude` CLI kontrolü de onboarding'de olsun: bulundu mu, giriş yapılmış mı? Test için kısa bir istek gönder.
- Geliştirme notu: ad-hoc imzalı her yeni build'de macOS TCC izinleri sıfırlanabilir. Sabit bir dev sertifikası ile imzala.

---

## 8. Proje yapısı

```
Ribbon/
├─ Ribbon.xcodeproj  (veya Package.swift + Xcode app target)
├─ Ribbon/
│  ├─ App/            RibbonApp.swift, AppDelegate.swift (çentik paneli, LSUIElement = YES)
│  ├─ Capture/        KindleWindowTracker.swift, PageCapture.swift, ImageDiff.swift
│  ├─ OCR/            OCRService.swift, PageModel.swift, CoordinateMapper.swift
│  ├─ Speech/         PushToTalkHotkey.swift, SpeechService.swift
│  ├─ Query/          QueryCoordinator.swift, LocalMatcher.swift, QuestionParser.swift
│  ├─ Claude/         ClaudeBridge.swift (protocol), CLIBridge.swift, Prompts.swift, Schemas.swift
│  ├─ Annotate/       Annotator.swift
│  ├─ Overlay/        OverlayController.swift, UnderlineLayer.swift, CardPanel.swift, CardView.swift, MapCardView.swift
│  ├─ Storage/        Cache.swift, Settings.swift
│  └─ Onboarding/     PermissionsView.swift
├─ RibbonTests/
│  ├─ fixtures/sample-page.png
│  ├─ OCRServiceTests.swift      (fixture → beklenen kelimeler/kutular)
│  ├─ LocalMatcherTests.swift
│  ├─ QuestionParserTests.swift
│  └─ CoordinateMapperTests.swift
└─ README.md
```

---

## 9. Aşamalar (her aşama kendi başına çalışır durumda bitmeli)

**M0 — İskelet.** Çentik paneli, onboarding, üç izin, `claude` CLI kontrolü.
*Bitti sayılır:* İzinler verilir ve menüde "Kindle bulundu / bulunamadı" yazar.

**M1 — Görme. (En kritik aşama)** Kindle yakalama, OCR ve debug overlay. Debug overlay, sayfadaki **her kelimenin etrafına** ince bir kutu çizer.
*Bitti sayılır:* Kutular, kelimelerin tam üstüne oturur. Pencere taşınınca, tam ekranda, Retina ekranda ve harici monitörde de oturur. Sayfa çevrilince 1 sn içinde yeni kutular gelir.

**M2 — Duyma.** Shift basılı tutunca dinleme göstergesi açılır ve canlı transkript yazılır.
*Bitti sayılır:* "What is DraftKings?" doğru yazıya dökülür (`contextualStrings` ile).

**M3 — Altını çizme.** `QuestionParser` + `LocalMatcher` + `UnderlineLayer`.
*Bitti sayılır:* Örnek sayfada aşağıdaki testler 300 ms altında çalışır (§10).

**M4 — Açıklama.** `CLIBridge` + `CardPanel`.
*Bitti sayılır:* Kart 4 sn içinde dolar. Kindle odağı kaybetmez. Kullanıcı hook'ları cevaba karışmaz.

**M5 — Harita.** `place` türü için MapKit kartı. (2026-12-15: yapıldı. Kartta 288×180 harita, sarı iğne, sol altta "Eyalet, Ülke" etiketi.)
*Bitti sayılır:* "Where is Las Vegas located?" sorusunda Nevada'yı gösteren harita çıkar.

**M6 — Proaktif terimler.** `Annotator` + önbellek + hover.
*Bitti sayılır:* Yeni sayfada en geç 5 sn içinde noktalı çizgiler çıkar. Aynı sayfaya dönünce anında çıkar.

**M7 — Cilalama.** Ayarlar (kısayol, model, açıklama dili, proaktif aç/kapa), kart animasyonu, kartı kelimeye bağlayan çizgi, hata mesajları.

---

## 10. Kabul testleri (`fixtures/sample-page.png` üzerinde)

| Soru | Altı çizilecek ifade | kind | Ek |
|---|---|---|---|
| "Where is Las Vegas located?" | `Las Vegas` (2. paragraf) | place | Harita: Nevada, ABD |
| "What is DraftKings?" | `DraftKings` | org | — |
| "Who is Nash?" | `Nash equilibria` | concept | Sayfada "Nash" tek başına geçmiyor, eşleşme ifadeyi bulmalı |
| "What is the Global Poker Index?" | `Global Poker Index` | org | — |
| "What does the River mean?" | `the River` (ilk geçtiği yer) | concept | `in_this_book`, kitaptaki özel anlamı açıklamalı |
| "Who are Oxford philosophers?" | `Oxford philosophers` (satır sonundan bölünüyor) | concept | İki satıra bölünen alt çizgi |
| "Who is Alex Karp?" | (yok) | person | Kart "Bu sayfada geçmiyor" etiketiyle açılır, alt çizgi çizilmez |

Proaktif mod bu sayfada en az şunları bulmalı: Las Vegas, South Florida, Bahamas, Global Poker Index, World Series of Poker, DraftKings, Nash equilibria, expected value, marginal utility, the River.

---

## 11. Riskler

| Risk | Etki | Önlem |
|---|---|---|
| Abonelik ile CLI kullanımı kural dışı sayılabilir | Hesap riski | Sadece kişisel kullanım. `APIBridge` seçeneğini hazır tut |
| `claude` CLI bayrakları sürüme göre değişir | Bridge bozulur | Bayrakları `claude --help` ile doğrula. Başlangıçta sürüm kontrolü yap |
| Kindle ekran yakalamayı engellerse | Uygulama çalışmaz | M1'de ilk iş olarak doğrula. Örnek ekran görüntüsü yakalamanın şu an çalıştığını gösteriyor |
| Koordinat hataları | Alt çizgi kayar | M1'deki debug overlay, tek `CoordinateMapper` ve birim testler |
| Proaktif mod abonelik limitini tüketir | Soru sorulamaz | Sayfa başına 1 istek, kalıcı önbellek, Haiku, kapatma seçeneği |
| Kalıcı CLI oturumu şişer | Yavaşlama | Sayfa değişiminde veya 10 soruda bir yeniden başlat, yedek süreci önceden ısıt |
| LLM yanlış bilgi verir | Güven kaybı | Kısa cevap. Prompt'ta "emin değilsen söyle" kuralı. v2'de web araması |

---

## 12. Sonraki sürüm fikirleri
- Sesli cevap (TTS), ayarlardan açılıp kapanır.
- Web araması ile güncel bilgi.
- Kitap boyunca "karakterler / yerler" sözlüğü ve tekrar eden terimleri hatırlama.
- Takip soruları ("peki o ne zaman kuruldu?"), aynı kart içinde sohbet.
- Apple Books ve PDF desteği.
