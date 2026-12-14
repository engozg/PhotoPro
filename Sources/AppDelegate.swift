import AppKit
import SwiftUI

/// PhotoPro ana pencere yaşam döngüsü, macOS menü çubuğu kısayolları ve Finder dosya açma delegesi.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let viewModel = PhotoStudioViewModel()
    private var mainWindow: NSWindow?
    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        setupMainMenu()
        openMainWindow()

        if let first = pendingURLs.first {
            viewModel.loadFromURL(first)
            pendingURLs.removeAll()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if mainWindow == nil {
            pendingURLs.append(url)
            return
        }
        openMainWindow()
        viewModel.loadFromURL(url)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openMainWindow()
        return true
    }

    private func openMainWindow() {
        if let window = mainWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = StudioView(viewModel: viewModel)
        let hostingController = NSHostingController(rootView: rootView)

        let window = NSWindow(contentViewController: hostingController)
        window.title = "PhotoPro"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.11, alpha: 1.0)
        window.appearance = NSAppearance(named: .darkAqua)
        window.setContentSize(NSSize(width: 1240, height: 800))
        window.minSize = NSSize(width: 980, height: 640)
        window.center()
        window.delegate = self

        self.mainWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // 1. PhotoPro Uygulama Menüsü
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "PhotoPro Hakkında", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "PhotoPro'dan Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 2. Dosya Menüsü
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "Dosya")
        fileMenu.addItem(makeMenuItem("Fotoğraf Aç...", action: #selector(handleOpenFile), key: "o"))
        fileMenu.addItem(makeMenuItem("Panodan Yapıştır", action: #selector(handlePaste), key: "v"))
        fileMenu.addItem(makeMenuItem("Örnek Fotoğrafı Yükle", action: #selector(handleLoadSample), key: ""))
        fileMenu.addItem(.separator())
        let exportItem = makeMenuItem("Dışa Aktar...", action: #selector(handleExport), key: "e")
        exportItem.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(exportItem)

        let batchItem = makeMenuItem("Toplu İşlem Kuyruğu...", action: #selector(handleOpenBatch), key: "b")
        batchItem.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(batchItem)
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 3. Düzenle Menüsü
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Düzenle")
        editMenu.addItem(makeMenuItem("Geri Al", action: #selector(handleUndo), key: "z"))
        let redoItem = makeMenuItem("Yinele", action: #selector(handleRedo), key: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(makeMenuItem("Arka Planı Kaldır (Apple Vision)", action: #selector(handleRemoveBackground), key: "b"))
        editMenu.addItem(makeMenuItem("Tüm Düzenlemeleri Sıfırla", action: #selector(handleResetAll), key: ""))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 4. Görünüm Menüsü
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "Görünüm")
        viewMenu.addItem(makeMenuItem("Öncesi / Sonrası Karşılaştır", action: #selector(handleToggleCompare), key: "\\"))
        viewMenu.addItem(.separator())
        viewMenu.addItem(makeMenuItem("Yakınlaştır", action: #selector(handleZoomIn), key: "+"))
        viewMenu.addItem(makeMenuItem("Uzaklaştır", action: #selector(handleZoomOut), key: "-"))
        viewMenu.addItem(makeMenuItem("Ekrana Sığdır", action: #selector(handleResetZoom), key: "0"))
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func makeMenuItem(_ title: String, action: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func handleOpenFile() {
        viewModel.openFilePanel()
    }

    @objc private func handlePaste() {
        viewModel.pasteFromClipboard()
    }

    @objc private func handleLoadSample() {
        viewModel.loadSamplePhoto()
    }

    @objc private func handleExport() {
        if viewModel.hasImage {
            viewModel.isExportSheetPresented = true
        }
    }

    @objc private func handleOpenBatch() {
        viewModel.isBatchSheetPresented = true
    }

    @objc private func handleUndo() {
        viewModel.undo()
    }

    @objc private func handleRedo() {
        viewModel.redo()
    }

    @objc private func handleRemoveBackground() {
        if viewModel.hasImage {
            viewModel.activeToolTab = .background
            viewModel.runBackgroundRemoval()
        }
    }

    @objc private func handleResetAll() {
        viewModel.resetAll()
    }

    @objc private func handleToggleCompare() {
        if viewModel.hasImage {
            viewModel.isComparing.toggle()
        }
    }

    @objc private func handleZoomIn() {
        if viewModel.hasImage { viewModel.zoomIn() }
    }

    @objc private func handleZoomOut() {
        if viewModel.hasImage { viewModel.zoomOut() }
    }

    @objc private func handleResetZoom() {
        if viewModel.hasImage { viewModel.resetZoom() }
    }
}
