import AppKit
import AVFoundation
import CoreVideo

/// A short video of the mockup where the devices turn slowly left and right and come back:
/// it loops without a jump, for a post or a store page.
enum Turntable {
    static let seconds: Double = 4
    static let fps = 30
    /// How far the devices turn each way, in degrees.
    static let amplitude: Double = 22
    /// Longest side of the video: H.264 players everywhere read 1920.
    static let maxSide = 1920

    /// The devices' turn at `t` (0…1 of the loop), around the angle they have in the mockup.
    static func yaw(base: Double, at t: Double) -> Double {
        min(60, max(-60, base + amplitude * sin(2 * .pi * t)))
    }

    /// The mockup at `t`: every device turned (a design mapped onto a photo stays where it is).
    static func frame(_ project: Project, at t: Double) -> Project {
        var p = project
        for i in p.items.indices where p.items[i].kind != .screenOnly {
            p.items[i].yaw = yaw(base: project.items[i].yaw, at: t)
        }
        return p
    }

    /// The video's size: the canvas, scaled down to fit `maxSide`, with even sides (H.264 needs them).
    static func videoSize(width: Int, height: Int, maxSide: Int = maxSide) -> (width: Int, height: Int, scale: CGFloat) {
        let scale = min(1, CGFloat(maxSide) / CGFloat(max(width, height)))
        func even(_ v: CGFloat) -> Int { max(2, Int((v / 2).rounded(.down)) * 2) }
        let w = even(CGFloat(width) * scale), h = even(CGFloat(height) * scale)
        return (w, h, CGFloat(w) / CGFloat(width))
    }

    /// Writes the video to `url` (MP4, H.264), calling `progress` with 0…1. Runs off the main thread.
    static func write(_ project: Project, to url: URL, progress: @escaping (Double) -> Void = { _ in }) throws {
        let size = videoSize(width: project.width, height: project.height)
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: size.width,
            AVVideoHeightKey: size.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: size.width * size.height * 6],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size.width,
            kCVPixelBufferHeightKey as String: size.height,
        ])
        guard writer.canAdd(input) else { throw CocoaError(.fileWriteUnknown) }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        let count = Int(seconds * Double(fps))
        for index in 0..<count {
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
            let t = Double(index) / Double(count)
            guard let image = Renderer.shared.render(frame(project, at: t), scale: size.scale),
                  let buffer = pixelBuffer(image, width: size.width, height: size.height, pool: adaptor.pixelBufferPool) else {
                writer.cancelWriting()
                throw CocoaError(.fileWriteUnknown)
            }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps)))
            progress(Double(index + 1) / Double(count))
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    private static func pixelBuffer(_ image: CGImage, width: Int, height: Int, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
        if buffer == nil {
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
        }
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        // A video has no transparency: white behind.
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    /// Asks where to save, then writes the video in the background with a progress window.
    @MainActor
    static func export(_ project: Project) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        let base = ProjectStore.shared.fileURL?.deletingPathExtension().lastPathComponent ?? S.mockup
        panel.nameFieldStringValue = "\(base).mp4"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 320, height: 70), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = S.videoExporting
        window.isReleasedWhenClosed = false
        let indicator = NSProgressIndicator(frame: CGRect(x: 20, y: 25, width: 280, height: 20))
        indicator.isIndeterminate = false
        indicator.minValue = 0
        indicator.maxValue = 1
        window.contentView?.addSubview(indicator)
        window.center()
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try write(project, to: url) { p in DispatchQueue.main.async { indicator.doubleValue = p } } }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    window.orderOut(nil)
                    if case .failure(let error) = result { showError(S.exportFailed, error) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            }
        }
    }
}
