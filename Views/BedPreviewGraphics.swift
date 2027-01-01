import SwiftUI

struct MattressDrawing: Shape {
    enum Part { case frame, top, foot, underglow }
    var part: Part
    func path(in rect: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)]
        switch part {
        case .frame: points = [(0.06,0.47),(0.65,0.17),(0.95,0.48),(0.95,0.63),(0.35,0.94),(0.06,0.60)]
        case .top: points = [(0.06,0.42),(0.65,0.12),(0.95,0.43),(0.35,0.84)]
        case .foot: points = [(0.25,0.70),(0.84,0.35),(0.95,0.43),(0.35,0.84)]
        case .underglow: points = [(0.07,0.62),(0.35,0.95),(0.95,0.64)]
        }
        var path = Path()
        for (index, point) in points.enumerated() {
            let p = CGPoint(x: point.0 * rect.width, y: point.1 * rect.height)
            if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        if part != .underglow { path.closeSubpath() }
        return path
    }
}

struct MattressPreview: View {
    var heat: Double = 0
    var light: Double = 0
    var body: some View {
        GeometryReader { _ in
            ZStack {
                MattressDrawing(part: .frame).fill(Color(red: 0.29, green: 0.25, blue: 0.21))
                MattressDrawing(part: .top).fill(Color(red: 0.62, green: 0.55, blue: 0.44))
                MattressDrawing(part: .foot).fill(BergerPalette.warm.opacity(heat))
                    .shadow(color: BergerPalette.warm.opacity(heat), radius: 9)
                MattressDrawing(part: .underglow).stroke(BergerPalette.amber.opacity(light), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .shadow(color: BergerPalette.amber.opacity(light), radius: 10)
            }
        }
        .frame(height: 105)
        .accessibilityLabel("Mattress zone preview")
    }
}

struct BaseProfileShape: Shape {
    var head: Double
    var foot: Double
    func path(in rect: CGRect) -> Path {
        let h = rect.height, w = rect.width
        let left = h * (0.56 - 0.40 * head / 100)
        let right = h * (0.56 - 0.30 * foot / 100)
        return Path { p in
            p.move(to: CGPoint(x: 0.04*w, y: left))
            p.addLine(to: CGPoint(x: 0.32*w, y: 0.56*h))
            p.addLine(to: CGPoint(x: 0.69*w, y: 0.56*h))
            p.addLine(to: CGPoint(x: 0.96*w, y: right))
            p.addLine(to: CGPoint(x: 0.96*w, y: right + 0.16*h))
            p.addLine(to: CGPoint(x: 0.69*w, y: 0.72*h))
            p.addLine(to: CGPoint(x: 0.32*w, y: 0.72*h))
            p.addLine(to: CGPoint(x: 0.04*w, y: left + 0.16*h))
            p.closeSubpath()
        }
    }
}

struct BasePreview: View {
    var head: Int?
    var foot: Int?
    var body: some View {
        ZStack(alignment: .bottom) {
            Capsule().fill(BergerPalette.border).frame(height: 4).padding(.horizontal, 8)
            BaseProfileShape(head: Double(head ?? 0), foot: Double(foot ?? 0))
                .fill(Color(red: 0.62, green: 0.55, blue: 0.44))
                .animation(.easeInOut(duration: 0.3), value: head)
                .animation(.easeInOut(duration: 0.3), value: foot)
        }
        .frame(height: 85)
        .accessibilityLabel(head == nil || foot == nil ? "Base position not fully reported" : "Last commanded base position")
    }
}

struct LevelBar: View {
    var level: Intensity
    var color: Color
    private var count: Int {
        switch level { case .off: return 0; case .low: return 1; case .medium: return 2; case .high: return 3 }
    }
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { index in
                Capsule().fill(index < count ? color : BergerPalette.border)
                    .frame(height: 9)
                    .shadow(color: index < count ? color.opacity(0.5) : .clear, radius: 5)
            }
        }
        .accessibilityLabel("Intensity: \(level.rawValue)")
    }
}
