import AppKit
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

func expect(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("❌ PhotoPro Test Hatası: \(message)\n", stderr)
        exit(1)
    }
}

func makeSyntheticCircularMask(width: Int, height: Int) -> CIImage {
    let rect = CGRect(x: 0, y: 0, width: width, height: height)
    let cs = CGColorSpaceCreateDeviceGray()
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.none.rawValue
    )!
    ctx.setFillColor(gray: 0.0, alpha: 1.0)
    ctx.fill(rect)
    ctx.setFillColor(gray: 1.0, alpha: 1.0)
    ctx.fillEllipse(in: CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
    return CIImage(cgImage: ctx.makeImage()!)
}

@main
struct PhotoProTestRunner {
    static func main() {
        // 1. EditHistory testleri
        do {
            let history = EditHistory()
            expect(!history.canUndo && !history.canRedo, "Başlangıçta undo/redo kapalı olmalı")

            var r1 = EditRecipe.clean
            r1.adjustments.exposure = 0.45
            expect(history.push(r1, label: "Pozlama"), "İlk değişiklik eklenmeli")
            expect(!history.push(r1, label: "Tekrar"), "Aynı tarif tekrar eklenmemeli")
            expect(history.canUndo && !history.canRedo, "Push sonrası canUndo true, canRedo false olmalı")

            var r2 = r1
            r2.presetId = "cinematic"
            expect(history.push(r2, label: "Sinematik"), "İkinci değişiklik eklenmeli")

            let undone = history.undo()
            expect(undone == r1, "Undo önceki duruma dönmeli")
            expect(history.canRedo, "Undo sonrası canRedo true olmalı")

            var r3 = r1
            r3.transform.rotationQuarterTurns = 1
            expect(history.push(r3, label: "Döndür"), "Yeni dal eklenmeli")
            expect(!history.canRedo, "Yeni dal sonrası redo temizlenmeli")

            let jumped = history.jumpTo(index: 0)
            expect(jumped == .clean, "jumpTo(0) orijinal tarife dönmeli")
            let redone = history.redo()
            expect(redone == r1, "Redo çalışmalı")

            // 50 kayıt sınırı testi
            let capHistory = EditHistory()
            for i in 1...65 {
                var r = EditRecipe.clean
                r.adjustments.exposure = Double(i) * 0.01
                capHistory.push(r, label: "Adım \(i)")
            }
            expect(capHistory.entries.count == EditHistory.maxEntries, "Geçmiş en fazla \(EditHistory.maxEntries) kayıt tutmalı")
        }

        // 2. CropAspectRatio ve NormalizedRect testleri
        do {
            let sq = CropAspectRatio.square.centeredCropRect(forWidth: 1200, height: 900)
            expect(abs(sq.width - 900) < 0.01 && abs(sq.height - 900) < 0.01, "1:1 kırpma 900x900 olmalı")
            expect(abs(sq.minX - 150) < 0.01, "1:1 kırpma ortalanmalı")

            let ig45 = CropAspectRatio.portrait45.centeredCropRect(forWidth: 1000, height: 1000)
            expect(abs(ig45.width - 800) < 0.01 && abs(ig45.height - 1000) < 0.01, "4:5 kırpma 800x1000 olmalı")

            let story = CropAspectRatio.story916.centeredCropRect(forWidth: 1600, height: 1600)
            expect(abs(story.width - 900) < 0.01 && abs(story.height - 1600) < 0.01, "9:16 kırpma 900x1600 olmalı")

            let cine = CropAspectRatio.cinema169.centeredCropRect(forWidth: 1600, height: 1600)
            expect(abs(cine.width - 1600) < 0.01 && abs(cine.height - 900) < 0.01, "16:9 kırpma 1600x900 olmalı")

            let badRect = NormalizedRect(x: -0.5, y: 0.9, width: 2.0, height: 0.001).clamped()
            expect(badRect.x >= 0 && badRect.y >= 0 && badRect.x + badRect.width <= 1.0001 && badRect.y + badRect.height <= 1.0001, "clamped() [0,1] içinde kalmalı")
        }

        // 3. FilterPresetCatalog testleri
        do {
            let presets = FilterPresetCatalog.all
            expect(presets.count >= 20, "En az 20 preset tanımlı olmalı (bulunan: \(presets.count))")
            let uniqueIds = Set(presets.map(\.id))
            expect(uniqueIds.count == presets.count, "Tüm preset kimlikleri benzersiz olmalı")
            expect(presets.allSatisfy { !$0.name.isEmpty }, "Tüm preset adları dolu olmalı")
        }

        // 4. Örnek stüdyo görseli + Metal/Core Image render testi
        let engine = ImageProcessingEngine.shared
        let sampleCG = ImageProcessingEngine.generateSampleStudioImage()
        expect(sampleCG.width == 1200 && sampleCG.height == 900, "Örnek görsel 1200x900 olmalı")
        let loaded = try! engine.loadImage(from: sampleCG)

        do {
            var recipe = EditRecipe.clean
            recipe.adjustments.exposure = 0.25
            recipe.adjustments.contrast = 1.12
            recipe.adjustments.saturation = 1.15
            recipe.presetId = "cinematic"
            recipe.transform.rotationQuarterTurns = 1
            recipe.transform.cropAspect = .square

            let out = engine.render(source: loaded.fullImage, mask: nil, recipe: recipe)
            expect(abs(out.extent.width - 900) < 2 && abs(out.extent.height - 900) < 2, "Döndürülmüş + 1:1 kırpılmış çıktı ~900x900 olmalı, bulunan: \(out.extent)")
            let nsImg = engine.makeNSImage(from: out)
            expect(nsImg != nil, "Render sonucu NSImage oluşturabilmeli")
        }

        // 5. Maske birleştirme testi (.transparent, .solid, .gradient)
        do {
            let mask = makeSyntheticCircularMask(width: 1200, height: 900)
            for style in [
                BackgroundStyle.transparent,
                BackgroundStyle.solid(hex: "#1E293B"),
                BackgroundStyle.gradient(topHex: "#5B21B6", bottomHex: "#EC4899")
            ] {
                var recipe = EditRecipe.clean
                recipe.removeBackground = true
                recipe.backgroundStyle = style
                let out = engine.render(source: loaded.previewImage, mask: mask, recipe: recipe)
                expect(Int(out.extent.width) == 1200 && Int(out.extent.height) == 900, "Maske birleştirme boyutu korunmalı (\(style))")
            }
        }

        // 6. Gerçek disk dışa aktarım testi (PNG, JPEG, HEIC, TIFF)
        do {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("photopro_export_test_\(UUID().uuidString)")
            try! FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            var recipe = EditRecipe.clean
            recipe.presetId = "tealOrange"
            let mask = makeSyntheticCircularMask(width: 1200, height: 900)
            recipe.removeBackground = true
            recipe.backgroundStyle = .transparent

            for fmt in ExportFormat.allCases {
                let dest = tmpDir.appendingPathComponent("test.\(fmt.fileExtension)")
                try! engine.exportImage(
                    source: loaded.previewImage,
                    mask: mask,
                    recipe: recipe,
                    format: fmt,
                    quality: 0.9,
                    destinationURL: dest
                )
                let data = try! Data(contentsOf: dest)
                expect(data.count > 1000, "\(fmt.rawValue) çıktı dosyası boş olmamalı")

                if fmt == .png {
                    expect(Array(data.prefix(4)) == [0x89, 0x50, 0x4E, 0x47], "PNG imzası geçerli olmalı")
                } else if fmt == .jpeg {
                    expect(Array(data.prefix(2)) == [0xFF, 0xD8], "JPEG imzası geçerli olmalı")
                }
            }
        }

        // 7. Faz 2: Yüz Rötuşu maske uygulaması
        do {
            let circleMask = makeSyntheticCircularMask(width: 1200, height: 900)
            let faceMasks = FaceMaskSet(
                faceCount: 1,
                skinMask: circleMask,
                eyesMask: circleMask,
                underEyeMask: circleMask,
                lipsMask: circleMask,
                teethMask: circleMask
            )
            var recipe = EditRecipe.clean
            recipe.faceRetouch = FaceRetouchValues(
                skinSmooth: 0.75,
                eyeBrighten: 0.65,
                underEyeBrighten: 0.55,
                lipEnhance: 0.60,
                smileWhiten: 0.50
            )
            expect(!recipe.faceRetouch.isNeutral, "Yüz rötuşu değerleri nötr olmamalı")
            let out = engine.render(source: loaded.fullImage, mask: nil, faceMasks: faceMasks, recipe: recipe)
            expect(Int(out.extent.width) == 1200 && Int(out.extent.height) == 900, "Yüz rötuşu sonrası boyut korunmalı")
            expect(engine.makeNSImage(from: out) != nil, "Yüz rötuşu çıktısı geçerli NSImage üretmeli")
        }

        // 8. Faz 2: Leke / Düzeltme Fırçası darbeleri ve geçmiş geri alma
        do {
            let clamped = SpotHealStroke(x: -0.3, y: 1.5, radius: 0.5, strength: 2.0, mode: .heal).clamped()
            expect(clamped.x == 0.0 && clamped.y == 1.0 && clamped.radius == 0.12 && clamped.strength == 1.0, "SpotHealStroke.clamped() sınırları korumalı")

            let history = EditHistory()
            var r = EditRecipe.clean
            r.spotStrokes = [
                SpotHealStroke(x: 0.5, y: 0.5, radius: 0.04, strength: 0.9, mode: .heal),
                SpotHealStroke(x: 0.35, y: 0.45, radius: 0.05, strength: 0.75, mode: .soften)
            ]
            expect(history.push(r, label: "Leke Düzelt"), "Fırça darbeleri geçmişe eklenmeli")
            let out = engine.render(source: loaded.fullImage, mask: nil, recipe: r)
            expect(Int(out.extent.width) == 1200 && Int(out.extent.height) == 900, "Leke fırçası sonrası boyut korunmalı")
            expect(engine.makeNSImage(from: out) != nil, "Leke fırçası çıktısı geçerli olmalı")
            let prev = history.undo()
            expect(prev?.spotStrokes.isEmpty == true, "Geri alma sonrası fırça darbeleri temizlenmeli")
        }

        // 9. Faz 2: BatchProcessor uçtan uca toplu işlem & boyutlandırma testi
        do {
            let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("photopro_batch_test_\(UUID().uuidString)")
            let inDir = tmpRoot.appendingPathComponent("input")
            let outDir = tmpRoot.appendingPathComponent("output")
            try! FileManager.default.createDirectory(at: inDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpRoot) }

            var inputs: [URL] = []
            for idx in 1...3 {
                let u = inDir.appendingPathComponent("ornek_\(idx).png")
                try! engine.exportImage(
                    source: loaded.fullImage,
                    mask: nil,
                    recipe: .clean,
                    format: .png,
                    quality: 1.0,
                    destinationURL: u
                )
                inputs.append(u)
            }

            var batchRecipe = EditRecipe.clean
            batchRecipe.presetId = "cinematic"
            let batchOpts = BatchOptions(
                applyCurrentRecipe: true,
                removeBackground: false,
                backgroundStyle: .original,
                resizeEnabled: true,
                maxLongEdge: 600,
                exportFormat: .jpeg,
                quality: 0.88,
                filenameSuffix: "_batch"
            )

            for (idx, srcURL) in inputs.enumerated() {
                let outURL = try! BatchProcessor.processSingleFile(
                    sourceURL: srcURL,
                    outputDirectory: outDir,
                    options: batchOpts,
                    baseRecipe: batchRecipe,
                    engine: engine
                )
                expect(outURL.lastPathComponent == "ornek_\(idx + 1)_batch.jpeg", "Toplu işlem dosya adı doğru olmalı: \(outURL.lastPathComponent)")
                let bytes = try! Data(contentsOf: outURL)
                expect(Array(bytes.prefix(2)) == [0xFF, 0xD8], "Toplu işlem çıktısı geçerli JPEG olmalı")
                let loadedOut = try! engine.loadImage(from: outURL)
                let longEdge = max(loadedOut.fullImage.extent.width, loadedOut.fullImage.extent.height)
                expect(abs(longEdge - 600) <= 1.0, "Uzun kenar 600 px olmalı, bulunan: \(longEdge)")
            }
        }

        // 10. Faz 3: Canlı Histogram, 5 Noktalı Ton Eğrisi ve Otomatik İyileştir
        do {
            let hist = engine.computeHistogram(for: loaded.fullImage, bins: 64)
            expect(hist.red.count == 64 && hist.green.count == 64 && hist.blue.count == 64 && hist.luma.count == 64, "Histogram 64 kutulu olmalı")
            expect(hist.luma.contains(where: { $0 > 0.05 }), "Histogram verisi sıfır olmamalı")

            var r = EditRecipe.clean
            r.autoEnhance = true
            r.toneCurve = ToneCurveValues(blacks: 0.03, shadows: 0.20, midtones: 0.56, highlights: 0.80, whites: 0.98)
            expect(!r.toneCurve.isNeutral, "Ton eğrisi nötr olmamalı")
            let out = engine.render(source: loaded.fullImage, mask: nil, recipe: r)
            expect(Int(out.extent.width) == 1200 && Int(out.extent.height) == 900, "Oto İyileştir + Ton Eğrisi boyutu korunmalı")
            expect(engine.makeNSImage(from: out) != nil, "Oto İyileştir + Ton Eğrisi çıktısı geçerli olmalı")
        }

        // 11. Faz 3: .cube 3D LUT ayrıştırma ve GPU render testi
        do {
            let cubeText = """
            TITLE "Sıcak Test LUT"
            LUT_3D_SIZE 2
            0.0 0.0 0.0
            1.0 0.0 0.0
            0.0 1.0 0.0
            1.0 1.0 0.0
            0.0 0.0 1.0
            1.0 0.0 1.0
            0.0 1.0 1.0
            1.0 0.95 0.9
            """
            let parsed = try! LutParser.parseCube(text: cubeText)
            expect(parsed.title == "Sıcak Test LUT" && parsed.dimension == 2, "LUT başlık ve boyut doğrulanmalı")
            expect(parsed.cubeData.count == 2 * 2 * 2 * 4 * 4, "2x2x2 LUT 128 bayt olmalı")

            let tmpLut = FileManager.default.temporaryDirectory.appendingPathComponent("test_\(UUID().uuidString).cube")
            try! cubeText.write(to: tmpLut, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: tmpLut) }

            var r = EditRecipe.clean
            r.lutFilePath = tmpLut.path
            r.lutDisplayName = parsed.title
            r.lutIntensity = 0.8
            let out = engine.render(source: loaded.fullImage, mask: nil, recipe: r)
            expect(engine.makeNSImage(from: out) != nil, "3D LUT GPU render çıktısı geçerli olmalı")

            var failedInvalid = false
            do {
                _ = try LutParser.parseCube(text: "LUT_3D_SIZE 4\n0 0 0\n")
            } catch {
                failedInvalid = true
            }
            expect(failedInvalid, "Eksik LUT verisinde hata fırlatılmalı")
        }

        // 12. Faz 3: Portre Bokeh & Color Pop render testi
        do {
            let mask = makeSyntheticCircularMask(width: 1200, height: 900)
            var r = EditRecipe.clean
            r.portraitDepth = PortraitDepthSettings(bokehIntensity: 0.75, colorPopIntensity: 0.85)
            let out = engine.render(source: loaded.fullImage, mask: mask, recipe: r)
            expect(Int(out.extent.width) == 1200 && Int(out.extent.height) == 900, "Bokeh & Color Pop boyutu korunmalı")
            expect(engine.makeNSImage(from: out) != nil, "Bokeh & Color Pop çıktısı geçerli olmalı")
        }

        // 13. Faz 3: Kırpmadan Oran Uyarlama (9:16 Blur-Fill) ve 5 Artistik Stil testi
        do {
            var r = EditRecipe.clean
            r.frameFill = FrameFillSettings(enabled: true, targetAspect: .story916, style: .blurFill, paddingFraction: 0.05)
            let framed = engine.render(source: loaded.fullImage, mask: nil, recipe: r)
            let ratio = framed.extent.width / max(framed.extent.height, 1)
            expect(abs(ratio - (9.0 / 16.0)) < 0.02, "Blur-Fill 9:16 oranı sağlanmalı, bulunan: \(ratio)")
            expect(engine.makeNSImage(from: framed) != nil, "Blur-Fill çıktısı geçerli olmalı")

            for style in ArtisticStyle.allCases where style != .none {
                var sr = EditRecipe.clean
                sr.artisticStyle = style
                sr.artisticIntensity = 0.85
                let styledOut = engine.render(source: loaded.fullImage, mask: nil, recipe: sr)
                expect(Int(styledOut.extent.width) == 1200 && Int(styledOut.extent.height) == 900, "Artistik stil (\(style.rawValue)) boyutu korunmalı")
                expect(engine.makeNSImage(from: styledOut) != nil, "Artistik stil (\(style.rawValue)) geçerli olmalı")
            }
        }

        // 14. Faz 3: Metin Filigranı & Yüz Sansürleme testi
        do {
            let mask = makeSyntheticCircularMask(width: 1200, height: 900)
            let faceMasks = FaceMaskSet(
                faceCount: 1,
                skinMask: mask,
                eyesMask: mask,
                underEyeMask: mask,
                lipsMask: mask,
                teethMask: mask,
                fullFaceMask: mask
            )
            for pos in [WatermarkPosition.bottomRight, .tiled] {
                for priv in [FacePrivacyMode.blur, .pixelate] {
                    var r = EditRecipe.clean
                    r.facePrivacyMode = priv
                    r.watermark = WatermarkSettings(enabled: true, text: "PhotoPro Test", position: pos, opacity: 0.7, sizeScale: 0.05)
                    let out = engine.render(source: loaded.fullImage, mask: nil, faceMasks: faceMasks, recipe: r)
                    expect(engine.makeNSImage(from: out) != nil, "Filigran + Yüz sansür çıktısı geçerli olmalı")
                }
            }
        }

        // 15. Faz 3: CustomPresetStore kaydet / oku / sil testi
        do {
            let tmpStoreURL = FileManager.default.temporaryDirectory.appendingPathComponent("photopro_presets_\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: tmpStoreURL) }
            let store = CustomPresetStore(storageURL: tmpStoreURL)

            var r = EditRecipe.clean
            r.presetId = "noir"
            r.adjustments.contrast = 1.25
            let saved = try! store.save(name: "Benim Noir Stilim", recipe: r)
            let loadedList = store.loadAll()
            expect(loadedList.count == 1 && loadedList[0].name == "Benim Noir Stilim", "Özel stil kaydedilip geri yüklenmeli")
            let afterDelete = try! store.delete(id: saved.id)
            expect(afterDelete.isEmpty, "Özel stil silinebilmeli")
        }

        // 16. Faz 3: MetadataInspector GPS/EXIF temizleme ve 2x Akıllı Büyütme testi
        do {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("photopro_meta_test_\(UUID().uuidString)")
            try! FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let srcWithMeta = tmpDir.appendingPathComponent("with_gps.jpg")
            let metaDest = CGImageDestinationCreateWithURL(srcWithMeta as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
            let props: [CFString: Any] = [
                kCGImagePropertyTIFFDictionary: [
                    kCGImagePropertyTIFFMake: "Apple",
                    kCGImagePropertyTIFFModel: "TestCam"
                ],
                kCGImagePropertyExifDictionary: [
                    kCGImagePropertyExifLensModel: "35mm f/1.4",
                    kCGImagePropertyExifISOSpeedRatings: [200]
                ],
                kCGImagePropertyGPSDictionary: [
                    kCGImagePropertyGPSLatitude: 41.0082,
                    kCGImagePropertyGPSLatitudeRef: "N",
                    kCGImagePropertyGPSLongitude: 28.9784,
                    kCGImagePropertyGPSLongitudeRef: "E"
                ]
            ]
            CGImageDestinationAddImage(metaDest, sampleCG, props as CFDictionary)
            expect(CGImageDestinationFinalize(metaDest), "Meta verili örnek JPEG yazılmalı")

            let readBack = MetadataInspector.readMetadata(from: srcWithMeta)
            expect(readBack.hasGPS && readBack.cameraModel?.contains("TestCam") == true, "Okunan meta veride GPS ve kamera modeli görünmeli")

            let strippedURL = tmpDir.appendingPathComponent("stripped_2x.jpg")
            try! engine.exportImage(
                source: loaded.fullImage,
                mask: nil,
                recipe: .clean,
                format: .jpeg,
                quality: 0.9,
                upscaleFactor: 2.0,
                sourceURLForMetadata: srcWithMeta,
                stripMetadata: true,
                destinationURL: strippedURL
            )

            let cleanedMeta = MetadataInspector.readMetadata(from: strippedURL)
            expect(!cleanedMeta.hasGPS && cleanedMeta.cameraModel == nil && cleanedMeta.lensModel == nil, "stripMetadata=true sonrası GPS ve EXIF temizlenmiş olmalı")

            let upscaledImg = try! engine.loadImage(from: strippedURL)
            expect(Int(upscaledImg.fullImage.extent.width) == 2400 && Int(upscaledImg.fullImage.extent.height) == 1800, "2x büyütme 2400x1800 çıktı üretmeli, bulunan: \(upscaledImg.fullImage.extent)")
        }

        print("✅ Tüm PhotoPro Faz 1 + Faz 2 + Faz 3 birim, Core Image GPU, LUT, Bokeh, Blur-Fill, Gizlilik ve Toplu İşlem testleri geçti!")
    }
}
