import AppKit
import ScreenCaptureKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let capture = CaptureController()
    private var overlays: [SelectionWindow] = []
    private weak var stopItem: NSMenuItem?
    private weak var previewItem: NSMenuItem?
    private weak var frontItem: NSMenuItem?
    private weak var stopSeparator: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Screen Region Share")
        statusItem.menu = makeMenu()
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Selecionar região", action: #selector(selectRegion), keyEquivalent: "")
        let toggle = NSMenuItem(title: "Ocultar janela", action: #selector(togglePreview), keyEquivalent: "h")
        toggle.isHidden = !capture.isRunning
        menu.addItem(toggle)
        previewItem = toggle
        let front = NSMenuItem(title: "Trazer janela para frente", action: #selector(bringPreviewToFront), keyEquivalent: "")
        front.isHidden = !capture.isRunning
        menu.addItem(front)
        frontItem = front
        let stop = NSMenuItem(title: "Parar compartilhamento", action: #selector(stopSharing), keyEquivalent: "")
        stop.isEnabled = capture.isRunning
        stop.isHidden = !capture.isRunning
        menu.addItem(stop)
        stopItem = stop
        let separator = NSMenuItem.separator()
        separator.isHidden = !capture.isRunning
        stopSeparator = separator
        menu.addItem(separator)
        menu.addItem(withTitle: "Sair", action: #selector(quit), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        menu.delegate = self
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        previewItem?.isHidden = !capture.isRunning
        frontItem?.isHidden = !capture.isPreviewShown
        previewItem?.title = capture.isPreviewShown ? "Ocultar janela" : "Mostrar janela"
        stopItem?.isEnabled = capture.isRunning
        stopItem?.isHidden = !capture.isRunning
        stopSeparator?.isHidden = !capture.isRunning
    }

    @objc private func selectRegion() {
        overlays.forEach { $0.close() }
        overlays = NSScreen.screens.map { screen in
            let window = SelectionWindow(screen: screen)
            window.onFinish = { [weak self] rect, selectedScreen in
                self?.overlays.forEach { $0.close() }
                self?.overlays.removeAll()
                guard let rect, let selectedScreen else { return }
                self?.capture.start(rect: rect, screen: selectedScreen) { [weak self] failure in
                    self?.show(failure)
                }
            }
            return window
        }
        NSApp.activate(ignoringOtherApps: true)
        overlays.forEach { $0.makeKeyAndOrderFront() }
    }

    @objc private func togglePreview() {
        capture.togglePreview()
    }

    @objc private func bringPreviewToFront() {
        capture.bringPreviewToFront()
    }

    @objc private func stopSharing() {
        capture.stop()
    }

    @objc private func quit() {
        capture.stop()
        NSApp.terminate(nil)
    }

    private func show(_ failure: CaptureFailure) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        switch failure {
        case .other(let message):
            alert.messageText = "Não foi possível capturar a tela"
            alert.informativeText = message
            alert.addButton(withTitle: "OK")
            alert.runModal()
        case .permissionDenied:
            alert.messageText = "Permissão de Gravação da Tela necessária"
            alert.informativeText = "Ative o Screen Region Share em Ajustes do Sistema > Privacidade e Segurança > Gravação da Tela e depois reabra o app. Se ele já aparece ativado, remova-o da lista (botão −) e permita novamente."
            alert.addButton(withTitle: "Abrir Ajustes")
            alert.addButton(withTitle: "Reabrir app")
            alert.addButton(withTitle: "Cancelar")
            switch alert.runModal() {
            case .alertFirstButtonReturn: openScreenCaptureSettings()
            case .alertSecondButtonReturn: relaunch()
            default: break
            }
        }
    }

    private func openScreenCaptureSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }

    private func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            guard error == nil else { return }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
