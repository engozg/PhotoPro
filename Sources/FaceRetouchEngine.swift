import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Vision

/// Bir fotoğraf içindeki yüz bölgeleri için ayrıştırılmış Core Image maske seti.
public struct FaceMaskSet: @unchecked Sendable {
    public let faceCount: Int
    public let skinMask: CIImage?
    public let eyesMask: CIImage?
    public let underEyeMask: CIImage?
    public let lipsMask: CIImage?
    public let teethMask: CIImage?
    public let fullFaceMask: CIImage?

    public init(
        faceCount: Int,
        skinMask: CIImage?,
        eyesMask: CIImage?,
        underEyeMask: CIImage?,
        lipsMask: CIImage?,
        teethMask: CIImage?,
        fullFaceMask: CIImage? = nil
    ) {
        self.faceCount = faceCount
        self.skinMask = skinMask
        self.eyesMask = eyesMask
        self.underEyeMask = underEyeMask
        self.lipsMask = lipsMask
        self.teethMask = teethMask
        self.fullFaceMask = fullFaceMask
    }

    public static let empty = FaceMaskSet(
        faceCount: 0,
        skinMask: nil,
        eyesMask: nil,
        underEyeMask: nil,
        lipsMask: nil,
        teethMask: nil,
        fullFaceMask: nil
    )
}

/// Apple Vision (`VNDetectFaceLandmarksRequest`) ve Core Image ile %100 yerel yüz rötuşu motoru.
public enum FaceRetouchEngine {
    /// Görseldeki tüm yüzleri yerel olarak tespit edip bölge maskelerini üretir.
    public static func detectFaceMasks(from cgImage: CGImage) throws -> FaceMaskSet {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        guard let faces = request.results, !faces.isEmpty else {
            return .empty
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return .empty }

        let skinCtx = makeGrayContext(width: width, height: height)
        let fullFaceCtx = makeGrayContext(width: width, height: height)
        let eyesCtx = makeGrayContext(width: width, height: height)
        let underEyeCtx = makeGrayContext(width: width, height: height)
        let lipsCtx = makeGrayContext(width: width, height: height)
        let teethCtx = makeGrayContext(width: width, height: height)

        let imageSize = CGSize(width: width, height: height)

        for face in faces {
            let bbox = face.boundingBox
            guard let lm = face.landmarks else { continue }

            // 1. Cilt maskesi: yüz ovali/konturu eksi gözler, kaşlar ve ağız
            if let contour = lm.faceContour {
                let pts = convertPoints(contour, boundingBox: bbox, imageSize: imageSize)
                if pts.count >= 3 {
                    var facePoly = pts
                    // Alın üst bölgesi için yüz kutusunun tepe orta bölgesini yumuşakça dahil et
                    let topCenter = CGPoint(
                        x: (bbox.midX) * imageSize.width,
                        y: (bbox.maxY - bbox.height * 0.04) * imageSize.height
                    )
                    facePoly.append(topCenter)
                    fillPolygon(pts: facePoly, in: skinCtx, gray: 1.0)
                    fillPolygon(pts: facePoly, in: fullFaceCtx, gray: 1.0)
                }
            } else {
                let faceRect = CGRect(
                    x: bbox.minX * imageSize.width,
                    y: bbox.minY * imageSize.height,
                    width: bbox.width * imageSize.width,
                    height: bbox.height * imageSize.height
                )
                skinCtx.setFillColor(gray: 1.0, alpha: 1.0)
                skinCtx.fillEllipse(in: faceRect)
                fullFaceCtx.setFillColor(gray: 1.0, alpha: 1.0)
                fullFaceCtx.fillEllipse(in: faceRect)
            }

            // Gözleri, kaşları ve dudakları cilt yumuşatma maskesinden çıkar (detay koruması)
            for exclusion in [lm.leftEye, lm.rightEye, lm.leftEyebrow, lm.rightEyebrow, lm.outerLips] {
                if let region = exclusion {
                    let pts = convertPoints(region, boundingBox: bbox, imageSize: imageSize)
                    fillPolygon(pts: pts, in: skinCtx, gray: 0.0)
                }
            }

            // 2. Göz maskesi (sol & sağ göz)
            for eyeRegion in [lm.leftEye, lm.rightEye] {
                if let eyeRegion {
                    let pts = convertPoints(eyeRegion, boundingBox: bbox, imageSize: imageSize)
                    fillPolygon(pts: pts, in: eyesCtx, gray: 1.0)

                    // Göz altı bölgesi (gözün hemen altına yerleşen yumuşak elips)
                    if let bounds = boundingRect(of: pts) {
                        let underRect = CGRect(
                            x: bounds.minX - bounds.width * 0.12,
                            y: bounds.minY - bounds.height * 1.45,
                            width: bounds.width * 1.24,
                            height: bounds.height * 1.15
                        )
                        underEyeCtx.setFillColor(gray: 1.0, alpha: 1.0)
                        underEyeCtx.fillEllipse(in: underRect)
                    }
                }
            }

            // 3. Dudak ve iç ağız / gülümseme (diş) maskeleri
            if let outerLips = lm.outerLips {
                let outerPts = convertPoints(outerLips, boundingBox: bbox, imageSize: imageSize)
                fillPolygon(pts: outerPts, in: lipsCtx, gray: 1.0)
            }
            if let innerLips = lm.innerLips {
                let innerPts = convertPoints(innerLips, boundingBox: bbox, imageSize: imageSize)
                fillPolygon(pts: innerPts, in: lipsCtx, gray: 0.0)
                fillPolygon(pts: innerPts, in: teethCtx, gray: 1.0)
            }
        }

        let baseBlur = max(2.0, Double(max(width, height)) * 0.008)
        let fineBlur = max(1.0, Double(max(width, height)) * 0.0025)
        let fullExtent = CGRect(x: 0, y: 0, width: width, height: height)

        return FaceMaskSet(
            faceCount: faces.count,
            skinMask: buildNormalizedMask(from: skinCtx, blurRadius: baseBlur, extent: fullExtent),
            eyesMask: buildNormalizedMask(from: eyesCtx, blurRadius: fineBlur, extent: fullExtent),
            underEyeMask: buildNormalizedMask(from: underEyeCtx, blurRadius: baseBlur * 1.15, extent: fullExtent),
            lipsMask: buildNormalizedMask(from: lipsCtx, blurRadius: fineBlur, extent: fullExtent),
            teethMask: buildNormalizedMask(from: teethCtx, blurRadius: fineBlur, extent: fullExtent),
            fullFaceMask: buildNormalizedMask(from: fullFaceCtx, blurRadius: baseBlur * 0.85, extent: fullExtent)
        )
    }

    /// Maske setini hedef görüntü boyutuna ölçekler.
    public static func scaled(_ maskSet: FaceMaskSet, to targetExtent: CGRect) -> FaceMaskSet {
        func scaleOne(_ mask: CIImage?) -> CIImage? {
            guard let mask, mask.extent.width > 0, mask.extent.height > 0 else { return nil }
            let sx = targetExtent.width / mask.extent.width
            let sy = targetExtent.height / mask.extent.height
            let transformed = mask.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            let ox = transformed.extent.origin.x
            let oy = transformed.extent.origin.y
            let normalized = (ox != 0 || oy != 0)
                ? transformed.transformed(by: CGAffineTransform(translationX: -ox, y: -oy))
                : transformed
            return normalized.cropped(to: targetExtent)
        }

        return FaceMaskSet(
            faceCount: maskSet.faceCount,
            skinMask: scaleOne(maskSet.skinMask),
            eyesMask: scaleOne(maskSet.eyesMask),
            underEyeMask: scaleOne(maskSet.underEyeMask),
            lipsMask: scaleOne(maskSet.lipsMask),
            teethMask: scaleOne(maskSet.teethMask),
            fullFaceMask: scaleOne(maskSet.fullFaceMask)
        )
    }

    /// Core Image filtrelerini yalnızca tespit edilen yüz bölgelerine uygular.
    public static func applyFaceRetouch(
        _ values: FaceRetouchValues,
        masks: FaceMaskSet,
        to source: CIImage
    ) -> CIImage {
        guard !values.isNeutral else { return source }

        var image = source
        let extent = source.extent
        let activeMasks = scaled(masks, to: extent)
        let shortEdge = min(extent.width, extent.height)

        // 1. Cilt Pürüzsüzleştirme
        if values.skinSmooth > 0.001, let skinMask = activeMasks.skinMask {
            let nr = CIFilter.noiseReduction()
            nr.inputImage = image
            nr.noiseLevel = Float(0.02 + values.skinSmooth * 0.07)
            nr.sharpness = 0.25

            let blur = CIFilter.gaussianBlur()
            blur.inputImage = (nr.outputImage ?? image).cropped(to: extent)
            blur.radius = Float(max(1.2, shortEdge * 0.004 * values.skinSmooth))

            let softened = (blur.outputImage ?? image).cropped(to: extent)
            image = blend(foreground: softened, background: image, mask: skinMask, amount: values.skinSmooth, extent: extent)
        }

        // 2. Göz Altı Aydınlatma & Morluk Azaltma
        if values.underEyeBrighten > 0.001, let underMask = activeMasks.underEyeMask {
            let exp = CIFilter.exposureAdjust()
            exp.inputImage = image
            exp.ev = Float(0.28 + values.underEyeBrighten * 0.55)

            let blur = CIFilter.gaussianBlur()
            blur.inputImage = (exp.outputImage ?? image).cropped(to: extent)
            blur.radius = Float(max(1.0, shortEdge * 0.003))

            let brightened = (blur.outputImage ?? image).cropped(to: extent)
            image = blend(foreground: brightened, background: image, mask: underMask, amount: values.underEyeBrighten * 0.78, extent: extent)
        }

        // 3. Göz Parlatma & Netleştirme
        if values.eyeBrighten > 0.001, let eyesMask = activeMasks.eyesMask {
            let exp = CIFilter.exposureAdjust()
            exp.inputImage = image
            exp.ev = Float(values.eyeBrighten * 0.35)

            let sharp = CIFilter.sharpenLuminance()
            sharp.inputImage = (exp.outputImage ?? image).cropped(to: extent)
            sharp.sharpness = Float(values.eyeBrighten * 0.95)

            let enhanced = (sharp.outputImage ?? image).cropped(to: extent)
            image = blend(foreground: enhanced, background: image, mask: eyesMask, amount: values.eyeBrighten, extent: extent)
        }

        // 4. Dudak Canlandırma
        if values.lipEnhance > 0.001, let lipsMask = activeMasks.lipsMask {
            let cc = CIFilter.colorControls()
            cc.inputImage = image
            cc.saturation = Float(1.0 + values.lipEnhance * 0.45)
            cc.contrast = Float(1.0 + values.lipEnhance * 0.08)

            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = (cc.outputImage ?? image).cropped(to: extent)
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(x: 6500 + values.lipEnhance * 420.0, y: values.lipEnhance * 18.0)

            let enhanced = (temp.outputImage ?? image).cropped(to: extent)
            image = blend(foreground: enhanced, background: image, mask: lipsMask, amount: values.lipEnhance * 0.85, extent: extent)
        }

        // 5. Diş / Gülümseme Beyazlatma
        if values.smileWhiten > 0.001, let teethMask = activeMasks.teethMask {
            let cc = CIFilter.colorControls()
            cc.inputImage = image
            cc.saturation = Float(max(0.25, 1.0 - values.smileWhiten * 0.55))
            cc.brightness = Float(values.smileWhiten * 0.14)

            let exp = CIFilter.exposureAdjust()
            exp.inputImage = (cc.outputImage ?? image).cropped(to: extent)
            exp.ev = Float(values.smileWhiten * 0.28)

            let whitened = (exp.outputImage ?? image).cropped(to: extent)
            image = blend(foreground: whitened, background: image, mask: teethMask, amount: values.smileWhiten * 0.85, extent: extent)
        }

        return image
    }

    /// Tespit edilen yüzleri gizlilik için bulanıklaştırır veya pikselleştirir.
    public static func applyFacePrivacy(
        _ mode: FacePrivacyMode,
        masks: FaceMaskSet,
        to source: CIImage
    ) -> CIImage {
        guard mode != .none else { return source }
        let extent = source.extent
        let activeMasks = scaled(masks, to: extent)
        guard let faceMask = activeMasks.fullFaceMask ?? activeMasks.skinMask else {
            return source
        }

        let shortEdge = max(min(extent.width, extent.height), 1)
        let censored: CIImage

        switch mode {
        case .none:
            return source
        case .blur:
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = source.clampedToExtent()
            blur.radius = Float(max(12.0, shortEdge * 0.032))
            censored = (blur.outputImage ?? source).cropped(to: extent)
        case .pixelate:
            let pix = CIFilter.pixellate()
            pix.inputImage = source.clampedToExtent()
            pix.scale = Float(max(10.0, shortEdge * 0.028))
            censored = (pix.outputImage ?? source).cropped(to: extent)
        }

        let blend = CIFilter.blendWithMask()
        blend.inputImage = censored
        blend.backgroundImage = source
        blend.maskImage = faceMask
        return (blend.outputImage ?? source).cropped(to: extent)
    }

    // MARK: - Yardımcılar

    private static func blend(
        foreground: CIImage,
        background: CIImage,
        mask: CIImage,
        amount: Double,
        extent: CGRect
    ) -> CIImage {
        let clampedAmount = min(max(amount, 0.0), 1.0)
        var effectiveMask = mask
        if clampedAmount < 0.999 {
            let cc = CIFilter.colorControls()
            cc.inputImage = mask
            cc.contrast = 1.0
            cc.brightness = 0.0
            // Maskeyi yoğunluk oranıyla ölçekle (alpha/parlaklık azaltma)
            let matrix = CIFilter.colorMatrix()
            matrix.inputImage = mask
            matrix.rVector = CIVector(x: clampedAmount, y: 0, z: 0, w: 0)
            matrix.gVector = CIVector(x: 0, y: clampedAmount, z: 0, w: 0)
            matrix.bVector = CIVector(x: 0, y: 0, z: clampedAmount, w: 0)
            matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            effectiveMask = (matrix.outputImage ?? mask).cropped(to: extent)
        }

        let blend = CIFilter.blendWithMask()
        blend.inputImage = foreground
        blend.backgroundImage = background
        blend.maskImage = effectiveMask
        return (blend.outputImage ?? background).cropped(to: extent)
    }

    private static func makeGrayContext(width: Int, height: Int) -> CGContext {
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
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx
    }

    private static func convertPoints(
        _ region: VNFaceLandmarkRegion2D,
        boundingBox bbox: CGRect,
        imageSize: CGSize
    ) -> [CGPoint] {
        region.normalizedPoints.map { pt in
            CGPoint(
                x: (bbox.origin.x + pt.x * bbox.size.width) * imageSize.width,
                y: (bbox.origin.y + pt.y * bbox.size.height) * imageSize.height
            )
        }
    }

    private static func fillPolygon(pts: [CGPoint], in ctx: CGContext, gray: CGFloat) {
        guard pts.count >= 3 else { return }
        ctx.saveGState()
        ctx.beginPath()
        ctx.move(to: pts[0])
        for pt in pts.dropFirst() {
            ctx.addLine(to: pt)
        }
        ctx.closePath()
        ctx.setFillColor(gray: gray, alpha: 1.0)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func boundingRect(of pts: [CGPoint]) -> CGRect? {
        guard let first = pts.first else { return nil }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for p in pts.dropFirst() {
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
    }

    private static func buildNormalizedMask(from ctx: CGContext, blurRadius: Double, extent: CGRect) -> CIImage? {
        guard let cg = ctx.makeImage() else { return nil }
        let ci = CIImage(cgImage: cg)
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = ci
        blur.radius = Float(blurRadius)
        return (blur.outputImage ?? ci).cropped(to: extent)
    }
}
