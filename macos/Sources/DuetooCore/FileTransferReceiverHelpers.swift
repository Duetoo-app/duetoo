import Foundation

extension FileTransferReceiver {
    func decline(
        streamId: UInt32,
        code: UInt16,
        now: Int,
        recordDecline: Bool
    ) -> [Outbound] {
        if let current = active, current.streamId == streamId {
            batch.close(deviceId: deviceId, batchId: current.offer.batchId)
            active = nil
        }
        pendingOffers.removeAll { $0.streamId == streamId }
        if recordDecline {
            recentDeclines.append(now)
            pruneDeclines(now: now)
            if recentDeclines.count >= FileTransferLimits.declinesBeforeBlock {
                rateLimited = true
            }
        }
        lastResultCode = code
        return [.decline(FileDecline(code: code), streamId: streamId)]
    }

    func fail(_ current: Active, code: UInt16, now: Int) -> [Outbound] {
        _ = now
        let deletePartial = [
            FileTransferErrorCode.hashMismatch,
            FileTransferErrorCode.sizeMismatch,
            FileTransferErrorCode.batchViolation,
            ControlErrorCode.cancelledByUser,
            ControlErrorCode.permissionRevoked
        ].contains(code)
        if deletePartial {
            sink.abort()
            journal.remove(transferId: current.offer.transferId)
        }
        lastResultCode = code
        active = nil
        return [.result(FileResult(code: code), streamId: current.streamId)]
    }

    func pruneDeclines(now: Int) {
        recentDeclines = recentDeclines.filter {
            now - $0 < FileTransferLimits.declineWindowMs
        }
    }

    func upsertJournal(_ current: Active, now: Int) {
        journal.upsert(
            FileTransferJournalEntry(
                deviceId: deviceId,
                transferId: current.offer.transferId,
                batchId: current.offer.batchId,
                batchIndex: current.offer.batchIndex,
                batchCount: current.offer.batchCount,
                batchTotalSize: current.offer.batchTotalSize,
                sanitizedName: current.sanitizedName,
                fileSize: current.offer.fileSize,
                bytesDurable: sink.durableOffset,
                createdAtMs: now
            )
        )
        lastDurableJournalMs = now
        lastDurableJournalBytes = sink.durableOffset
    }

    func maybeJournal(_ current: Active, now: Int) {
        let durable = sink.durableOffset
        let bytesDelta = durable &- lastDurableJournalBytes
        let timeDelta = now - lastDurableJournalMs
        guard bytesDelta >= FileTransferLimits.durableJournalIntervalBytes
            || timeDelta >= FileTransferLimits.durableJournalIntervalMs
        else { return }
        upsertJournal(current, now: now)
    }
}
