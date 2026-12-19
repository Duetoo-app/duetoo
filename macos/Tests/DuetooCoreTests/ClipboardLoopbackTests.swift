import XCTest
@testable import DuetooCore

/// Mac engine and a peer engine joined through real codecs (T-22-10).
final class ClipboardLoopbackTests: XCTestCase {
    func test_copyOnAAppliedOnBNoPingPong() {
        var macIds: UInt64 = 1_000
        var peerIds: UInt64 = 2_000
        let mac = ClipboardSyncEngine(
            permission: .control,
            clipIdGenerator: {
                defer { macIds += 1 }
                return macIds
            }
        )
        let peer = ClipboardSyncEngine(
            config: ClipboardSyncEngine.Config(requireControlToAccept: false),
            permission: .control,
            clipIdGenerator: {
                defer { peerIds += 1 }
                return peerIds
            }
        )
        _ = mac.handle(
            .sessionReady(localState: [.sending, .accepting], peerMaxTextBytes: 32_000)
        )
        _ = peer.handle(
            .sessionReady(localState: [.sending, .accepting], peerMaxTextBytes: 32_000)
        )
        _ = mac.handle(.peerState([.sending, .accepting]))
        _ = peer.handle(.peerState([.sending, .accepting]))

        // Baselines
        _ = mac.handle(
            .localChange(
                changeCount: 1,
                types: PasteboardTypeSnapshot(
                    types: [ClipboardPasteboardType.utf8PlainText]
                ),
                text: Data("old".utf8),
                marker: nil,
                now: 0
            )
        )
        _ = peer.handle(
            .localChange(
                changeCount: 1,
                types: PasteboardTypeSnapshot(
                    types: [ClipboardPasteboardType.utf8PlainText]
                ),
                text: Data("old".utf8),
                marker: nil,
                now: 0
            )
        )

        _ = mac.handle(
            .localChange(
                changeCount: 2,
                types: PasteboardTypeSnapshot(
                    types: [ClipboardPasteboardType.utf8PlainText]
                ),
                text: Data("hello".utf8),
                marker: nil,
                now: 10
            )
        )
        let macSend = mac.handle(.tick(now: 400))
        guard case .sendText(let clipId, let flags, let text)? =
            macSend.compactMap({ cmd -> ClipboardCommand? in
                if case .sendText = cmd { return cmd }
                return nil
            }).first
        else {
            return XCTFail("mac should send")
        }

        let wire = ClipboardMessages.encodeText(
            clipId: clipId,
            flags: flags,
            text: text
        )
        let decoded = ClipboardMessages.decodeText(wire)!
        let peerCmds = peer.handle(
            .remoteText(
                clipId: decoded.clipId,
                flags: decoded.flags,
                text: decoded.text,
                streamId: 0,
                now: 410
            )
        )
        XCTAssertTrue(peerCmds.contains { if case .apply = $0 { return true }; return false })
        _ = peer.handle(
            .writeCompleted(
                ClipboardWriteResult(newChangeCount: 2, readBackMatches: true),
                clipId: decoded.clipId,
                text: decoded.text
            )
        )
        // Peer's own write observation must not bounce back.
        let bounce = peer.handle(
            .localChange(
                changeCount: 2,
                types: PasteboardTypeSnapshot(
                    types: [
                        ClipboardPasteboardType.utf8PlainText,
                        ClipboardPasteboardType.duetooClip
                    ]
                ),
                text: decoded.text,
                marker: {
                    var d = Data()
                    d.appendBigEndian(decoded.clipId)
                    return d
                }(),
                now: 420
            )
        )
        XCTAssertFalse(bounce.contains { if case .sendText = $0 { return true }; return false })

        // Simultaneous local copies ⇒ local wins, no ping-pong after long idle.
        _ = mac.handle(
            .localChange(
                changeCount: 3,
                types: PasteboardTypeSnapshot(
                    types: [ClipboardPasteboardType.utf8PlainText]
                ),
                text: Data("mac-local".utf8),
                marker: nil,
                now: 1_000
            )
        )
        _ = peer.handle(
            .localChange(
                changeCount: 3,
                types: PasteboardTypeSnapshot(
                    types: [ClipboardPasteboardType.utf8PlainText]
                ),
                text: Data("peer-local".utf8),
                marker: nil,
                now: 1_000
            )
        )
        let midMac = mac.handle(
            .remoteText(
                clipId: 9_001,
                flags: 0,
                text: Data("peer-local".utf8),
                streamId: 0,
                now: 1_050
            )
        )
        XCTAssertEqual(
            midMac,
            [.reply(clipId: 9_001, result: .superseded, streamId: 0)]
        )
        for t in stride(from: 1_100, through: 100_000, by: 500) {
            let a = mac.handle(.tick(now: t))
            let b = peer.handle(.tick(now: t))
            let sends = (a + b).filter { if case .sendText = $0 { return true }; return false }
            // At most one send each for their pending locals; no oscillation.
            XCTAssertLessThanOrEqual(sends.count, 2)
        }
    }
}
