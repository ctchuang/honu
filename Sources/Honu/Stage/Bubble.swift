import SwiftUI

/// Names one bubble on the stage.
struct BubbleID: Hashable, Sendable {
    let rawValue: Int
}

/// One bubble: a view of one item of one microapp, showing the item under
/// its title.
@Observable
@MainActor
final class Bubble: Identifiable {
    let id: BubbleID
    let target: ViewTarget
    var center: CGPoint
    /// Speed and direction, in points per second.
    var velocity: CGPoint = .zero
    /// The size its microapp asks for, which may change, as an Ask chat
    /// grows with its answer.
    var microappSize: CGSize
    /// The size the user last resized it to, if any. It is kept while the
    /// bubble is zoomed to its microapp's size, so zooming can bring it back.
    var userSize: CGSize?
    /// Zoomed to its microapp's size though it has a user's size.
    var isZoomed = false
    /// The smallest the user can resize it to, as its microapp says.
    var minSize: CGSize
    /// What the bubble keeps for itself about its item, made by its microapp.
    @ObservationIgnored let viewState: AnyObject?
    /// Held over the octopus, where letting go deletes it; it shrinks.
    var isDoomed = false
    /// Being dragged: it is lifted off the desk, see-through, and passes over
    /// the other bubbles, which stay as they are until it is put down.
    var isLifted = false
    /// How see-through a lifted bubble is.
    static let liftedOpacity = 0.5
    /// Dropped on the octopus: on its way into the mouth or out of sight in
    /// the stomach, until it is forgotten or spat back.
    private(set) var isSwallowed = false
    /// The path it is following out of the turtle, back from the octopus,
    /// or into it, rather than the physics or the pointer.
    private(set) var flight: Flight?
    /// Whether its item is being worked on, which makes it breathe.
    var isBusy = false
    /// How strongly it breathes, easing between 0 and 1 with `isBusy`.
    private(set) var breath: Double = 0
    /// Seconds of breathing so far, for its rhythm.
    private(set) var breathTime: Double = 0
    /// The motion being played and how many seconds into it.
    private(set) var motion: (motion: Motion, time: Double)?
    /// Its outline while it wobbles like jelly; none at rest, when it is its
    /// rounded rectangle.
    private(set) var outline: Outline?
    /// The squash, stretch, and shear of its content while it wobbles, in
    /// its own coordinates at full size; the identity at rest.
    private(set) var contentTransform: CGAffineTransform = .identity
    /// The soft ring its outline follows while it wobbles.
    @ObservationIgnored private var jelly: Jelly?
    /// Where it was drawn last frame, if it was free then.
    @ObservationIgnored private var lastSpot: CGPoint?
    /// How fast where it is drawn moves, smoothed, in points per second;
    /// none until it has been drawn twice in a row.
    @ObservationIgnored private var pace: CGPoint?
    /// Whether it has just landed from a flight out of the turtle or the
    /// octopus, and is to splat.
    @ObservationIgnored private var landed = false
    /// The scale it was drawn at last frame, and how fast it was growing.
    @ObservationIgnored private var lastScale: CGFloat?
    @ObservationIgnored private var growth: Double?
    /// How much other bubbles pushing it changed its velocity since last
    /// frame.
    @ObservationIgnored private var knocks = CGPoint.zero
    /// The edges of the bubbles pushing it this frame, in the stage's
    /// coordinates, which its jelly is pressed flat against.
    @ObservationIgnored private var contacts: [Jelly.Contact] = []
    /// The bubbles pushing it this frame, and those that pressed on it last
    /// frame, for the physics log.
    @ObservationIgnored private var pressers: [ViewTarget] = []
    @ObservationIgnored private var lastPressers: [ViewTarget] = []

    static let doomedScale: CGFloat = 0.6
    /// How deep the rim is at the sides and bottom, around the content.
    static let rimWidth: CGFloat = 10
    /// How deep the rim is at the top, along the outer edge of the title.
    static let topRimWidth: CGFloat = 6
    /// How far from a corner the rim resizes both ways.
    static let cornerReach: CGFloat = 20
    /// How tall the title is, above the content.
    static let titleHeight: CGFloat = 36
    /// How tall the strip of glass left to drag by is, in place of the
    /// title, when the content shows the title itself.
    static let untitledHeight: CGFloat = 28
    /// Seconds a flight out of the turtle or back from the octopus lasts.
    nonisolated static let spawnSeconds: Double = 0.8
    /// Seconds a bubble takes to go down into the octopus.
    nonisolated static let swallowSeconds: Double = 0.3
    /// How far a busy bubble's glass swells at the height of each breath.
    static let breathPoints: CGFloat = 4
    /// Breaths per second while busy.
    static let breathRate: Double = 0.8
    /// How quickly breathing fades in and out (1/s), so it never starts or stops abruptly.
    static let breathFadeRate: Double = 3
    /// Seconds over which its pace is smoothed, so a jittery pointer does
    /// not shake it.
    static let paceSmoothing: Double = 0.05
    /// Change in pace (points/s) in one frame, or pace, that sets a bubble at
    /// rest wobbling.
    static let wobbleKick: Double = 40
    static let wobblePace: Double = 300
    /// Pace (points/s) below which a settled ring comes to rest.
    static let restPace: Double = 20
    /// How hard a bubble splats when it lands (1/s).
    static let splat: Double = 2
    /// How much more its jelly feels other bubbles pushing it than the push
    /// moves it, so a bump shows even when the push is gentle.
    static let knockInertia: Double = 1.5
    /// How much its jelly lags behind it growing or shrinking as it flies
    /// out of the turtle, so it overshoots and wobbles.
    static let growthInertia: Double = 1
    /// How much of the changes in its pace its jelly feels while it flies
    /// out of the turtle.
    static let flightInertia: Double = 0.4
    /// Change in growth (1/s) in one frame that sets a bubble wobbling.
    static let wobbleGrowth: Double = 0.05

    init(
        id: BubbleID, target: ViewTarget, center: CGPoint, appearance: Appearance,
        viewState: AnyObject?
    ) {
        self.id = id
        self.target = target
        self.center = center
        microappSize = appearance.size
        minSize = appearance.minSize
        self.viewState = viewState
    }

    /// Its size at full scale: the user's size, unless it has none or is
    /// zoomed to its microapp's size.
    var size: CGSize {
        if let userSize, !isZoomed { return userSize }
        return microappSize
    }

    /// Size relative to full size: small, growing (with a little overshoot)
    /// while flying out, and shrinking to nothing on the way into the octopus.
    var scale: CGFloat {
        if let flight { return flight.scale }
        return isSwallowed ? 0 : 1
    }

    /// The scale it is drawn at.
    var drawnScale: CGFloat {
        scale * (isDoomed ? Self.doomedScale : 1)
    }

    /// Where it is drawn, for hit-testing.
    var frame: CGRect {
        let size = CGSize(width: size.width * drawnScale, height: size.height * drawnScale)
        return CGRect(
            x: center.x - size.width / 2, y: center.y - size.height / 2,
            width: size.width, height: size.height)
    }

    /// The corner radius of its outline at full size, a little rounder than
    /// a window's.
    var cornerRadius: CGFloat { 30 }

    /// Whether `point` is inside its outline as drawn, so presses on the
    /// transparent area past its rounded corners go to whatever is below.
    func contains(_ point: CGPoint) -> Bool {
        let outline = RoundedRectangle(cornerRadius: cornerRadius * drawnScale, style: .continuous)
        return outline.path(in: frame).contains(point)
    }

    /// Which edges dragging from `point` resizes: those of the rim it is on,
    /// both of a corner within `cornerReach` of it, or none off the rim. The
    /// rim is the glass between the outline and the content, `rimWidth` deep
    /// at the sides and bottom, and only `topRimWidth` at the top, which
    /// leaves the rest of the title for moving the bubble.
    func rimEdges(at point: CGPoint) -> Edges {
        guard contains(point) else { return [] }
        let inner = CGRect(
            x: frame.minX + Self.rimWidth, y: frame.minY + Self.topRimWidth,
            width: frame.width - 2 * Self.rimWidth,
            height: frame.height - Self.topRimWidth - Self.rimWidth)
        let innerOutline = RoundedRectangle(
            cornerRadius: cornerRadius - Self.rimWidth, style: .continuous)
        guard !innerOutline.path(in: inner).contains(point) else { return [] }
        var edges: Edges = []
        if point.x < frame.minX + Self.cornerReach {
            edges.insert(.left)
        } else if point.x > frame.maxX - Self.cornerReach {
            edges.insert(.right)
        }
        if point.y < frame.minY + Self.cornerReach {
            edges.insert(.top)
        } else if point.y > frame.maxY - Self.cornerReach {
            edges.insert(.bottom)
        }
        return edges
    }

    /// Whether `point` is on its content, below the title (or the strip in
    /// its place, without one) and inside the rim, which dragging leaves to
    /// the content, such as a map a page pans.
    func contentContains(_ point: CGPoint, showsTitle: Bool) -> Bool {
        let top = showsTitle ? Self.titleHeight : Self.untitledHeight
        let content = CGRect(
            x: frame.minX + Self.rimWidth, y: frame.minY + top,
            width: frame.width - 2 * Self.rimWidth,
            height: frame.height - top - Self.rimWidth)
        return content.contains(point)
    }

    /// Where it is drawn this frame, moved by the motion being played.
    var drawnFrame: CGRect {
        frame.offsetBy(dx: motionOffset.width, dy: motionOffset.height)
    }

    /// Where its wobbling outline is drawn this frame, grown by `grow`
    /// points, in the stage's coordinates; none at rest.
    func drawnOutline(grownBy grow: CGFloat) -> [CGPoint]? {
        guard let outline else { return nil }
        let frame = drawnFrame
        let middle = CGPoint(x: frame.midX, y: frame.midY)
        return zip(outline.points, outline.normals).map {
            middle + $0 * drawnScale + $1 * grow
        }
    }

    /// The box its glass is drawn in this frame, breathing and wobbling
    /// included.
    var drawnBounds: CGRect {
        let grow = swell * drawnScale
        if let outline = drawnOutline(grownBy: grow) {
            return CGRect(around: outline)
        }
        return drawnFrame.insetBy(dx: -grow, dy: -grow)
    }

    /// Where it is going to rest: where a flight ends, otherwise where it is.
    var destination: CGPoint { flight?.to ?? center }

    var isInFlight: Bool { flight != nil }

    /// Whether it is left to the physics: not following a path of its own.
    var isFree: Bool { !isInFlight && !isSwallowed }

    /// Whether the pointer can pick it up: only while it is free.
    var isGrabbable: Bool { isFree }

    /// Whether it is out of sight in the octopus's stomach.
    var isHidden: Bool { isSwallowed && !isInFlight }

    /// How far the glass swells this frame from breathing. Only the glass
    /// swells, so the content and hit-testing hold still.
    var swell: CGFloat {
        Self.breathPoints * breath * (0.5 - 0.5 * cos(2 * .pi * Self.breathRate * breathTime))
    }

    /// How far the motion being played moves the whole bubble this frame.
    var motionOffset: CGSize {
        motion.map { $0.motion.offset(at: $0.time) } ?? .zero
    }

    /// Starts playing `motion`, replacing any motion being played.
    func play(_ motion: Motion) {
        self.motion = (motion, 0)
    }

    /// Flies from `start`, small, to `place`, growing on the way.
    func fly(from start: CGPoint, to place: CGPoint) {
        isSwallowed = false
        isDoomed = false
        velocity = .zero
        center = start
        flight = Flight(kind: .spawn, from: start, to: place)
    }

    /// Goes down into the octopus's `mouth`, shrinking to nothing.
    func swallow(into mouth: CGPoint) {
        flight = Flight(kind: .swallow(fromScale: drawnScale), from: center, to: mouth)
        isSwallowed = true
        isDoomed = false
        velocity = .zero
    }

    /// Moves it, and any flight it is on, by `offset`, as when Honu moves to
    /// another screen; its jelly comes to rest and feels no jump.
    func shift(by offset: CGPoint) {
        center = center + offset
        if let flight {
            self.flight = Flight(
                kind: flight.kind, from: flight.from + offset, to: flight.to + offset,
                progress: flight.progress)
        }
        rest()
        lastSpot = nil
        pace = nil
    }

    /// Advances the breathing, the motion, and the flight by `dt` seconds.
    func animate(dt: Double) {
        let target: Double = isBusy ? 1 : 0
        if breath != target {
            breath += (target - breath) * (1 - exp(-Self.breathFadeRate * dt))
            if abs(breath - target) < 0.001 {
                breath = target
            }
        }
        if breath > 0 {
            breathTime += dt
        } else if breathTime != 0 {
            breathTime = 0
        }
        if let (motion, time) = motion {
            self.motion = time + dt < motion.seconds ? (motion, time + dt) : nil
        }

        guard var flight else { return }
        flight.progress = min(flight.progress + dt / flight.seconds, 1)
        center = flight.position
        self.flight = flight.progress < 1 ? flight : nil
        if case .spawn = flight.kind, self.flight == nil {
            landed = true
        }
    }

    /// Another bubble pushing it changed its velocity by `change`, which its
    /// jelly feels more than the push moves it.
    func knock(_ change: CGPoint) {
        knocks = knocks + change
    }

    /// Another bubble pushes it this frame along `normal`, its edge passing
    /// through `point`: its jelly is pressed flat against that edge.
    func press(at point: CGPoint, toward normal: CGPoint, by other: Bubble) {
        contacts.append(Jelly.Contact(point: point, normal: normal))
        pressers.append(other.target)
    }

    /// Advances its jelly by `dt` seconds, on a screen of `bounds`: changes
    /// in how where it is drawn moves, other bubbles pushing it, and growing
    /// as it flies out set it wobbling, and it comes to rest once settled. A
    /// bubble being resized, flying into the octopus, or swallowed, or whose
    /// size changed, comes to rest at once.
    func wobble(dt: Double, bounds: CGSize, resizing: Bool) {
        let scale = drawnScale
        var spawning = false
        if case .spawn = flight?.kind {
            spawning = true
        }
        guard isFree || spawning, !resizing, dt > 0, scale > 0.1,
            jelly.map({ $0.size == size }) ?? true
        else {
            rest()
            lastSpot = nil
            lastScale = nil
            knocks = .zero
            contacts = []
            pressers = []
            return
        }
        let spot = CGPoint(x: center.x + motionOffset.width, y: center.y + motionOffset.height)
        // Its pace starts as it is found, so a flight out of the turtle
        // starting fast, or letting go after resizing, is no kick; changes
        // after that are.
        var change = CGPoint.zero
        if let lastSpot {
            let velocity = (spot - lastSpot) * (1 / dt)
            if let pace {
                let smoothed = pace + (velocity - pace) * (1 - exp(-dt / Self.paceSmoothing))
                change = smoothed - pace
                self.pace = smoothed
            } else {
                pace = velocity
            }
        } else {
            pace = nil
        }
        lastSpot = spot
        // A flight follows a path of its own, so it shakes the jelly less.
        if spawning {
            change = change * Self.flightInertia
        }
        let pace = self.pace ?? .zero
        // Its growth is known from its second frame on, and changes from its
        // third.
        var growthChange = 0.0
        if let lastScale {
            let rate = (scale - lastScale) / dt
            growthChange = growth.map { rate - $0 } ?? 0
            growth = rate
        } else {
            growth = nil
        }
        lastScale = scale
        let knock = knocks * Self.knockInertia
        knocks = .zero
        // The edges pressing on it, relative to where it is drawn, at full scale.
        let pressing = contacts.map {
            Jelly.Contact(point: ($0.point - spot) * (1 / scale), normal: $0.normal)
        }
        contacts = []
        lastPressers = pressers
        pressers = []
        if jelly == nil {
            guard
                landed || change.length > Self.wobbleKick || pace.length > Self.wobblePace
                    || knock.length > Self.wobbleKick || abs(growthChange) > Self.wobbleGrowth
                    || !pressing.isEmpty
            else { return }
            jelly = Jelly(size: size, cornerRadius: cornerRadius)
        }
        guard var jelly else { return }
        if landed {
            jelly.splat(Self.splat)
            landed = false
        }
        jelly.feel(change + knock)
        // Lagging behind its growth, it bulges as growing slows, and caves
        // in as it speeds up.
        jelly.inflate(-growthChange * Self.growthInertia)
        let walls = CGRect(
            x: -spot.x / scale, y: -spot.y / scale, width: bounds.width / scale,
            height: bounds.height / scale)
        jelly.step(dt: dt, velocity: pace, walls: walls, contacts: pressing)
        // A ring gone to infinity or NaN never settles, and its outline,
        // drawn nowhere, would let the glass of the bubbles around it merge
        // with its own: it comes back to rest at once.
        guard jelly.isFinite else {
            if Stage.logsPhysics {
                let inputs =
                    "dt \(dt) change \(change) knock \(knock) growth \(growthChange) "
                    + "pace \(pace) scale \(scale) walls \(walls) pressing \(pressing)"
                FileHandle.standardError.write(
                    Data("[physics] \(target) jelly broke: \(inputs)\n".utf8))
            }
            rest()
            return
        }
        if jelly.isSettled && pace.length < Self.restPace && pressing.isEmpty {
            rest()
            return
        }
        self.jelly = jelly
        outline = jelly.outline(margin: Self.rimWidth - 4)
        let middle = CGAffineTransform(translationX: size.width / 2, y: size.height / 2)
        contentTransform = middle.inverted()
            .concatenating(jelly.contentTransform)
            .concatenating(middle)
    }

    /// What keeps it from resting, for the physics log (`HONU_LOG_PHYSICS`):
    /// its velocity, its pace, and its jelly's unrest and presses; none at rest.
    var unrest: String? {
        let pace = self.pace ?? .zero
        guard velocity != .zero || jelly != nil || pace.length >= Self.restPace else {
            return nil
        }
        var line = String(
            format: "%@#%d frame %@ velocity (%.2f, %.2f) pace (%.1f, %.1f)",
            target.app.rawValue, target.item.rawValue, "\(frame.integral)", velocity.x,
            velocity.y, pace.x, pace.y)
        if let jelly {
            let (distance, speed) = jelly.unrest
            line += String(
                format: " jelly off %.2f moving %.2f settled %@ pressed by [%@]", distance, speed,
                jelly.isSettled ? "yes" : "no",
                lastPressers.map { "\($0.app.rawValue)#\($0.item.rawValue)" }.joined(
                    separator: ", "))
        }
        return line
    }

    /// Drops its jelly: its outline is its rounded rectangle again, and its
    /// content is as laid out.
    private func rest() {
        jelly = nil
        if outline != nil { outline = nil }
        if contentTransform != .identity { contentTransform = .identity }
    }
}
