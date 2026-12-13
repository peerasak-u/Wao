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
    private var pending: Task<Void, Never>?
    @Published private(set) var starting = false
    @Published var unavailable = false

    func attach(_ layer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        controller = AVPictureInPictureController(playerLayer: layer)
        controller?.delegate = self
        controller?.requiresLinearPlayback = true
    }

    func prepare(_ language: GuideLanguage) async {
        clear()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        do {
            try await Self.writeGuide(language, to: url)
            try Task.checkCancellation()
            movie = url
            loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            ready = true
            player.isMuted = true
            player.play()
        } catch {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func start() {
        guard !starting else { return }
        guard let controller, loop != nil else { unavailable = true; return }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, mode: .moviePlayback, options: .mixWithOthers)
            try audio.setActive(true)
            ownsAudio = true
        } catch { unavailable = true; return }
        starting = true
        player.play()
        pending = Task {
            for _ in 0..<15 {
                if Task.isCancelled { return }
                if controller.isPictureInPicturePossible {
                    controller.startPictureInPicture()
                    try? await Task.sleep(for: .seconds(3))
                    break
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            if !Task.isCancelled { failed() }
        }
    }

    private func failed() {
        guard starting else { return }
        stop()
        unavailable = true
    }

    private func stop() {
        pending?.cancel()
        pending = nil
        starting = false
        controller?.stopPictureInPicture()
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
        ready = false
        loop?.disableLooping()
        loop = nil
        player.removeAllItems()
        if let movie { try? FileManager.default.removeItem(at: movie) }
        movie = nil
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        guard controller === self.controller, starting else { controller.stopPictureInPicture(); return }
        pending?.cancel()
        pending = nil
        starting = false
        Self.openSettings()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        if controller === self.controller { failed() }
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
            guide.attach(layer)
        }
        return view
    }

    func updateUIView(_ uiView: VideoView, context: Context) {}
}
