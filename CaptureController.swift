import AppKit
import CoreVideo
@preconcurrency import ScreenCaptureKit

enum CaptureFailure {
    case permissionDenied
    case other(String)
}

@MainActor
final class CaptureController: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private var preview: PreviewWindow?
    private var startTask: Task<Void, Never>?
    private let outputQueue = DispatchQueue(label: "com.yeldo.screenregionshare.frames", qos: .userInteractive)
    var isRunning: Bool { preview != nil }
    var isPreviewShown: Bool { preview?.isShown ?? false }

    /// O app não aparece no ⌘Tab, então o menu é o caminho para reencontrar a janela coberta.
    func bringPreviewToFront() { preview?.reveal() }

    func togglePreview() {
        guard let preview else { return }
        if preview.isShown { preview.orderOut(nil) } else { preview.reveal() }
    }

    func start(rect: CGRect, screen: NSScreen, onError: @escaping (CaptureFailure) -> Void) {
        stop()
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            onError(.permissionDenied)
            return
        }
        let screenFrame = screen.frame
        let sourceRect = CGRect(x: rect.minX - screenFrame.minX, y: screenFrame.maxY - rect.maxY, width: rect.width, height: rect.height)
        let previewWindow = PreviewWindow(regionSize: rect.size)
        preview = previewWindow
        previewWindow.orderFrontRegardless()

        startTask = Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                // stop() ou uma nova seleção podem ter acontecido durante a espera.
                try Task.checkCancellation()
                guard let displayNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                      let display = content.displays.first(where: { $0.displayID == displayNumber.uint32Value }) else {
                    throw CaptureError.displayUnavailable
                }
                let ownApplication = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
                let filter = SCContentFilter(display: display, excludingApplications: ownApplication, exceptingWindows: [])
                let config = SCStreamConfiguration()
                config.sourceRect = sourceRect
                let scale = min(screen.backingScaleFactor, 1920 / rect.width, 1200 / rect.height)
                config.width = max(1, Int(rect.width * scale))
                config.height = max(1, Int(rect.height * scale))
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                config.queueDepth = 5
                config.showsCursor = true
                let newStream = SCStream(filter: filter, configuration: config, delegate: self)
                try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: outputQueue)
                stream = newStream
                try await newStream.startCapture()
                if Task.isCancelled { try? await newStream.stopCapture() }
            } catch {
                guard !Task.isCancelled else { return }
                stop()
                onError(Self.failure(for: error))
            }
        }
    }

    func stop() {
        startTask?.cancel()
        startTask = nil
        let current = stream
        stream = nil
        preview?.close()
        preview = nil
        if let current { Task { try? await current.stopCapture() } }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() else { return }
        let frame = surface as IOSurface
        DispatchQueue.main.async { [weak self] in
            // Ignora quadros atrasados de uma captura anterior.
            guard let self, self.stream === stream else { return }
            self.preview?.show(frame)
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, self.stream === stream else { return }
            self.stop()
        }
    }

    private static func failure(for error: Error) -> CaptureFailure {
        let nsError = error as NSError
        if nsError.domain == SCStreamErrorDomain && nsError.code == SCStreamError.Code.userDeclined.rawValue {
            return .permissionDenied
        }
        return .other(error.localizedDescription)
    }

    private enum CaptureError: LocalizedError {
        case displayUnavailable
        var errorDescription: String? { "Não foi possível localizar a tela selecionada." }
    }
}
