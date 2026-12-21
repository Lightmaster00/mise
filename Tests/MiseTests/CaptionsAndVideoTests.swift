import AVFoundation
import CoreGraphics
import XCTest
@testable import Mise

final class CaptionsAndVideoTests: XCTestCase {
    func testOldFilesStillOpenAndCaptionsRoundTrip() throws {
        let old = #"{"version":1,"width":800,"height":600,"background":{"transparent":{}},"items":[],"assets":{}}"#
        XCTAssertNil(try Project.decode(Data(old.utf8)).captions)

        var p = Project()
        var c = Caption(text: "Bonjour", y: 0.2)
        c.color = RGBA(hex: "#FF3366")!
        c.weight = .heavy
        c.style = .rounded
        p.captions = [c]
        XCTAssertEqual(try Project.decode(p.encoded()).captions, [c])
    }

    func testCaptionsAreCleaned() throws {
        var c = Caption(text: String(repeating: "x", count: 500))
        c.size = 9; c.x = .nan; c.width = -1
        c.sanitize()
        XCTAssertEqual(c.text.count, Caption.maxLength)
        XCTAssertEqual(c.size, 0.3)
        XCTAssertEqual(c.x, 0.5)
        XCTAssertEqual(c.width, 0.1)

        var p = Project()
        p.captions = (0..<30).map { Caption(text: "\($0)") }
        p.sanitize()
        XCTAssertEqual(p.captions?.count, Caption.maxCount)
        p.captions = []
        p.sanitize()
        XCTAssertNil(p.captions)
    }

    /// The text is drawn where it was put: dark pixels in the middle band, none at the top.
    func testCaptionIsDrawnWhereItBelongs() throws {
        var p = Project()
        p.width = 600; p.height = 400
        p.background = .solid(.white)
        var c = Caption(text: "MISE", y: 0.5)
        c.size = 0.2
        c.color = .black
        p.captions = [c]
        let image = try XCTUnwrap(Renderer.shared.render(p, scale: 1))
        func darkPixels(rows: Range<Int>) -> Int {
            let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let data = ctx.data!.assumingMemoryBound(to: UInt8.self)
            var n = 0
            for y in rows { for x in 0..<image.width where data[(y * image.width + x) * 4] < 80 { n += 1 } }
            return n
        }
        XCTAssertGreaterThan(darkPixels(rows: 170..<230), 500)
        XCTAssertEqual(darkPixels(rows: 0..<60), 0)
    }

    func testTurntableLoopsAndStaysInRange() {
        XCTAssertEqual(Turntable.yaw(base: 10, at: 0), 10, accuracy: 1e-9)
        XCTAssertEqual(Turntable.yaw(base: 10, at: 0.25), 10 + Turntable.amplitude, accuracy: 1e-9)
        XCTAssertEqual(Turntable.yaw(base: 10, at: 1), Turntable.yaw(base: 10, at: 0), accuracy: 1e-9)
        XCTAssertEqual(Turntable.yaw(base: 55, at: 0.25), 60)

        var p = Project()
        p.items = [Item(.phone, yaw: 5), Item(.screenOnly)]
        p.items[1].sanitize()
        let turned = Turntable.frame(p, at: 0.75)
        XCTAssertEqual(turned.items[0].yaw, 5 - Turntable.amplitude, accuracy: 1e-9)
        XCTAssertEqual(turned.items[1], p.items[1])
    }

    func testVideoSizeIsEvenAndFits() {
        let big = Turntable.videoSize(width: 1290, height: 2796)
        XCTAssertLessThanOrEqual(max(big.width, big.height), Turntable.maxSide)
        XCTAssertEqual(big.width % 2, 0); XCTAssertEqual(big.height % 2, 0)
        let small = Turntable.videoSize(width: 801, height: 601)
        XCTAssertEqual(small.width, 800); XCTAssertEqual(small.height, 600)
    }

    func testWritesAFourSecondMP4() async throws {
        var p = Project()
        p.width = 320; p.height = 240
        p.items = [Item(.phone, size: 0.8)]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mise-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        final class Last: @unchecked Sendable { var value = 0.0 }
        let last = Last()
        try Turntable.write(p, to: url) { last.value = $0 }
        XCTAssertEqual(last.value, 1, accuracy: 1e-9)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, Turntable.seconds, accuracy: 0.1)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 320, height: 240))
    }
}
