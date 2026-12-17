import Foundation

/// Uses monotonic time for play. Food, water and litter keep their own saved
/// wall-clock deadlines, so time away never generates a backlog of actions.
struct CatRoutine {
    enum Activity: Equatable {
        case litter, meal, drink, bed, treeNap
        case butterfly, tunnel, scratch, tree, yarn, watchFish, mouse
    }
    struct Needs {
        var litter = false
        var meal = false
        var drink = false
        var urgent: Activity? {
            if litter { return .litter }
            if meal { return .meal }
            if drink { return .drink }
            return nil
        }
    }
    struct Scene {
        var needs = Needs()
        var butterfly = false
        var tank = false
        var yarn = false
        var tree = Double.infinity
        var scratch = Double.infinity
        var tunnel = Double.infinity
        var mouse = Double.infinity
    }

    var enabled = true
    private(set) var fatigue = 0.0
    private(set) var playAfter = -Double.infinity
    private(set) var watchAfter: Double
    private(set) var yarnAfter: Double
    private(set) var lastChoice: Activity?
    var tired: Bool { fatigue >= 90 }
    private var freshCatch = false

    init(now: Double) {
        watchAfter = now + .random(in: 30...50)
        yarnAfter = now + .random(in: 36...60)
    }
    mutating func idle(_ seconds: Double) {
        fatigue = min(100, fatigue + seconds)
    }
    mutating func played(_ effort: Double, at now: Double) {
        idle(effort)
        playAfter = now + .random(in: 4...8)
    }
    mutating func rested() { fatigue = 0 }
    mutating func landed(at now: Double) {
        freshCatch = true
        watchAfter = now + 2
    }
    mutating func putYarnAway(at now: Double) {
        yarnAfter = now + .random(in: 85...145)
    }
    mutating func chose(_ activity: Activity, at now: Double) {
        lastChoice = activity
        if activity == .watchFish {
            freshCatch = false
            watchAfter = now + .random(in: 65...110)
            playAfter = now + 9
        }
    }

    func next(_ scene: Scene, at now: Double) -> Activity? {
        guard enabled else { return nil }
        if let need = scene.needs.urgent { return need }
        if tired {
            return scene.tree <= now && lastChoice != .treeNap ? .treeNap : .bed
        }
        if freshCatch && scene.tank && now >= watchAfter { return .watchFish }
        guard now >= playAfter else { return nil }
        if scene.butterfly { return .butterfly }
        if fatigue >= 80 { return scene.tree <= now ? .treeNap : nil }

        // Jitter breaks ties between toys. A long-unvisited toy eventually
        // outranks a newly available one, even after a busy stretch.
        let options: [(Activity, Double)] = [
            (.tunnel, scene.tunnel), (.scratch, scene.scratch), (.tree, scene.tree),
            (.mouse, scene.mouse), (.watchFish, scene.tank ? watchAfter : .infinity),
            (.yarn, scene.yarn ? yarnAfter : .infinity)
        ]
        return options.compactMap { activity, due -> (Activity, Double)? in
            guard now >= due else { return nil }
            let score = now - due + Double.random(in: 0...16) - (lastChoice == activity ? 30 : 0)
            return (activity, score)
        }.max { $0.1 < $1.1 }?.0
    }
}
