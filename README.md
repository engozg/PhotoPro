# PhotoPro — Faz 1, 2 & 3 (Yerel Pro Fotoğraf Stüdyosu)

**PhotoPro**, macOS 14+ üzerinde %100 çevrimdışı çalışan, **Metal GPU hızlandırmalı Core Image** ve **Apple Vision** tabanlı yerel fotoğraf düzenleme, renk derecelendirme, portre derinliği, yüz rötuşu ve toplu işlem stüdyosudur. Fotoğraflarınız asla harici sunuculara gönderilmez ve dışa aktarımda filigran bulunmaz.

## Özellikler

- **Dark Mode Glassmorphism Stüdyo:** Sol araç şeridi, orta GPU tuval (sürükle-bırak destekli) ve sağ bağlamsal denetçi.
- **Pro Renk Stüdyosu (Faz 3):** Canlı 64-kutu **RGB Histogram**, **Tek Tıkla Otomatik İyileştir**, 5 noktalı **Ton Eğrisi**, **`.cube` 3D LUT** yükleme, **Özel Stil Kaydetme** ve **2× Akıllı Büyütme (Lanczos)**.
- **Portre Bokeh & Color Pop (Faz 3):** Apple Vision maskesiyle yalnızca arka plana f/1.4 lens bulanıklığı (`CIDiscBlur`) veya seçici siyah-beyaz uygulama.
- **Kırpmadan Oran Uyarlama & Artistik Stiller (Faz 3):** `9:16`, `4:5`, `1:1`, `16:9` oranlarına kesmeden `Blur-Fill` uyarlama; Karakalem, Çizgi Roman, Halftone, Yağlı Boya, Piksel Sanat efektleri ve konumlanabilir **Metin Filigranı**.
- **Gizlilik Araçları (Faz 3):** Tek tıkla **Yüz Sansürleme** (Bulanıklaştır / Pikselleştir) ve dışa aktarımda **EXIF / GPS Konum Temizleyici**.
- **Canlı Öncesi / Sonrası Karşılaştırma:** Sürüklenebilir cam ayırıcı çizgisi ile orijinal ve düzenlenmiş hali anlık kıyaslama (`⌘\`).
- **Yerel Arka Plan Kaldırma (Apple Vision):** `VNGenerateForegroundInstanceMaskRequest` ile cihaz üzerinde anlık ön plan ayrıştırma ve şeffaf, düz renk, gradyan veya özel renk zemin ekleme (`⌘B`).
- **Yerel Yüz Rötuşu & Leke Fırçası (Faz 2):** `VNDetectFaceLandmarksRequest` ile otomatik yüz bölgesi maskeleme (cilt, göz, göz altı, dudak, diş) ve tuval üzeri `Leke Düzelt` / `Bölgesel Yumuşat` fırçası.
- **Toplu İşlem Kuyruğu (Faz 2):** Onlarca fotoğrafı tek seferde arka plan kaldırma, boyut sınırlama (`1080 / 1920 / 2048 / 3840 px`), aktif stüdyo ayarlarını uygulama ve PNG/JPEG/HEIC/TIFF dönüştürme (`⇧⌘B`).
- **Geçmiş & Kısayollar:** 50 adımlı Geri Al (`⌘Z`) / Yinele (`⇧⌘Z`) ve tam çözünürlüklü PNG / JPEG / HEIC / TIFF dışa aktarma (`⇧⌘E`).

## Derleme ve Kurulum

```bash
bash Scripts/build-app.sh
bash Scripts/install-app.sh
```

> Derlenen uygulama: `build/PhotoPro.app`

## Testleri Çalıştırma

```bash
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -parse-as-library \
  -module-cache-path /tmp/photopro-module-cache \
  Sources/EditState.swift Sources/LutParser.swift Sources/CustomPresetStore.swift Sources/MetadataInspector.swift Sources/FaceRetouchEngine.swift Sources/ImageProcessingEngine.swift Sources/BatchProcessor.swift Tests/PhotoProTests.swift \
  -framework AppKit -framework SwiftUI -framework CoreImage -framework Metal -framework Vision -framework UniformTypeIdentifiers -framework ImageIO \
  -o /tmp/photopro_tests && /tmp/photopro_tests
```
