package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Spec 029 slice 5: T-29-11 (Kotlin half) and T-29-23. */
class SendSchedulerTest {
    private val idle = ControlLinkHealth.IDLE
    private var scheduler = SendScheduler()

    @Before
    fun setUp() {
        scheduler = SendScheduler()
    }

    private fun item(id: Int, sendClass: SendClass, bytes: Int = 100, at: Long = 0, expiresAfter: Long? = null) =
        ScheduledSend(id, sendClass, bytes, at, expiresAfter)

    private fun drainIds(now: Long, health: ControlLinkHealth = idle): List<Int> {
        val ids = ArrayList<Int>()
        while (true) ids.add((scheduler.dequeue(now, health) ?: break).id)
        return ids
    }

    @Test
    fun strictPriorityAcrossClassesAndFifoWithinAClass() {
        listOf(
            1 to SendClass.BULK,
            2 to SendClass.INTERACTIVE,
            3 to SendClass.REALTIME,
            4 to SendClass.TOUCH,
            5 to SendClass.LEGACY_CONTROL,
            6 to SendClass.INTERACTIVE,
            7 to SendClass.REALTIME
        ).forEach { (id, sendClass) -> assertTrue(scheduler.enqueue(item(id, sendClass))) }
        assertEquals(listOf(5, 4, 3, 7, 2, 6, 1), drainIds(1))
        assertTrue(scheduler.isEmpty)
    }

    @Test
    fun bulkIsHeldAtTheHighWaterMark() {
        scheduler.enqueue(item(1, SendClass.BULK))
        val high = SendSchedulerConfig().highWaterBytes
        assertNull(scheduler.dequeue(1, idle.copy(bytesInFlight = high)))
        assertEquals(1, scheduler.dequeue(1, idle.copy(bytesInFlight = high - 1))?.id)
    }

    @Test
    fun interactiveAndRealtimeAreNotGatedByHighWaterOrVideoHealth() {
        scheduler.enqueue(item(1, SendClass.INTERACTIVE))
        scheduler.enqueue(item(2, SendClass.REALTIME))
        val busy = idle.copy(bytesInFlight = 10_000_000, oldestUnconfirmedVideoSendAge = 10_000)
        assertEquals(listOf(2, 1), drainIds(1, busy))
    }

    @Test
    fun bulkRecordsOverTheCapAreRefusedAtEnqueue() {
        assertTrue(scheduler.enqueue(item(1, SendClass.BULK, bytes = 32 * 1024)))
        assertFalse(scheduler.enqueue(item(2, SendClass.BULK, bytes = 32 * 1024 + 1)))
        assertEquals(1, scheduler.waitingCount)
    }

    @Test
    fun bulkIsHeldWhenTheOldestVideoSendIsStalled() {
        scheduler.enqueue(item(1, SendClass.BULK))
        val threshold = idle.videoStallThreshold
        assertNull(scheduler.dequeue(1, idle.copy(oldestUnconfirmedVideoSendAge = threshold)))
        assertEquals(1, scheduler.dequeue(1, idle.copy(oldestUnconfirmedVideoSendAge = threshold - 1))?.id)
    }

    @Test
    fun bulkTurnIsAskedOnlyAfterLocalGatingPasses() {
        scheduler.enqueue(item(1, SendClass.BULK))
        var asked = 0
        assertNull(
            scheduler.dequeue(1, idle.copy(bytesInFlight = 1_000_000)) {
                asked++
                true
            }
        )
        assertEquals(0, asked)
        assertNull(
            scheduler.dequeue(1, idle) {
                asked++
                false
            }
        )
        assertEquals(1, asked)
        assertEquals(1, scheduler.waitingCount)
        assertEquals(1, scheduler.dequeue(1, idle) { true }?.id)
    }

    @Test
    fun p3GuardAllowsOneInteractiveItemPer100msUnderABusyRealtimeQueue() {
        (100 until 140).forEach { scheduler.enqueue(item(it, SendClass.REALTIME)) }
        scheduler.enqueue(item(1, SendClass.INTERACTIVE))
        scheduler.enqueue(item(2, SendClass.INTERACTIVE))
        assertEquals(100, scheduler.dequeue(99, idle)?.id)
        assertEquals(1, scheduler.dequeue(100, idle)?.id)
        assertEquals(101, scheduler.dequeue(150, idle)?.id)
        assertEquals(102, scheduler.dequeue(199, idle)?.id)
        assertEquals(2, scheduler.dequeue(200, idle)?.id)
    }

    @Test
    fun bulkStarvationGuardGrantsOneRecordPer250msWhenRealtimeIsFresh() {
        scheduler.enqueue(item(100, SendClass.REALTIME, at = 250))
        scheduler.enqueue(item(101, SendClass.REALTIME, at = 250))
        scheduler.enqueue(item(1, SendClass.BULK, at = 0))
        scheduler.enqueue(item(2, SendClass.BULK, at = 0))
        assertEquals(100, scheduler.dequeue(249, idle)?.id)
        assertEquals(1, scheduler.dequeue(250, idle)?.id)
        assertEquals(101, scheduler.dequeue(300, idle)?.id)
        scheduler.enqueue(item(110, SendClass.REALTIME, at = 500))
        assertEquals(2, scheduler.dequeue(500, idle)?.id)
    }

    @Test
    fun bulkStarvationGuardDoesNotFireWhenRealtimeItselfIsWaitingLong() {
        scheduler.enqueue(item(100, SendClass.REALTIME, at = 0))
        scheduler.enqueue(item(1, SendClass.BULK, at = 0))
        assertEquals(100, scheduler.dequeue(300, idle)?.id)
    }

    @Test
    fun sealingHappensAtDequeueSoCounterOrderEqualsWireOrder() {
        scheduler.enqueue(item(30, SendClass.INTERACTIVE))
        scheduler.enqueue(item(10, SendClass.REALTIME))
        scheduler.enqueue(item(20, SendClass.LEGACY_CONTROL))
        var counter = 0
        val sealed = ArrayList<Pair<Int, Int>>()
        val wire = scheduler.drain(1, idle) { send ->
            counter++
            sealed.add(send.id to counter)
            send.id
        }
        assertEquals(listOf(20, 10, 30), wire)
        assertEquals(wire, sealed.map { it.first })
        assertEquals(listOf(1, 2, 3), sealed.map { it.second })
    }

    @Test
    fun expiredItemsAreDroppedBeforeSealingAndConsumeNoCounter() {
        scheduler.enqueue(item(1, SendClass.INTERACTIVE, at = 0, expiresAfter = 50))
        scheduler.enqueue(item(2, SendClass.INTERACTIVE, at = 0))
        var counter = 0
        val wire = scheduler.drain(60, idle) { send ->
            counter++
            send.id
        }
        assertEquals(listOf(2), wire)
        assertEquals(1, counter)
        assertEquals(1, scheduler.expiredCount)
    }

    @Test
    fun drainLimitAndDecliningSealerBehave() {
        (1..5).forEach { scheduler.enqueue(item(it, SendClass.INTERACTIVE)) }
        assertEquals(listOf(1, 2), scheduler.drain(1, idle, limit = 2) { it.id })
        assertEquals(listOf(4, 5), scheduler.drain(1, idle) { if (it.id == 3) null else it.id })
    }

    private fun classify(
        message: ControlMessage,
        priority: ControlPriority? = ControlPriority.INTERACTIVE,
        streamClass: SendClass? = null,
        realtimeStreamOpen: Boolean = false
    ) = SendClassifier.classify(message, priority, streamClass, realtimeStreamOpen)

    @Test
    fun realtimeFlagIsHonoredOnlyForARealtimeDescriptor() {
        val realtime = ControlMessage(ControlFlags.REALTIME, 0x10, 1, 2)
        assertEquals(SendClass.REALTIME, classify(realtime, ControlPriority.REALTIME))
        assertEquals(SendClass.INTERACTIVE, classify(realtime, ControlPriority.INTERACTIVE))
        val flow = ControlMessage(ControlFlags.REALTIME or ControlFlags.FLOW_CONTROLLED, 0x10, 1, 2)
        assertEquals(SendClass.REALTIME, classify(flow, ControlPriority.REALTIME))
        assertEquals(SendClass.BULK, classify(flow, ControlPriority.BULK))
    }

    @Test
    fun flowControlledWithoutRealtimeIsBulkAndPlainMessagesAreInteractive() {
        val flow = ControlMessage(ControlFlags.FLOW_CONTROLLED, 0x10, 1, 2)
        assertEquals(SendClass.BULK, classify(flow, ControlPriority.BULK))
        assertEquals(SendClass.INTERACTIVE, classify(ControlMessage(0, 0x10, 1, 0), ControlPriority.BULK))
    }

    @Test
    fun coreMessagesNamingAStreamFollowThatStreamsClass() {
        listOf(ControlMessage.credit(4, 10), ControlMessage.streamReset(4, 1), ControlMessage.streamClose(4))
            .forEach {
                assertEquals(SendClass.BULK, classify(it, null, SendClass.BULK))
                assertEquals(SendClass.REALTIME, classify(it, null, SendClass.REALTIME))
                assertEquals(SendClass.INTERACTIVE, classify(it, null, null))
            }
    }

    @Test
    fun endStreamOnBulkCapabilityStaysBulkSoFinishNeverOvertakesData() {
        val finish = ControlMessage(ControlFlags.END_STREAM, 0x10, 6, 2)
        assertEquals(SendClass.BULK, classify(finish, ControlPriority.BULK))
        assertEquals(SendClass.BULK, classify(finish, null, SendClass.BULK))
        assertEquals(SendClass.INTERACTIVE, classify(finish, ControlPriority.INTERACTIVE))
    }

    @Test
    fun connectionCreditIsRealtimeOnlyWhileARealtimeStreamIsOpen() {
        val credit = ControlMessage.credit(0, 10)
        assertEquals(SendClass.REALTIME, classify(credit, null, realtimeStreamOpen = true))
        assertEquals(SendClass.INTERACTIVE, classify(credit, null, realtimeStreamOpen = false))
        assertEquals(SendClass.INTERACTIVE, classify(ControlMessage.ping(1), null))
    }

    @Test
    fun snapshotFollowsVideoSendAndConfirmEvents() {
        val ledger = SendAccountingLedger()
        assertNull(ControlLinkHealth.from(ledger, 0).oldestUnconfirmedVideoSendAge)
        val first = ledger.didHandOff(1_000, SendKind.VIDEO, 100)
        val second = ledger.didHandOff(2_000, SendKind.VIDEO, 140)
        var health = ControlLinkHealth.from(ledger, 200)
        assertEquals(100L, health.oldestUnconfirmedVideoSendAge)
        assertEquals(3_000, health.bytesInFlight)
        ledger.didConfirm(first)
        health = ControlLinkHealth.from(ledger, 200)
        assertEquals(60L, health.oldestUnconfirmedVideoSendAge)
        ledger.didConfirm(second)
        ledger.didConfirm(12345)
        health = ControlLinkHealth.from(ledger, 200)
        assertNull(health.oldestUnconfirmedVideoSendAge)
        assertEquals(0, health.bytesInFlight)
    }

    @Test
    fun bulkBytesAndWriterQueueAgeAreTracked() {
        val ledger = SendAccountingLedger()
        val bulk = ledger.didHandOff(30_000, SendKind.BULK, 0)
        ledger.didHandOff(500, SendKind.OTHER, 0)
        val health = ControlLinkHealth.from(ledger, 10, videoStallThreshold = 250)
        assertEquals(30_500, health.bytesInFlight)
        assertEquals(30_000, health.bulkBytesInFlight)
        assertEquals(250L, health.videoStallThreshold)
        ledger.didConfirm(bulk)
        assertEquals(0, ControlLinkHealth.from(ledger, 10).bulkBytesInFlight)
        assertNull(ControlLinkHealth.from(ledger, 0).writerQueueAge)
        val queued = ledger.didQueue(10)
        ledger.didQueue(30)
        assertEquals(40L, ControlLinkHealth.from(ledger, 50).writerQueueAge)
        ledger.didWrite(queued)
        assertEquals(20L, ControlLinkHealth.from(ledger, 50).writerQueueAge)
    }
}
