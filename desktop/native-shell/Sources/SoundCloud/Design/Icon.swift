import SwiftUI

/// Lucide icon rendered from the same path data the React UI uses.
/// `Icon("Home", size: 17)`; `filled: true` = `fill="currentColor" strokeWidth={0}`.
struct Icon: View {
    let name: String
    var size: CGFloat = 16
    var strokeWidth: CGFloat = 2
    var filled = false
    /// fill + stroke (lucide `fill="currentColor"` with default stroke)
    var fillAndStroke = false

    init(_ name: String, size: CGFloat = 16, strokeWidth: CGFloat = 2, filled: Bool = false, fillAndStroke: Bool = false) {
        self.name = name
        self.size = size
        self.strokeWidth = strokeWidth
        self.filled = filled
        self.fillAndStroke = fillAndStroke
    }

    private var paths: [String] {
        CustomIcons.icons[name] ?? LucideData.icons[name] ?? LucideData.icons["Music"] ?? []
    }

    var body: some View {
        let shape = SVGShape(paths: paths)
        let lw = strokeWidth * size / 24
        ZStack {
            if filled || fillAndStroke {
                shape.fill(style: FillStyle(eoFill: false))
            }
            if !filled {
                shape.stroke(style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
    }
}

enum CustomIcons {
    static let icons: [String: [String]] = [
        // lib/icons.tsx repeatAbIcon16 — brackets framing a small loop arrow.
        "RepeatAB": [
            "M8 4H6a1 1 0 0 0-1 1v14a1 1 0 0 0 1 1h2",
            "M16 4h2a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1h-2",
            "M14.5 10.5a3 3 0 1 0 .4 4",
            "M15 8v3h-3",
        ],
    ]
}
