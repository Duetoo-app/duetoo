import XCTest
@testable import DuetooCore

/// T-24-03: fragment assembly and fragmentation.
final class CastFrameAssemblerTests: XCTestCase {
    func test_inOrderSingleFragment() {
        var assembler = CastFrameAssembler()
        assembler.noteConfig(seq: 1)
        let header = CastFrameHeader(
            configSeq: 1,
            frameSeq: 0,
            ptsMs: 0,
            frameFlags: [.key, .last],
            fragIndex: 0
        )
        let outcome = assembler.push(header: header, data: Data([1, 2, 3]))
        guard case .frame(let unit) = outcome else {
            return XCTFail("expected frame")
        }
        XCTAssertEqual(unit.data, Data([1, 2, 3]))
        XCTAssertTrue(unit.isKey)
    }

    func test_multiFragmentAndExactlyTwoMillion() throws {
        var assembler = CastFrameAssembler()
        assembler.noteConfig(seq: 1)
        let payload = Data(count: 2_000_000)
        let parts = try XCTUnwrap(
            CastFrameFragmenter.fragments(
                configSeq: 1,
                frameSeq: 0,
                ptsMs: 5,
                isKey: true,
                accessUnit: payload
            )
        )
        XCTAssertEqual(parts.count, 123)
        var last: CastFrameAssembler.Outcome = .needMore
        for (header, data) in parts {
            last = assembler.push(header: header, data: data)
        }
        guard case .frame(let unit) = last else {
            return XCTFail("expected assembled frame")
        }
        XCTAssertEqual(unit.data.count, 2_000_000)
    }

    func test_gapRepeatOversizeWrongConfigNonKeyJump() {
        var assembler = CastFrameAssembler()
        assembler.noteConfig(seq: 1)
        _ = assembler.push(
            header: CastFrameHeader(
                configSeq: 1, frameSeq: 0, ptsMs: 0,
                frameFlags: [.key], fragIndex: 0
            ),
            data: Data([1])
        )
        XCTAssertEqual(
            assembler.push(
                header: CastFrameHeader(
                    configSeq: 1, frameSeq: 0, ptsMs: 0,
                    frameFlags: [.key, .last], fragIndex: 2
                ),
                data: Data([2])
            ),
            .violation(.gap)
        )

        assembler.noteConfig(seq: 1)
        _ = assembler.push(
            header: CastFrameHeader(
                configSeq: 1, frameSeq: 1, ptsMs: 0,
                frameFlags: [.key], fragIndex: 0
            ),
            data: Data([1])
        )
        _ = assembler.push(
            header: CastFrameHeader(
                configSeq: 1, frameSeq: 1, ptsMs: 0,
                frameFlags: [.key], fragIndex: 1
            ),
            data: Data([2])
        )
        XCTAssertEqual(
            assembler.push(
                header: CastFrameHeader(
                    configSeq: 1, frameSeq: 1, ptsMs: 0,
                    frameFlags: [.key], fragIndex: 1
                ),
                data: Data([3])
            ),
            .violation(.repeatIndex)
        )

        assembler.noteConfig(seq: 1)
        XCTAssertEqual(
            assembler.push(
                header: CastFrameHeader(
                    configSeq: 2, frameSeq: 0, ptsMs: 0,
                    frameFlags: [.key, .last], fragIndex: 0
                ),
                data: Data([1])
            ),
            .violation(.wrongConfigSeq)
        )

        _ = assembler.push(
            header: CastFrameHeader(
                configSeq: 1, frameSeq: 0, ptsMs: 0,
                frameFlags: [.key, .last], fragIndex: 0
            ),
            data: Data([1])
        )
        XCTAssertEqual(
            assembler.push(
                header: CastFrameHeader(
                    configSeq: 1, frameSeq: 5, ptsMs: 0,
                    frameFlags: [.last], fragIndex: 0
                ),
                data: Data([2])
            ),
            .violation(.nonKeyJump)
        )
        // KEY jump is accepted.
        guard case .frame = assembler.push(
            header: CastFrameHeader(
                configSeq: 1, frameSeq: 5, ptsMs: 0,
                frameFlags: [.key, .last], fragIndex: 0
            ),
            data: Data([3])
        ) else {
            return XCTFail("key jump should succeed")
        }
    }

    func test_fragmenterSizes() {
        XCTAssertEqual(
            CastFrameFragmenter.fragments(
                configSeq: 1, frameSeq: 0, ptsMs: 0, isKey: true,
                accessUnit: Data([1])
            )?.count,
            1
        )
        XCTAssertEqual(
            CastFrameFragmenter.fragments(
                configSeq: 1, frameSeq: 0, ptsMs: 0, isKey: true,
                accessUnit: Data(count: 16_384)
            )?.count,
            1
        )
        XCTAssertEqual(
            CastFrameFragmenter.fragments(
                configSeq: 1, frameSeq: 0, ptsMs: 0, isKey: true,
                accessUnit: Data(count: 16_385)
            )?.count,
            2
        )
        XCTAssertNil(
            CastFrameFragmenter.fragments(
                configSeq: 1, frameSeq: 0, ptsMs: 0, isKey: true,
                accessUnit: Data(count: 2_000_001)
            )
        )
    }

    func test_noAllocationBeforeValidationOversizeFragment() {
        var assembler = CastFrameAssembler()
        assembler.noteConfig(seq: 1)
        XCTAssertEqual(
            assembler.push(
                header: CastFrameHeader(
                    configSeq: 1, frameSeq: 0, ptsMs: 0,
                    frameFlags: [.key, .last], fragIndex: 0
                ),
                data: Data(count: 16_385)
            ),
            .violation(.oversize)
        )
    }
}
