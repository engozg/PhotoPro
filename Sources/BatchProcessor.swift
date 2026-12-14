import AppKit
import CoreImage
import Foundation
import UniformTypeIdentifiers

public enum BatchItemStatus: Equatable, Sendable {
    case pending
    case processing
    case completed(outputURL: URL)
    case failed(String)

    public var label: String {
        switch self {
        case .pending: return "Bekliyor"
        case .processing: return "İşleniyor..."
        case .completed: return "Tamamlandı"
        case .failed: return "Hata"
        }
    }
}

public struct BatchItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sourceURL: URL
    public let fileName: String
    public var status: BatchItemStatus

    public init(
        id: UUID = UUID(),
        sourceURL: URL,
        status: BatchItemStatus = .pending
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.fileName = sourceURL.lastPathComponent
        self.status = status
    }
}

/// Disk üzerindeki görselleri arka planda sırayla işleyip hedef klasöre kaydeden saf motor.
public enum BatchProcessor {
    private static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "webp", "bmp"
    ]

    public static func isSupportedImageURL(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    /// Tek bir görsel dosyasını verilen ayarlarla işleyip hedef klasöre yazar.
    public static func processSingleFile(
        sourceURL: URL,
        outputDirectory: URL,
        options: BatchOptions,
        baseRecipe: EditRecipe,
        engine: ImageProcessingEngine = .shared
    ) throws -> URL {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let loaded = try engine.loadImage(from: sourceURL)

        var effectiveRecipe = options.applyCurrentRecipe ? baseRecipe : EditRecipe.clean
        if options.removeBackground {
            effectiveRecipe.removeBackground = true
            effectiveRecipe.backgroundStyle = options.backgroundStyle
        } else if !options.applyCurrentRecipe {
            effectiveRecipe.removeBackground = false
            effectiveRecipe.backgroundStyle = .original
        }

        let fgMask: CIImage? = effectiveRecipe.removeBackground
            ? (try? engine.generateForegroundMask(from: loaded.cgImage))
            : nil

        let faceMasks: FaceMaskSet? = !effectiveRecipe.faceRetouch.isNeutral
            ? (try? FaceRetouchEngine.detectFaceMasks(from: loaded.cgImage))
            : nil

        let rawStem = (sourceURL.lastPathComponent as NSString).deletingPathExtension
        let safeSuffix = options.filenameSuffix.trimmingCharacters(in: CharacterSet(charactersIn: "/\\:"))
        let destName = "\(rawStem)\(safeSuffix).\(options.exportFormat.fileExtension)"
        let destURL = uniqueDestinationURL(in: outputDirectory, preferredName: destName)

        let maxEdge: CGFloat? = options.resizeEnabled && options.maxLongEdge > 0
            ? CGFloat(options.maxLongEdge)
            : nil

        try engine.exportImage(
            source: loaded.fullImage,
            mask: fgMask,
            faceMasks: faceMasks,
            recipe: effectiveRecipe,
            format: options.exportFormat,
            quality: options.quality,
            maxLongEdge: maxEdge,
            destinationURL: destURL
        )

        return destURL
    }

    private static func uniqueDestinationURL(in dir: URL, preferredName: String) -> URL {
        let candidate = dir.appendingPathComponent(preferredName)
        if !FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        let stem = (preferredName as NSString).deletingPathExtension
        let ext = (preferredName as NSString).pathExtension
        for idx in 2...999 {
            let next = dir.appendingPathComponent("\(stem)_\(idx).\(ext)")
            if !FileManager.default.fileExists(atPath: next.path) {
                return next
            }
        }
        return dir.appendingPathComponent("\(stem)_\(UUID().uuidString.prefix(6)).\(ext)")
    }
}

/// Toplu işlem kuyruğunun arayüz durumu ve arka plan yürütücüsü.
@MainActor
public final class BatchViewModel: ObservableObject {
    @Published public var items: [BatchItem] = []
    @Published public var options: BatchOptions = BatchOptions()
    @Published public var outputDirectory: URL?
    @Published public var isRunning: Bool = false
    @Published public var progressFraction: Double = 0.0
    @Published public var completedCount: Int = 0
    @Published public var failedCount: Int = 0
    @Published public var statusMessage: String?
    @Published public var errorMessage: String?
    @Published public var isDropTargeted: Bool = false

    private var cancelled: Bool = false
    private var lastSavedFiles: [URL] = []

    public init() {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        self.outputDirectory = desktop?.appendingPathComponent("PhotoPro_Toplu_Cikti", isDirectory: true)
    }

    public func addFilesPanel() {
        let panel = NSOpenPanel()
        panel.title = "PhotoPro — Toplu İşlem Fotoğraflarını Seç"
        panel.prompt = "Kuyruğa Ekle"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image, .png, .jpeg, .heic, .tiff, .webP]

        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    public func addURLs(_ urls: [URL]) {
        var collected: [URL] = []
        let fm = FileManager.default

        for url in urls {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                if let entries = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    collected.append(contentsOf: entries.filter { BatchProcessor.isSupportedImageURL($0) })
                }
            } else if BatchProcessor.isSupportedImageURL(url) {
                collected.append(url)
            }
        }

        let existingPaths = Set(items.map(\.sourceURL.path))
        var added = 0
        for u in collected where !existingPaths.contains(u.path) {
            items.append(BatchItem(sourceURL: u))
            added += 1
        }
        if added > 0 {
            errorMessage = nil
            statusMessage = "\(added) fotoğraf kuyruğa eklendi."
        }
    }

    public func removeItem(id: UUID) {
        guard !isRunning else { return }
        items.removeAll { $0.id == id }
    }

    public func clearAll() {
        guard !isRunning else { return }
        items.removeAll()
        progressFraction = 0
        completedCount = 0
        failedCount = 0
        lastSavedFiles.removeAll()
        statusMessage = nil
        errorMessage = nil
    }

    public func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.title = "Çıktı Klasörünü Seç"
        panel.prompt = "Seç"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true

        if panel.runModal() == .OK, let url = panel.url {
            outputDirectory = url
        }
    }

    public func cancel() {
        cancelled = true
        statusMessage = "İptal ediliyor..."
    }

    public func revealOutputDirectory() {
        if let first = lastSavedFiles.first {
            NSWorkspace.shared.activateFileViewerSelecting([first])
            return
        }
        if let dir = outputDirectory {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            NSWorkspace.shared.open(dir)
        }
    }

    public func startProcessing(baseRecipe: EditRecipe) {
        guard !isRunning else { return }
        guard !items.isEmpty else {
            errorMessage = "Lütfen işlemek için en az bir fotoğraf ekleyin."
            return
        }
        guard let destDir = outputDirectory else {
            errorMessage = "Lütfen bir çıktı klasörü seçin."
            return
        }

        isRunning = true
        cancelled = false
        completedCount = 0
        failedCount = 0
        progressFraction = 0.0
        lastSavedFiles.removeAll()
        errorMessage = nil
        statusMessage = "Toplu işlem başlatıldı..."

        for i in items.indices {
            items[i].status = .pending
        }

        let snapshotItems = items
        let currentOptions = options
        let currentRecipe = baseRecipe

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let total = snapshotItems.count

            for (idx, item) in snapshotItems.enumerated() {
                let shouldStop = DispatchQueue.main.sync { self?.cancelled ?? true }
                if shouldStop {
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.isRunning = false
                        self.statusMessage = "Toplu işlem kullanıcı tarafından iptal edildi."
                    }
                    return
                }

                DispatchQueue.main.async {
                    if let pos = self?.items.firstIndex(where: { $0.id == item.id }) {
                        self?.items[pos].status = .processing
                    }
                    self?.statusMessage = "İşleniyor (\(idx + 1)/\(total)): \(item.fileName)"
                }

                do {
                    let outURL = try BatchProcessor.processSingleFile(
                        sourceURL: item.sourceURL,
                        outputDirectory: destDir,
                        options: currentOptions,
                        baseRecipe: currentRecipe
                    )
                    DispatchQueue.main.async {
                        guard let self else { return }
                        if let pos = self.items.firstIndex(where: { $0.id == item.id }) {
                            self.items[pos].status = .completed(outputURL: outURL)
                        }
                        self.completedCount += 1
                        self.lastSavedFiles.append(outURL)
                        self.progressFraction = Double(idx + 1) / Double(max(total, 1))
                    }
                } catch {
                    DispatchQueue.main.async {
                        guard let self else { return }
                        if let pos = self.items.firstIndex(where: { $0.id == item.id }) {
                            self.items[pos].status = .failed(error.localizedDescription)
                        }
                        self.failedCount += 1
                        self.progressFraction = Double(idx + 1) / Double(max(total, 1))
                    }
                }
            }

            DispatchQueue.main.async {
                guard let self else { return }
                self.isRunning = false
                self.progressFraction = 1.0
                if self.failedCount == 0 {
                    self.statusMessage = "\(self.completedCount) fotoğraf başarıyla işlendi."
                } else {
                    self.statusMessage = "\(self.completedCount) tamamlandı, \(self.failedCount) hata oluştu."
                }
            }
        }
    }
}
