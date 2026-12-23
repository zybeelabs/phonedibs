/// Who may use the phone. Pure state: the caller passes the time in and never blocks in here.

public struct Timeouts: Codable, Sendable {
    public var idleContended = 120.0
    public var idleAlone = 600.0
    /// Counted from the arrival of the first waiter.
    public var maxContended = 1200.0
    public var step = 600.0
    /// How long a place in the queue survives without a connected client.
    public var place = 180.0
    /// The phone is free, but the first in the queue is not connected right now.
    public var turn = 45.0
    /// Agents go on this long after the last touch.
    public var afterTouch = 30.0
    public init() {}
}

public struct Client: Codable, Sendable, Equatable {
    public var id: String
    public var label: String
    public var pid: Int32
    /// Process IDs are reused; the start time tells two processes apart.
    public var pidStart: UInt64

    public init(id: String, label: String = "", pid: Int32 = 0, pidStart: UInt64 = 0) {
        self.id = id
        self.label = label
        self.pid = pid
        self.pidStart = pidStart
    }
}

public struct Step: Codable, Sendable, Equatable {
    public var name: String
    public var since: Double
}

public struct Lease: Codable, Sendable, Equatable {
    public var client: Client
    public var generation: UInt64
    public var since: Double
    public var lastUsed: Double
    public var steps: [Step] = []
}

public struct Ticket: Codable, Sendable, Equatable {
    public var client: Client
    public var since: Double
    public var seen: Double
    public var connections: Int
}

public struct Broker: Sendable {
    public var timeouts: Timeouts
    public private(set) var lease: Lease?
    public private(set) var queue: [Ticket] = []
    public private(set) var generation: UInt64
    /// Set while the human has the phone; every timer stands still.
    public private(set) var takenOverAt: Double?
    /// Set when a touch started the pause: agents go on by themselves after this moment.
    public private(set) var resumeAt: Double?
    private var lost: [String: String] = [:]

    public init(timeouts: Timeouts = Timeouts(), generation: UInt64 = 0) {
        self.timeouts = timeouts
        self.generation = generation
    }

    /// After a restart: the holder keeps the phone, its interrupted steps are gone.
    public init(timeouts: Timeouts, restoring client: Client?, generation: UInt64, now: Double) {
        self.init(timeouts: timeouts, generation: generation)
        if let client { lease = Lease(client: client, generation: generation, since: now, lastUsed: now) }
    }

    public func holds(_ id: String) -> Bool { lease?.client.id == id }

    public func place(of id: String) -> Int? {
        queue.firstIndex { $0.client.id == id }.map { $0 + 1 }
    }

    // MARK: waiting

    /// Joins the queue. Every `connect` needs one `disconnect`.
    public mutating func connect(_ client: Client, now: Double) {
        guard !holds(client.id) else { return }
        if let i = queue.firstIndex(where: { $0.client.id == client.id }) {
            queue[i].connections += 1
            queue[i].seen = now
        } else {
            queue.append(Ticket(client: client, since: now, seen: now, connections: 1))
        }
    }

    public mutating func disconnect(_ id: String, now: Double) {
        guard let i = queue.firstIndex(where: { $0.client.id == id }) else { return }
        queue[i].connections = max(0, queue[i].connections - 1)
        queue[i].seen = now
    }

    /// The lease, if it is this client's or its turn has come.
    public mutating func claim(_ id: String, now: Double) -> Lease? {
        if holds(id) { return lease }
        guard lease == nil, takenOverAt == nil,
              let next = queue.first(where: { $0.connections > 0 || now - $0.seen < timeouts.turn }),
              next.client.id == id
        else { return nil }
        queue.removeAll { $0.client.id == id }
        generation += 1
        lease = Lease(client: next.client, generation: generation, since: now, lastUsed: now)
        return lease
    }

    // MARK: working

    /// False when the lease is gone or the human has the phone: the step must not run.
    public mutating func begin(_ id: String, generation: UInt64, step: String, now: Double) -> Bool {
        guard takenOverAt == nil, holds(id), lease?.generation == generation else { return false }
        lease?.steps.append(Step(name: step, since: now))
        return true
    }

    public mutating func end(_ id: String, generation: UInt64, step: String, now: Double) {
        guard holds(id), lease?.generation == generation else { return }
        if let i = lease?.steps.firstIndex(where: { $0.name == step }) { lease?.steps.remove(at: i) }
        lease?.lastUsed = now
    }

    public mutating func release(_ id: String) {
        queue.removeAll { $0.client.id == id }
        if holds(id) { lease = nil }
    }

    /// Frees the phone regardless of a running step; its old generation can no longer act.
    public mutating func evict(why: String) {
        if let lease { lost[lease.client.id] = why }
        lease = nil
    }

    public mutating func takeLossReason(_ id: String) -> String? { lost.removeValue(forKey: id) }

    // MARK: human

    /// A deliberate pause lasts until `handBack`, also when a touch had started it.
    public mutating func takeOver(now: Double) {
        if takenOverAt == nil { takenOverAt = now }
        resumeAt = nil
    }

    /// Somebody touched the phone itself.
    public mutating func touched(now: Double) {
        if takenOverAt == nil {
            takenOverAt = now
        } else if resumeAt == nil {
            return
        }
        resumeAt = now + timeouts.afterTouch
    }

    public mutating func handBack(now: Double) {
        guard let start = takenOverAt else { return }
        let pause = now - start
        takenOverAt = nil
        resumeAt = nil
        lease?.lastUsed += pause
        if let steps = lease?.steps {
            lease?.steps = steps.map { Step(name: $0.name, since: $0.since + pause) }
        }
        for i in queue.indices {
            // Someone who joined during the pause has only waited since then.
            let shift = min(pause, now - queue[i].since)
            queue[i].since += shift
            queue[i].seen = min(now, queue[i].seen + shift)
        }
    }

    // MARK: timeouts

    public mutating func expire(now: Double, alive: (Client) -> Bool) {
        if let resumeAt, now >= resumeAt { handBack(now: now) }
        queue.removeAll { !alive($0.client) || (takenOverAt == nil && $0.connections == 0 && now - $0.seen > timeouts.place) }
        guard let lease else { return }
        if !alive(lease.client) { return evict(why: "its process ended") }
        guard takenOverAt == nil else { return }
        if let oldest = lease.steps.map(\.since).min() {
            if now - oldest > timeouts.step { evict(why: "a step ran longer than \(Int(timeouts.step))s") }
            return
        }
        if now - lease.lastUsed > (queue.isEmpty ? timeouts.idleAlone : timeouts.idleContended) {
            evict(why: "idle for \(Int(now - lease.lastUsed))s")
        } else if let first = queue.first, now - first.since > timeouts.maxContended {
            evict(why: "time limit, others waited \(Int(now - first.since))s")
        }
    }
}
