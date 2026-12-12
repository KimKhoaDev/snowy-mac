import AppKit

/// A full-screen playground: throw snowballs, build snowmen, hit targets. Esc leaves.
@MainActor
final class SnowPlay {
    static let shared = SnowPlay()
    private var panel: PlayPanel?

    func start() {
        stop()
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let window = PlayPanel(contentRect: screen.visibleFrame, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = NSColor.black.withAlphaComponent(0.12)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = PlayView(frame: CGRect(origin: .zero, size: screen.visibleFrame.size))
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        panel = window
        view.run()
    }

    func stop() {
        (panel?.contentView as? PlayView)?.halt()
        panel?.orderOut(nil)
        panel = nil
    }
}

private final class PlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct Ball {
    var position: CGPoint
    var velocity: CGVector
    var radius: CGFloat
    var building: Bool
    var resting = false
}

private struct Puff {
    var position: CGPoint
    var velocity: CGVector
    var life: CGFloat
}

private final class PlayView: NSView {
    private enum Mode { case throwing, snowman, targets }
    private var mode = Mode.throwing
    private var balls: [Ball] = []
    private var puffs: [Puff] = []
    private var targets: [CGPoint] = []
    private var aimStart: CGPoint?
    private var aimNow = CGPoint.zero
    private var growing: CGFloat?
    private var score = 0
    private var best = UserDefaults.standard.integer(forKey: "playBest")
    private var timeLeft = 0.0
    private var timer: Timer?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func run() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(1.0 / 60) }
        }
    }

    func halt() {
        timer?.invalidate()
        timer = nil
    }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "\u{1b}": SnowPlay.shared.stop()
        case "1": reset(.throwing)
        case "2": reset(.snowman)
        case "3": reset(.targets)
        case "c": reset(mode)
        case "b":
            // Snowball barrage.
            for _ in 0..<25 {
                balls.append(Ball(position: CGPoint(x: .random(in: 0...bounds.width), y: -20),
                                  velocity: CGVector(dx: .random(in: -200...200), dy: .random(in: 0...200)),
                                  radius: .random(in: 8...16), building: false))
            }
        default: super.keyDown(with: event)
        }
    }

    private func reset(_ next: Mode) {
        mode = next
        balls.removeAll()
        puffs.removeAll()
        aimStart = nil
        growing = nil
        score = 0
        timeLeft = next == .targets ? 60 : 0
        targets = next == .targets ? (0..<5).map { _ in randomTarget() } : []
    }

    private func randomTarget() -> CGPoint {
        CGPoint(x: .random(in: 60...max(61, bounds.width - 60)),
                y: .random(in: 80...max(81, bounds.height * 0.6)))
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        aimNow = point
        if mode == .snowman { growing = 14 } else { aimStart = point }
    }

    override func mouseDragged(with event: NSEvent) {
        aimNow = convert(event.locationInWindow, from: nil)
    }

    override func mouseUp(with event: NSEvent) {
        if let radius = growing {
            balls.append(Ball(position: aimNow, velocity: CGVector(dx: 0, dy: 0), radius: radius, building: true))
            growing = nil
        }
        if let start = aimStart {
            // Slingshot: drag back, let go.
            balls.append(Ball(position: start,
                              velocity: CGVector(dx: (start.x - aimNow.x) * 6, dy: (start.y - aimNow.y) * 6),
                              radius: 12, building: false))
            aimStart = nil
        }
        if balls.count > 80 { balls.removeFirst(balls.count - 80) }
    }

    private func splat(_ point: CGPoint) {
        for _ in 0..<14 {
            puffs.append(Puff(position: point,
                              velocity: CGVector(dx: .random(in: -160...160), dy: .random(in: -220...80)),
                              life: 1))
        }
    }

    private func tick(_ dt: CGFloat) {
        if let radius = growing { growing = min(90, radius + 40 * dt) }
        var index = 0
        while index < balls.count {
            var ball = balls[index]
            if !ball.resting {
                ball.velocity.dy += 900 * dt
                ball.position.x += ball.velocity.dx * dt
                ball.position.y += ball.velocity.dy * dt
                var floor = bounds.height - ball.radius
                if ball.building {
                    // Stack on whichever resting ball is underneath.
                    for other in balls where other.building && other.resting
                        && abs(other.position.x - ball.position.x) < other.radius * 0.8 {
                        let top = other.position.y - (other.radius + ball.radius) * 0.85
                        if ball.position.y <= other.position.y { floor = min(floor, top) }
                    }
                }
                if ball.position.y >= floor {
                    if ball.building {
                        ball.position.y = floor
                        ball.resting = true
                    } else {
                        splat(ball.position)
                        balls.remove(at: index)
                        continue
                    }
                }
                if !ball.building, let hit = targets.firstIndex(where: {
                    hypot($0.x - ball.position.x, $0.y - ball.position.y) < 30 + ball.radius
                }), timeLeft > 0 {
                    score += 1
                    if score > best {
                        best = score
                        UserDefaults.standard.set(best, forKey: "playBest")
                    }
                    splat(targets[hit])
                    targets[hit] = randomTarget()
                    balls.remove(at: index)
                    continue
                }
            }
            balls[index] = ball
            index += 1
        }
        for i in puffs.indices {
            puffs[i].velocity.dy += 700 * dt
            puffs[i].position.x += puffs[i].velocity.dx * dt
            puffs[i].position.y += puffs[i].velocity.dy * dt
            puffs[i].life -= dt * 1.4
        }
        puffs.removeAll { $0.life <= 0 }
        if mode == .targets { timeLeft = max(0, timeLeft - Double(dt)) }
        needsDisplay = true
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius,
                                    width: radius * 2, height: radius * 2)).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        for target in targets {
            circle(target, 30, .systemRed)
            circle(target, 20, .white)
            circle(target, 10, .systemRed)
        }
        let top = balls.filter { $0.building && $0.resting }
        for ball in balls {
            circle(ball.position, ball.radius, NSColor(white: 0.97, alpha: 1))
            // A ball resting on others, with nothing above it, becomes a head.
            let stacked = ball.building && ball.resting && ball.position.y < bounds.height - ball.radius - 4
            let covered = top.contains { $0.position.y < ball.position.y - 4
                && abs($0.position.x - ball.position.x) < ball.radius }
            if stacked && !covered {
                let p = ball.position, r = ball.radius
                circle(CGPoint(x: p.x - r * 0.3, y: p.y - r * 0.2), r * 0.1, .black)
                circle(CGPoint(x: p.x + r * 0.3, y: p.y - r * 0.2), r * 0.1, .black)
                circle(CGPoint(x: p.x, y: p.y + r * 0.1), r * 0.14, .systemOrange)
                NSColor.black.setFill()
                CGRect(x: p.x - r * 0.8, y: p.y - r, width: r * 1.6, height: r * 0.18).fill()
                CGRect(x: p.x - r * 0.45, y: p.y - r * 1.6, width: r * 0.9, height: r * 0.65).fill()
            }
        }
        for puff in puffs { circle(puff.position, 4 * puff.life, NSColor(white: 1, alpha: puff.life)) }
        if let radius = growing { circle(aimNow, radius, NSColor(white: 1, alpha: 0.8)) }
        if let start = aimStart {
            let line = NSBezierPath()
            line.move(to: start)
            line.line(to: aimNow)
            line.lineWidth = 3
            NSColor.white.setStroke()
            line.stroke()
            circle(start, 12, .white)
        }
        var text = "1 Snowball fight   2 Build a snowman   3 Targets   B Barrage   C Clear   Esc Exit"
        if mode == .snowman { text += "\nHold to grow a ball, release to drop it. Stack them!" }
        if mode == .targets { text += "\nScore \(score)   Best \(best)   Time \(Int(timeLeft.rounded(.up)))" }
        (text as NSString).draw(at: CGPoint(x: 24, y: 20), withAttributes: [
            .font: NSFont.boldSystemFont(ofSize: 18), .foregroundColor: NSColor.white,
            .strokeColor: NSColor.black, .strokeWidth: -2
        ])
    }
}
