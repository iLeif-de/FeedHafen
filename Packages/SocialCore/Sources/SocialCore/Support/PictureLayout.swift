import CoreGraphics

/// Arranges pictures in rows of equal height, so that every picture keeps its shape and none is cropped (A3).
public struct PictureLayout: Sendable, Equatable {
    public private(set) var frames: [CGRect] = []
    public var height: CGFloat { frames.map(\.maxY).max() ?? 0 }

    /// - Parameter ratios: width divided by height; nil if the service does not say.
    public init(_ ratios: [Double?], width: CGFloat, spacing: CGFloat = 6, rowHeight: CGFloat = 230, maxHeight: CGFloat = 460) {
        guard width > 0 else { frames = ratios.map { _ in .zero }; return }
        // Extremely long pictures would push everything else away; they get a margin instead.
        let shapes = ratios.map { ratio in ratio.flatMap { $0.isFinite && $0 > 0 ? min(max($0, 0.35), 4) : nil } ?? 4.0 / 3 }
        var y: CGFloat = 0, row: [Double] = []

        func close(limit: CGFloat) {
            let gaps = spacing * CGFloat(row.count - 1)
            let height = min((width - gaps) / row.reduce(0, +), limit)
            var x: CGFloat = 0
            for shape in row {
                frames.append(CGRect(x: x, y: y, width: height * shape, height: height))
                x += height * shape + spacing
            }
            y += height + spacing
            row = []
        }

        for shape in shapes {
            row.append(shape)
            // Full as soon as the row is wide enough at the wanted height.
            if shapes.count > 1, (width - spacing * CGFloat(row.count - 1)) / row.reduce(0, +) <= rowHeight { close(limit: maxHeight) }
        }
        if !row.isEmpty { close(limit: shapes.count == 1 ? maxHeight : rowHeight * 1.3) }
    }
}
