import SwiftUI
import UniformTypeIdentifiers

/// Toplu işlem kuyruğu ve ayarları modalı (sıfır @State; tüm durum BatchViewModel üzerindedir).
struct BatchSheetView: View {
    @ObservedObject var batchVM: BatchViewModel
    let baseRecipe: EditRecipe
    @Environment(\.dismiss) private var dismiss

    private let resizeOptions: [Int] = [1080, 1920, 2048, 3840]

    var body: some View {
        VStack(spacing: 14) {
            // Başlık
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Toplu İşlem Kuyruğu")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                    Text("Onlarca fotoğrafı cihaz üzerinde tek seferde dönüştürün, boyutlandırın veya arka planını kaldırın")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.62))
                }
                Spacer()
                Button {
                    if !batchVM.isRunning { dismiss() }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.white.opacity(batchVM.isRunning ? 0.25 : 0.6))
                }
                .buttonStyle(.plain)
                .disabled(batchVM.isRunning)
            }

            Divider().background(Color.white.opacity(0.12))

            HStack(alignment: .top, spacing: 14) {
                // Sol Sütun: Dosya Kuyruğu
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Button {
                            batchVM.addFilesPanel()
                        } label: {
                            Label("Fotoğraf / Klasör Ekle", systemImage: "plus.rectangle.on.folder")
                        }
                        .buttonStyle(SecondaryGlassButtonStyle())
                        .disabled(batchVM.isRunning)

                        Spacer()

                        Button("Temizle") {
                            batchVM.clearAll()
                        }
                        .buttonStyle(SecondaryGlassButtonStyle())
                        .disabled(batchVM.isRunning || batchVM.items.isEmpty)
                    }

                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.white.opacity(0.04))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(
                                        batchVM.isDropTargeted ? Color(red: 0.30, green: 0.76, blue: 0.98) : Color.white.opacity(0.10),
                                        lineWidth: batchVM.isDropTargeted ? 2 : 1
                                    )
                            )

                        if batchVM.items.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "square.stack.3d.up")
                                    .font(.system(size: 28))
                                    .foregroundColor(.white.opacity(0.45))
                                Text("Fotoğrafları veya klasörü buraya sürükleyin")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.white.opacity(0.75))
                                Text("PNG, JPEG, HEIC, TIFF, WebP desteklenir")
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.48))
                            }
                            .padding()
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 6) {
                                    ForEach(batchVM.items) { item in
                                        batchItemRow(item)
                                    }
                                }
                                .padding(8)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onDrop(of: [.fileURL], isTargeted: $batchVM.isDropTargeted) { providers in
                        handleBatchDrop(providers)
                    }
                }
                .frame(maxWidth: .infinity)

                // Sağ Sütun: İşlem Ayarları
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("İşlem Seçenekleri")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)

                        Toggle("Aktif stüdyo ayar & filtresini uygula", isOn: $batchVM.options.applyCurrentRecipe)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12))
                            .disabled(batchVM.isRunning)

                        Toggle("Arka planı kaldır (Apple Vision)", isOn: $batchVM.options.removeBackground)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12))
                            .disabled(batchVM.isRunning)

                        if batchVM.options.removeBackground {
                            HStack(spacing: 6) {
                                bgQuickButton("Şeffaf", style: .transparent)
                                bgQuickButton("Beyaz", style: .solid(hex: "#FFFFFF"))
                                bgQuickButton("Siyah", style: .solid(hex: "#0D1017"))
                            }
                        }

                        Divider().background(Color.white.opacity(0.12))

                        Toggle("Uzun kenarı sınırla", isOn: $batchVM.options.resizeEnabled)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12))
                            .disabled(batchVM.isRunning)

                        if batchVM.options.resizeEnabled {
                            HStack(spacing: 6) {
                                ForEach(resizeOptions, id: \.self) { px in
                                    let selected = batchVM.options.maxLongEdge == px
                                    Button("\(px) px") {
                                        batchVM.options.maxLongEdge = px
                                    }
                                    .buttonStyle(ToggleGlassButtonStyle(isActive: selected))
                                    .disabled(batchVM.isRunning)
                                }
                            }
                        }

                        Divider().background(Color.white.opacity(0.12))

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Çıktı Biçimi")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white.opacity(0.85))

                            HStack(spacing: 6) {
                                ForEach(ExportFormat.allCases) { fmt in
                                    Button(fmt.fileExtension.uppercased()) {
                                        batchVM.options.exportFormat = fmt
                                    }
                                    .buttonStyle(ToggleGlassButtonStyle(isActive: batchVM.options.exportFormat == fmt))
                                    .disabled(batchVM.isRunning)
                                }
                            }
                        }

                        if batchVM.options.exportFormat.supportsQuality {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Kalite")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(.white.opacity(0.82))
                                    Spacer()
                                    Text("%\(Int(round(batchVM.options.quality * 100)))")
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundColor(Color(red: 0.30, green: 0.76, blue: 0.98))
                                }
                                Slider(value: $batchVM.options.quality, in: 0.4...1.0, step: 0.02)
                                    .disabled(batchVM.isRunning)
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Dosya Adı Eki")
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.82))
                            TextField("_photopro", text: $batchVM.options.filenameSuffix)
                                .textFieldStyle(.roundedBorder)
                                .disabled(batchVM.isRunning)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Hedef Klasör")
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.82))
                            HStack {
                                Text(batchVM.outputDirectory?.lastPathComponent ?? "Seçilmedi")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(.white.opacity(0.85))
                                    .lineLimit(1)
                                Spacer()
                                Button("Değiştir...") {
                                    batchVM.chooseOutputDirectory()
                                }
                                .buttonStyle(SecondaryGlassButtonStyle())
                                .disabled(batchVM.isRunning)
                            }
                        }
                    }
                    .padding(12)
                }
                .frame(width: 280)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.10), lineWidth: 1)
                        )
                )
            }
            .frame(maxHeight: .infinity)

            // Alt İlerleme ve Kontroller
            if batchVM.isRunning || batchVM.progressFraction > 0 {
                ProgressView(value: batchVM.progressFraction)
                    .progressViewStyle(.linear)
            }

            if let err = batchVM.errorMessage {
                Text(err)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let status = batchVM.statusMessage {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Text("\(batchVM.items.count) dosya kuyrukta")
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.6))

                Spacer()

                if batchVM.completedCount > 0 {
                    Button {
                        batchVM.revealOutputDirectory()
                    } label: {
                        Label("Finder'da Göster", systemImage: "folder")
                    }
                    .buttonStyle(SecondaryGlassButtonStyle())
                }

                if batchVM.isRunning {
                    Button("İptal Et") {
                        batchVM.cancel()
                    }
                    .buttonStyle(SecondaryGlassButtonStyle())
                } else {
                    Button("Kapat") {
                        dismiss()
                    }
                    .buttonStyle(SecondaryGlassButtonStyle())

                    Button {
                        batchVM.startProcessing(baseRecipe: baseRecipe)
                    } label: {
                        Label("İşlemi Başlat", systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryGlowButtonStyle())
                    .disabled(batchVM.items.isEmpty)
                }
            }
        }
        .padding(18)
        .frame(width: 740, height: 590)
        .background(Color(red: 0.07, green: 0.09, blue: 0.14))
        .preferredColorScheme(.dark)
    }

    private func batchItemRow(_ item: BatchItem) -> some View {
        HStack(spacing: 8) {
            statusIcon(item.status)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.fileName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(statusSubtitle(item.status))
                    .font(.system(size: 10.5))
                    .foregroundColor(statusColor(item.status))
                    .lineLimit(1)
            }
            Spacer()
            if !batchVM.isRunning {
                Button {
                    batchVM.removeItem(id: item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.05))
        )
    }

    private func bgQuickButton(_ title: String, style: BackgroundStyle) -> some View {
        Button(title) {
            batchVM.options.backgroundStyle = style
        }
        .buttonStyle(ToggleGlassButtonStyle(isActive: batchVM.options.backgroundStyle == style))
        .disabled(batchVM.isRunning)
    }

    @ViewBuilder
    private func statusIcon(_ status: BatchItemStatus) -> some View {
        switch status {
        case .pending:
            Image(systemName: "clock")
                .foregroundColor(.white.opacity(0.5))
        case .processing:
            ProgressView()
                .controlSize(.small)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(Color(red: 0.22, green: 0.84, blue: 0.56))
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
        }
    }

    private func statusSubtitle(_ status: BatchItemStatus) -> String {
        switch status {
        case .failed(let msg): return msg
        case .completed(let url): return "Kaydedildi: \(url.lastPathComponent)"
        default: return status.label
        }
    }

    private func statusColor(_ status: BatchItemStatus) -> Color {
        switch status {
        case .completed: return Color(red: 0.22, green: 0.84, blue: 0.56)
        case .failed: return .orange
        default: return .white.opacity(0.55)
        }
    }

    private func handleBatchDrop(_ providers: [NSItemProvider]) -> Bool {
        var matched = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                matched = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    DispatchQueue.main.async {
                        batchVM.addURLs([url])
                    }
                }
            }
        }
        return matched
    }
}
