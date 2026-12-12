import AppKit

/// Snowballs and snowmen on the desktop itself. Hold Option to roll a ball at the pointer,
/// let go to drop or throw it. The overlay never takes clicks.
@MainActor
final class DesktopSnowballs {
    static let shared = DesktopSnowballs()
    private var panel: NSPanel?
    private var timer: Timer?
    private var frame = 0

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        let mouse = NSEvent.mouseLocation
        let holding = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option
        if holding || panel != nil,
           let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            let area = screen.visibleFrame
            if panel == nil || (holding && panel?.frame != area) { open(area) }
        }
        guard let panel, let view = panel.contentView as? SnowballView else { return }
        let point = CGPoint(x: mouse.x - panel.frame.minX, y: mouse.y - panel.frame.minY)
        if frame % 10 == 0 { view.update(windows: windowRects(relativeTo: panel.frame.origin)) }
        frame += 1
        view.step(pointer: point, holding: holding, dt: 1.0 / 60)
        if view.isEmpty {
            panel.orderOut(nil)
            self.panel = nil
        }
    }

    /// Windows and widgets, front to back, in the overlay's coordinates.
    private func windowRects(relativeTo origin: CGPoint) -> [CGRect] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first?.frame.height else { return [] }
        return list.compactMap { info -> CGRect? in
            let layer = info[kCGWindowLayer as String] as? Int ?? 1
            let widget = info[kCGWindowOwnerName as String] as? String == "Notification Center"
            guard layer == 0 || (widget && layer < 0),
                  (info[kCGWindowAlpha as String] as? Double ?? 0) > 0.1,
                  let value = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: value),
                  bounds.width >= 80, bounds.height >= 60, bounds.height < primary * 0.98 else { return nil }
            return CGRect(x: bounds.minX - origin.x, y: primary - bounds.maxY - origin.y,
                          width: bounds.width, height: bounds.height)
        }
    }

    private func open(_ area: CGRect) {
        frame = 0
        panel?.orderOut(nil)
        let window = NSPanel(contentRect: area, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = SnowballView(frame: CGRect(origin: .zero, size: area.size))
        window.orderFrontRegardless()
        panel = window
    }
}

private struct Ball {
    var position: CGPoint
    var velocity = CGVector(dx: 0, dy: 0)
    var radius: CGFloat
    var age = 0.0
    var resting = false
}

private final class SnowballView: NSView {
    private var balls: [Ball] = []
    private var held: Ball?
    private var windows: [CGRect] = []

    func update(windows next: [CGRect]) {
        guard next != windows else { return }
        windows = next
        // A window moved or closed: let resting balls settle again.
        for i in balls.indices { balls[i].resting = false }
    }

    var isEmpty: Bool { balls.isEmpty && held == nil }

    /// Coordinates have the origin at the bottom left, so gravity is negative.
    func step(pointer: CGPoint, holding: Bool, dt: CGFloat) {
        if holding {
            if var ball = held {
                let dx = pointer.x - ball.position.x, dy = pointer.y - ball.position.y
                // Rolling grows the ball faster than just holding it.
                ball.radius = min(70, ball.radius + 8 * dt + hypot(dx, dy) * 0.025)
                ball.velocity = CGVector(dx: ball.velocity.dx * 0.6 + dx / dt * 0.4,
                                         dy: ball.velocity.dy * 0.6 + dy / dt * 0.4)
                ball.position = pointer
                held = ball
            } else {
                held = Ball(position: pointer, radius: 8)
            }
        } else if var ball = held {
            ball.velocity.dx = max(-1800, min(1800, ball.velocity.dx))
            ball.velocity.dy = max(-1800, min(1800, ball.velocity.dy))
            balls.append(ball)
            held = nil
            if balls.count > 40 { balls.removeFirst() }
        }
        var moved = holding || held != nil
        for i in balls.indices {
            balls[i].age += Double(dt)
            var ball = balls[i]
            // Small balls melt after 8 seconds, snowman parts after 3 minutes.
            guard !ball.resting else { continue }
            moved = true
            ball.velocity.dy -= 1400 * dt
            ball.position.x += ball.velocity.dx * dt
            ball.position.y += ball.velocity.dy * dt
            if ball.position.x < ball.radius || ball.position.x > bounds.width - ball.radius {
                ball.velocity.dx *= -0.4
                ball.position.x = max(ball.radius, min(bounds.width - ball.radius, ball.position.x))
            }
            var floor = ball.radius
            for (j, other) in balls.enumerated() where j != i && other.resting && other.radius >= 16 {
                if abs(other.position.x - ball.position.x) < other.radius * 0.8,
                   ball.position.y >= other.position.y {
                    floor = max(floor, other.position.y + (other.radius + ball.radius) * 0.85)
                }
            }
            // Land on a window top only when falling onto it, and only where it is visible.
            let previousBottom = ball.position.y - ball.velocity.dy * dt - ball.radius
            for (index, window) in windows.enumerated()
                where ball.position.x >= window.minX && ball.position.x <= window.maxX
                && previousBottom >= window.maxY - 2
                && !windows[..<index].contains(where: { $0.contains(CGPoint(x: ball.position.x, y: window.maxY - 1)) }) {
                floor = max(floor, window.maxY + ball.radius)
            }
            if ball.position.y <= floor, ball.velocity.dy <= 0 {
                ball.position.y = floor
                if ball.velocity.dy < -250 {
                    ball.velocity.dy *= -0.2
                    ball.velocity.dx *= 0.6
                } else {
                    ball.resting = true
                    ball.velocity = CGVector(dx: 0, dy: 0)
                }
            }
            balls[i] = ball
        }
        let count = balls.count
        balls.removeAll { $0.age > ($0.radius < 16 ? 8 : 180) }
        if balls.count != count {
            // Let anything that lost its support fall again.
            for i in balls.indices { balls[i].resting = false }
            moved = true
        }
        if moved { needsDisplay = true }
    }

    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        for ball in balls + (held.map { [$0] } ?? []) {
            let p = ball.position, r = ball.radius
            circle(p.x, p.y, r, NSColor(red: 0.84, green: 0.89, blue: 0.96, alpha: 1))
            circle(p.x - r * 0.08, p.y + r * 0.1, r * 0.86, NSColor(white: 0.98, alpha: 1))
            // The top ball of a stack becomes the head.
            let stacked = ball.resting && r >= 16 && balls.contains { $0.position.y < p.y - 4
                && $0.radius >= 16 && abs($0.position.x - p.x) < $0.radius }
            let covered = balls.contains { $0.position.y > p.y + 4 && $0.radius >= 16
                && abs($0.position.x - p.x) < r }
            if stacked && !covered {
                circle(p.x - r * 0.3, p.y + r * 0.2, r * 0.1, .black)
                circle(p.x + r * 0.3, p.y + r * 0.2, r * 0.1, .black)
                circle(p.x, p.y - r * 0.1, r * 0.14, .systemOrange)
            }
        }
    }
}
