// Deterministic input traces. These tests neither sample nor synthesize system events.
func runGestureTests() -> Int {
    var passed = 0
    let up: UInt8 = 0, left: UInt8 = 1, right: UInt8 = 2, both: UInt8 = 3, unknown: UInt8 = 4

    func point(_ ms: Int, _ side: UInt8, count: UInt32 = 0, conflict: Bool = false) -> Snapshot {
        Snapshot(time: Double(ms) / 1000, side: side, interrupted: conflict, count: count)
    }
    func check(_ name: String, _ trace: [Snapshot], fires: [Int] = [], gap: Double = 0.42) {
        var recognizer = DoubleTap(gap: gap)
        var actual: [Int] = []
        for sample in trace where recognizer.sample(sample) {
            actual.append(Int((sample.time * 1000).rounded()))
        }
        precondition(actual == fires, "\(name) expected release times \(fires), got \(actual) ms")
        passed += 1
    }

    let first = [point(0, up), point(40, left), point(100, up)]
    for side in [left, right, unknown] {
        check("double tap on side \(side)", [
            point(0, up), point(40, side), point(100, up), point(180, side), point(240, up)
        ], fires: [240])
    }
    check("single tap", first + [point(620, up)])
    check("wait for second release", first + [point(180, left), point(220, left)])
    check("duplicate samples", first + [
        point(110, up), point(180, left), point(190, left), point(240, up), point(250, up)
    ], fires: [240])
    check("rapid extra taps suppressed, then rearmed", first + [
        point(180, left), point(240, up), point(300, left), point(360, up),
        point(400, left), point(450, up), point(610, left), point(670, up),
        point(740, left), point(800, up)
    ], fires: [240, 800])
    check("tap spanning cooldown does not prime", first + [
        point(180, left), point(240, up), point(530, left), point(600, up),
        point(680, left), point(740, up)
    ], fires: [240])
    check("different sides", first + [point(180, right), point(240, up)])
    check("different side starts fresh pair", first + [
        point(180, right), point(240, up), point(300, right), point(360, up)
    ], fires: [360])
    check("both keys together", first + [
        point(180, left), point(200, both), point(220, right), point(240, up)
    ])
    check("side changes without release", first + [
        point(180, right), point(200, left), point(240, up)
    ])
    check("modifier chord", first + [
        point(180, left), point(190, left, conflict: true), point(210, left), point(240, up)
    ])
    check("modifier between taps", first + [
        point(130, up, conflict: true), point(150, up), point(180, left), point(240, up)
    ])

    // Snapshot combines key, mouse and scroll counts. Exercise transitions at
    // different points in the gesture, including a wrapping UInt32 counter.
    check("command plus another key", first + [
        point(180, left), point(200, left, count: 1), point(240, up, count: 1)
    ])
    check("mouse click between taps", first + [
        point(130, up, count: 1), point(180, left, count: 1), point(240, up, count: 1)
    ])
    check("scroll burst before release", first + [
        point(180, left), point(240, up, count: 9)
    ])
    check("counter wrap", [
        point(0, up, count: .max), point(40, left, count: .max), point(100, up, count: .max),
        point(180, left), point(240, up)
    ])
    check("clean pair after interruption", first + [
        point(130, up, count: 1), point(180, left, count: 1), point(240, up, count: 1),
        point(300, left, count: 1), point(360, up, count: 1)
    ], fires: [360])

    check("long first hold", [
        point(0, up), point(40, left), point(371, up), point(410, left), point(460, up)
    ])
    check("long second hold", first + [point(180, left), point(511, up)])
    check("gap measured from release to next press", first + [
        point(519, left), point(848, up)
    ], fires: [848])
    check("gap exceeded", first + [point(521, left), point(570, up)])
    check("custom gap", first + [point(350, left), point(390, up)], gap: 0.2)
    check("stale tap replaced", first + [
        point(580, left), point(640, up), point(700, left), point(760, up)
    ], fires: [760])
    check("started while key held", [
        point(40, left), point(100, up), point(180, left), point(240, up)
    ])
    check("sampling lost between taps", first + [
        point(1000, left), point(1050, up), point(1110, left), point(1150, up)
    ], gap: 1.2)
    check("sampling restored after stall", first + [
        point(180, left), point(1200, up), point(1300, left), point(1360, up),
        point(1430, left), point(1490, up)
    ], fires: [1490])
    check("backwards clock", first + [point(80, up), point(180, left), point(240, up)])
    return passed
}
