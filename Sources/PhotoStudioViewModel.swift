import AppKit
import CoreImage
import Foundation
import SwiftUI
import UniformTypeIdentifiers

public enum StudioToolTab: String, CaseIterable, Identifiable {
    case adjust = "Ayarla"
    case filters = "Filtreler"
    case background = "Arka Plan"
    case retouch = "Rötuş"
    case creative = "Stil & Efekt"
    case crop = "Kırp"
    case history = "Geçmiş"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .adjust: return "slider.horizontal.3"
        case .filters: return "camera.filters"
        case .background: return "person.and.background.dotted"
        case .retouch: return "face.smiling"
        case .creative: return "wand.and.stars"
        case .crop: return "crop.rotate"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

public struct ImageMetadata: Equatable {
    public var fileName: String
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var fileSizeBytes: Int64?

    public var resolutionText: String {
        "\(pixelWidth) × \(pixelHeight) px"
    }

    public var formattedFileSize: String {
        guard let bytes = fileSizeBytes, bytes > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

@MainActor
public final class PhotoStudioViewModel: ObservableObject {
    private let engine = ImageProcessingEngine.shared

    @Published public var recipe: EditRecipe = .clean
    @Published public var activeToolTab: StudioToolTab = .adjust
    @Published public var isComparing: Bool = false
    @Published public var compareSplitPosition: CGFloat = 0.5
    @Published public var zoomScale: CGFloat = 1.0

    @Published public private(set) var hasImage: Bool = false
    @Published public private(set) var imageMetadata: ImageMetadata?
    @Published public private(set) var originalPreviewNSImage: NSImage?
    @Published public private(set) var editedPreviewNSImage: NSImage?
    @Published public private(set) var outputPixelSize: CGSize = .zero
    @Published public private(set) var filterThumbnails: [String: NSImage] = [:]

    @Published public private(set) var historyEntries: [EditHistoryEntry] = []
    @Published public private(set) var historyIndex: Int = 0
    @Published public private(set) var canUndo: Bool = false
    @Published public private(set) var canRedo: Bool = false

    @Published public private(set) var isProcessingMask: Bool = false
    @Published public private(set) var hasCachedMask: Bool = false
    @Published public var statusBanner: String?
    @Published public var errorBanner: String?
    @Published public var isExportSheetPresented: Bool = false
    @Published public var isBatchSheetPresented: Bool = false
    @Published public var isDropTargeted: Bool = false
    @Published public var exportFormat: ExportFormat = .png
    @Published public var exportQuality: Double = 0.92
    @Published public var estimatedExportBytes: Int?
    @Published public var customBackgroundColor: Color = .white

    // Faz 2: Yüz Rötuşu & Leke Fırçası
    public let batchViewModel = BatchViewModel()
    @Published public private(set) var isDetectingFaces: Bool = false
    @Published public private(set) var hasFaceDetectionRun: Bool = false
    @Published public private(set) var detectedFaceCount: Int?
    @Published public var isSpotBrushActive: Bool = false
    @Published public var spotBrushMode: SpotBrushMode = .heal
    @Published public var spotBrushRadius: Double = 0.035
    @Published public var spotBrushStrength: Double = 0.85
    @Published public var activeBrushPreviewNormalized: CGPoint?

    // Faz 3: Histogram, LUT, Özel Preset, Gizlilik ve Dışa Aktarım Büyütme
    @Published public private(set) var histogramData: HistogramData = .empty
    @Published public private(set) var customPresets: [CustomPreset] = []
    @Published public var newPresetName: String = ""
    @Published public private(set) var photoMetadata: PhotoMetadataSummary?
    @Published public var exportUpscaleFactor: Double = 1.0
    @Published public var exportStripMetadata: Bool = true

    private let presetStore = CustomPresetStore()
    private var currentSourceURL: URL?
    private var fullCIImage: CIImage?
    private var previewCIImage: CIImage?
    private var fullCGImage: CGImage?
    private var cachedMaskCIImage: CIImage?
    private var previewMaskCIImage: CIImage?
    private var cachedFaceMasks: FaceMaskSet?
    private var previewFaceMasks: FaceMaskSet?

    private var history = EditHistory()
    private var renderGeneration: Int = 0
    private var pendingRenderWorkItem: DispatchWorkItem?
    private var statusClearWorkItem: DispatchWorkItem?

    public init() {
        self.customPresets = presetStore.loadAll()
    }

    // MARK: - Görsel Yükleme

    public func openFilePanel() {
        let panel = NSOpenPanel()
        panel.title = "PhotoPro — Fotoğraf Seç"
        panel.prompt = "Aç"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image, .png, .jpeg, .heic, .tiff, .webP]

        if panel.runModal() == .OK, let url = panel.url {
            loadFromURL(url)
        }
    }

    public func loadFromURL(_ url: URL) {
        errorBanner = nil
        do {
            let loaded = try engine.loadImage(from: url)
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let fileSize = attrs?[.size] as? Int64
            let meta = ImageMetadata(
                fileName: url.lastPathComponent,
                pixelWidth: Int(loaded.fullImage.extent.width),
                pixelHeight: Int(loaded.fullImage.extent.height),
                fileSizeBytes: fileSize
            )
            installLoadedImage(
                fullCI: loaded.fullImage,
                previewCI: loaded.previewImage,
                fullCG: loaded.cgImage,
                metadata: meta,
                sourceURL: url
            )
            showStatus("Fotoğraf yüklendi: \(meta.fileName)")
        } catch {
            errorBanner = error.localizedDescription
            NSLog("[PhotoPro] Görsel yükleme hatası: %@", error.localizedDescription)
        }
    }

    public func pasteFromClipboard() {
        let pb = NSPasteboard.general

        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let firstURL = urls.first {
            loadFromURL(firstURL)
            return
        }

        if let nsImage = NSImage(pasteboard: pb),
           let cg = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            errorBanner = nil
            do {
                let loaded = try engine.loadImage(from: cg)
                let meta = ImageMetadata(
                    fileName: "Panodan Yapıştırılan.png",
                    pixelWidth: cg.width,
                    pixelHeight: cg.height,
                    fileSizeBytes: nil
                )
                installLoadedImage(
                    fullCI: loaded.fullImage,
                    previewCI: loaded.previewImage,
                    fullCG: loaded.cgImage,
                    metadata: meta
                )
                showStatus("Panodaki görsel stüdyoya aktarıldı.")
            } catch {
                errorBanner = error.localizedDescription
            }
            return
        }

        errorBanner = "Panoda yapıştırılabilecek geçerli bir görsel bulunamadı."
    }

    public func loadSamplePhoto() {
        errorBanner = nil
        do {
            let sampleCG = ImageProcessingEngine.generateSampleStudioImage()
            let loaded = try engine.loadImage(from: sampleCG)
            let meta = ImageMetadata(
                fileName: "Ornek_Studyo_Sahnesi.png",
                pixelWidth: sampleCG.width,
                pixelHeight: sampleCG.height,
                fileSizeBytes: nil
            )
            installLoadedImage(
                fullCI: loaded.fullImage,
                previewCI: loaded.previewImage,
                fullCG: loaded.cgImage,
                metadata: meta,
                sourceURL: nil
            )
            showStatus("Örnek stüdyo fotoğrafı yüklendi.")
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    private func installLoadedImage(
        fullCI: CIImage,
        previewCI: CIImage,
        fullCG: CGImage,
        metadata: ImageMetadata,
        sourceURL: URL? = nil
    ) {
        self.currentSourceURL = sourceURL
        self.photoMetadata = sourceURL.map { MetadataInspector.readMetadata(from: $0) }
        self.fullCIImage = fullCI
        self.previewCIImage = previewCI
        self.fullCGImage = fullCG
        self.cachedMaskCIImage = nil
        self.previewMaskCIImage = nil
        self.hasCachedMask = false
        self.isProcessingMask = false
        self.cachedFaceMasks = nil
        self.previewFaceMasks = nil
        self.hasFaceDetectionRun = false
        self.isDetectingFaces = false
        self.detectedFaceCount = nil
        self.isSpotBrushActive = false
        self.activeBrushPreviewNormalized = nil
        self.imageMetadata = metadata
        self.hasImage = true
        self.zoomScale = 1.0
        self.isComparing = false
        self.compareSplitPosition = 0.5

        self.recipe = .clean
        self.history.reset(with: .clean, label: "Orijinal Fotoğraf")
        syncHistoryPublishedState()
        generateFilterThumbnails(from: previewCI)
        renderPreviewImmediately()
    }

    // MARK: - Düzenleme & Geçmiş

    public func schedulePreviewRender(debounceMs: Int = 12) {
        guard previewCIImage != nil else { return }
        pendingRenderWorkItem?.cancel()
        renderGeneration += 1
        let gen = renderGeneration

        let item = DispatchWorkItem { [weak self] in
            self?.performPreviewRender(generation: gen)
        }
        pendingRenderWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(debounceMs), execute: item)
    }

    private func renderPreviewImmediately() {
        pendingRenderWorkItem?.cancel()
        renderGeneration += 1
        performPreviewRender(generation: renderGeneration)
    }

    private func performPreviewRender(generation: Int) {
        guard let previewCI = previewCIImage, let fullCI = fullCIImage else { return }
        let currentRecipe = recipe
        let currentMask = previewMaskCIImage
        let currentFaceMasks = previewFaceMasks
        let engineRef = engine

        var beforeRecipe = EditRecipe.clean
        beforeRecipe.transform = currentRecipe.transform

        let fullExtent = engineRef.render(
            source: fullCI,
            mask: cachedMaskCIImage,
            faceMasks: cachedFaceMasks,
            recipe: currentRecipe
        ).extent

        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            let renderedAfter = engineRef.render(
                source: previewCI,
                mask: currentMask,
                faceMasks: currentFaceMasks,
                recipe: currentRecipe
            )
            let renderedBefore = engineRef.render(source: previewCI, mask: nil, faceMasks: nil, recipe: beforeRecipe)
            let afterNS = engineRef.makeNSImage(from: renderedAfter)
            let beforeNS = engineRef.makeNSImage(from: renderedBefore)
            let hist = engineRef.computeHistogram(for: renderedAfter)

            DispatchQueue.main.async {
                guard let self, generation == self.renderGeneration else { return }
                self.editedPreviewNSImage = afterNS
                self.originalPreviewNSImage = beforeNS
                self.outputPixelSize = fullExtent.size
                self.histogramData = hist
            }
        }
    }

    private func generateFilterThumbnails(from previewCI: CIImage) {
        filterThumbnails = [:]
        let engineRef = engine
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var result: [String: NSImage] = [:]
            for preset in FilterPresetCatalog.all {
                if let img = engineRef.renderThumbnail(source: previewCI, preset: preset, maxSide: 124) {
                    result[preset.id] = img
                }
            }
            DispatchQueue.main.async {
                self?.filterThumbnails = result
            }
        }
    }

    public func commitSnapshot(label: String) {
        if history.push(recipe, label: label) {
            syncHistoryPublishedState()
        }
    }

    public func undo() {
        guard let prev = history.undo() else { return }
        recipe = prev
        syncHistoryPublishedState()
        renderPreviewImmediately()
    }

    public func redo() {
        guard let next = history.redo() else { return }
        recipe = next
        syncHistoryPublishedState()
        renderPreviewImmediately()
    }

    public func jumpToHistory(index: Int) {
        guard let target = history.jumpTo(index: index) else { return }
        recipe = target
        syncHistoryPublishedState()
        renderPreviewImmediately()
    }

    public func resetAll() {
        guard hasImage else { return }
        recipe = .clean
        commitSnapshot(label: "Tüm Düzenlemeler Sıfırlandı")
        renderPreviewImmediately()
        showStatus("Tüm düzenlemeler sıfırlandı.")
    }

    private func syncHistoryPublishedState() {
        historyEntries = history.entries
        historyIndex = history.currentIndex
        canUndo = history.canUndo
        canRedo = history.canRedo
    }

    // MARK: - Filtreler, Dönüşüm ve Arka Plan

    public func applyPreset(_ preset: FilterPreset) {
        recipe.presetId = preset.id
        if preset.id != "original" && recipe.presetIntensity < 0.05 {
            recipe.presetIntensity = 1.0
        }
        commitSnapshot(label: "Filtre: \(preset.name)")
        renderPreviewImmediately()
    }

    public func rotateRight() {
        recipe.transform.rotationQuarterTurns = (recipe.transform.rotationQuarterTurns + 1) % 4
        commitSnapshot(label: "Sağa 90° Döndür")
        renderPreviewImmediately()
    }

    public func rotateLeft() {
        recipe.transform.rotationQuarterTurns = (recipe.transform.rotationQuarterTurns + 3) % 4
        commitSnapshot(label: "Sola 90° Döndür")
        renderPreviewImmediately()
    }

    public func flipHorizontal() {
        recipe.transform.flipHorizontal.toggle()
        commitSnapshot(label: "Yatay Çevir")
        renderPreviewImmediately()
    }

    public func flipVertical() {
        recipe.transform.flipVertical.toggle()
        commitSnapshot(label: "Dikey Çevir")
        renderPreviewImmediately()
    }

    public func setCropAspect(_ aspect: CropAspectRatio) {
        recipe.transform.cropAspect = aspect
        commitSnapshot(label: "Kırpma Oranı: \(aspect.title)")
        renderPreviewImmediately()
    }

    public func runBackgroundRemoval() {
        guard let cg = fullCGImage, let previewCI = previewCIImage else { return }
        errorBanner = nil

        if cachedMaskCIImage != nil {
            recipe.removeBackground = true
            if recipe.backgroundStyle == .original {
                recipe.backgroundStyle = .transparent
            }
            commitSnapshot(label: "Arka Plan Kaldırıldı")
            renderPreviewImmediately()
            showStatus("Arka plan kaldırıldı.")
            return
        }

        isProcessingMask = true
        let engineRef = engine
        let targetPreviewExtent = previewCI.extent

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let fullMask = try engineRef.generateForegroundMask(from: cg)
                let scaleX = targetPreviewExtent.width / max(fullMask.extent.width, 1)
                let scaleY = targetPreviewExtent.height / max(fullMask.extent.height, 1)
                let scaledMask = fullMask.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

                DispatchQueue.main.async {
                    guard let self else { return }
                    self.cachedMaskCIImage = fullMask
                    self.previewMaskCIImage = scaledMask
                    self.hasCachedMask = true
                    self.isProcessingMask = false
                    self.recipe.removeBackground = true
                    if self.recipe.backgroundStyle == .original {
                        self.recipe.backgroundStyle = .transparent
                    }
                    self.commitSnapshot(label: "Arka Plan Kaldırıldı (Vision AI)")
                    self.renderPreviewImmediately()
                    self.showStatus("Ön plan nesnesi Apple Vision ile yerel olarak ayrıştırıldı.")
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isProcessingMask = false
                    self.errorBanner = error.localizedDescription
                }
            }
        }
    }

    public func setBackgroundStyle(_ style: BackgroundStyle) {
        if style == .original {
            recipe.removeBackground = false
            recipe.backgroundStyle = .original
            commitSnapshot(label: "Orijinal Arka Plan")
            renderPreviewImmediately()
            return
        }

        if cachedMaskCIImage == nil {
            recipe.backgroundStyle = style
            runBackgroundRemoval()
            return
        }

        recipe.removeBackground = true
        recipe.backgroundStyle = style
        commitSnapshot(label: "Arka Plan: \(style.displayName)")
        renderPreviewImmediately()
    }

    // MARK: - Faz 2: Yerel Yüz Rötuşu & Leke Fırçası

    public func detectFacesIfNeeded(force: Bool = false) {
        guard let cg = fullCGImage, let previewCI = previewCIImage else { return }
        if !force && (hasFaceDetectionRun || isDetectingFaces) { return }

        isDetectingFaces = true
        errorBanner = nil
        let targetExtent = previewCI.extent

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let fullFaces = try FaceRetouchEngine.detectFaceMasks(from: cg)
                let scaledFaces = FaceRetouchEngine.scaled(fullFaces, to: targetExtent)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.cachedFaceMasks = fullFaces
                    self.previewFaceMasks = scaledFaces
                    self.detectedFaceCount = fullFaces.faceCount
                    self.hasFaceDetectionRun = true
                    self.isDetectingFaces = false
                    if fullFaces.faceCount == 0 {
                        self.showStatus("Görselde yüz algılanmadı; leke fırçasını kullanabilirsiniz.")
                    } else {
                        self.showStatus("\(fullFaces.faceCount) yüz algılandı (Apple Vision).")
                        self.renderPreviewImmediately()
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isDetectingFaces = false
                    self.hasFaceDetectionRun = true
                    self.errorBanner = "Yüz algılama hatası: \(error.localizedDescription)"
                }
            }
        }
    }

    public func resetFaceRetouch() {
        recipe.faceRetouch = .neutral
        commitSnapshot(label: "Yüz Rötuşu Sıfırlandı")
        renderPreviewImmediately()
    }

    public func addSpotStroke(normalizedX: Double, normalizedY: Double) {
        guard hasImage else { return }
        let stroke = SpotHealStroke(
            x: normalizedX,
            y: normalizedY,
            radius: spotBrushRadius,
            strength: spotBrushStrength,
            mode: spotBrushMode
        ).clamped()
        recipe.spotStrokes.append(stroke)
        commitSnapshot(label: "\(spotBrushMode.title) (#\(recipe.spotStrokes.count))")
        renderPreviewImmediately()
    }

    public func undoLastSpotStroke() {
        guard !recipe.spotStrokes.isEmpty else { return }
        recipe.spotStrokes.removeLast()
        commitSnapshot(label: "Son Fırça Darbesi Geri Alındı")
        renderPreviewImmediately()
    }

    public func clearSpotStrokes() {
        guard !recipe.spotStrokes.isEmpty else { return }
        recipe.spotStrokes.removeAll()
        commitSnapshot(label: "Fırça Darbeleri Temizlendi")
        renderPreviewImmediately()
    }

    // MARK: - Faz 3: Otomatik İyileştir, Ton Eğrisi, .cube LUT, Özel Preset, Portre & Gizlilik

    public func toggleAutoEnhance() {
        recipe.autoEnhance.toggle()
        commitSnapshot(label: recipe.autoEnhance ? "Otomatik İyileştir Açık" : "Otomatik İyileştir Kapalı")
        renderPreviewImmediately()
    }

    public func resetToneCurve() {
        recipe.toneCurve = .neutral
        commitSnapshot(label: "Ton Eğrisi Sıfırlandı")
        renderPreviewImmediately()
    }

    public func importLutPanel() {
        let panel = NSOpenPanel()
        panel.title = "PhotoPro — .cube 3D LUT Seç"
        panel.prompt = "Yükle"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if let cubeType = UTType(filenameExtension: "cube") {
            panel.allowedContentTypes = [cubeType]
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let parsed = try engine.loadAndCacheLut(path: url.path)
            recipe.lutFilePath = url.path
            recipe.lutDisplayName = parsed.title
            recipe.lutIntensity = 0.85
            commitSnapshot(label: "3D LUT: \(parsed.title)")
            renderPreviewImmediately()
            showStatus("3D LUT yüklendi: \(parsed.title) (\(parsed.dimension)³)")
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func clearLut() {
        recipe.lutFilePath = nil
        recipe.lutDisplayName = nil
        commitSnapshot(label: "3D LUT Kaldırıldı")
        renderPreviewImmediately()
    }

    public func saveCurrentAsCustomPreset() {
        do {
            let saved = try presetStore.save(name: newPresetName, recipe: recipe)
            customPresets = presetStore.loadAll()
            newPresetName = ""
            showStatus("Özel stil kaydedildi: \(saved.name)")
        } catch {
            errorBanner = "Özel stil kaydedilemedi: \(error.localizedDescription)"
        }
    }

    public func applyCustomPreset(_ preset: CustomPreset) {
        let keepStrokes = recipe.spotStrokes
        let keepMaskRemove = recipe.removeBackground
        recipe = preset.recipe
        recipe.spotStrokes = keepStrokes
        if !keepMaskRemove && recipe.removeBackground && cachedMaskCIImage == nil {
            runBackgroundRemoval()
        }
        commitSnapshot(label: "Özel Stil: \(preset.name)")
        renderPreviewImmediately()
    }

    public func deleteCustomPreset(id: UUID) {
        do {
            customPresets = try presetStore.delete(id: id)
        } catch {
            errorBanner = "Özel stil silinemedi: \(error.localizedDescription)"
        }
    }

    public func ensureForegroundMaskForPortraitEffects() {
        guard cachedMaskCIImage == nil, !isProcessingMask, let cg = fullCGImage, let previewCI = previewCIImage else {
            return
        }
        isProcessingMask = true
        let engineRef = engine
        let targetPreviewExtent = previewCI.extent

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let fullMask = try engineRef.generateForegroundMask(from: cg)
                let scaleX = targetPreviewExtent.width / max(fullMask.extent.width, 1)
                let scaleY = targetPreviewExtent.height / max(fullMask.extent.height, 1)
                let scaledMask = fullMask.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.cachedMaskCIImage = fullMask
                    self.previewMaskCIImage = scaledMask
                    self.hasCachedMask = true
                    self.isProcessingMask = false
                    self.renderPreviewImmediately()
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isProcessingMask = false
                    self.errorBanner = error.localizedDescription
                }
            }
        }
    }

    public func setFacePrivacyMode(_ mode: FacePrivacyMode) {
        recipe.facePrivacyMode = mode
        if mode != .none && !hasFaceDetectionRun && !isDetectingFaces {
            detectFacesIfNeeded(force: true)
        }
        commitSnapshot(label: "Yüz Sansürü: \(mode.title)")
        renderPreviewImmediately()
    }

    // MARK: - Yakınlaştırma & Dışa Aktarma

    public func zoomIn() {
        zoomScale = min(4.0, zoomScale + 0.25)
    }

    public func zoomOut() {
        zoomScale = max(0.25, zoomScale - 0.25)
    }

    public func resetZoom() {
        zoomScale = 1.0
    }

    public func refreshExportEstimate() {
        guard let fullCI = fullCIImage else {
            estimatedExportBytes = nil
            return
        }
        let fmt = exportFormat
        let q = exportQuality
        let upscale = exportUpscaleFactor
        let strip = exportStripMetadata
        let srcURL = currentSourceURL
        let mask = cachedMaskCIImage
        let faceMasks = cachedFaceMasks
        let currentRecipe = recipe
        let engineRef = engine

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let size = try? engineRef.encodeData(
                source: fullCI,
                mask: mask,
                faceMasks: faceMasks,
                recipe: currentRecipe,
                format: fmt,
                quality: q,
                upscaleFactor: upscale,
                sourceURLForMetadata: srcURL,
                stripMetadata: strip
            ).count
            DispatchQueue.main.async {
                self?.estimatedExportBytes = size
            }
        }
    }

    public func estimateExportDataSize(format: ExportFormat, quality: Double) -> Int? {
        guard let fullCI = fullCIImage else { return nil }
        return try? engine.encodeData(
            source: fullCI,
            mask: cachedMaskCIImage,
            faceMasks: cachedFaceMasks,
            recipe: recipe,
            format: format,
            quality: quality,
            upscaleFactor: exportUpscaleFactor,
            sourceURLForMetadata: currentSourceURL,
            stripMetadata: exportStripMetadata
        ).count
    }

    public func exportToDisk(format: ExportFormat, quality: Double) {
        guard let fullCI = fullCIImage else { return }
        let savePanel = NSSavePanel()
        savePanel.title = "PhotoPro — Dışa Aktar"
        savePanel.prompt = "Kaydet"

        let baseName = ((imageMetadata?.fileName ?? "PhotoPro_Cikti") as NSString).deletingPathExtension
        savePanel.nameFieldStringValue = "\(baseName)_duzenlenmis.\(format.fileExtension)"

        if let utType = UTType(filenameExtension: format.fileExtension) {
            savePanel.allowedContentTypes = [utType]
        }

        guard savePanel.runModal() == .OK, let destURL = savePanel.url else {
            return
        }

        errorBanner = nil
        do {
            try engine.exportImage(
                source: fullCI,
                mask: cachedMaskCIImage,
                faceMasks: cachedFaceMasks,
                recipe: recipe,
                format: format,
                quality: quality,
                upscaleFactor: exportUpscaleFactor,
                sourceURLForMetadata: currentSourceURL,
                stripMetadata: exportStripMetadata,
                destinationURL: destURL
            )
            isExportSheetPresented = false
            showStatus("Dışa aktarıldı: \(destURL.lastPathComponent)")
        } catch {
            errorBanner = error.localizedDescription
            NSLog("[PhotoPro] Dışa aktarma hatası: %@", error.localizedDescription)
        }
    }

    private func showStatus(_ message: String) {
        statusClearWorkItem?.cancel()
        statusBanner = message
        let item = DispatchWorkItem { [weak self] in
            self?.statusBanner = nil
        }
        statusClearWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: item)
    }
}
