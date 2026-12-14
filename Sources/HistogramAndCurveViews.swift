import SwiftUI

/// Canlı 64-kutu RGB + parlaklık alan histogram grafiği.
struct RGBHistogramView: View {
    let data: HistogramData

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.32))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                )

            if data.isEmpty {
                Text("Histogram hazırlanıyor...")
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.45))
            } else {
                Canvas { context, size in
                    drawGrid(in: context, size: size)
                    drawChannel(data.blue, color: Color(red: 0.25, green: 0.60, blue: 1.0), in: context, size: size)
                    drawChannel(data.green, color: Color(red: 0.22, green: 0.86, blue: 0.56), in: context, size: size)
                    drawChannel(data.red, color: Color(red: 1.0, green: 0.36, blue: 0.42), in: context, size: size)
                    drawLumaLine(data.luma, in: context, size: size)
                }
                .padding(6)
            }
        }
        .frame(height: 82)
    }

    private func drawGrid(in context: GraphicsContext, size: CGSize) {
        for i in 1..<4 {
            let x = size.width * CGFloat(i) / 4.0
            var path = Path()
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: size.height))
            context.stroke(path, with: .color(.white.opacity(0.07)), lineWidth: 0.7)
        }
    }

    private func drawChannel(_ values: [Double], color: Color, in context: GraphicsContext, size: CGSize) {
        guard values.count > 1 else { return }
        var fillPath = Path()
        fillPath.move(to: CGPoint(x: 0, y: size.height))
        for (idx, v) in values.enumerated() {
            let x = size.width * CGFloat(idx) / CGFloat(values.count - 1)
            let y = size.height * (1.0 - CGFloat(min(max(v, 0), 1)))
            fillPath.addLine(to: CGPoint(x: x, y: y))
        }
        fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
        fillPath.closeSubpath()
        context.fill(fillPath, with: .color(color.opacity(0.26)))
    }

    private func drawLumaLine(_ values: [Double], in context: GraphicsContext, size: CGSize) {
        guard values.count > 1 else { return }
        var linePath = Path()
        for (idx, v) in values.enumerated() {
            let x = size.width * CGFloat(idx) / CGFloat(values.count - 1)
            let y = size.height * (1.0 - CGFloat(min(max(v, 0), 1)))
            if idx == 0 {
                linePath.move(to: CGPoint(x: x, y: y))
            } else {
                linePath.addLine(to: CGPoint(x: x, y: y))
            }
        }
        context.stroke(linePath, with: .color(.white.opacity(0.65)), lineWidth: 1.0)
    }
}

/// 5 noktalı Ton Eğrisi görsel önizleme grafiği.
struct ToneCurvePreviewView: View {
    let curve: ToneCurveValues

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.black.opacity(0.32))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                )

            Canvas { context, size in
                let pad: CGFloat = 8
                let w = max(1, size.width - pad * 2)
                let h = max(1, size.height - pad * 2)

                // Diyagonal nötr referans çizgisi
                var diag = Path()
                diag.move(to: CGPoint(x: pad, y: pad + h))
                diag.addLine(to: CGPoint(x: pad + w, y: pad))
                context.stroke(diag, with: .color(.white.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                let points = [
                    CGPoint(x: pad + 0.00 * w, y: pad + (1.0 - curve.blacks) * h),
                    CGPoint(x: pad + 0.25 * w, y: pad + (1.0 - curve.shadows) * h),
                    CGPoint(x: pad + 0.50 * w, y: pad + (1.0 - curve.midtones) * h),
                    CGPoint(x: pad + 0.75 * w, y: pad + (1.0 - curve.highlights) * h),
                    CGPoint(x: pad + 1.00 * w, y: pad + (1.0 - curve.whites) * h)
                ]

                var curvePath = Path()
                curvePath.move(to: points[0])
                for i in 1..<points.count {
                    let prev = points[i - 1]
                    let curr = points[i]
                    let midX = (prev.x + curr.x) * 0.5
                    curvePath.addCurve(
                        to: curr,
                        control1: CGPoint(x: midX, y: prev.y),
                        control2: CGPoint(x: midX, y: curr.y)
                    )
                }
                context.stroke(
                    curvePath,
                    with: .color(Color(red: 0.34, green: 0.78, blue: 0.99)),
                    lineWidth: 2.0
                )

                for pt in points {
                    let dotRect = CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)
                    context.fill(Path(ellipseIn: dotRect), with: .color(.white))
                }
            }
        }
        .frame(height: 92)
    }
}
