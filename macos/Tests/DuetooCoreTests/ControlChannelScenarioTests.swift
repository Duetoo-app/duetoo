import XCTest
@testable import DuetooCore

/// Drives `ControlChannel` with `protocol/fixtures/control-scenarios-v1.json`.
/// The Kotlin port interprets the same file, so both are pinned to one behavior.
final class ControlChannelScenarioTests: XCTestCase {
    func test_everyScenarioProducesTheExactActions() throws {
        let root = try Self.loadScenarios()
        let scenarios = try XCTUnwrap(root["scenarios"] as? [[String: Any]])
        XCTAssertGreaterThan(scenarios.count, 30)
        for scenario in scenarios {
            ScenarioRun(scenario).run()
        }
    }

    static func loadScenarios() throws -> [String: Any] {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent(
                "protocol/fixtures/control-scenarios-v1.json"
            )
            if FileManager.default.fileExists(atPath: candidate.path) {
                let json = try JSONSerialization.jsonObject(
                    with: Data(contentsOf: candidate)
                )
                return json as? [String: Any] ?? [:]
            }
            dir = dir.deletingLastPathComponent()
        }
        throw NSError(domain: "scenarios", code: 1)
    }
}

private final class ScenarioRun {
    private let name: String
    private let steps: [[String: Any]]
    private let channel: ControlChannel
    private var denied = Set<UInt16>()

    init(_ scenario: [String: Any]) {
        name = scenario.str("name")
        steps = scenario["steps"] as? [[String: Any]] ?? []
        let isHost = scenario.str("side") == "host"
        let castRole: CapabilityRoles = isHost ? [.receive] : [.send]
        let local = CapsMessage(entries: [
            .core(),
            CapabilityEntry(id: 0x10, maxRevision: 1, roles: [.send, .receive]),
            CapabilityEntry(id: 0x11, maxRevision: 1, roles: [.send, .receive]),
            CapabilityEntry(id: 0x30, maxRevision: 1, roles: castRole)
        ])
        channel = ControlChannel(
            side: isHost ? .host : .device,
            localCaps: local
        )
        channel.policyAllows = { [unowned self] capability, _ in
            !self.denied.contains(capability)
        }
    }

    func run() {
        for (index, step) in steps.enumerated() {
            let repeats = step["repeat"] as? Int ?? 1
            for _ in 0..<repeats {
                perform(step, label: "\(name)#\(index)")
            }
        }
    }

    private func perform(_ step: [String: Any], label: String) {
        let now = step.int("at")
        var lines: [String] = []
        switch step.str("op") {
        case "start": channel.start(now: now)
        case "recv": channel.receive(Self.message(step)!.encode(), now: now)
        case "recvRaw": channel.receive(step.hex("hex"), now: now)
        case "send":
            lines.append(Self.render(channel.send(Self.message(step)!, now: now)))
        case "tick": channel.tick(now: now)
        case "ping": channel.sendPing(token: UInt32(step.int("token")))
        case "alloc": lines.append("id \(channel.allocateStreamId())")
        case "consumed":
            channel.consumed(streamId: UInt32(step.int("stream")), bytes: UInt32(step.int("bytes")))
        case "grant":
            channel.grantCredit(streamId: UInt32(step.int("stream")), bytes: UInt32(step.int("bytes")))
        case "closeStream": channel.closeStream(UInt32(step.int("stream")))
        case "reset":
            channel.resetStream(UInt32(step.int("stream")), code: UInt16(step.int("code")))
        case "resetCapability":
            channel.resetStreams(
                capabilityId: UInt16(step.int("cap")),
                code: UInt16(step.int("code"))
            )
        case "policy":
            denied = Set((step["deny"] as? [Int] ?? []).map { UInt16($0) })
        case "streamClass":
            let realtime = channel.streamIsRealtime(UInt32(step.int("stream")))
            lines.append(realtime.map { $0 ? "realtime" : "normal" } ?? "none")
        default: XCTFail("unknown op in \(label)")
        }
        lines += channel.drain().map(Self.render)
        let expected = step["expect"] as? [String] ?? []
        XCTAssertEqual(lines, expected, label)
        if let violations = step["violations"] as? Int {
            XCTAssertEqual(channel.violationCount(now: now), violations, label)
        }
    }

    static func message(_ step: [String: Any]) -> ControlMessage? {
        guard let json = step["msg"] as? [String: Any] else { return nil }
        let body = json["len"].flatMap { $0 as? Int }.map { Data(count: $0) }
            ?? json.hex("hex")
        return ControlMessage(
            flags: ControlFlags(rawValue: UInt8(json.int("flags"))),
            capabilityId: UInt16(json.int("cap")),
            messageType: UInt16(json.int("type")),
            streamId: UInt32(json.int("stream")),
            body: body
        )
    }

    static func render(_ result: ControlSendResult) -> String {
        switch result {
        case .queued: return "queued"
        case .unavailable(let reason): return "unavailable:\(reason.rawValue)"
        }
    }

    static func hex4(_ value: UInt16) -> String {
        "0x" + String(format: "%04x", value)
    }

    static func render(_ action: ControlAction) -> String {
        switch action {
        case .send(let message): return "send " + describeOutbound(message)
        case .deliver(let message):
            return "deliver cap=\(message.capabilityId) type=\(message.messageType) "
                + "s=\(message.streamId) f=\(message.flags.rawValue) len=\(message.body.count)"
        case .pong(let token): return "pong \(token)"
        case .peerError(let body, let streamId):
            return "peerError \(hex4(body.code)) s=\(streamId) "
                + "cap=\(body.refCapability) type=\(body.refType)"
        case .streamReset(let id, _, let code, let origin):
            return "reset s=\(id) \(hex4(code)) \(origin == .local ? "local" : "remote")"
        case .negotiated(let negotiation):
            return "negotiated " + negotiation.capabilities.keys.sorted()
                .map(String.init).joined(separator: ",")
        case .stateChanged(let state): return "state \(describe(state))"
        }
    }

    static func describe(_ state: ControlChannelState) -> String {
        switch state {
        case .off: return "off"
        case .awaitPeerCaps: return "awaitPeerCaps"
        case .ready: return "ready"
        case .failed(let failure): return "failed(\(failure))"
        }
    }

    static func describeOutbound(_ message: ControlMessage) -> String {
        guard message.capabilityId == ControlCapabilityId.core else {
            return "msg cap=\(message.capabilityId) type=\(message.messageType) "
                + "s=\(message.streamId) f=\(message.flags.rawValue) len=\(message.body.count)"
        }
        switch message.messageType {
        case CoreMessageType.caps: return "caps"
        case CoreMessageType.ping: return "ping \(ControlCoreBody.token(message.body) ?? 0)"
        case CoreMessageType.pong: return "pong \(ControlCoreBody.token(message.body) ?? 0)"
        case CoreMessageType.error:
            let body = ControlErrorBody.decode(message.body)
            return "error \(hex4(body?.code ?? 0)) s=\(message.streamId) "
                + "ref=\(body?.refCapability ?? 0)/\(body?.refType ?? 0)"
        case CoreMessageType.credit:
            return "credit s=\(message.streamId) \(ControlCoreBody.credit(message.body) ?? 0)"
        case CoreMessageType.streamReset:
            return "reset s=\(message.streamId) \(hex4(ControlCoreBody.code(message.body) ?? 0))"
        default: return "close s=\(message.streamId)"
        }
    }
}
