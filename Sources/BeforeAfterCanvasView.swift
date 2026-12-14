import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Şeffaf arka planları gösteren koyu damalı zemin.
struct CheckerboardBackdrop: View {
    let tileSize: CGFloat = 14

    var body: some View {
        Canvas { context, size in
            let cols = Int(ceil(size.width / tileSize))
            let rows = Int(ceil(size.height / tileSize))
            let darkA = Color(red: 0.08, green: 0.09, blue: 0.13)
            let darkB = Color(red: 0.11, green: 0.13, blue: 0.18)

            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(darkA))
            for r in 0..<rows {
                for c in 0..<cols where (r + c).isMultiple(of: 2) {
                    let rect = CGRect(
                        x: CGFloat(c) * tileSize,
                        y: CGFloat(r) * tileSize,
                        width: tileSize,
                        height: tileSize
                    )
                    context.fill(Path(rect), with: .color(darkB))
                }
            }
        }
    }
}

/// GPU tuval önizlemesi, sürükle-bırak karşılama ekranı ve etkileşimli Öncesi/Sonrası ayırıcı.
struct BeforeAfterCanvasView: View {
    @ObservedObject var viewModel: PhotoStudioViewModel

    var body: some View {
        ZStack {
            CheckerboardBackdrop()

            if viewModel.hasImage {
                GeometryReader { geo in
                    let fitSize = fittedSize(for: viewModel.outputPixelSize, inside: geo.size)
                    let displaySize = CGSize(
                        width: fitSize.width * viewModel.zoomScale,
                        height: fitSize.height * viewModel.zoomScale
                    )

                    ScrollView([.horizontal, .vertical], showsIndicators: true) {
                        ZStack {
                            if let afterImg = viewModel.editedPreviewNSImage {
                                if viewModel.isComparing, let beforeImg = viewModel.originalPreviewNSImage {
                                    splitComparisonStage(
                                        beforeImg: beforeImg,
                                        afterImg: afterImg,
                                        size: displaySize
                                    )
                                } else {
                                    ZStack {
                                        Image(nsImage: afterImg)
                                            .resizable()
                                            .interpolation(.high)
                                            .frame(width: displaySize.width, height: displaySize.height)
                                            .shadow(color: .black.opacity(0.45), radius: 22, y: 10)

                                        if viewModel.isSpotBrushActive {
                                            spotBrushOverlay(size: displaySize)
                                        }
                                    }
                                    .frame(width: displaySize.width, height: displaySize.height)
                                }
                            } else {
                                ProgressView()
                                    .progressViewStyle(.circular)
                                    .controlSize(.large)
                            }
                        }
                        .frame(
                            minWidth: max(geo.size.width, displaySize.width + 48),
                            minHeight: max(geo.size.height, displaySize.height + 48)
                        )
                    }
                }
            } else {
                emptyDropZone
            }

            if viewModel.isDropTargeted {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color(red: 0.25, green: 0.72, blue: 0.98), style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
                    .background(Color(red: 0.25, green: 0.72, blue: 0.98).opacity(0.08))
                    .padding(16)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .onDrop(of: [.fileURL, .image], isTargeted: $viewModel.isDropTargeted) { providers in
            handleDrop(providers)
        }
    }

    @ViewBuilder
    private func splitComparisonStage(beforeImg: NSImage, afterImg: NSImage, size: CGSize) -> some View {
        let clampedSplit = min(max(viewModel.compareSplitPosition, 0.04), 0.96)
        let splitX = size.width * clampedSplit

        ZStack {
            // Sağ taraf: Sonra (düzenlenmiş)
            Image(nsImage: afterImg)
                .resizable()
                .interpolation(.high)
                .frame(width: size.width, height: size.height)

            // Sol taraf: Önce (kırpılmış üst katman)
            Image(nsImage: beforeImg)
                .resizable()
                .interpolation(.high)
                .frame(width: size.width, height: size.height)
                .mask(
                    HStack(spacing: 0) {
                        Rectangle().frame(width: splitX)
                        Spacer(minLength: 0)
                    }
                )

            // Önce / Sonra hap rozetleri
            VStack {
                HStack {
                    badgePill("Önce")
                    Spacer()
                    badgePill("Sonra")
                }
                .padding(12)
                Spacer()
            }
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)

            // Sürüklenebilir cam ayırıcı çizgi ve tutamaç
            ZStack {
                Rectangle()
                    .fill(Color.white.opacity(0.88))
                    .frame(width: 2, height: size.height)
                    .shadow(color: .black.opacity(0.6), radius: 3)

                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 34, height: 34)
                    .overlay(
                        Circle().stroke(Color.white.opacity(0.55), lineWidth: 1.2)
                    )
                    .overlay(
                        Image(systemName: "chevron.left.chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 6)
            }
            .position(x: splitX, y: size.height * 0.5)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let next = value.location.x / max(size.width, 1)
                        viewModel.compareSplitPosition = min(max(next, 0.04), 0.96)
                    }
            )
        }
        .frame(width: size.width, height: size.height)
        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
    }

    private func badgePill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.58))
            .overlay(
                Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.8)
            )
            .clipShape(Capsule())
    }

    private var emptyDropZone: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.36, green: 0.44, blue: 0.96).opacity(0.25),
                                Color(red: 0.18, green: 0.72, blue: 0.96).opacity(0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 72, height: 72)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1)
                    )

                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundColor(Color(red: 0.44, green: 0.80, blue: 1.0))
            }

            VStack(spacing: 6) {
                Text("Fotoğrafı buraya sürükleyip bırakın")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)

                Text("%100 yerel Metal GPU & Apple Vision stüdyosu — fotoğrafınız cihazdan dışarı çıkmaz")
                    .font(.system(size: 12.5))
                    .foregroundColor(.white.opacity(0.64))
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 10) {
                Button {
                    viewModel.openFilePanel()
                } label: {
                    Label("Dosya Seç (⌘O)", systemImage: "folder")
                }
                .buttonStyle(PrimaryGlowButtonStyle())

                Button {
                    viewModel.pasteFromClipboard()
                } label: {
                    Label("Panodan Yapıştır", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(SecondaryGlassButtonStyle())

                Button {
                    viewModel.loadSamplePhoto()
                } label: {
                    Label("Örnek Fotoğraf", systemImage: "sparkles")
                }
                .buttonStyle(SecondaryGlassButtonStyle())
            }
            .padding(.top, 4)
        }
        .padding(32)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
        )
        .padding(24)
    }

    private func fittedSize(for imageSize: CGSize, inside container: CGSize) -> CGSize {
        let padding: CGFloat = 48
        let maxW = max(container.width - padding, 120)
        let maxH = max(container.height - padding, 120)
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGSize(width: maxW * 0.6, height: maxH * 0.6)
        }
        let scale = min(maxW / imageSize.width, maxH / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    DispatchQueue.main.async {
                        viewModel.loadFromURL(url)
                    }
                }
                return true
            }
        }
        return false
    }

    @ViewBuilder
    private func spotBrushOverlay(size: CGSize) -> some View {
        let shortEdge = min(size.width, size.height)
        let ringDiameter = max(10, CGFloat(viewModel.spotBrushRadius) * shortEdge * 2.0)

        ZStack {
            // Mevcut fırça darbelerinin rehber halkaları
            ForEach(viewModel.recipe.spotStrokes) { stroke in
                let d = max(8, CGFloat(stroke.radius) * shortEdge * 2.0)
                Circle()
                    .stroke(Color.white.opacity(0.32), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(width: d, height: d)
                    .position(
                        x: CGFloat(stroke.x) * size.width,
                        y: CGFloat(stroke.y) * size.height
                    )
                    .allowsHitTesting(false)
            }

            if let pt = viewModel.activeBrushPreviewNormalized {
                Circle()
                    .stroke(Color(red: 0.30, green: 0.78, blue: 0.99), lineWidth: 1.6)
                    .background(Circle().fill(Color(red: 0.30, green: 0.78, blue: 0.99).opacity(0.14)))
                    .frame(width: ringDiameter, height: ringDiameter)
                    .position(x: pt.x * size.width, y: pt.y * size.height)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let nx = min(max(value.location.x / max(size.width, 1), 0), 1)
                    let ny = min(max(value.location.y / max(size.height, 1), 0), 1)
                    viewModel.activeBrushPreviewNormalized = CGPoint(x: nx, y: ny)
                }
                .onEnded { value in
                    let nx = min(max(value.location.x / max(size.width, 1), 0), 1)
                    let ny = min(max(value.location.y / max(size.height, 1), 0), 1)
                    viewModel.activeBrushPreviewNormalized = nil
                    viewModel.addSpotStroke(normalizedX: nx, normalizedY: ny)
                }
        )
    }
}
