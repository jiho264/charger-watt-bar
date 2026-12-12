import AppKit

/// Recent readings of the menu bar value, drawn as a small line graph inside the menu.
final class PowerGraphView: NSView {
    private struct Sample { let time: Date; let watts: Double; let onBattery: Bool }
    private var samples: [Sample] = []
    private let span: TimeInterval = 300       // five minutes
    private let maxGap: TimeInterval = 6       // do not join readings across sleep or dropouts

    init() { super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 76)) }
    required init?(coder: NSCoder) { fatalError("not used") }

    func add(_ watts: Double, onBattery: Bool, at time: Date = Date()) {
        samples.append(Sample(time: time, watts: watts, onBattery: onBattery))
        samples.removeAll { time.timeIntervalSince($0.time) > span }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let plot = NSRect(x: 14, y: 6, width: bounds.width - 28, height: bounds.height - 26)
        let peak = samples.map(\.watts).max() ?? 0
        let top = max(10, (peak / 10).rounded(.up) * 10)

        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.menuFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor]
        NSAttributedString(string: "Last 5 min", attributes: style)
            .draw(at: NSPoint(x: plot.minX, y: plot.maxY + 4))
        let scale = NSAttributedString(string: String(format: "peak %.1f W · scale %.0f W", peak, top), attributes: style)
        scale.draw(at: NSPoint(x: plot.maxX - scale.size().width, y: plot.maxY + 4))

        NSColor.separatorColor.setStroke()
        for y in [plot.minY, plot.midY, plot.maxY] {
            NSBezierPath.strokeLine(from: NSPoint(x: plot.minX, y: y), to: NSPoint(x: plot.maxX, y: y))
        }

        guard let now = samples.last?.time else { return }
        func point(_ s: Sample) -> NSPoint {
            NSPoint(x: plot.maxX - plot.width * now.timeIntervalSince(s.time) / span,
                    y: plot.minY + plot.height * s.watts / top)
        }
        for (a, b) in zip(samples, samples.dropFirst())
        where b.time.timeIntervalSince(a.time) <= maxGap && a.onBattery == b.onBattery {
            let line = NSBezierPath()
            line.lineWidth = 1.5
            line.lineCapStyle = .round
            line.move(to: point(a))
            line.line(to: point(b))
            (b.onBattery ? NSColor.systemOrange : NSColor.systemBlue).setStroke()
            line.stroke()
        }
    }
}
