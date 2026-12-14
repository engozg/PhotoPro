import AppKit
import SwiftUI

private struct StudioVisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// PhotoPro ana stüdyo arayüzü (Üst araç çubuğu + Sol araç şeridi + Orta tuval + Sağ denetçi).
struct StudioView: View {
    @ObservedObject var viewModel: PhotoStudioViewModel

    var body: some View {
        ZStack {
            StudioVisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                .ignoresSafeArea()

            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.08, blue: 0.13).opacity(0.84),
                    Color(red: 0.04, green: 0.05, blue: 0.09).opacity(0.92)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 10) {
                topToolbar

                if let err = viewModel.errorBanner {
                    bannerRow(text: err, isError: true)
                } else if let status = viewModel.statusBanner {
                    bannerRow(text: status, isError: false)
                }

                HStack(spacing: 12) {
                    leftToolRail

                    BeforeAfterCanvasView(viewModel: viewModel)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    rightInspectorPanel
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 34)
            .padding(.bottom, 14)
        }
        .frame(minWidth: 980, minHeight: 640)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $viewModel.isExportSheetPresented) {
            ExportSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isBatchSheetPresented) {
            BatchSheetView(batchVM: viewModel.batchViewModel, baseRecipe: viewModel.recipe)
        }
    }

    // MARK: - Üst Araç Çubuğu

    private var topToolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.36, green: 0.44, blue: 0.96), Color(red: 0.18, green: 0.72, blue: 0.96)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 30, height: 30)
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("PhotoPro")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                    if let meta = viewModel.imageMetadata {
                        Text("\(meta.fileName) · \(meta.resolutionText)")
                            .font(.system(size: 10.5))
                            .foregroundColor(.white.opacity(0.62))
                            .lineLimit(1)
                    } else {
                        Text("Yerel GPU Fotoğraf Stüdyosu")
                            .font(.system(size: 10.5))
                            .foregroundColor(.white.opacity(0.62))
                    }
                }
            }

            Spacer()

            Group {
                Button {
                    viewModel.openFilePanel()
                } label: {
                    Label("Aç", systemImage: "folder")
                }
                .buttonStyle(SecondaryGlassButtonStyle())

                Button {
                    viewModel.pasteFromClipboard()
                } label: {
                    Label("Yapıştır", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(SecondaryGlassButtonStyle())
            }

            Divider().frame(height: 18).background(Color.white.opacity(0.15))

            Group {
                Button {
                    viewModel.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(IconGlassButtonStyle())
                .disabled(!viewModel.canUndo)
                .help("Geri Al (⌘Z)")

                Button {
                    viewModel.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .buttonStyle(IconGlassButtonStyle())
                .disabled(!viewModel.canRedo)
                .help("Yinele (⇧⌘Z)")

                Button {
                    viewModel.isComparing.toggle()
                } label: {
                    Label("Karşılaştır", systemImage: "rectangle.split.2x1")
                }
                .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.isComparing))
                .disabled(!viewModel.hasImage)

                Button {
                    viewModel.resetAll()
                } label: {
                    Text("Sıfırla")
                }
                .buttonStyle(SecondaryGlassButtonStyle())
                .disabled(!viewModel.hasImage)
            }

            Divider().frame(height: 18).background(Color.white.opacity(0.15))

            HStack(spacing: 4) {
                Button { viewModel.zoomOut() } label: { Image(systemName: "minus.magnifyingglass") }
                    .buttonStyle(IconGlassButtonStyle())
                    .disabled(!viewModel.hasImage)
                Button { viewModel.resetZoom() } label: {
                    Text("%\(Int(round(viewModel.zoomScale * 100)))")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .frame(minWidth: 42)
                }
                .buttonStyle(SecondaryGlassButtonStyle())
                .disabled(!viewModel.hasImage)
                Button { viewModel.zoomIn() } label: { Image(systemName: "plus.magnifyingglass") }
                    .buttonStyle(IconGlassButtonStyle())
                    .disabled(!viewModel.hasImage)
            }

            Button {
                viewModel.isBatchSheetPresented = true
            } label: {
                Label("Toplu İşlem", systemImage: "square.stack.3d.up")
            }
            .buttonStyle(SecondaryGlassButtonStyle())
            .help("Toplu İşlem Kuyruğu (⇧⌘B)")

            Button {
                viewModel.isExportSheetPresented = true
            } label: {
                Label("Dışa Aktar", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(PrimaryGlowButtonStyle())
            .disabled(!viewModel.hasImage)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(glassPanelBackground(cornerRadius: 14))
    }

    // MARK: - Sol Araç Şeridi

    private var leftToolRail: some View {
        VStack(spacing: 8) {
            ForEach(StudioToolTab.allCases) { tab in
                let active = viewModel.activeToolTab == tab
                Button {
                    viewModel.activeToolTab = tab
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: tab.symbolName)
                            .font(.system(size: 16, weight: .medium))
                        Text(tab.rawValue)
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(active ? .white : .white.opacity(0.62))
                    .frame(width: 66, height: 56)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(active ? Color(red: 0.28, green: 0.56, blue: 0.96).opacity(0.26) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(active ? Color(red: 0.32, green: 0.72, blue: 0.98).opacity(0.55) : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(8)
        .background(glassPanelBackground(cornerRadius: 16))
    }

    // MARK: - Sağ Denetçi Paneli

    private var rightInspectorPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch viewModel.activeToolTab {
                case .adjust:
                    adjustInspector
                case .filters:
                    filtersInspector
                case .background:
                    backgroundInspector
                case .retouch:
                    retouchInspector
                case .creative:
                    creativeInspector
                case .crop:
                    cropInspector
                case .history:
                    historyInspector
                }
            }
            .padding(14)
        }
        .frame(width: 312)
        .background(glassPanelBackground(cornerRadius: 16))
        .disabled(!viewModel.hasImage)
        .opacity(viewModel.hasImage ? 1.0 : 0.55)
    }

    // MARK: - 1. Ayarla Sekmesi

    private var adjustInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Canlı RGB Histogram")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Button {
                        viewModel.toggleAutoEnhance()
                    } label: {
                        Label(viewModel.recipe.autoEnhance ? "Oto İyileştir ✓" : "Oto İyileştir", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.recipe.autoEnhance))
                }
                RGBHistogramView(data: viewModel.histogramData)
            }

            Divider().background(Color.white.opacity(0.12))

            inspectorSectionHeader("Işık & Kontrast") {
                viewModel.recipe.adjustments.exposure = 0
                viewModel.recipe.adjustments.brightness = 0
                viewModel.recipe.adjustments.contrast = 1.0
                viewModel.recipe.adjustments.highlights = 1.0
                viewModel.recipe.adjustments.shadows = 0.0
                viewModel.commitSnapshot(label: "Işık Sıfırlandı")
                viewModel.schedulePreviewRender(debounceMs: 0)
            }

            sliderRow(title: "Pozlama", value: $viewModel.recipe.adjustments.exposure, range: -2.0...2.0, formatted: String(format: "%+.2f", viewModel.recipe.adjustments.exposure), commitLabel: "Pozlama")
            sliderRow(title: "Parlaklık", value: $viewModel.recipe.adjustments.brightness, range: -0.5...0.5, formatted: String(format: "%+.2f", viewModel.recipe.adjustments.brightness), commitLabel: "Parlaklık")
            sliderRow(title: "Kontrast", value: $viewModel.recipe.adjustments.contrast, range: 0.5...1.5, formatted: String(format: "%.2f", viewModel.recipe.adjustments.contrast), commitLabel: "Kontrast")
            sliderRow(title: "Açık Tonlar", value: $viewModel.recipe.adjustments.highlights, range: 0.0...1.0, formatted: String(format: "%.2f", viewModel.recipe.adjustments.highlights), commitLabel: "Açık Tonlar")
            sliderRow(title: "Gölgeler", value: $viewModel.recipe.adjustments.shadows, range: 0.0...1.0, formatted: String(format: "%.2f", viewModel.recipe.adjustments.shadows), commitLabel: "Gölgeler")

            Divider().background(Color.white.opacity(0.12))

            inspectorSectionHeader("Renk & Beyaz Dengesi") {
                viewModel.recipe.adjustments.saturation = 1.0
                viewModel.recipe.adjustments.temperature = 0.0
                viewModel.recipe.adjustments.tint = 0.0
                viewModel.commitSnapshot(label: "Renk Sıfırlandı")
                viewModel.schedulePreviewRender(debounceMs: 0)
            }

            sliderRow(title: "Doygunluk", value: $viewModel.recipe.adjustments.saturation, range: 0.0...2.0, formatted: String(format: "%.2f", viewModel.recipe.adjustments.saturation), commitLabel: "Doygunluk")
            sliderRow(title: "Sıcaklık", value: $viewModel.recipe.adjustments.temperature, range: -100...100, formatted: String(format: "%+.0f", viewModel.recipe.adjustments.temperature), commitLabel: "Sıcaklık")
            sliderRow(title: "Ton (Tint)", value: $viewModel.recipe.adjustments.tint, range: -100...100, formatted: String(format: "%+.0f", viewModel.recipe.adjustments.tint), commitLabel: "Ton")

            Divider().background(Color.white.opacity(0.12))

            inspectorSectionHeader("Detay & Optik") {
                viewModel.recipe.adjustments.sharpness = 0.0
                viewModel.recipe.adjustments.noiseReduction = 0.0
                viewModel.recipe.adjustments.vignette = 0.0
                viewModel.commitSnapshot(label: "Detay Sıfırlandı")
                viewModel.schedulePreviewRender(debounceMs: 0)
            }

            sliderRow(title: "Keskinlik", value: $viewModel.recipe.adjustments.sharpness, range: 0.0...1.5, formatted: String(format: "%.2f", viewModel.recipe.adjustments.sharpness), commitLabel: "Keskinlik")
            sliderRow(title: "Gürültü Azalt", value: $viewModel.recipe.adjustments.noiseReduction, range: 0.0...0.1, formatted: String(format: "%.3f", viewModel.recipe.adjustments.noiseReduction), commitLabel: "Gürültü Azalt")
            sliderRow(title: "Vinyet", value: $viewModel.recipe.adjustments.vignette, range: 0.0...2.0, formatted: String(format: "%.2f", viewModel.recipe.adjustments.vignette), commitLabel: "Vinyet")

            Divider().background(Color.white.opacity(0.12))

            inspectorSectionHeader("5 Noktalı Ton Eğrisi") {
                viewModel.resetToneCurve()
            }

            ToneCurvePreviewView(curve: viewModel.recipe.toneCurve)

            sliderRow(title: "Siyahlar", value: $viewModel.recipe.toneCurve.blacks, range: 0.0...0.25, formatted: String(format: "%.2f", viewModel.recipe.toneCurve.blacks), commitLabel: "Ton Eğrisi: Siyahlar")
            sliderRow(title: "Gölgeler (Eğri)", value: $viewModel.recipe.toneCurve.shadows, range: 0.05...0.50, formatted: String(format: "%.2f", viewModel.recipe.toneCurve.shadows), commitLabel: "Ton Eğrisi: Gölgeler")
            sliderRow(title: "Orta Tonlar", value: $viewModel.recipe.toneCurve.midtones, range: 0.15...0.85, formatted: String(format: "%.2f", viewModel.recipe.toneCurve.midtones), commitLabel: "Ton Eğrisi: Orta Tonlar")
            sliderRow(title: "Açık Tonlar (Eğri)", value: $viewModel.recipe.toneCurve.highlights, range: 0.50...0.95, formatted: String(format: "%.2f", viewModel.recipe.toneCurve.highlights), commitLabel: "Ton Eğrisi: Açık Tonlar")
            sliderRow(title: "Beyazlar", value: $viewModel.recipe.toneCurve.whites, range: 0.75...1.0, formatted: String(format: "%.2f", viewModel.recipe.toneCurve.whites), commitLabel: "Ton Eğrisi: Beyazlar")
        }
    }

    // MARK: - 2. Filtreler Sekmesi

    private var filtersInspector: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 3D .cube LUT Bölümü
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("3D .cube LUT")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    if viewModel.recipe.lutFilePath != nil {
                        Button("Kaldır") {
                            viewModel.clearLut()
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.orange)
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    Button {
                        viewModel.importLutPanel()
                    } label: {
                        Label(viewModel.recipe.lutDisplayName ?? ".cube LUT Yükle", systemImage: "cube.transparent")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryGlassButtonStyle())
                }

                if viewModel.recipe.lutFilePath != nil {
                    sliderRow(
                        title: "LUT Yoğunluğu",
                        value: $viewModel.recipe.lutIntensity,
                        range: 0.0...1.0,
                        formatted: "%\(Int(round(viewModel.recipe.lutIntensity * 100)))",
                        commitLabel: "LUT Yoğunluğu"
                    )
                }
            }

            Divider().background(Color.white.opacity(0.12))

            // Özel Kullanıcı Presetleri
            VStack(alignment: .leading, spacing: 8) {
                Text("Özel Ön Ayarlarım")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)

                HStack(spacing: 6) {
                    TextField("Yeni stil adı...", text: $viewModel.newPresetName)
                        .textFieldStyle(.roundedBorder)
                    Button("Kaydet") {
                        viewModel.saveCurrentAsCustomPreset()
                    }
                    .buttonStyle(PrimaryGlowButtonStyle())
                }

                if !viewModel.customPresets.isEmpty {
                    ForEach(viewModel.customPresets) { custom in
                        HStack(spacing: 6) {
                            Button {
                                viewModel.applyCustomPreset(custom)
                            } label: {
                                HStack {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 10))
                                        .foregroundColor(Color(red: 0.96, green: 0.72, blue: 0.24))
                                    Text(custom.name)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.deleteCustomPreset(id: custom.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.white.opacity(0.55))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(0.05))
                        )
                    }
                }
            }

            Divider().background(Color.white.opacity(0.12))

            Text("Yerleşik Renk & Film Ön Ayarları")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)

            if viewModel.recipe.presetId != "original" {
                sliderRow(
                    title: "Filtre Yoğunluğu",
                    value: $viewModel.recipe.presetIntensity,
                    range: 0.0...1.0,
                    formatted: "%\(Int(round(viewModel.recipe.presetIntensity * 100)))",
                    commitLabel: "Filtre Yoğunluğu"
                )
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(FilterPresetCatalog.all) { preset in
                    let selected = viewModel.recipe.presetId == preset.id
                    Button {
                        viewModel.applyPreset(preset)
                    } label: {
                        VStack(spacing: 5) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                                    .frame(height: 76)

                                if let thumb = viewModel.filterThumbnails[preset.id] {
                                    Image(nsImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(height: 76)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                } else {
                                    Image(systemName: "photo")
                                        .foregroundColor(.white.opacity(0.35))
                                }
                            }
                            Text(preset.name)
                                .font(.system(size: 11, weight: selected ? .bold : .medium))
                                .foregroundColor(selected ? Color(red: 0.35, green: 0.78, blue: 0.99) : .white.opacity(0.86))
                                .lineLimit(1)
                        }
                        .padding(5)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selected ? Color(red: 0.25, green: 0.62, blue: 0.96).opacity(0.18) : Color.white.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(selected ? Color(red: 0.30, green: 0.76, blue: 0.98) : Color.white.opacity(0.08), lineWidth: selected ? 1.5 : 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 3. Arka Plan Sekmesi

    private var backgroundInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Yerel Arka Plan Kaldırma")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)

            Text("Apple Vision motoru ile internet veya bulut yüklemesi olmadan ön plan nesnesini milisaniyeler içinde ayırın.")
                .font(.system(size: 11.5))
                .foregroundColor(.white.opacity(0.65))

            Button {
                viewModel.runBackgroundRemoval()
            } label: {
                HStack {
                    if viewModel.isProcessingMask {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "wand.and.stars")
                    }
                    Text(viewModel.isProcessingMask ? "Ayrıştırılıyor..." : (viewModel.hasCachedMask ? "Arka Planı Kaldır (Hazır)" : "Arka Planı Kaldır (Apple Vision)"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryGlowButtonStyle())
            .disabled(viewModel.isProcessingMask)

            Divider().background(Color.white.opacity(0.12))

            Text("Zemin Seçenekleri")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(.white)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                backgroundOptionCard(
                    title: "Orijinal",
                    selected: !viewModel.recipe.removeBackground || viewModel.recipe.backgroundStyle == .original,
                    preview: AnyView(
                        Image(systemName: "photo")
                            .foregroundColor(.white.opacity(0.8))
                    )
                ) {
                    viewModel.setBackgroundStyle(.original)
                }

                ForEach(BackgroundPresetItem.studioPresets) { preset in
                    let isSelected = viewModel.recipe.removeBackground && viewModel.recipe.backgroundStyle == preset.style
                    backgroundOptionCard(
                        title: preset.title,
                        selected: isSelected,
                        preview: backgroundSwatch(for: preset.style)
                    ) {
                        viewModel.setBackgroundStyle(preset.style)
                    }
                }
            }

            HStack {
                Text("Özel Zemin Rengi")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                Spacer()
                ColorPicker("", selection: $viewModel.customBackgroundColor, supportsOpacity: false)
                    .labelsHidden()
                    .onChange(of: viewModel.customBackgroundColor) { _, newColor in
                        if let hex = hexString(from: newColor) {
                            viewModel.setBackgroundStyle(.solid(hex: hex))
                        }
                    }
            }
            .padding(.top, 4)

            Divider().background(Color.white.opacity(0.12))

            VStack(alignment: .leading, spacing: 10) {
                Text("Portre Alan Derinliği (Bokeh & Color Pop)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)

                Text("Orijinal arka planı koruyup lens bulanıklığı (f/1.4) veya seçici siyah-beyaz uygulayın.")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.64))

                portraitDepthSlider(
                    title: "Arka Plan Bokeh (f/1.4)",
                    value: $viewModel.recipe.portraitDepth.bokehIntensity,
                    commitLabel: "Portre Bokeh"
                )
                portraitDepthSlider(
                    title: "Color Pop (S&B Arka Plan)",
                    value: $viewModel.recipe.portraitDepth.colorPopIntensity,
                    commitLabel: "Color Pop"
                )
            }
        }
    }

    private func portraitDepthSlider(title: String, value: Binding<Double>, commitLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.84))
                Spacer()
                Text("%\(Int(round(value.wrappedValue * 100)))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(Color(red: 0.35, green: 0.78, blue: 0.99))
            }
            Slider(value: value, in: 0.0...1.0) { editing in
                if !editing {
                    viewModel.commitSnapshot(label: commitLabel)
                }
            }
            .onChange(of: value.wrappedValue) { _, newVal in
                if newVal > 0.001 {
                    if viewModel.recipe.removeBackground {
                        viewModel.recipe.removeBackground = false
                    }
                    viewModel.ensureForegroundMaskForPortraitEffects()
                }
                viewModel.schedulePreviewRender()
            }
        }
    }

    // MARK: - 4. Rötuş & Leke Fırçası Sekmesi

    private var retouchInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Apple Vision Yüz Rötuşu")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Button("Sıfırla") {
                    viewModel.resetFaceRetouch()
                }
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.white.opacity(0.65))
                .buttonStyle(.plain)
            }

            Button {
                viewModel.detectFacesIfNeeded(force: true)
            } label: {
                HStack {
                    if viewModel.isDetectingFaces {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "face.smiling")
                    }
                    Text(viewModel.isDetectingFaces ? "Yüzler Taranıyor..." : "Yüzleri Algıla (Apple Vision)")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryGlowButtonStyle())
            .disabled(viewModel.isDetectingFaces)

            if let faceCount = viewModel.detectedFaceCount {
                HStack(spacing: 6) {
                    Image(systemName: faceCount > 0 ? "checkmark.circle.fill" : "info.circle")
                        .foregroundColor(faceCount > 0 ? Color(red: 0.22, green: 0.84, blue: 0.56) : .orange)
                    Text(faceCount > 0 ? "\(faceCount) yüz bölgesi hazır" : "Bu görselde yüz algılanamadı")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.84))
                }
            }

            faceSliderRow(
                title: "Cilt Pürüzsüzleştirme",
                value: $viewModel.recipe.faceRetouch.skinSmooth,
                commitLabel: "Cilt Pürüzsüzleştirme"
            )
            faceSliderRow(
                title: "Göz Altı Aydınlatma",
                value: $viewModel.recipe.faceRetouch.underEyeBrighten,
                commitLabel: "Göz Altı Aydınlatma"
            )
            faceSliderRow(
                title: "Göz Parlatma",
                value: $viewModel.recipe.faceRetouch.eyeBrighten,
                commitLabel: "Göz Parlatma"
            )
            faceSliderRow(
                title: "Dudak Canlandırma",
                value: $viewModel.recipe.faceRetouch.lipEnhance,
                commitLabel: "Dudak Canlandırma"
            )
            faceSliderRow(
                title: "Gülümseme / Diş Beyazlatma",
                value: $viewModel.recipe.faceRetouch.smileWhiten,
                commitLabel: "Gülümseme Beyazlatma"
            )

            Divider().background(Color.white.opacity(0.12))

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Leke & Düzeltme Fırçası")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Toggle("", isOn: $viewModel.isSpotBrushActive)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }

                Text(viewModel.isSpotBrushActive
                     ? "Tuvalde leke veya kusurun üzerine tıklayın. (Karşılaştırma açıkken fırça duraklar)"
                     : "Tuvalde noktasal leke gidermek veya yumuşatmak için fırçayı açın.")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.64))

                HStack(spacing: 6) {
                    ForEach(SpotBrushMode.allCases) { mode in
                        Button(mode.title) {
                            viewModel.spotBrushMode = mode
                        }
                        .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.spotBrushMode == mode))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Fırça Boyutu")
                            .font(.system(size: 11.5))
                            .foregroundColor(.white.opacity(0.84))
                        Spacer()
                        Text("%\(Int(round(viewModel.spotBrushRadius * 1000)))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(Color(red: 0.35, green: 0.78, blue: 0.99))
                    }
                    Slider(value: $viewModel.spotBrushRadius, in: 0.01...0.10)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Etki Gücü")
                            .font(.system(size: 11.5))
                            .foregroundColor(.white.opacity(0.84))
                        Spacer()
                        Text("%\(Int(round(viewModel.spotBrushStrength * 100)))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(Color(red: 0.35, green: 0.78, blue: 0.99))
                    }
                    Slider(value: $viewModel.spotBrushStrength, in: 0.2...1.0)
                }

                HStack(spacing: 8) {
                    Button("Son Noktayı Sil") {
                        viewModel.undoLastSpotStroke()
                    }
                    .buttonStyle(SecondaryGlassButtonStyle())
                    .disabled(viewModel.recipe.spotStrokes.isEmpty)

                    Button("Temizle (\(viewModel.recipe.spotStrokes.count))") {
                        viewModel.clearSpotStrokes()
                    }
                    .buttonStyle(SecondaryGlassButtonStyle())
                    .disabled(viewModel.recipe.spotStrokes.isEmpty)
                }
            }

            Divider().background(Color.white.opacity(0.12))

            VStack(alignment: .leading, spacing: 8) {
                Text("Tek Tıkla Yüz Sansürleme (Gizlilik)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)

                HStack(spacing: 6) {
                    ForEach(FacePrivacyMode.allCases) { mode in
                        Button(mode.title) {
                            viewModel.setFacePrivacyMode(mode)
                        }
                        .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.recipe.facePrivacyMode == mode))
                    }
                }
            }
        }
    }

    // MARK: - 5. Stil & Efekt Sekmesi (Faz 3)

    private var creativeInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Artistik Stiller
            VStack(alignment: .leading, spacing: 8) {
                Text("Yerel Artistik Stiller")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(ArtisticStyle.allCases) { style in
                        Button(style.title) {
                            viewModel.recipe.artisticStyle = style
                            viewModel.commitSnapshot(label: "Artistik Stil: \(style.title)")
                            viewModel.schedulePreviewRender(debounceMs: 0)
                        }
                        .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.recipe.artisticStyle == style))
                    }
                }

                if viewModel.recipe.artisticStyle != .none {
                    sliderRow(
                        title: "Efekt Yoğunluğu",
                        value: $viewModel.recipe.artisticIntensity,
                        range: 0.1...1.0,
                        formatted: "%\(Int(round(viewModel.recipe.artisticIntensity * 100)))",
                        commitLabel: "Artistik Yoğunluk"
                    )
                }
            }

            Divider().background(Color.white.opacity(0.12))

            // Kırpmadan Oran Uyarlama (Blur-Fill)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Kırpmadan Oran Uyarla (Blur-Fill)")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Toggle("", isOn: $viewModel.recipe.frameFill.enabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .onChange(of: viewModel.recipe.frameFill.enabled) { _, enabled in
                            viewModel.commitSnapshot(label: enabled ? "Blur-Fill Açık" : "Blur-Fill Kapalı")
                            viewModel.schedulePreviewRender(debounceMs: 0)
                        }
                }

                if viewModel.recipe.frameFill.enabled {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach([CropAspectRatio.story916, .portrait45, .square, .portrait34, .landscape43, .cinema169]) { ratio in
                            Button(ratio.title) {
                                viewModel.recipe.frameFill.targetAspect = ratio
                                viewModel.commitSnapshot(label: "Çerçeve Oranı: \(ratio.title)")
                                viewModel.schedulePreviewRender(debounceMs: 0)
                            }
                            .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.recipe.frameFill.targetAspect == ratio))
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(FrameFillStyle.allCases) { fstyle in
                            Button(fstyle.title) {
                                viewModel.recipe.frameFill.style = fstyle
                                viewModel.commitSnapshot(label: "Çerçeve Stili: \(fstyle.title)")
                                viewModel.schedulePreviewRender(debounceMs: 0)
                            }
                            .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.recipe.frameFill.style == fstyle))
                        }
                    }

                    sliderRow(
                        title: "Kenar Boşluğu",
                        value: $viewModel.recipe.frameFill.paddingFraction,
                        range: 0.0...0.20,
                        formatted: "%\(Int(round(viewModel.recipe.frameFill.paddingFraction * 100)))",
                        commitLabel: "Çerçeve Boşluğu"
                    )
                }
            }

            Divider().background(Color.white.opacity(0.12))

            // Metin Filigranı
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Metin Filigranı (Watermark)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Toggle("", isOn: $viewModel.recipe.watermark.enabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .onChange(of: viewModel.recipe.watermark.enabled) { _, enabled in
                            viewModel.commitSnapshot(label: enabled ? "Filigran Açık" : "Filigran Kapalı")
                            viewModel.schedulePreviewRender(debounceMs: 0)
                        }
                }

                if viewModel.recipe.watermark.enabled {
                    TextField("Filigran metni...", text: $viewModel.recipe.watermark.text)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: viewModel.recipe.watermark.text) { _, _ in
                            viewModel.schedulePreviewRender()
                        }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(WatermarkPosition.allCases) { pos in
                            Button(pos.title) {
                                viewModel.recipe.watermark.position = pos
                                viewModel.commitSnapshot(label: "Filigran Konumu: \(pos.title)")
                                viewModel.schedulePreviewRender(debounceMs: 0)
                            }
                            .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.recipe.watermark.position == pos))
                        }
                    }

                    sliderRow(
                        title: "Opaklık",
                        value: $viewModel.recipe.watermark.opacity,
                        range: 0.15...1.0,
                        formatted: "%\(Int(round(viewModel.recipe.watermark.opacity * 100)))",
                        commitLabel: "Filigran Opaklığı"
                    )
                    sliderRow(
                        title: "Yazı Boyutu",
                        value: $viewModel.recipe.watermark.sizeScale,
                        range: 0.025...0.10,
                        formatted: "%\(Int(round(viewModel.recipe.watermark.sizeScale * 1000)))",
                        commitLabel: "Filigran Boyutu"
                    )
                }
            }
        }
    }

    private func faceSliderRow(title: String, value: Binding<Double>, commitLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.84))
                Spacer()
                Text("%\(Int(round(value.wrappedValue * 100)))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(Color(red: 0.35, green: 0.78, blue: 0.99))
            }
            Slider(value: value, in: 0.0...1.0) { editing in
                if !editing {
                    viewModel.commitSnapshot(label: commitLabel)
                }
            }
            .onChange(of: value.wrappedValue) { _, newVal in
                if newVal > 0.001 && !viewModel.hasFaceDetectionRun && !viewModel.isDetectingFaces {
                    viewModel.detectFacesIfNeeded()
                }
                viewModel.schedulePreviewRender()
            }
        }
    }

    // MARK: - 5. Kırp & Döndür Sekmesi

    private var cropInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Döndürme & Çevirme")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)

            HStack(spacing: 8) {
                Button { viewModel.rotateLeft() } label: {
                    Label("Sola 90°", systemImage: "rotate.left")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryGlassButtonStyle())

                Button { viewModel.rotateRight() } label: {
                    Label("Sağa 90°", systemImage: "rotate.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryGlassButtonStyle())
            }

            HStack(spacing: 8) {
                Button { viewModel.flipHorizontal() } label: {
                    Label("Yatay", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.recipe.transform.flipHorizontal))

                Button { viewModel.flipVertical() } label: {
                    Label("Dikey", systemImage: "arrow.up.and.down.righttriangle.up.righttriangle.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ToggleGlassButtonStyle(isActive: viewModel.recipe.transform.flipVertical))
            }

            sliderRow(
                title: "Düzleştirme Açısı",
                value: $viewModel.recipe.transform.straightenAngle,
                range: -45.0...45.0,
                formatted: String(format: "%+.1f°", viewModel.recipe.transform.straightenAngle),
                commitLabel: "Düzleştirme Açısı"
            )

            Divider().background(Color.white.opacity(0.12))

            Text("Hazır En-Boy Oranları")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(CropAspectRatio.allCases) { ratio in
                    let selected = viewModel.recipe.transform.cropAspect == ratio
                    Button {
                        viewModel.setCropAspect(ratio)
                    } label: {
                        VStack(spacing: 2) {
                            Text(ratio.title)
                                .font(.system(size: 12.5, weight: .bold))
                            Text(ratio.subtitle)
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.62))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(selected ? Color(red: 0.25, green: 0.62, blue: 0.96).opacity(0.24) : Color.white.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(selected ? Color(red: 0.30, green: 0.76, blue: 0.98) : Color.white.opacity(0.10), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 5. Geçmiş Sekmesi

    private var historyInspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Düzenleme Geçmişi")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)

            ForEach(Array(viewModel.historyEntries.enumerated().reversed()), id: \.element.id) { idx, entry in
                let isCurrent = idx == viewModel.historyIndex
                Button {
                    viewModel.jumpToHistory(index: idx)
                } label: {
                    HStack {
                        Circle()
                            .fill(isCurrent ? Color(red: 0.30, green: 0.76, blue: 0.98) : Color.white.opacity(0.28))
                            .frame(width: 7, height: 7)
                        Text(entry.label)
                            .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                            .foregroundColor(isCurrent ? .white : .white.opacity(0.75))
                            .lineLimit(1)
                        Spacer()
                        Text("#\(idx + 1)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.45))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isCurrent ? Color.white.opacity(0.12) : Color.white.opacity(0.03))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Yardımcı Görünümler

    private func inspectorSectionHeader(_ title: String, onReset: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)
            Spacer()
            Button("Sıfırla", action: onReset)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.white.opacity(0.65))
                .buttonStyle(.plain)
        }
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        formatted: String,
        commitLabel: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.84))
                Spacer()
                Text(formatted)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(Color(red: 0.35, green: 0.78, blue: 0.99))
            }
            Slider(value: value, in: range) { editing in
                if !editing {
                    viewModel.commitSnapshot(label: commitLabel)
                }
            }
            .onChange(of: value.wrappedValue) { _, _ in
                viewModel.schedulePreviewRender()
            }
        }
    }

    private func backgroundOptionCard(
        title: String,
        selected: Bool,
        preview: AnyView,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                preview
                    .frame(width: 24, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.white.opacity(0.24), lineWidth: 0.8)
                    )
                Text(title)
                    .font(.system(size: 11.5, weight: selected ? .bold : .medium))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Color(red: 0.25, green: 0.62, blue: 0.96).opacity(0.22) : Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(selected ? Color(red: 0.30, green: 0.76, blue: 0.98) : Color.white.opacity(0.10), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func backgroundSwatch(for style: BackgroundStyle) -> AnyView {
        switch style {
        case .original:
            return AnyView(Color.gray.opacity(0.4))
        case .transparent:
            return AnyView(CheckerboardBackdrop())
        case .solid(let hex):
            let rgb = BackgroundStyle.rgbComponents(fromHex: hex)
            return AnyView(Color(red: rgb.r, green: rgb.g, blue: rgb.b))
        case .gradient(let topHex, let bottomHex):
            let top = BackgroundStyle.rgbComponents(fromHex: topHex)
            let bot = BackgroundStyle.rgbComponents(fromHex: bottomHex)
            return AnyView(
                LinearGradient(
                    colors: [Color(red: top.r, green: top.g, blue: top.b), Color(red: bot.r, green: bot.g, blue: bot.b)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    private func bannerRow(text: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundColor(isError ? .orange : Color(red: 0.22, green: 0.84, blue: 0.56))
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.92))
            Spacer()
            if isError {
                Button {
                    viewModel.errorBanner = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isError ? Color.orange.opacity(0.16) : Color(red: 0.16, green: 0.72, blue: 0.48).opacity(0.16))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isError ? Color.orange.opacity(0.45) : Color(red: 0.22, green: 0.84, blue: 0.56).opacity(0.45), lineWidth: 0.8)
        )
    }

    private func glassPanelBackground(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.white.opacity(0.055))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.11), lineWidth: 1)
            )
    }

    private func hexString(from color: Color) -> String? {
        guard let nsColor = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let r = Int(round(nsColor.redComponent * 255))
        let g = Int(round(nsColor.greenComponent * 255))
        let b = Int(round(nsColor.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

// MARK: - Paylaşılan Düğme Stilleri

struct PrimaryGlowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6.5)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.36, green: 0.44, blue: 0.96).opacity(configuration.isPressed ? 0.8 : 1.0),
                        Color(red: 0.18, green: 0.70, blue: 0.96).opacity(configuration.isPressed ? 0.8 : 1.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: Color(red: 0.25, green: 0.62, blue: 0.96).opacity(0.32), radius: 6, y: 2)
    }
}

struct SecondaryGlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(.white.opacity(0.92))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
            )
    }
}

struct IconGlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundColor(.white.opacity(0.92))
            .frame(width: 30, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.18 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
            )
    }
}

struct ToggleGlassButtonStyle: ButtonStyle {
    let isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isActive ? Color(red: 0.25, green: 0.62, blue: 0.96).opacity(0.32) : Color.white.opacity(0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isActive ? Color(red: 0.30, green: 0.76, blue: 0.98) : Color.white.opacity(0.14), lineWidth: 1)
            )
    }
}
