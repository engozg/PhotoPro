import Foundation

/// Standart 0..1 aralığında kırpma dikdörtgeni.
public struct NormalizedRect: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public static let full = NormalizedRect(x: 0, y: 0, width: 1, height: 1)

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// Değerleri [0, 1] sınırları içinde tutar ve minimum boyutu garanti eder.
    public func clamped(minSize: Double = 0.05) -> NormalizedRect {
        let clampedMin = min(max(minSize, 0.01), 1.0)
        let w = min(max(width, clampedMin), 1.0)
        let h = min(max(height, clampedMin), 1.0)
        let nx = min(max(x, 0.0), 1.0 - w)
        let ny = min(max(y, 0.0), 1.0 - h)
        return NormalizedRect(x: nx, y: ny, width: w, height: h)
    }
}

/// Hazır kırpma en-boy oranları.
public enum CropAspectRatio: String, CaseIterable, Codable, Identifiable, Sendable {
    case free
    case square
    case portrait45
    case portrait34
    case landscape43
    case story916
    case cinema169

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .free: return "Serbest"
        case .square: return "1:1"
        case .portrait45: return "4:5"
        case .portrait34: return "3:4"
        case .landscape43: return "4:3"
        case .story916: return "9:16"
        case .cinema169: return "16:9"
        }
    }

    public var subtitle: String {
        switch self {
        case .free: return "Orijinal"
        case .square: return "Kare"
        case .portrait45: return "Instagram"
        case .portrait34: return "Portre"
        case .landscape43: return "Klasik"
        case .story916: return "Hikaye"
        case .cinema169: return "Sinema"
        }
    }

    /// Genişlik / Yükseklik oranı.
    public var ratio: Double? {
        switch self {
        case .free: return nil
        case .square: return 1.0
        case .portrait45: return 4.0 / 5.0
        case .portrait34: return 3.0 / 4.0
        case .landscape43: return 4.0 / 3.0
        case .story916: return 9.0 / 16.0
        case .cinema169: return 16.0 / 9.0
        }
    }

    /// Verilen piksel boyutları içinde merkezden bu orana uygun piksel kırpma dikdörtgeni hesaplar.
    public func centeredCropRect(forWidth width: Double, height: Double) -> CGRect {
        guard width > 0, height > 0 else { return .zero }
        guard let targetRatio = ratio else {
            return CGRect(x: 0, y: 0, width: width, height: height)
        }
        let currentRatio = width / height
        if currentRatio > targetRatio {
            let newWidth = height * targetRatio
            let xOffset = (width - newWidth) * 0.5
            return CGRect(x: xOffset, y: 0, width: newWidth, height: height)
        } else {
            let newHeight = width / targetRatio
            let yOffset = (height - newHeight) * 0.5
            return CGRect(x: 0, y: yOffset, width: width, height: newHeight)
        }
    }
}

/// Arka plan kaldırma sonrasında uygulanacak zemin stili.
public enum BackgroundStyle: Codable, Equatable, Hashable, Sendable {
    case original
    case transparent
    case solid(hex: String)
    case gradient(topHex: String, bottomHex: String)

    public var displayName: String {
        switch self {
        case .original: return "Orijinal"
        case .transparent: return "Şeffaf"
        case .solid(let hex): return "Düz (\(hex.uppercased()))"
        case .gradient: return "Gradyan"
        }
    }

    public static func rgbComponents(fromHex hex: String) -> (r: Double, g: Double, b: Double) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var intVal: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&intVal)
        if cleaned.count == 6 {
            let r = Double((intVal >> 16) & 0xFF) / 255.0
            let g = Double((intVal >> 8) & 0xFF) / 255.0
            let b = Double(intVal & 0xFF) / 255.0
            return (r, g, b)
        }
        return (1.0, 1.0, 1.0)
    }
}

/// Stüdyo hazır arka plan seçenekleri.
public struct BackgroundPresetItem: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let style: BackgroundStyle

    public static let studioPresets: [BackgroundPresetItem] = [
        BackgroundPresetItem(id: "transparent", title: "Şeffaf", style: .transparent),
        BackgroundPresetItem(id: "white", title: "Saf Beyaz", style: .solid(hex: "#FFFFFF")),
        BackgroundPresetItem(id: "black", title: "Mat Siyah", style: .solid(hex: "#0D1017")),
        BackgroundPresetItem(id: "studioGray", title: "Stüdyo Grisi", style: .solid(hex: "#272C38")),
        BackgroundPresetItem(id: "neonPurple", title: "Neon Mor", style: .gradient(topHex: "#5B21B6", bottomHex: "#EC4899")),
        BackgroundPresetItem(id: "ocean", title: "Okyanus", style: .gradient(topHex: "#0284C7", bottomHex: "#0F172A")),
        BackgroundPresetItem(id: "sunset", title: "Gün Batımı", style: .gradient(topHex: "#F97316", bottomHex: "#9333EA"))
    ]
}

/// Core Image tabanlı temel ışık, renk ve detay ayarları.
public struct AdjustmentValues: Codable, Equatable, Hashable, Sendable {
    public var exposure: Double = 0.0          // -2.0 ... 2.0
    public var brightness: Double = 0.0        // -0.5 ... 0.5
    public var contrast: Double = 1.0          // 0.5 ... 1.5
    public var saturation: Double = 1.0        // 0.0 ... 2.0
    public var temperature: Double = 0.0       // -100 ... 100
    public var tint: Double = 0.0              // -100 ... 100
    public var highlights: Double = 1.0        // 0.0 ... 1.0 (1.0 = nötr)
    public var shadows: Double = 0.0           // 0.0 ... 1.0 (0.0 = nötr)
    public var sharpness: Double = 0.0         // 0.0 ... 1.5
    public var vignette: Double = 0.0          // 0.0 ... 2.0
    public var noiseReduction: Double = 0.0    // 0.0 ... 0.1

    public static let neutral = AdjustmentValues()

    public init(
        exposure: Double = 0.0,
        brightness: Double = 0.0,
        contrast: Double = 1.0,
        saturation: Double = 1.0,
        temperature: Double = 0.0,
        tint: Double = 0.0,
        highlights: Double = 1.0,
        shadows: Double = 0.0,
        sharpness: Double = 0.0,
        vignette: Double = 0.0,
        noiseReduction: Double = 0.0
    ) {
        self.exposure = exposure
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
        self.temperature = temperature
        self.tint = tint
        self.highlights = highlights
        self.shadows = shadows
        self.sharpness = sharpness
        self.vignette = vignette
        self.noiseReduction = noiseReduction
    }
}

/// Döndürme, aynalama, düzleştirme ve kırpma durumu.
public struct TransformState: Codable, Equatable, Hashable, Sendable {
    public var rotationQuarterTurns: Int = 0   // 0, 1, 2, 3 (saat yönünde 90° adımlar)
    public var straightenAngle: Double = 0.0   // -45 ... 45 derece
    public var flipHorizontal: Bool = false
    public var flipVertical: Bool = false
    public var cropAspect: CropAspectRatio = .free
    public var cropRectNormalized: NormalizedRect = .full

    public static let identity = TransformState()

    public init(
        rotationQuarterTurns: Int = 0,
        straightenAngle: Double = 0.0,
        flipHorizontal: Bool = false,
        flipVertical: Bool = false,
        cropAspect: CropAspectRatio = .free,
        cropRectNormalized: NormalizedRect = .full
    ) {
        self.rotationQuarterTurns = ((rotationQuarterTurns % 4) + 4) % 4
        self.straightenAngle = straightenAngle
        self.flipHorizontal = flipHorizontal
        self.flipVertical = flipVertical
        self.cropAspect = cropAspect
        self.cropRectNormalized = cropRectNormalized.clamped()
    }
}

/// Yerleşik yaratıcı renk/film ön ayarı.
public struct FilterPreset: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let ciFilterName: String?
    public let exposureDelta: Double
    public let contrastDelta: Double
    public let saturationDelta: Double
    public let temperatureDelta: Double
    public let tintDelta: Double
    public let vignetteDelta: Double

    public init(
        id: String,
        name: String,
        ciFilterName: String? = nil,
        exposureDelta: Double = 0,
        contrastDelta: Double = 0,
        saturationDelta: Double = 0,
        temperatureDelta: Double = 0,
        tintDelta: Double = 0,
        vignetteDelta: Double = 0
    ) {
        self.id = id
        self.name = name
        self.ciFilterName = ciFilterName
        self.exposureDelta = exposureDelta
        self.contrastDelta = contrastDelta
        self.saturationDelta = saturationDelta
        self.temperatureDelta = temperatureDelta
        self.tintDelta = tintDelta
        self.vignetteDelta = vignetteDelta
    }
}

/// 22 adet yerel GPU hızlandırmalı filtre ön ayarı.
public enum FilterPresetCatalog {
    public static let all: [FilterPreset] = [
        FilterPreset(id: "original", name: "Orijinal"),
        FilterPreset(id: "cinematic", name: "Sinematik", ciFilterName: "CIPhotoEffectProcess", contrastDelta: 0.10, saturationDelta: -0.10, temperatureDelta: -8, vignetteDelta: 0.35),
        FilterPreset(id: "tealOrange", name: "Teal & Orange", contrastDelta: 0.14, saturationDelta: 0.18, temperatureDelta: 16, tintDelta: -14, vignetteDelta: 0.25),
        FilterPreset(id: "warmSunset", name: "Gün Batımı", exposureDelta: 0.08, contrastDelta: 0.08, saturationDelta: 0.22, temperatureDelta: 36, tintDelta: 10),
        FilterPreset(id: "coolNordic", name: "Soğuk Kuzey", contrastDelta: 0.06, saturationDelta: -0.18, temperatureDelta: -34, tintDelta: -6),
        FilterPreset(id: "matteFilm", name: "Mat Film", ciFilterName: "CIPhotoEffectFade", exposureDelta: 0.05, contrastDelta: -0.08, saturationDelta: -0.12),
        FilterPreset(id: "retro70", name: "Retro 70s", ciFilterName: "CIPhotoEffectTransfer", contrastDelta: 0.05, saturationDelta: -0.05, temperatureDelta: 18, vignetteDelta: 0.30),
        FilterPreset(id: "sepia", name: "Sepya", ciFilterName: "CISepiaTone", saturationDelta: -0.15, vignetteDelta: 0.25),
        FilterPreset(id: "noir", name: "Noir S&B", ciFilterName: "CIPhotoEffectNoir", contrastDelta: 0.16, vignetteDelta: 0.40),
        FilterPreset(id: "highContrastBW", name: "Sert S&B", ciFilterName: "CIPhotoEffectMono", contrastDelta: 0.28),
        FilterPreset(id: "portraitGlow", name: "Portre Parıltısı", exposureDelta: 0.15, contrastDelta: -0.04, saturationDelta: 0.08, temperatureDelta: 12),
        FilterPreset(id: "vividNature", name: "Canlı Doğa", contrastDelta: 0.10, saturationDelta: 0.36, temperatureDelta: 6),
        FilterPreset(id: "cyberpunk", name: "Cyberpunk", contrastDelta: 0.22, saturationDelta: 0.34, temperatureDelta: -24, tintDelta: 34, vignetteDelta: 0.35),
        FilterPreset(id: "pastelSoft", name: "Pastel Yumuşak", exposureDelta: 0.14, contrastDelta: -0.12, saturationDelta: -0.22, tintDelta: 8),
        FilterPreset(id: "goldenHour", name: "Altın Saat", exposureDelta: 0.12, contrastDelta: 0.06, saturationDelta: 0.20, temperatureDelta: 42),
        FilterPreset(id: "dramatic", name: "Dramatik", contrastDelta: 0.28, saturationDelta: -0.20, vignetteDelta: 0.55),
        FilterPreset(id: "darkMoody", name: "Koyu Moody", exposureDelta: -0.22, contrastDelta: 0.18, saturationDelta: -0.24, temperatureDelta: -12, vignetteDelta: 0.60),
        FilterPreset(id: "chrome", name: "Krom", ciFilterName: "CIPhotoEffectChrome", contrastDelta: 0.08),
        FilterPreset(id: "polaroid", name: "Polaroid", ciFilterName: "CIPhotoEffectInstant", contrastDelta: 0.05, temperatureDelta: 10, vignetteDelta: 0.22),
        FilterPreset(id: "studioCrisp", name: "Stüdyo Net", exposureDelta: 0.05, contrastDelta: 0.14, saturationDelta: 0.10),
        FilterPreset(id: "silverTone", name: "Gümüş Ton", ciFilterName: "CIPhotoEffectTonal", contrastDelta: 0.10),
        FilterPreset(id: "autumn", name: "Sonbahar", contrastDelta: 0.10, saturationDelta: 0.16, temperatureDelta: 28, tintDelta: 12, vignetteDelta: 0.20)
    ]

    public static func preset(withId id: String) -> FilterPreset {
        all.first(where: { $0.id == id }) ?? all[0]
    }
}

/// Yerel yüz rötuşu ayarları (Apple Vision yüz işaret noktalarına dayalı).
public struct FaceRetouchValues: Codable, Equatable, Hashable, Sendable {
    public var skinSmooth: Double = 0.0        // 0.0 ... 1.0
    public var eyeBrighten: Double = 0.0       // 0.0 ... 1.0
    public var underEyeBrighten: Double = 0.0  // 0.0 ... 1.0
    public var lipEnhance: Double = 0.0        // 0.0 ... 1.0
    public var smileWhiten: Double = 0.0       // 0.0 ... 1.0

    public static let neutral = FaceRetouchValues()

    public var isNeutral: Bool {
        skinSmooth < 0.001 &&
        eyeBrighten < 0.001 &&
        underEyeBrighten < 0.001 &&
        lipEnhance < 0.001 &&
        smileWhiten < 0.001
    }

    public init(
        skinSmooth: Double = 0.0,
        eyeBrighten: Double = 0.0,
        underEyeBrighten: Double = 0.0,
        lipEnhance: Double = 0.0,
        smileWhiten: Double = 0.0
    ) {
        self.skinSmooth = skinSmooth
        self.eyeBrighten = eyeBrighten
        self.underEyeBrighten = underEyeBrighten
        self.lipEnhance = lipEnhance
        self.smileWhiten = smileWhiten
    }
}

/// Tuval üzeri leke / düzeltme fırçası modu.
public enum SpotBrushMode: String, Codable, Equatable, Hashable, Sendable, CaseIterable, Identifiable {
    case heal
    case soften

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .heal: return "Leke Düzelt"
        case .soften: return "Bölgesel Yumuşat"
        }
    }
}

/// Dönüşüm sonrası görüntü uzayında normalize [0, 1] fırça darbesi.
public struct SpotHealStroke: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var x: Double       // 0.0 ... 1.0 (soldan sağa)
    public var y: Double       // 0.0 ... 1.0 (yukarıdan aşağıya)
    public var radius: Double  // 0.008 ... 0.12 (görüntü kısa kenarına oranla)
    public var strength: Double // 0.1 ... 1.0
    public var mode: SpotBrushMode

    public init(
        id: UUID = UUID(),
        x: Double,
        y: Double,
        radius: Double = 0.035,
        strength: Double = 0.85,
        mode: SpotBrushMode = .heal
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.radius = radius
        self.strength = strength
        self.mode = mode
    }

    public func clamped() -> SpotHealStroke {
        SpotHealStroke(
            id: id,
            x: min(max(x, 0.0), 1.0),
            y: min(max(y, 0.0), 1.0),
            radius: min(max(radius, 0.008), 0.12),
            strength: min(max(strength, 0.1), 1.0),
            mode: mode
        )
    }
}

/// 5 noktalı ton eğrisi değerleri (Y giriş -> Y çıkış).
public struct ToneCurveValues: Codable, Equatable, Hashable, Sendable {
    public var blacks: Double = 0.0        // 0.0 ... 0.25
    public var shadows: Double = 0.25      // 0.0 ... 0.50
    public var midtones: Double = 0.50     // 0.15 ... 0.85
    public var highlights: Double = 0.75   // 0.50 ... 1.0
    public var whites: Double = 1.0        // 0.75 ... 1.0

    public static let neutral = ToneCurveValues()

    public var isNeutral: Bool {
        abs(blacks - 0.0) < 0.002 &&
        abs(shadows - 0.25) < 0.002 &&
        abs(midtones - 0.50) < 0.002 &&
        abs(highlights - 0.75) < 0.002 &&
        abs(whites - 1.0) < 0.002
    }

    public init(
        blacks: Double = 0.0,
        shadows: Double = 0.25,
        midtones: Double = 0.50,
        highlights: Double = 0.75,
        whites: Double = 1.0
    ) {
        self.blacks = blacks
        self.shadows = shadows
        self.midtones = midtones
        self.highlights = highlights
        self.whites = whites
    }
}

/// Portre modunda alan derinliği (Bokeh) ve seçici renk (Color Pop) ayarları.
public struct PortraitDepthSettings: Codable, Equatable, Hashable, Sendable {
    public var bokehIntensity: Double = 0.0     // 0.0 ... 1.0
    public var colorPopIntensity: Double = 0.0  // 0.0 ... 1.0

    public static let neutral = PortraitDepthSettings()

    public var isNeutral: Bool {
        bokehIntensity < 0.001 && colorPopIntensity < 0.001
    }

    public init(bokehIntensity: Double = 0.0, colorPopIntensity: Double = 0.0) {
        self.bokehIntensity = bokehIntensity
        self.colorPopIntensity = colorPopIntensity
    }
}

/// Kırpmadan oran uyarlama zemin stilleri.
public enum FrameFillStyle: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case blurFill
    case darkGlass
    case whiteGallery
    case blackMatte

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .blurFill: return "Bulanık Cam"
        case .darkGlass: return "Koyu Stüdyo"
        case .whiteGallery: return "Beyaz Galeri"
        case .blackMatte: return "Mat Siyah"
        }
    }
}

/// Kırpmadan sosyal medya oranlarına uyarlama (Blur-Fill) ayarları.
public struct FrameFillSettings: Codable, Equatable, Hashable, Sendable {
    public var enabled: Bool = false
    public var targetAspect: CropAspectRatio = .story916
    public var style: FrameFillStyle = .blurFill
    public var paddingFraction: Double = 0.05
    public var blurRadius: Double = 32.0

    public init(
        enabled: Bool = false,
        targetAspect: CropAspectRatio = .story916,
        style: FrameFillStyle = .blurFill,
        paddingFraction: Double = 0.05,
        blurRadius: Double = 32.0
    ) {
        self.enabled = enabled
        self.targetAspect = targetAspect
        self.style = style
        self.paddingFraction = paddingFraction
        self.blurRadius = blurRadius
    }
}

/// %100 yerel Core Image artistik stil efektleri.
public enum ArtisticStyle: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case none
    case sketch
    case comic
    case halftone
    case oilPaint
    case pixelArt

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return "Yok"
        case .sketch: return "Karakalem"
        case .comic: return "Çizgi Roman"
        case .halftone: return "Halftone Baskı"
        case .oilPaint: return "Yağlı Boya"
        case .pixelArt: return "Piksel Sanat"
        }
    }
}

/// Apple Vision tabanlı tek tıkla yüz sansürleme modu.
public enum FacePrivacyMode: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case none
    case blur
    case pixelate

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return "Yok"
        case .blur: return "Bulanıklaştır"
        case .pixelate: return "Pikselleştir"
        }
    }
}

/// Filigran konum seçenekleri.
public enum WatermarkPosition: String, CaseIterable, Codable, Equatable, Hashable, Sendable, Identifiable {
    case bottomRight
    case bottomLeft
    case topRight
    case topLeft
    case center
    case tiled

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bottomRight: return "Sağ Alt"
        case .bottomLeft: return "Sol Alt"
        case .topRight: return "Sağ Üst"
        case .topLeft: return "Sol Üst"
        case .center: return "Merkez"
        case .tiled: return "Döşeli"
        }
    }
}

/// Metin filigranı ayarları.
public struct WatermarkSettings: Codable, Equatable, Hashable, Sendable {
    public var enabled: Bool = false
    public var text: String = "PhotoPro"
    public var position: WatermarkPosition = .bottomRight
    public var opacity: Double = 0.65
    public var sizeScale: Double = 0.045

    public init(
        enabled: Bool = false,
        text: String = "PhotoPro",
        position: WatermarkPosition = .bottomRight,
        opacity: Double = 0.65,
        sizeScale: Double = 0.045
    ) {
        self.enabled = enabled
        self.text = text
        self.position = position
        self.opacity = opacity
        self.sizeScale = sizeScale
    }
}

/// Bir fotoğraf üzerindeki tüm tahribatsız düzenlemelerin tarifi.
public struct EditRecipe: Codable, Equatable, Hashable, Sendable {
    public var adjustments: AdjustmentValues = .neutral
    public var presetId: String = "original"
    public var presetIntensity: Double = 1.0
    public var removeBackground: Bool = false
    public var backgroundStyle: BackgroundStyle = .original
    public var transform: TransformState = .identity
    public var faceRetouch: FaceRetouchValues = .neutral
    public var spotStrokes: [SpotHealStroke] = []
    public var autoEnhance: Bool = false
    public var toneCurve: ToneCurveValues = .neutral
    public var lutFilePath: String?
    public var lutDisplayName: String?
    public var lutIntensity: Double = 0.85
    public var portraitDepth: PortraitDepthSettings = .neutral
    public var frameFill: FrameFillSettings = FrameFillSettings()
    public var artisticStyle: ArtisticStyle = .none
    public var artisticIntensity: Double = 0.85
    public var facePrivacyMode: FacePrivacyMode = .none
    public var watermark: WatermarkSettings = WatermarkSettings()

    public static let clean = EditRecipe()

    public init(
        adjustments: AdjustmentValues = .neutral,
        presetId: String = "original",
        presetIntensity: Double = 1.0,
        removeBackground: Bool = false,
        backgroundStyle: BackgroundStyle = .original,
        transform: TransformState = .identity,
        faceRetouch: FaceRetouchValues = .neutral,
        spotStrokes: [SpotHealStroke] = [],
        autoEnhance: Bool = false,
        toneCurve: ToneCurveValues = .neutral,
        lutFilePath: String? = nil,
        lutDisplayName: String? = nil,
        lutIntensity: Double = 0.85,
        portraitDepth: PortraitDepthSettings = .neutral,
        frameFill: FrameFillSettings = FrameFillSettings(),
        artisticStyle: ArtisticStyle = .none,
        artisticIntensity: Double = 0.85,
        facePrivacyMode: FacePrivacyMode = .none,
        watermark: WatermarkSettings = WatermarkSettings()
    ) {
        self.adjustments = adjustments
        self.presetId = presetId
        self.presetIntensity = presetIntensity
        self.removeBackground = removeBackground
        self.backgroundStyle = backgroundStyle
        self.transform = transform
        self.faceRetouch = faceRetouch
        self.spotStrokes = spotStrokes
        self.autoEnhance = autoEnhance
        self.toneCurve = toneCurve
        self.lutFilePath = lutFilePath
        self.lutDisplayName = lutDisplayName
        self.lutIntensity = lutIntensity
        self.portraitDepth = portraitDepth
        self.frameFill = frameFill
        self.artisticStyle = artisticStyle
        self.artisticIntensity = artisticIntensity
        self.facePrivacyMode = facePrivacyMode
        self.watermark = watermark
    }
}

/// Toplu işlem kuyruğu ayarları.
public struct BatchOptions: Codable, Equatable, Sendable {
    public var applyCurrentRecipe: Bool = true
    public var removeBackground: Bool = false
    public var backgroundStyle: BackgroundStyle = .transparent
    public var resizeEnabled: Bool = false
    public var maxLongEdge: Int = 1920
    public var exportFormat: ExportFormat = .png
    public var quality: Double = 0.90
    public var filenameSuffix: String = "_photopro"

    public init(
        applyCurrentRecipe: Bool = true,
        removeBackground: Bool = false,
        backgroundStyle: BackgroundStyle = .transparent,
        resizeEnabled: Bool = false,
        maxLongEdge: Int = 1920,
        exportFormat: ExportFormat = .png,
        quality: Double = 0.90,
        filenameSuffix: String = "_photopro"
    ) {
        self.applyCurrentRecipe = applyCurrentRecipe
        self.removeBackground = removeBackground
        self.backgroundStyle = backgroundStyle
        self.resizeEnabled = resizeEnabled
        self.maxLongEdge = maxLongEdge
        self.exportFormat = exportFormat
        self.quality = quality
        self.filenameSuffix = filenameSuffix
    }
}

/// Geçmiş paneli için tek bir anlık görüntü.
public struct EditHistoryEntry: Identifiable, Equatable {
    public let id: UUID
    public let label: String
    public let recipe: EditRecipe
    public let timestamp: Date

    public init(id: UUID = UUID(), label: String, recipe: EditRecipe, timestamp: Date = Date()) {
        self.id = id
        self.label = label
        self.recipe = recipe
        self.timestamp = timestamp
    }
}

/// Geri Al / Yinele desteği sağlayan en fazla 50 adımlı geçmiş yığını.
public final class EditHistory {
    public static let maxEntries = 50

    public private(set) var entries: [EditHistoryEntry]
    public private(set) var currentIndex: Int

    public init(initialRecipe: EditRecipe = .clean, initialLabel: String = "Orijinal Fotoğraf") {
        self.entries = [EditHistoryEntry(label: initialLabel, recipe: initialRecipe)]
        self.currentIndex = 0
    }

    public var currentRecipe: EditRecipe {
        entries[currentIndex].recipe
    }

    public var canUndo: Bool {
        currentIndex > 0
    }

    public var canRedo: Bool {
        currentIndex < entries.count - 1
    }

    @discardableResult
    public func push(_ recipe: EditRecipe, label: String) -> Bool {
        if entries[currentIndex].recipe == recipe {
            return false
        }
        if currentIndex < entries.count - 1 {
            entries.removeSubrange((currentIndex + 1)..<entries.count)
        }
        entries.append(EditHistoryEntry(label: label, recipe: recipe))
        if entries.count > Self.maxEntries {
            let overflow = entries.count - Self.maxEntries
            entries.removeFirst(overflow)
        }
        currentIndex = entries.count - 1
        return true
    }

    @discardableResult
    public func undo() -> EditRecipe? {
        guard canUndo else { return nil }
        currentIndex -= 1
        return entries[currentIndex].recipe
    }

    @discardableResult
    public func redo() -> EditRecipe? {
        guard canRedo else { return nil }
        currentIndex += 1
        return entries[currentIndex].recipe
    }

    @discardableResult
    public func jumpTo(index: Int) -> EditRecipe? {
        guard entries.indices.contains(index) else { return nil }
        currentIndex = index
        return entries[currentIndex].recipe
    }

    public func reset(with recipe: EditRecipe = .clean, label: String = "Orijinal Fotoğraf") {
        entries = [EditHistoryEntry(label: label, recipe: recipe)]
        currentIndex = 0
    }
}

/// Desteklenen çıktı dosya formatları.
public enum ExportFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case png
    case jpeg
    case heic
    case tiff

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .png: return "PNG (Kayıpsız & Şeffaf)"
        case .jpeg: return "JPEG (Evrensel)"
        case .heic: return "HEIC (Yüksek Verimli)"
        case .tiff: return "TIFF (Baskı / Arşiv)"
        }
    }

    public var fileExtension: String { rawValue }

    public var supportsQuality: Bool {
        self == .jpeg || self == .heic
    }

    public var supportsTransparency: Bool {
        self == .png || self == .tiff || self == .heic
    }
}
