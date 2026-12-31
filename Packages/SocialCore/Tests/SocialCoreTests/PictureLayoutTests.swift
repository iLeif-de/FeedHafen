import CoreGraphics
@testable import SocialCore
import Testing

struct PictureLayoutTests {
    @Test(arguments: [[1.5], [0.6], [1.5, 0.7], [1, 1, 1], [0.5, 2, 1.3, 0.8], [3, 3, 0.5, 0.5, 1]])
    func keepsShapesAndStaysInside(ratios: [Double]) {
        let layout = PictureLayout(ratios, width: 500)
        #expect(layout.frames.count == ratios.count)
        for (frame, ratio) in zip(layout.frames, ratios) {
            #expect(abs(frame.width / frame.height - ratio) < 0.001, "not cropped or stretched")
            #expect(frame.minX >= 0 && frame.maxX <= 500.001)
            #expect(frame.height <= 460.001)
        }
        for (index, frame) in layout.frames.enumerated() {
            #expect(!layout.frames.dropFirst(index + 1).contains { $0.insetBy(dx: 0.01, dy: 0.01).intersects(frame) })
        }
        #expect(layout.height == layout.frames.map(\.maxY).max())
    }

    @Test func wideFillsTheWidthAndTallIsLimited() {
        #expect(PictureLayout([2], width: 500).frames == [CGRect(x: 0, y: 0, width: 500, height: 250)])
        #expect(PictureLayout([0.5], width: 500).frames == [CGRect(x: 0, y: 0, width: 230, height: 460)])
    }

    @Test func twoShareARowWithEqualHeight() {
        let frames = PictureLayout([1.5, 0.75], width: 500).frames
        #expect(frames[0].height == frames[1].height)
        #expect(frames[0].minY == frames[1].minY)
        #expect(abs(frames[1].maxX - 500) < 0.001)
    }

    @Test func unknownAndExtremeShapes() {
        #expect(PictureLayout([nil], width: 400).frames[0].height == 300)
        #expect(PictureLayout([0.01], width: 400).frames[0].width == 161)
        #expect(PictureLayout([.nan, 0], width: 400).frames.allSatisfy { $0.height > 0 && $0.height.isFinite })
        #expect(PictureLayout([], width: 400).height == 0)
        #expect(PictureLayout([1], width: 0).height == 0)
    }
}
