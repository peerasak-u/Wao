import AVKit
import SwiftUI

/// The inline checklist and the silent PiP movie share their labels and layout.
@MainActor
final class GuidePlayer: NSObject, ObservableObject, @preconcurrency AVPictureInPictureControllerDelegate {
    @Published private(set) var ready = false
    var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }
    let player = AVQueuePlayer()
    private var loop: AVPlayerLooper?
    private var controller: AVPictureInPictureController?
    private var movie: URL?
    private var ownsAudio = false
    weak var layer: AVPlayerLayer?
    private var displayObservation: NSKeyValueObservation?
    private var pending: NSKeyValueObservation?
    private var didStart: (() -> Void)?

    enum Startup: Equatable {
        case preparing, idle, waitingForPiP, starting, failed(String)
    }
    @Published private(set) var startup: Startup = .preparing

    func prepare(_ language: GuideLanguage) async {
        clear()
        startup = .preparing
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        do {
            try await Self.writeGuide(language, to: url)
            try Task.checkCancellation()
            movie = url
            loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            player.play()
            guard let layer else { throw CocoaError(.featureUnsupported) }
            displayObservation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                Task { @MainActor in
                    guard let self, self.movie == url, layer.isReadyForDisplay else { return }
                    self.displayObservation = nil
                    self.ready = true
                    self.startup = .idle
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: url)
            if !Task.isCancelled { fail("เตรียมวิดีโอไม่ได้", error) }
        }
    }

    func start(didStart: @escaping () -> Void) {
        guard ready, controller == nil, let layer else { return }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, mode: .moviePlayback)
            try audio.setActive(true)
            ownsAudio = true
        } catch {
            fail("เปิดระบบเสียงสำหรับวิดีโอไม่ได้", error)
            return
        }
        guard let controller = AVPictureInPictureController(playerLayer: layer) else {
            fail("iOS ยังเปิดหน้าต่างลอยไม่ได้")
            return
        }
        self.controller = controller
        controller.delegate = self
        controller.requiresLinearPlayback = true
        self.didStart = didStart
        startup = .waitingForPiP
        player.play()
        pending = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
            Task { @MainActor in
                guard let self, self.controller === controller, self.startup == .waitingForPiP,
                      controller.isPictureInPicturePossible else { return }
                self.pending = nil
                self.startup = .starting
                controller.startPictureInPicture()
            }
        }
    }

    private func fail(_ message: String, _ error: Error? = nil) {
        stop()
        let detail = error.map { " (\(($0 as NSError).domain) \(($0 as NSError).code))" } ?? ""
        startup = .failed(message + detail)
    }

    func stop() {
        pending = nil
        didStart = nil
        controller?.delegate = nil
        controller?.stopPictureInPicture()
        controller = nil
        startup = .idle
        player.pause()
        if ownsAudio {
            ownsAudio = false
            let audio = AVAudioSession.sharedInstance()
            if audio.category == .playback && audio.mode == .moviePlayback {
                try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    func clear() {
        stop()
        displayObservation = nil
        ready = false
        loop?.disableLooping()
        loop = nil
        player.removeAllItems()
        if let movie { try? FileManager.default.removeItem(at: movie) }
        movie = nil
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        guard controller === self.controller, let didStart else { controller.stopPictureInPicture(); return }
        pending = nil
        self.didStart = nil
        startup = .idle
        didStart()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        if controller === self.controller { fail("iOS เปิดหน้าต่างลอยไม่ได้", error) }
    }

    static func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    private static func writeGuide(_ language: GuideLanguage, to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 720, AVVideoHeightKey: 560
        ])
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 720, kCVPixelBufferHeightKey as String: 560
        ])
        writer.add(input)
        guard writer.startWriting() else { throw CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        defer { if writer.status == .writing { writer.cancelWriting() } }
        for index in 0..<4 {
            try Task.checkCancellation()
            let renderer = ImageRenderer(content: KeyboardGuide(language: language, highlight: index + 1)
                .frame(width: 360, height: 280).foregroundStyle(.white).background(Color(white: 0.1))
                .environment(\.colorScheme, .dark))
            renderer.scale = 2
            var buffer: CVPixelBuffer?
            guard let image = renderer.cgImage, let pool = adapter.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let buffer else { throw CocoaError(.fileWriteUnknown) }
            guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw CocoaError(.fileWriteUnknown) }
            let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: 720, height: 560,
                                    bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: 720, height: 560))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            while !input.isReadyForMoreMediaData && writer.status == .writing {
                try await Task.sleep(for: .milliseconds(20))
            }
            guard context != nil, adapter.append(buffer, withPresentationTime: CMTime(value: Int64(index * 3), timescale: 1))
            else { throw CocoaError(.fileWriteUnknown) }
        }
        writer.endSession(atSourceTime: CMTime(value: 12, timescale: 1))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw CocoaError(.fileWriteUnknown) }
    }
}

struct GuideVideo: UIViewRepresentable {
    let guide: GuidePlayer

    final class VideoView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> VideoView {
        let view = VideoView()
        if let layer = view.layer as? AVPlayerLayer {
            layer.player = guide.player
            guide.layer = layer
        }
        return view
    }

    func updateUIView(_ uiView: VideoView, context: Context) {}
}
