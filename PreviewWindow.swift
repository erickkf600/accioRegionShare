import AppKit
import IOSurface

final class PreviewWindow: NSWindow {
    private let imageView = PreviewImageView()

    init(regionSize: CGSize) {
        let width = max(regionSize.width, 1)
        let height = max(regionSize.height, 1)
        let scale = min(min(1000 / width, 700 / height), max(320 / width, 180 / height))
        let initial = CGSize(width: width * scale, height: height * scale)
        super.init(contentRect: CGRect(origin: CGPoint(x: 120, y: 120), size: initial), styleMask: [.borderless, .miniaturizable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        title = "Região compartilhada"
        isOpaque = true
        backgroundColor = .black
        level = .normal
        isMovableByWindowBackground = true
        // Janela comum: fica atrás das outras, em um só Space e nunca sobre apps em tela cheia.
        collectionBehavior = [.managed, .fullScreenNone]
        contentView = imageView
        imageView.addControls(minimize: { [weak self] in self?.miniaturize(nil) },
                              hide: { [weak self] in self?.orderOut(nil) })
        aspectRatio = NSSize(width: max(regionSize.width, 1), height: max(regionSize.height, 1))
    }

    var isShown: Bool { isVisible && !isMiniaturized }

    /// Traz de volta a janela minimizada ou oculta.
    func reveal() {
        if isMiniaturized { deminiaturize(nil) }
        orderFrontRegardless()
    }

    func show(_ surface: IOSurface) {
        imageView.layer?.contents = surface
    }
}

/// Entrega o IOSurface direto ao Core Animation, sem converter cada quadro em CGImage.
private final class PreviewImageView: NSView {
    private let controls = NSStackView()
    private var onMinimize: (() -> Void)?
    private var onHide: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) não é usado") }

    /// Botões no canto superior esquerdo, visíveis só com o mouse sobre a janela.
    func addControls(minimize: @escaping () -> Void, hide: @escaping () -> Void) {
        onMinimize = minimize
        onHide = hide
        controls.addArrangedSubview(makeButton("minus", "Minimizar", #selector(minimizeClicked)))
        controls.addArrangedSubview(makeButton("eye.slash", "Ocultar (reabra pelo menu da barra)", #selector(hideClicked)))
        controls.spacing = 6
        controls.isHidden = true
        controls.translatesAutoresizingMaskIntoConstraints = false
        addSubview(controls)
        NSLayoutConstraint.activate([
            controls.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            controls.topAnchor.constraint(equalTo: topAnchor, constant: 8)
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { controls.isHidden = false }
    override func mouseExited(with event: NSEvent) { controls.isHidden = true }

    private func makeButton(_ symbol: String, _ label: String, _ action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.isBordered = false
        button.contentTintColor = .white
        button.toolTip = label
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        button.layer?.cornerRadius = 6
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return button
    }

    @objc private func minimizeClicked() {
        controls.isHidden = true
        onMinimize?()
    }

    @objc private func hideClicked() {
        controls.isHidden = true
        onHide?()
    }
}
