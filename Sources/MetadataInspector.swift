import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Yüklenen fotoğrafın kamera, pozlama ve konum (GPS) özeti.
public struct PhotoMetadataSummary: Equatable, Sendable {
    public let cameraModel: String?
    public let lensModel: String?
    public let iso: String?
    public let aperture: String?
    public let shutterSpeed: String?
    public let focalLength: String?
    public let captureDate: String?
    public let hasGPS: Bool
    public let gpsSummary: String?
    public let colorModel: String?

    public var hasAnyDetails: Bool {
        cameraModel != nil || lensModel != nil || iso != nil || aperture != nil || hasGPS || captureDate != nil
    }
}

/// EXIF / GPS meta verilerini okuyan ve dışa aktarımda gizlilik için temizleyen yardımcı.
public enum MetadataInspector {
    public static func readMetadata(from url: URL) -> PhotoMetadataSummary {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return PhotoMetadataSummary(
                cameraModel: nil, lensModel: nil, iso: nil, aperture: nil,
                shutterSpeed: nil, focalLength: nil, captureDate: nil,
                hasGPS: false, gpsSummary: nil, colorModel: nil
            )
        }
        return parseProperties(props)
    }

    public static func readMetadata(from data: Data) -> PhotoMetadataSummary {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return PhotoMetadataSummary(
                cameraModel: nil, lensModel: nil, iso: nil, aperture: nil,
                shutterSpeed: nil, focalLength: nil, captureDate: nil,
                hasGPS: false, gpsSummary: nil, colorModel: nil
            )
        }
        return parseProperties(props)
    }

    private static func parseProperties(_ props: [CFString: Any]) -> PhotoMetadataSummary {
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any]

        let make = (tiff?[kCGImagePropertyTIFFMake] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = (tiff?[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let camera: String? = {
            switch (make, model) {
            case let (mk?, md?) where !md.lowercased().contains(mk.lowercased()):
                return "\(mk) \(md)"
            case let (_, md?):
                return md
            case let (mk?, nil):
                return mk
            default:
                return nil
            }
        }()

        let lens = exif?[kCGImagePropertyExifLensModel] as? String
        let isoArr = exif?[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber]
        let isoText = isoArr?.first.map { "ISO \($0.intValue)" }
        let fNumber = (exif?[kCGImagePropertyExifFNumber] as? NSNumber).map {
            String(format: "f/%.1f", $0.doubleValue)
        }
        let expTime = (exif?[kCGImagePropertyExifExposureTime] as? NSNumber).map { sec -> String in
            let v = sec.doubleValue
            if v > 0 && v < 1.0 {
                return "1/\(Int(round(1.0 / v))) sn"
            }
            return String(format: "%.2f sn", v)
        }
        let focal = (exif?[kCGImagePropertyExifFocalLength] as? NSNumber).map {
            String(format: "%.0f mm", $0.doubleValue)
        }
        let captureDate = exif?[kCGImagePropertyExifDateTimeOriginal] as? String
            ?? tiff?[kCGImagePropertyTIFFDateTime] as? String

        var gpsText: String?
        if let lat = gps?[kCGImagePropertyGPSLatitude] as? NSNumber,
           let lon = gps?[kCGImagePropertyGPSLongitude] as? NSNumber {
            let latRef = (gps?[kCGImagePropertyGPSLatitudeRef] as? String) ?? "N"
            let lonRef = (gps?[kCGImagePropertyGPSLongitudeRef] as? String) ?? "E"
            gpsText = String(format: "%.4f° %@, %.4f° %@", lat.doubleValue, latRef, lon.doubleValue, lonRef)
        }

        let colorModel = props[kCGImagePropertyColorModel] as? String

        return PhotoMetadataSummary(
            cameraModel: camera,
            lensModel: lens,
            iso: isoText,
            aperture: fNumber,
            shutterSpeed: expTime,
            focalLength: focal,
            captureDate: captureDate,
            hasGPS: gps != nil && !(gps?.isEmpty ?? true),
            gpsSummary: gpsText,
            colorModel: colorModel
        )
    }

    /// Dışa aktarılan görüntü verisine gizlilik politikasını uygular.
    /// `stripMetadata == true` ise tüm EXIF, GPS ve TIFF meta verilerini temizler.
    public static func applyMetadataPolicy(
        to imageData: Data,
        format: ExportFormat,
        quality: Double,
        sourceURL: URL?,
        stripMetadata: Bool
    ) -> Data {
        guard let imgSource = CGImageSourceCreateWithData(imageData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(imgSource, 0, nil) else {
            return imageData
        }

        let utType: UTType = {
            switch format {
            case .png: return .png
            case .jpeg: return .jpeg
            case .heic: return .heic
            case .tiff: return .tiff
            }
        }()

        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(outData, utType.identifier as CFString, 1, nil) else {
            return imageData
        }

        var props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: min(max(quality, 0.1), 1.0)
        ]

        if !stripMetadata,
           let srcURL = sourceURL,
           let origSource = CGImageSourceCreateWithURL(srcURL as CFURL, nil),
           let origProps = CGImageSourceCopyPropertiesAtIndex(origSource, 0, nil) as? [CFString: Any] {
            if let exif = origProps[kCGImagePropertyExifDictionary] {
                props[kCGImagePropertyExifDictionary] = exif
            }
            if let tiff = origProps[kCGImagePropertyTIFFDictionary] {
                props[kCGImagePropertyTIFFDictionary] = tiff
            }
            if let gps = origProps[kCGImagePropertyGPSDictionary] {
                props[kCGImagePropertyGPSDictionary] = gps
            }
        }

        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            return imageData
        }
        return outData as Data
    }
}
