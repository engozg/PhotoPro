import SwiftUI

/// Tam çözünürlüklü dışa aktarma penceresi (PNG, JPEG, HEIC, TIFF, 2x Büyütme ve EXIF/GPS Gizliliği).
struct ExportSheetView: View {
    @ObservedObject var viewModel: PhotoStudioViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Fotoğrafı Dışa Aktar")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                    Text("Filigransız ve tam çözünürlüklü yerel kayıt")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.62))
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
            }

            Divider().background(Color.white.opacity(0.12))

            VStack(alignment: .leading, spacing: 7) {
                Text("Dosya Biçimi")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))

                ForEach(ExportFormat.allCases) { fmt in
                    Button {
                        viewModel.exportFormat = fmt
                        viewModel.refreshExportEstimate()
                    } label: {
                        HStack {
                            Image(systemName: viewModel.exportFormat == fmt ? "largecircle.fill.circle" : "circle")
                                .foregroundColor(viewModel.exportFormat == fmt ? Color(red: 0.30, green: 0.76, blue: 0.98) : .white.opacity(0.45))
                            Text(fmt.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.white)
                            Spacer()
                            if fmt.supportsTransparency {
                                Text("Alfa")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(Color(red: 0.30, green: 0.85, blue: 0.62))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(red: 0.30, green: 0.85, blue: 0.62).opacity(0.14))
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(viewModel.exportFormat == fmt ? Color.white.opacity(0.12) : Color.white.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(viewModel.exportFormat == fmt ? Color(red: 0.30, green: 0.76, blue: 0.98).opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if viewModel.exportFormat.supportsQuality {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Sıkıştırma Kalitesi")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                        Spacer()
                        Text("%\(Int(round(viewModel.exportQuality * 100)))")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(Color(red: 0.30, green: 0.76, blue: 0.98))
                    }
                    Slider(value: $viewModel.exportQuality, in: 0.4...1.0, step: 0.02) { editing in
                        if !editing { viewModel.refreshExportEstimate() }
                    }
                }
            }

            // 2x Akıllı Büyütme
            VStack(alignment: .leading, spacing: 6) {
                Text("Çözünürlük Ölçeği")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                HStack(spacing: 8) {
                    Button("1× Orijinal") {
                        viewModel.exportUpscaleFactor = 1.0
                        viewModel.refreshExportEstimate()
                    }
                    .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.exportUpscaleFactor < 1.5))

                    Button("2× Akıllı Büyütme (Lanczos)") {
                        viewModel.exportUpscaleFactor = 2.0
                        viewModel.refreshExportEstimate()
                    }
                    .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.exportUpscaleFactor >= 1.5))
                }
            }

            // EXIF / GPS Gizlilik Bölümü
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Dışa aktarırken GPS ve EXIF meta verilerini temizle", isOn: $viewModel.exportStripMetadata)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white)
                    .onChange(of: viewModel.exportStripMetadata) { _, _ in
                        viewModel.refreshExportEstimate()
                    }

                if let meta = viewModel.photoMetadata, meta.hasAnyDetails {
                    let details = [meta.cameraModel, meta.aperture, meta.iso, meta.gpsSummary].compactMap { $0 }.joined(separator: " · ")
                    if !details.isEmpty {
                        Text(meta.hasGPS
                             ? "Algılanan konum/EXIF: \(details)"
                             : "Algılanan EXIF: \(details)")
                            .font(.system(size: 10.5))
                            .foregroundColor(meta.hasGPS ? .orange.opacity(0.9) : .white.opacity(0.60))
                            .lineLimit(2)
                    }
                }
            }
            .padding(9)
            .background(Color.white.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if viewModel.recipe.removeBackground &&
                viewModel.recipe.backgroundStyle == .transparent &&
                viewModel.exportFormat == .jpeg {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundColor(.orange)
                    Text("JPEG şeffaflığı desteklemediği için şeffaf alanlar beyaz zeminle kaydedilir.")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.82))
                }
                .padding(8)
                .background(Color.orange.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack {
                let outW = Int(round(viewModel.outputPixelSize.width * viewModel.exportUpscaleFactor))
                let outH = Int(round(viewModel.outputPixelSize.height * viewModel.exportUpscaleFactor))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Çıktı: \(outW) × \(outH) px")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.75))
                    if let bytes = viewModel.estimatedExportBytes {
                        Text("Tahmini boyut: \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.56))
                    }
                }
                Spacer()
                Button("Vazgeç") {
                    dismiss()
                }
                .buttonStyle(SecondaryGlassButtonStyle())

                Button("Kaydet...") {
                    viewModel.exportToDisk(format: viewModel.exportFormat, quality: viewModel.exportQuality)
                }
                .buttonStyle(PrimaryGlowButtonStyle())
            }
        }
        .padding(20)
        .frame(width: 448)
        .background(
            ZStack {
                Color(red: 0.08, green: 0.10, blue: 0.15)
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.03))
            }
        )
        .preferredColorScheme(.dark)
        .onAppear {
            if viewModel.recipe.removeBackground && viewModel.recipe.backgroundStyle == .transparent {
                viewModel.exportFormat = .png
            }
            viewModel.refreshExportEstimate()
        }
    }
}
