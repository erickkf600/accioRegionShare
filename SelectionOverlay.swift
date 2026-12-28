import AppKit

private final class OverlayNSWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

final class SelectionWindow {
    let window: NSWindow
    var onFinish: ((CGRect?, NSScreen?) -> Void)?
    private let selectionView: SelectionView

    init(screen: NSScreen) {
        selectionView = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
        window = OverlayNSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        // O ARC já é dono da janela; sem isto, close() a libera uma segunda vez (EXC_BAD_ACCESS).
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.acceptsMouseMovedEvents = true
        window.contentView = selectionView
        selectionView.autoresizingMask = [.width, .height]
        selectionView.onFinish = { [weak self] rect in
            self?.onFinish?(rect, rect == nil ? nil : screen)
        }
    }

    func makeKeyAndOrderFront() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(selectionView)
    }
    func close() { window.close() }
}

private final class SelectionView: NSView {
    var onFinish: ((CGRect?) -> Void)?
    private var selection: CGRect = .zero
    private var anchor: CGPoint = .zero
    private var dragMode: DragMode = .new
    private let handleSize: CGFloat = 18

    private enum DragMode { case new, move, resize }
    private var resizeOrigin: CGRect = .zero
    private var resizeAnchorCorner: CGPoint = .zero

    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: CGRect) {
        NSColor.black.withAlphaComponent(0.38).setFill()
        bounds.fill()
        if selection.width > 0 && selection.height > 0 {
            NSColor.clear.setFill()
            selection.fill(using: .copy)
            NSColor.systemBlue.withAlphaComponent(0.20).setFill()
            selection.fill()
            NSColor.white.setStroke()
            let border = NSBezierPath(rect: selection)
            border.lineWidth = 2
            border.stroke()
            for point in [selection.minXminY, selection.maxXminY, selection.minXmaxY, selection.maxXmaxY] {
                let handle = CGRect(x: point.x - handleSize / 2, y: point.y - handleSize / 2, width: handleSize, height: handleSize)
                NSColor.white.setFill()
                NSBezierPath(roundedRect: handle, xRadius: 3, yRadius: 3).fill()
            }
            let size = "\(Int(selection.width)) × \(Int(selection.height))" as NSString
            size.draw(at: CGPoint(x: selection.minX + 8, y: selection.minY + 8), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white])
        }
        let hint = "Arraste para selecionar • Arraste dentro para mover • Enter confirmar • Esc cancelar" as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white]
        let size = hint.size(withAttributes: attributes)
        let pill = CGRect(x: (bounds.width - size.width - 32) / 2, y: bounds.height - 58, width: size.width + 32, height: 36)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 10, yRadius: 10).fill()
        hint.draw(at: CGPoint(x: pill.minX + 16, y: pill.minY + 10), withAttributes: attributes)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        anchor = point
        if selection.width > 0, let corner = resizeCorner(at: point) {
            dragMode = .resize
            resizeOrigin = selection
            resizeAnchorCorner = corner
        } else if selection.contains(point) {
            dragMode = .move
        } else {
            dragMode = .new
            selection = CGRect(origin: point, size: .zero)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch dragMode {
        case .new: selection = CGRect(x: min(anchor.x, point.x), y: min(anchor.y, point.y), width: abs(point.x - anchor.x), height: abs(point.y - anchor.y)).intersection(bounds)
        case .move:
            let dx = point.x - anchor.x, dy = point.y - anchor.y
            selection.origin.x = min(max(0, selection.minX + dx), bounds.maxX - selection.width)
            selection.origin.y = min(max(0, selection.minY + dy), bounds.maxY - selection.height)
            anchor = point
        case .resize:
            let opposite = CGPoint(x: resizeAnchorCorner.x == resizeOrigin.minX ? resizeOrigin.maxX : resizeOrigin.minX,
                                   y: resizeAnchorCorner.y == resizeOrigin.minY ? resizeOrigin.maxY : resizeOrigin.minY)
            selection = CGRect(x: min(opposite.x, point.x), y: min(opposite.y, point.y),
                               width: max(20, abs(point.x - opposite.x)), height: max(20, abs(point.y - opposite.y)))
        }
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53:
            finishAfterKeyEvent(nil)
        case 36, 76:
            if selection.width >= 20 && selection.height >= 20 {
                let screenRect = CGRect(x: window!.frame.minX + selection.minX, y: window!.frame.minY + selection.minY, width: selection.width, height: selection.height)
                finishAfterKeyEvent(screenRect)
            }
        default: super.keyDown(with: event)
        }
    }

    private func finishAfterKeyEvent(_ rect: CGRect?) {
        let completion = onFinish
        DispatchQueue.main.async {
            completion?(rect)
        }
    }

    private func resizeCorner(at point: CGPoint) -> CGPoint? {
        [selection.minXminY, selection.maxXminY, selection.minXmaxY, selection.maxXmaxY]
            .first { hypot($0.x - point.x, $0.y - point.y) <= handleSize * 1.4 }
    }
}

private extension CGRect {
    var minXminY: CGPoint { CGPoint(x: minX, y: minY) }
    var maxXminY: CGPoint { CGPoint(x: maxX, y: minY) }
    var minXmaxY: CGPoint { CGPoint(x: minX, y: maxY) }
    var maxXmaxY: CGPoint { CGPoint(x: maxX, y: maxY) }
}
