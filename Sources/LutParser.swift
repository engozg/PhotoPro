import Foundation

/// Ayrıştırılmış 3D LUT verisi (`CIColorCubeWithColorSpace` ile uyumlu Float32 RGBA).
public struct ParsedLut3D: Sendable {
    public let title: String
    public let dimension: Int
    public let cubeData: Data

    public init(title: String, dimension: Int, cubeData: Data) {
        self.title = title
        self.dimension = dimension
        self.cubeData = cubeData
    }
}

/// Standart `.cube` 3D LUT dosyalarını ayrıştıran yardımcı.
public enum LutParser {
    public enum LutError: LocalizedError {
        case invalidFile
        case unsupportedDimension(Int)
        case incompleteData(expected: Int, found: Int)

        public var errorDescription: String? {
            switch self {
            case .invalidFile:
                return "Geçersiz .cube LUT dosyası biçimi."
            case .unsupportedDimension(let dim):
                return "Desteklenmeyen LUT boyutu (\(dim)). 2 ile 65 arası boyut desteklenir."
            case .incompleteData(let expected, let found):
                return "LUT verisi eksik veya hatalı (beklenen \(expected) renk, bulunan \(found))."
            }
        }
    }

    public static func load(from url: URL) throws -> ParsedLut3D {
        let text = try String(contentsOf: url, encoding: .utf8)
        let fallback = (url.lastPathComponent as NSString).deletingPathExtension
        return try parseCube(text: text, fallbackTitle: fallback.isEmpty ? "Özel LUT" : fallback)
    }

    public static func parseCube(text: String, fallbackTitle: String = "Özel LUT") throws -> ParsedLut3D {
        var title = fallbackTitle
        var dimension: Int?
        var domainMin: (Float, Float, Float) = (0, 0, 0)
        var domainMax: (Float, Float, Float) = (1, 1, 1)
        var rgbaFloats: [Float] = []

        let lines = text.components(separatedBy: .newlines)
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }

            if trimmed.uppercased().hasPrefix("TITLE") {
                let rest = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if !rest.isEmpty {
                    title = rest
                }
                continue
            }

            if trimmed.uppercased().hasPrefix("LUT_1D_SIZE") {
                throw LutError.invalidFile
            }

            if trimmed.uppercased().hasPrefix("LUT_3D_SIZE") {
                let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
                guard parts.count >= 2, let dim = Int(parts[1]) else {
                    throw LutError.invalidFile
                }
                guard (2...65).contains(dim) else {
                    throw LutError.unsupportedDimension(dim)
                }
                dimension = dim
                rgbaFloats.reserveCapacity(dim * dim * dim * 4)
                continue
            }

            if trimmed.uppercased().hasPrefix("DOMAIN_MIN") {
                let vals = parseThreeFloats(from: String(trimmed.dropFirst(10)))
                if let vals { domainMin = vals }
                continue
            }

            if trimmed.uppercased().hasPrefix("DOMAIN_MAX") {
                let vals = parseThreeFloats(from: String(trimmed.dropFirst(10)))
                if let vals { domainMax = vals }
                continue
            }

            if let rgb = parseThreeFloats(from: trimmed) {
                let nr = normalize(rgb.0, minVal: domainMin.0, maxVal: domainMax.0)
                let ng = normalize(rgb.1, minVal: domainMin.1, maxVal: domainMax.1)
                let nb = normalize(rgb.2, minVal: domainMin.2, maxVal: domainMax.2)
                rgbaFloats.append(nr)
                rgbaFloats.append(ng)
                rgbaFloats.append(nb)
                rgbaFloats.append(1.0)
            }
        }

        guard let dim = dimension else {
            throw LutError.invalidFile
        }
        let expectedColors = dim * dim * dim
        let foundColors = rgbaFloats.count / 4
        guard foundColors == expectedColors else {
            throw LutError.incompleteData(expected: expectedColors, found: foundColors)
        }

        let data = rgbaFloats.withUnsafeBufferPointer { buffer in
            Data(buffer: buffer)
        }
        return ParsedLut3D(title: title, dimension: dim, cubeData: data)
    }

    private static func parseThreeFloats(from text: String) -> (Float, Float, Float)? {
        let parts = text.split(whereSeparator: { $0.isWhitespace })
        guard parts.count == 3,
              let r = Float(parts[0]),
              let g = Float(parts[1]),
              let b = Float(parts[2]) else {
            return nil
        }
        return (r, g, b)
    }

    private static func normalize(_ v: Float, minVal: Float, maxVal: Float) -> Float {
        let span = maxVal - minVal
        let mapped = abs(span) > 1e-6 ? (v - minVal) / span : v
        return min(max(mapped, 0.0), 1.0)
    }
}
