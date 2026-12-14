import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Metal
import UniformTypeIdentifiers
import Vision

/// 64 kutulu normalize RGB + parlaklık histogram verisi.
public struct HistogramData: Equatable, Sendable {
    public let red: [Double]
    public let green: [Double]
    public let blue: [Double]
    public let luma: [Double]

    public static let empty = HistogramData(red: [], green: [], blue: [], luma: [])

    public var isEmpty: Bool {
        red.isEmpty || green.isEmpty || blue.isEmpty
    }
}

/// GPU (Metal) hızlandırmalı Core Image ve yerel Apple Vision (ön plan ayırma) motoru.
public final class ImageProcessingEngine: @unchecked Sendable {
    public static let shared = ImageProcessingEngine()

    public let metalDevice: MTLDevice?
    public let ciContext: CIContext

    private let lutLock = NSLock()
    private var lutCache: [String: ParsedLut3D] = [:]

    public enum EngineError: LocalizedError {
        case imageLoadFailed
        case emptyForegroundMask
        case encodingFailed(String)

        public var errorDescription: String? {
            switch self {
            case .imageLoadFailed:
                return "Görsel yüklenemedi veya dosya biçimi desteklenmiyor."
            case .emptyForegroundMask:
                return "Görselde ayrıştırılabilecek belirgin bir ön plan nesnesi bulunamadı."
            case .encodingFailed(let detail):
                return "Görsel dışa aktarılamadı: \(detail)"
            }
        }
    }

    public init() {
        let device = MTLCreateSystemDefaultDevice()
        self.metalDevice = device
        let options: [CIContextOption: Any] = [
            .cacheIntermediates: true,
            .priorityRequestLow: false
        ]
        if let device {
            self.ciContext = CIContext(mtlDevice: device, options: options)
        } else {
            self.ciContext = CIContext(options: options)
        }
    }

    /// URL'den EXIF yönlendirmesi uygulanmış ve (0,0) noktasına hizalanmış görsel yükler.
    public func loadImage(from url: URL) throws -> (fullImage: CIImage, previewImage: CIImage, cgImage: CGImage) {
        guard let raw = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
            throw EngineError.imageLoadFailed
        }
        let normalized = normalizeOrigin(raw)
        guard let cg = ciContext.createCGImage(normalized, from: normalized.extent) else {
            throw EngineError.imageLoadFailed
        }
        let preview = makePreviewImage(from: normalized, maxDimension: 1800)
        return (normalized, preview, cg)
    }

    /// CGImage'dan tam boy ve önizleme katmanı oluşturur.
    public func loadImage(from cgImage: CGImage) throws -> (fullImage: CIImage, previewImage: CIImage, cgImage: CGImage) {
        let raw = CIImage(cgImage: cgImage)
        let normalized = normalizeOrigin(raw)
        let preview = makePreviewImage(from: normalized, maxDimension: 1800)
        return (normalized, preview, cgImage)
    }

    /// Kullanıcı dosya seçmeden deneyebilsin diye zengin tonlu yerel stüdyo örnek görseli üretir.
    public static func generateSampleStudioImage() -> CGImage {
        let width = 1200
        let height = 900
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!

        // Arka plan derin gradyanı
        let bgColors = [
            CGColor(red: 0.12, green: 0.16, blue: 0.28, alpha: 1.0),
            CGColor(red: 0.06, green: 0.08, blue: 0.14, alpha: 1.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(height)), end: CGPoint(x: CGFloat(width), y: 0), options: [])
        }

        // Yumuşak stüdyo ışık halesi
        let haloColors = [
            CGColor(red: 0.30, green: 0.62, blue: 0.98, alpha: 0.42),
            CGColor(red: 0.30, green: 0.62, blue: 0.98, alpha: 0.0)
        ] as CFArray
        if let halo = CGGradient(colorsSpace: colorSpace, colors: haloColors, locations: [0.0, 1.0]) {
            ctx.drawRadialGradient(
                halo,
                startCenter: CGPoint(x: 600, y: 490),
                startRadius: 20,
                endCenter: CGPoint(x: 600, y: 490),
                endRadius: 430,
                options: []
            )
        }

        // Alt stüdyo masası
        ctx.setFillColor(CGColor(red: 0.09, green: 0.11, blue: 0.18, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: 210))

        // Ön plan nesnesi: Stüdyo kamera/küre kompozisyonu (Apple Vision tarafından net algılanabilir)
        ctx.saveGState()
        let bodyRect = CGRect(x: 375, y: 225, width: 450, height: 390)
        let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: 58, cornerHeight: 58, transform: nil)
        ctx.addPath(bodyPath)
        ctx.clip()

        let objColors = [
            CGColor(red: 0.96, green: 0.44, blue: 0.34, alpha: 1.0),
            CGColor(red: 0.64, green: 0.25, blue: 0.88, alpha: 1.0)
        ] as CFArray
        if let objGrad = CGGradient(colorsSpace: colorSpace, colors: objColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                objGrad,
                start: CGPoint(x: 375, y: 615),
                end: CGPoint(x: 825, y: 225),
                options: []
            )
        }
        ctx.restoreGState()

        // Vizör çıkıntısı
        let topRect = CGRect(x: 505, y: 595, width: 190, height: 68)
        let topPath = CGPath(roundedRect: topRect, cornerWidth: 22, cornerHeight: 22, transform: nil)
        ctx.addPath(topPath)
        ctx.setFillColor(CGColor(red: 0.92, green: 0.56, blue: 0.42, alpha: 1.0))
        ctx.fillPath()

        // Lens halkası
        ctx.setFillColor(CGColor(red: 0.09, green: 0.12, blue: 0.20, alpha: 1.0))
        ctx.fillEllipse(in: CGRect(x: 475, y: 295, width: 250, height: 250))

        ctx.setFillColor(CGColor(red: 0.20, green: 0.72, blue: 0.96, alpha: 0.85))
        ctx.fillEllipse(in: CGRect(x: 515, y: 335, width: 170, height: 170))

        ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.72))
        ctx.fillEllipse(in: CGRect(x: 550, y: 425, width: 42, height: 42))

        return ctx.makeImage()!
    }

    /// Apple Vision (macOS 14+) ile %100 yerel ön plan nesne maskesi üretir.
    public func generateForegroundMask(from cgImage: CGImage) throws -> CIImage {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        guard let result = request.results?.first, !result.allInstances.isEmpty else {
            throw EngineError.emptyForegroundMask
        }

        let maskPixelBuffer = try result.generateScaledMaskForImage(
            forInstances: result.allInstances,
            from: handler
        )
        let maskImage = CIImage(cvPixelBuffer: maskPixelBuffer)
        return normalizeOrigin(maskImage)
    }

    /// Tüm tahribatsız düzenlemeleri GPU hattından geçirerek çıktı CIImage üretir.
    public func render(
        source: CIImage,
        mask: CIImage?,
        faceMasks: FaceMaskSet? = nil,
        recipe: EditRecipe,
        maxLongEdge: CGFloat? = nil,
        upscaleFactor: Double = 1.0
    ) -> CIImage {
        var image = normalizeOrigin(source)

        // 1. Arka plan kaldırma VEYA Portre Alan Derinliği (Bokeh & Color Pop)
        if recipe.removeBackground, let mask {
            image = applyBackgroundMask(image: image, mask: mask, style: recipe.backgroundStyle)
        } else if !recipe.portraitDepth.isNeutral, let mask {
            image = applyPortraitDepth(recipe.portraitDepth, mask: mask, to: image)
        }

        // 2. Yerel Yüz Rötuşu ve Yüz Gizlilik Sansürü (Apple Vision maskeleri)
        if let faceMasks, faceMasks.faceCount > 0 {
            if !recipe.faceRetouch.isNeutral {
                image = FaceRetouchEngine.applyFaceRetouch(recipe.faceRetouch, masks: faceMasks, to: image)
            }
            if recipe.facePrivacyMode != .none {
                image = FaceRetouchEngine.applyFacePrivacy(recipe.facePrivacyMode, masks: faceMasks, to: image)
            }
        }

        // 3. Tek Tıkla Otomatik İyileştir
        if recipe.autoEnhance {
            image = applyAutoEnhance(to: image)
        }

        // 4. Filtre ön ayarı (Preset) + .cube 3D LUT
        let preset = FilterPresetCatalog.preset(withId: recipe.presetId)
        let intensity = min(max(recipe.presetIntensity, 0.0), 1.0)
        if preset.id != "original" && intensity > 0.001 {
            image = applyPreset(preset, intensity: intensity, to: image)
        }
        if let lutPath = recipe.lutFilePath, !lutPath.isEmpty {
            image = applyLut(path: lutPath, intensity: recipe.lutIntensity, to: image)
        }

        // 5. Manuel ışık, renk, detay ayarları ve 5 noktalı Ton Eğrisi
        image = applyAdjustments(recipe.adjustments, preset: preset, intensity: intensity, to: image)
        if !recipe.toneCurve.isNeutral {
            image = applyToneCurve(recipe.toneCurve, to: image)
        }

        // 6. Yerel Artistik Stiller
        if recipe.artisticStyle != .none {
            image = applyArtisticStyle(recipe.artisticStyle, intensity: recipe.artisticIntensity, to: image)
        }

        // 7. Geometrik dönüşümler ve kırpma
        image = applyTransform(recipe.transform, to: image)

        // 8. Kırpmadan Oran Uyarlama (Blur-Fill / Stüdyo Çerçeve)
        if recipe.frameFill.enabled {
            image = applyFrameFill(recipe.frameFill, to: image)
        }

        // 9. Tuval üzeri leke / düzeltme fırçası darbeleri (dönüşüm sonrası uzayda)
        if !recipe.spotStrokes.isEmpty {
            image = applySpotStrokes(recipe.spotStrokes, to: image)
        }

        // 10. Metin Filigranı
        if recipe.watermark.enabled {
            image = applyWatermark(recipe.watermark, to: image)
        }

        // 11. 2x Akıllı Büyütme (Lanczos + kenar koruyucu netleştirme)
        if upscaleFactor > 1.01 {
            image = applySmartUpscale(factor: upscaleFactor, to: image)
        }

        // 12. Opsiyonel uzun kenar sınırlaması (toplu işlem ve dışa aktarım)
        if let maxEdge = maxLongEdge, maxEdge > 0 {
            image = makePreviewImage(from: normalizeOrigin(image), maxDimension: maxEdge)
        }

        return normalizeOrigin(image)
    }

    /// Görüntü için 64 kutulu RGB + Luma histogramı hesaplar.
    public func computeHistogram(for image: CIImage, bins: Int = 64) -> HistogramData {
        let normalized = normalizeOrigin(image)
        let extent = normalized.extent
        guard !extent.isEmpty, extent.width > 1, extent.height > 1 else {
            return .empty
        }

        let filter = CIFilter.areaHistogram()
        filter.inputImage = normalized
        filter.extent = extent
        filter.count = bins
        filter.scale = 1.0

        guard let histImage = filter.outputImage else {
            return .empty
        }

        var rawPixels = [Float](repeating: 0, count: bins * 4)
        ciContext.render(
            histImage,
            toBitmap: &rawPixels,
            rowBytes: bins * 4 * MemoryLayout<Float>.size,
            bounds: CGRect(x: 0, y: 0, width: bins, height: 1),
            format: .RGBAf,
            colorSpace: nil
        )

        var r = [Double](repeating: 0, count: bins)
        var g = [Double](repeating: 0, count: bins)
        var b = [Double](repeating: 0, count: bins)
        var l = [Double](repeating: 0, count: bins)

        var maxVal: Double = 0.0001
        for i in 0..<bins {
            let rv = max(0, Double(rawPixels[i * 4]))
            let gv = max(0, Double(rawPixels[i * 4 + 1]))
            let bv = max(0, Double(rawPixels[i * 4 + 2]))
            let lv = 0.2126 * rv + 0.7152 * gv + 0.0722 * bv
            r[i] = rv
            g[i] = gv
            b[i] = bv
            l[i] = lv
            maxVal = max(maxVal, rv, gv, bv, lv)
        }

        for i in 0..<bins {
            r[i] /= maxVal
            g[i] /= maxVal
            b[i] /= maxVal
            l[i] /= maxVal
        }

        return HistogramData(red: r, green: g, blue: b, luma: l)
    }

    public func loadAndCacheLut(path: String) throws -> ParsedLut3D {
        lutLock.lock()
        if let cached = lutCache[path] {
            lutLock.unlock()
            return cached
        }
        lutLock.unlock()

        let parsed = try LutParser.load(from: URL(fileURLWithPath: path))
        lutLock.lock()
        lutCache[path] = parsed
        lutLock.unlock()
        return parsed
    }

    /// Bir CGImage üzerinden NSImage oluşturur.
    public func makeNSImage(from ciImage: CIImage) -> NSImage? {
        let normalized = normalizeOrigin(ciImage)
        let extent = normalized.extent
        guard !extent.isEmpty, extent.width.isFinite, extent.height.isFinite else {
            return nil
        }
        guard let cg = ciContext.createCGImage(normalized, from: extent) else {
            return nil
        }
        return NSImage(cgImage: cg, size: NSSize(width: extent.width, height: extent.height))
    }

    /// Filtre sekmesi için küçük preset önizlemesi üretir.
    public func renderThumbnail(source: CIImage, preset: FilterPreset, maxSide: CGFloat = 132) -> NSImage? {
        let thumbBase = makePreviewImage(from: normalizeOrigin(source), maxDimension: maxSide)
        var recipe = EditRecipe.clean
        recipe.presetId = preset.id
        recipe.presetIntensity = 1.0
        let filtered = render(source: thumbBase, mask: nil, recipe: recipe)
        return makeNSImage(from: filtered)
    }

    /// Tam çözünürlüklü görseli seçilen formatta belleğe kodlar.
    public func encodeData(
        source: CIImage,
        mask: CIImage?,
        faceMasks: FaceMaskSet? = nil,
        recipe: EditRecipe,
        format: ExportFormat,
        quality: Double,
        maxLongEdge: CGFloat? = nil,
        upscaleFactor: Double = 1.0,
        sourceURLForMetadata: URL? = nil,
        stripMetadata: Bool = true
    ) throws -> Data {
        var rendered = render(
            source: source,
            mask: mask,
            faceMasks: faceMasks,
            recipe: recipe,
            maxLongEdge: maxLongEdge,
            upscaleFactor: upscaleFactor
        )
        // Şeffaflık desteklemeyen formatlarda (JPEG) şeffaf pikselleri temiz beyaz zemine oturt.
        if format == .jpeg {
            let bg = CIImage(color: .white).cropped(to: rendered.extent)
            rendered = rendered.composited(over: bg).cropped(to: rendered.extent)
        }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let clampedQuality = Float(min(max(quality, 0.1), 1.0))

        let encodedData: Data
        switch format {
        case .png:
            guard let data = ciContext.pngRepresentation(of: rendered, format: .RGBA8, colorSpace: colorSpace, options: [:]) else {
                throw EngineError.encodingFailed("PNG verisi oluşturulamadı.")
            }
            encodedData = data

        case .jpeg:
            let opts: [CIImageRepresentationOption: Any] = [
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: clampedQuality
            ]
            guard let data = ciContext.jpegRepresentation(of: rendered, colorSpace: colorSpace, options: opts) else {
                throw EngineError.encodingFailed("JPEG verisi oluşturulamadı.")
            }
            encodedData = data

        case .heic:
            let opts: [CIImageRepresentationOption: Any] = [
                kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: clampedQuality
            ]
            guard let data = ciContext.heifRepresentation(of: rendered, format: .RGBA8, colorSpace: colorSpace, options: opts) else {
                throw EngineError.encodingFailed("HEIC verisi oluşturulamadı.")
            }
            encodedData = data

        case .tiff:
            guard let data = ciContext.tiffRepresentation(of: rendered, format: .RGBA8, colorSpace: colorSpace, options: [:]) else {
                throw EngineError.encodingFailed("TIFF verisi oluşturulamadı.")
            }
            encodedData = data
        }

        return MetadataInspector.applyMetadataPolicy(
            to: encodedData,
            format: format,
            quality: quality,
            sourceURL: sourceURLForMetadata,
            stripMetadata: stripMetadata
        )
    }

    /// Tam çözünürlüklü görseli doğrudan diske yazar.
    public func exportImage(
        source: CIImage,
        mask: CIImage?,
        faceMasks: FaceMaskSet? = nil,
        recipe: EditRecipe,
        format: ExportFormat,
        quality: Double,
        maxLongEdge: CGFloat? = nil,
        upscaleFactor: Double = 1.0,
        sourceURLForMetadata: URL? = nil,
        stripMetadata: Bool = true,
        destinationURL: URL
    ) throws {
        let data = try encodeData(
            source: source,
            mask: mask,
            faceMasks: faceMasks,
            recipe: recipe,
            format: format,
            quality: quality,
            maxLongEdge: maxLongEdge,
            upscaleFactor: upscaleFactor,
            sourceURLForMetadata: sourceURLForMetadata,
            stripMetadata: stripMetadata
        )
        try data.write(to: destinationURL, options: .atomic)
    }

    // MARK: - Dahili Core Image Adımları

    private func applyBackgroundMask(image: CIImage, mask: CIImage, style: BackgroundStyle) -> CIImage {
        let targetExtent = image.extent
        let maskExtent = mask.extent
        guard maskExtent.width > 0, maskExtent.height > 0 else { return image }

        let scaleX = targetExtent.width / maskExtent.width
        let scaleY = targetExtent.height / maskExtent.height
        let scaledMask = normalizeOrigin(
            mask.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        ).cropped(to: targetExtent)

        let bgImage: CIImage
        switch style {
        case .original:
            return image
        case .transparent:
            bgImage = CIImage.clear.cropped(to: targetExtent)
        case .solid(let hex):
            let rgb = BackgroundStyle.rgbComponents(fromHex: hex)
            let color = CIColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
            bgImage = CIImage(color: color).cropped(to: targetExtent)
        case .gradient(let topHex, let bottomHex):
            let topRGB = BackgroundStyle.rgbComponents(fromHex: topHex)
            let bottomRGB = BackgroundStyle.rgbComponents(fromHex: bottomHex)
            let grad = CIFilter.linearGradient()
            grad.point0 = CGPoint(x: targetExtent.midX, y: targetExtent.maxY)
            grad.color0 = CIColor(red: topRGB.r, green: topRGB.g, blue: topRGB.b, alpha: 1.0)
            grad.point1 = CGPoint(x: targetExtent.midX, y: targetExtent.minY)
            grad.color1 = CIColor(red: bottomRGB.r, green: bottomRGB.g, blue: bottomRGB.b, alpha: 1.0)
            bgImage = (grad.outputImage ?? CIImage.clear).cropped(to: targetExtent)
        }

        let blend = CIFilter.blendWithMask()
        blend.inputImage = image
        blend.backgroundImage = bgImage
        blend.maskImage = scaledMask
        return (blend.outputImage ?? image).cropped(to: targetExtent)
    }

    private func applyPreset(_ preset: FilterPreset, intensity: Double, to image: CIImage) -> CIImage {
        guard let filterName = preset.ciFilterName, let effectFilter = CIFilter(name: filterName) else {
            return image
        }
        effectFilter.setValue(image, forKey: kCIInputImageKey)
        if filterName == "CISepiaTone" {
            effectFilter.setValue(intensity, forKey: kCIInputIntensityKey)
            return (effectFilter.outputImage ?? image).cropped(to: image.extent)
        }

        guard let effected = effectFilter.outputImage?.cropped(to: image.extent) else {
            return image
        }
        if intensity >= 0.999 {
            return effected
        }
        let dissolve = CIFilter.dissolveTransition()
        dissolve.inputImage = image
        dissolve.targetImage = effected
        dissolve.time = Float(intensity)
        return (dissolve.outputImage ?? effected).cropped(to: image.extent)
    }

    private func applyAdjustments(
        _ adj: AdjustmentValues,
        preset: FilterPreset,
        intensity: Double,
        to source: CIImage
    ) -> CIImage {
        var image = source
        let extent = source.extent

        let effectiveExposure = adj.exposure + preset.exposureDelta * intensity
        if abs(effectiveExposure) > 0.001 {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = image
            filter.ev = Float(effectiveExposure)
            image = (filter.outputImage ?? image).cropped(to: extent)
        }

        let effectiveContrast = max(0.25, adj.contrast + preset.contrastDelta * intensity)
        let effectiveSaturation = max(0.0, adj.saturation + preset.saturationDelta * intensity)
        let effectiveBrightness = adj.brightness

        if abs(effectiveContrast - 1.0) > 0.001 ||
            abs(effectiveSaturation - 1.0) > 0.001 ||
            abs(effectiveBrightness) > 0.001 {
            let filter = CIFilter.colorControls()
            filter.inputImage = image
            filter.contrast = Float(effectiveContrast)
            filter.saturation = Float(effectiveSaturation)
            filter.brightness = Float(effectiveBrightness)
            image = (filter.outputImage ?? image).cropped(to: extent)
        }

        let effectiveTemp = adj.temperature + preset.temperatureDelta * intensity
        let effectiveTint = adj.tint + preset.tintDelta * intensity
        if abs(effectiveTemp) > 0.5 || abs(effectiveTint) > 0.5 {
            let filter = CIFilter.temperatureAndTint()
            filter.inputImage = image
            filter.neutral = CIVector(x: 6500, y: 0)
            filter.targetNeutral = CIVector(x: 6500 + effectiveTemp * 22.0, y: effectiveTint * 1.2)
            image = (filter.outputImage ?? image).cropped(to: extent)
        }

        if abs(adj.highlights - 1.0) > 0.001 || abs(adj.shadows) > 0.001 {
            let filter = CIFilter.highlightShadowAdjust()
            filter.inputImage = image
            filter.highlightAmount = Float(adj.highlights)
            filter.shadowAmount = Float(adj.shadows)
            image = (filter.outputImage ?? image).cropped(to: extent)
        }

        if adj.noiseReduction > 0.0005 {
            let filter = CIFilter.noiseReduction()
            filter.inputImage = image
            filter.noiseLevel = Float(adj.noiseReduction)
            filter.sharpness = 0.4
            image = (filter.outputImage ?? image).cropped(to: extent)
        }

        if adj.sharpness > 0.001 {
            let filter = CIFilter.sharpenLuminance()
            filter.inputImage = image
            filter.sharpness = Float(adj.sharpness)
            image = (filter.outputImage ?? image).cropped(to: extent)
        }

        let effectiveVignette = adj.vignette + preset.vignetteDelta * intensity
        if effectiveVignette > 0.001 {
            let filter = CIFilter.vignette()
            filter.inputImage = image
            filter.intensity = Float(effectiveVignette)
            filter.radius = Float(max(extent.width, extent.height) * 0.48)
            image = (filter.outputImage ?? image).cropped(to: extent)
        }

        return image
    }

    private func applyTransform(_ transform: TransformState, to source: CIImage) -> CIImage {
        var image = normalizeOrigin(source)

        // 1. Aynalama
        if transform.flipHorizontal || transform.flipVertical {
            let sx: CGFloat = transform.flipHorizontal ? -1.0 : 1.0
            let sy: CGFloat = transform.flipVertical ? -1.0 : 1.0
            let ext = image.extent
            var t = CGAffineTransform(translationX: ext.midX, y: ext.midY)
            t = t.scaledBy(x: sx, y: sy)
            t = t.translatedBy(x: -ext.midX, y: -ext.midY)
            image = normalizeOrigin(image.transformed(by: t))
        }

        // 2. 90° Saat Yönünde Adımlı Döndürme
        let turns = ((transform.rotationQuarterTurns % 4) + 4) % 4
        if turns > 0 {
            let radians = -CGFloat(turns) * (.pi * 0.5)
            image = normalizeOrigin(image.transformed(by: CGAffineTransform(rotationAngle: radians)))
        }

        // 3. Düzleştirme Açısı (-45 ... 45 derece), siyah köşesiz güvenli zoom ile
        if abs(transform.straightenAngle) > 0.05 {
            let ext = image.extent
            let rad = -CGFloat(transform.straightenAngle) * (.pi / 180.0)
            let w = ext.width
            let h = ext.height
            let cosA = abs(cos(rad))
            let sinA = abs(sin(rad))
            let scaleX = (w * cosA + h * sinA) / max(w, 1)
            let scaleY = (w * sinA + h * cosA) / max(h, 1)
            let safeScale = max(scaleX, scaleY)

            var t = CGAffineTransform(translationX: ext.midX, y: ext.midY)
            t = t.rotated(by: rad)
            t = t.scaledBy(x: safeScale, y: safeScale)
            t = t.translatedBy(x: -ext.midX, y: -ext.midY)
            image = image.transformed(by: t).cropped(to: ext)
            image = normalizeOrigin(image)
        }

        // 4. Kırpma (önce aspect oranına göre merkez kırpma, sonra normalize dikdörtgen)
        let ext = image.extent
        let aspectRect = transform.cropAspect.centeredCropRect(forWidth: ext.width, height: ext.height)
        let norm = transform.cropRectNormalized.clamped()
        let finalCrop = CGRect(
            x: floor(aspectRect.minX + norm.x * aspectRect.width),
            y: floor(aspectRect.minY + (1.0 - norm.y - norm.height) * aspectRect.height),
            width: max(1.0, floor(norm.width * aspectRect.width)),
            height: max(1.0, floor(norm.height * aspectRect.height))
        ).intersection(ext)

        if !finalCrop.isNull && !finalCrop.isEmpty {
            image = normalizeOrigin(image.cropped(to: finalCrop))
        }

        return image
    }

    private func applySpotStrokes(_ strokes: [SpotHealStroke], to source: CIImage) -> CIImage {
        var image = normalizeOrigin(source)
        let extent = image.extent
        let w = extent.width
        let h = extent.height
        let shortEdge = min(w, h)
        guard w > 1, h > 1 else { return image }

        for rawStroke in strokes {
            let stroke = rawStroke.clamped()
            let radiusPx = max(3.0, stroke.radius * shortEdge)
            let cx = stroke.x * w
            let cy = (1.0 - stroke.y) * h

            guard let maskCI = makeRadialStrokeMask(
                center: CGPoint(x: cx, y: cy),
                radius: radiusPx,
                strength: stroke.strength,
                size: extent.size
            ) else {
                continue
            }

            let patchSource: CIImage
            switch stroke.mode {
            case .heal:
                let median = CIFilter(name: "CIMedianFilter")
                median?.setValue(image, forKey: kCIInputImageKey)
                let medianOut = (median?.outputImage ?? image).cropped(to: extent)

                let blur = CIFilter.gaussianBlur()
                blur.inputImage = medianOut
                blur.radius = Float(max(1.0, radiusPx * 0.16))
                patchSource = (blur.outputImage ?? medianOut).cropped(to: extent)

            case .soften:
                let blur = CIFilter.gaussianBlur()
                blur.inputImage = image
                blur.radius = Float(max(1.5, radiusPx * 0.25))
                patchSource = (blur.outputImage ?? image).cropped(to: extent)
            }

            let blend = CIFilter.blendWithMask()
            blend.inputImage = patchSource
            blend.backgroundImage = image
            blend.maskImage = maskCI
            image = (blend.outputImage ?? image).cropped(to: extent)
        }

        return image
    }

    private func makeRadialStrokeMask(
        center: CGPoint,
        radius: Double,
        strength: Double,
        size: CGSize
    ) -> CIImage? {
        let maskWidth = max(16, min(1024, Int(round(size.width * 0.5))))
        let maskHeight = max(16, min(1024, Int(round(size.height * 0.5))))
        let scaleX = CGFloat(maskWidth) / size.width
        let scaleY = CGFloat(maskHeight) / size.height

        let cs = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: maskWidth,
            height: maskHeight,
            bitsPerComponent: 8,
            bytesPerRow: maskWidth,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }

        ctx.setFillColor(gray: 0.0, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: maskWidth, height: maskHeight))

        let scaledCenter = CGPoint(x: center.x * scaleX, y: center.y * scaleY)
        let scaledRadius = CGFloat(radius) * max(scaleX, scaleY)
        let alpha = CGFloat(min(max(strength, 0.1), 1.0))

        let colors = [
            CGColor(gray: alpha, alpha: 1.0),
            CGColor(gray: alpha * 0.65, alpha: 1.0),
            CGColor(gray: 0.0, alpha: 1.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0.0, 0.55, 1.0]) {
            ctx.drawRadialGradient(
                grad,
                startCenter: scaledCenter,
                startRadius: 0,
                endCenter: scaledCenter,
                endRadius: max(1.0, scaledRadius),
                options: []
            )
        }

        guard let cg = ctx.makeImage() else { return nil }
        let maskCI = CIImage(cgImage: cg)
        let upScale = CGAffineTransform(
            scaleX: size.width / CGFloat(maskWidth),
            y: size.height / CGFloat(maskHeight)
        )
        return maskCI.transformed(by: upScale).cropped(to: CGRect(origin: .zero, size: size))
    }

    private func makePreviewImage(from normalized: CIImage, maxDimension: CGFloat) -> CIImage {
        let w = normalized.extent.width
        let h = normalized.extent.height
        let longest = max(w, h)
        guard longest > maxDimension, longest > 0 else {
            return normalized
        }
        let scale = maxDimension / longest
        let scaled = normalized.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return normalizeOrigin(scaled)
    }

    // MARK: - Faz 3 GPU İşlemleri

    private func applyPortraitDepth(_ settings: PortraitDepthSettings, mask: CIImage, to source: CIImage) -> CIImage {
        let extent = source.extent
        guard mask.extent.width > 0, mask.extent.height > 0 else { return source }
        let scaleX = extent.width / mask.extent.width
        let scaleY = extent.height / mask.extent.height
        let scaledMask = normalizeOrigin(
            mask.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        ).cropped(to: extent)

        var bg = source
        if settings.bokehIntensity > 0.001 {
            let shortEdge = max(min(extent.width, extent.height), 1)
            let blurRadius = Float(max(4.0, shortEdge * 0.022 * settings.bokehIntensity))
            let disc = CIFilter.discBlur()
            disc.inputImage = bg.clampedToExtent()
            disc.radius = blurRadius
            bg = (disc.outputImage ?? bg).cropped(to: extent)
        }

        if settings.colorPopIntensity > 0.001 {
            let cc = CIFilter.colorControls()
            cc.inputImage = bg
            cc.saturation = Float(max(0.0, 1.0 - settings.colorPopIntensity))
            cc.brightness = Float(-0.08 * settings.colorPopIntensity)
            bg = (cc.outputImage ?? bg).cropped(to: extent)
        }

        let blend = CIFilter.blendWithMask()
        blend.inputImage = source
        blend.backgroundImage = bg
        blend.maskImage = scaledMask
        return (blend.outputImage ?? source).cropped(to: extent)
    }

    private func applyAutoEnhance(to source: CIImage) -> CIImage {
        let extent = source.extent
        let filters = source.autoAdjustmentFilters(options: [.redEye: false])
        var current = source
        for filter in filters {
            filter.setValue(current, forKey: kCIInputImageKey)
            if let out = filter.outputImage {
                current = out.cropped(to: extent)
            }
        }
        return current
    }

    private func applyLut(path: String, intensity: Double, to source: CIImage) -> CIImage {
        guard let lut = try? loadAndCacheLut(path: path),
              let cubeFilter = CIFilter(name: "CIColorCubeWithColorSpace") else {
            return source
        }
        let extent = source.extent
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        cubeFilter.setValue(lut.dimension, forKey: "inputCubeDimension")
        cubeFilter.setValue(lut.cubeData, forKey: "inputCubeData")
        cubeFilter.setValue(cs, forKey: "inputColorSpace")
        cubeFilter.setValue(source, forKey: kCIInputImageKey)

        guard let lutOut = cubeFilter.outputImage?.cropped(to: extent) else {
            return source
        }
        let clamped = min(max(intensity, 0.0), 1.0)
        if clamped >= 0.999 {
            return lutOut
        }
        let dissolve = CIFilter.dissolveTransition()
        dissolve.inputImage = source
        dissolve.targetImage = lutOut
        dissolve.time = Float(clamped)
        return (dissolve.outputImage ?? lutOut).cropped(to: extent)
    }

    private func applyToneCurve(_ curve: ToneCurveValues, to source: CIImage) -> CIImage {
        let filter = CIFilter.toneCurve()
        filter.inputImage = source
        filter.point0 = CGPoint(x: 0.0, y: min(max(curve.blacks, 0.0), 0.35))
        filter.point1 = CGPoint(x: 0.25, y: min(max(curve.shadows, 0.0), 0.65))
        filter.point2 = CGPoint(x: 0.50, y: min(max(curve.midtones, 0.1), 0.9))
        filter.point3 = CGPoint(x: 0.75, y: min(max(curve.highlights, 0.35), 1.0))
        filter.point4 = CGPoint(x: 1.0, y: min(max(curve.whites, 0.65), 1.0))
        return (filter.outputImage ?? source).cropped(to: source.extent)
    }

    private func applyArtisticStyle(_ style: ArtisticStyle, intensity: Double, to source: CIImage) -> CIImage {
        let extent = source.extent
        let clamped = min(max(intensity, 0.0), 1.0)
        guard style != .none, clamped > 0.001 else { return source }

        let shortEdge = max(min(extent.width, extent.height), 1)
        let styled: CIImage

        switch style {
        case .none:
            return source
        case .sketch:
            let line = CIFilter.lineOverlay()
            line.inputImage = source
            line.nrNoiseLevel = 0.05
            line.nrSharpness = 0.71
            line.edgeIntensity = 1.15
            line.threshold = 0.12
            line.contrast = 50.0
            let paper = CIImage(color: CIColor(red: 0.96, green: 0.95, blue: 0.92, alpha: 1.0)).cropped(to: extent)
            styled = (line.outputImage ?? source).composited(over: paper).cropped(to: extent)

        case .comic:
            let comic = CIFilter.comicEffect()
            comic.inputImage = source
            styled = (comic.outputImage ?? source).cropped(to: extent)

        case .halftone:
            let halftone = CIFilter.cmykHalftone()
            halftone.inputImage = source
            halftone.center = CGPoint(x: extent.midX, y: extent.midY)
            halftone.width = Float(max(4.0, shortEdge * 0.012))
            halftone.angle = 0.35
            halftone.sharpness = 0.75
            styled = (halftone.outputImage ?? source).cropped(to: extent)

        case .oilPaint:
            let median = CIFilter(name: "CIMedianFilter")
            median?.setValue(source, forKey: kCIInputImageKey)
            let m1 = (median?.outputImage ?? source).cropped(to: extent)
            median?.setValue(m1, forKey: kCIInputImageKey)
            let m2 = (median?.outputImage ?? m1).cropped(to: extent)
            let cc = CIFilter.colorControls()
            cc.inputImage = m2
            cc.saturation = 1.28
            cc.contrast = 1.12
            styled = (cc.outputImage ?? m2).cropped(to: extent)

        case .pixelArt:
            let pix = CIFilter.pixellate()
            pix.inputImage = source.clampedToExtent()
            pix.scale = Float(max(6.0, shortEdge * 0.018))
            styled = (pix.outputImage ?? source).cropped(to: extent)
        }

        if clamped >= 0.999 {
            return styled
        }
        let dissolve = CIFilter.dissolveTransition()
        dissolve.inputImage = source
        dissolve.targetImage = styled
        dissolve.time = Float(clamped)
        return (dissolve.outputImage ?? styled).cropped(to: extent)
    }

    private func applyFrameFill(_ settings: FrameFillSettings, to source: CIImage) -> CIImage {
        let fg = normalizeOrigin(source)
        let fgW = fg.extent.width
        let fgH = fg.extent.height
        guard fgW > 1, fgH > 1 else { return fg }

        let targetRatio = settings.targetAspect.ratio ?? (fgW / fgH)
        let pad = min(max(settings.paddingFraction, 0.0), 0.25)

        // Fotoğrafı kırpmadan sığdıracak en küçük hedef tuvali hesapla
        let neededW = fgW / max(1.0 - pad * 2.0, 0.2)
        let neededH = fgH / max(1.0 - pad * 2.0, 0.2)
        let canvasW: CGFloat
        let canvasH: CGFloat
        if (neededW / neededH) > targetRatio {
            canvasW = ceil(neededW)
            canvasH = ceil(neededW / targetRatio)
        } else {
            canvasH = ceil(neededH)
            canvasW = ceil(neededH * targetRatio)
        }
        let canvasExtent = CGRect(x: 0, y: 0, width: canvasW, height: canvasH)

        let background: CIImage
        switch settings.style {
        case .blurFill:
            let fillScale = max(canvasW / fgW, canvasH / fgH)
            let scaled = normalizeOrigin(fg.transformed(by: CGAffineTransform(scaleX: fillScale, y: fillScale)))
            let cropX = max(0, (scaled.extent.width - canvasW) * 0.5)
            let cropY = max(0, (scaled.extent.height - canvasH) * 0.5)
            let croppedBg = normalizeOrigin(scaled.cropped(to: CGRect(x: cropX, y: cropY, width: canvasW, height: canvasH)))
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = croppedBg.clampedToExtent()
            blur.radius = Float(max(8.0, settings.blurRadius))
            let cc = CIFilter.colorControls()
            cc.inputImage = (blur.outputImage ?? croppedBg).cropped(to: canvasExtent)
            cc.brightness = -0.06
            background = (cc.outputImage ?? croppedBg).cropped(to: canvasExtent)

        case .darkGlass:
            let grad = CIFilter.linearGradient()
            grad.point0 = CGPoint(x: 0, y: canvasH)
            grad.color0 = CIColor(red: 0.11, green: 0.15, blue: 0.24, alpha: 1.0)
            grad.point1 = CGPoint(x: canvasW, y: 0)
            grad.color1 = CIColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1.0)
            background = (grad.outputImage ?? CIImage.black).cropped(to: canvasExtent)

        case .whiteGallery:
            background = CIImage(color: CIColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1.0)).cropped(to: canvasExtent)

        case .blackMatte:
            background = CIImage(color: CIColor(red: 0.04, green: 0.04, blue: 0.06, alpha: 1.0)).cropped(to: canvasExtent)
        }

        let offsetX = floor((canvasW - fgW) * 0.5)
        let offsetY = floor((canvasH - fgH) * 0.5)
        let positionedFg = fg.transformed(by: CGAffineTransform(translationX: offsetX, y: offsetY))
        return positionedFg.composited(over: background).cropped(to: canvasExtent)
    }

    private func applyWatermark(_ settings: WatermarkSettings, to source: CIImage) -> CIImage {
        let trimmed = settings.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return source }

        let image = normalizeOrigin(source)
        let extent = image.extent
        let w = Int(round(extent.width))
        let h = Int(round(extent.height))
        guard w > 10, h > 10 else { return image }

        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }

        let shortEdge = CGFloat(min(w, h))
        let fontSize = max(14.0, shortEdge * CGFloat(min(max(settings.sizeScale, 0.02), 0.14)))
        let alpha = CGFloat(min(max(settings.opacity, 0.1), 1.0))

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(alpha * 0.75)
        shadow.shadowOffset = NSSize(width: 1, height: -1)
        shadow.shadowBlurRadius = max(2, fontSize * 0.12)

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(alpha),
            .shadow: shadow
        ]
        let attrStr = NSAttributedString(string: trimmed, attributes: attrs)
        let textSize = attrStr.size()
        let margin = max(16.0, shortEdge * 0.04)

        let graphicsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsCtx

        switch settings.position {
        case .bottomRight:
            attrStr.draw(at: NSPoint(x: CGFloat(w) - textSize.width - margin, y: margin))
        case .bottomLeft:
            attrStr.draw(at: NSPoint(x: margin, y: margin))
        case .topRight:
            attrStr.draw(at: NSPoint(x: CGFloat(w) - textSize.width - margin, y: CGFloat(h) - textSize.height - margin))
        case .topLeft:
            attrStr.draw(at: NSPoint(x: margin, y: CGFloat(h) - textSize.height - margin))
        case .center:
            attrStr.draw(at: NSPoint(x: (CGFloat(w) - textSize.width) * 0.5, y: (CGFloat(h) - textSize.height) * 0.5))
        case .tiled:
            let stepX = max(textSize.width + margin * 2.2, 120)
            let stepY = max(textSize.height + margin * 2.4, 90)
            var y: CGFloat = margin
            var row = 0
            while y < CGFloat(h) {
                var x: CGFloat = (row % 2 == 0) ? margin : margin + stepX * 0.45
                while x < CGFloat(w) {
                    attrStr.draw(at: NSPoint(x: x, y: y))
                    x += stepX
                }
                y += stepY
                row += 1
            }
        }

        NSGraphicsContext.restoreGraphicsState()

        guard let overlayCG = ctx.makeImage() else { return image }
        let overlayCI = CIImage(cgImage: overlayCG)
        return overlayCI.composited(over: image).cropped(to: extent)
    }

    private func applySmartUpscale(factor: Double, to source: CIImage) -> CIImage {
        let clampedFactor = min(max(factor, 1.0), 4.0)
        guard clampedFactor > 1.01 else { return source }

        let lanczos = CIFilter.lanczosScaleTransform()
        lanczos.inputImage = normalizeOrigin(source)
        lanczos.scale = Float(clampedFactor)
        lanczos.aspectRatio = 1.0
        guard let scaled = lanczos.outputImage else { return source }
        let normalized = normalizeOrigin(scaled)
        let extent = normalized.extent

        let nr = CIFilter.noiseReduction()
        nr.inputImage = normalized
        nr.noiseLevel = 0.012
        nr.sharpness = 0.35
        let denoised = (nr.outputImage ?? normalized).cropped(to: extent)

        let sharp = CIFilter.unsharpMask()
        sharp.inputImage = denoised
        sharp.radius = 1.35
        sharp.intensity = 0.45
        return (sharp.outputImage ?? denoised).cropped(to: extent)
    }

    private func normalizeOrigin(_ image: CIImage) -> CIImage {
        let ext = image.extent
        guard ext.origin.x != 0 || ext.origin.y != 0 else {
            return image
        }
        guard ext.origin.x.isFinite && ext.origin.y.isFinite else {
            return image
        }
        return image.transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
    }
}
