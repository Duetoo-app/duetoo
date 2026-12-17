package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.AuthFrames
import com.dutoo.dutoo.protocol.ClientAuthState
import com.dutoo.dutoo.protocol.DevicePermission
import com.dutoo.dutoo.protocol.PairingUiState
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

class SessionHolderTest {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
    private val time = FakeTime()
    private val transports = mutableListOf<FakeTransport>()
    private var createFailure: Throwable? = null
    private var factoryGate: CompletableDeferred<Unit>? = null
    private lateinit var holder: SessionHolder

    private val endpoint = SessionEndpoint("192.168.1.20:7100")
    private val hello = HelloMessage(3, 1280, 800, 240, listOf(AvcProfile(100, 31)))
    private val config = HandshakeReply.Config(1920, 1080, 100, 31, 60)

    @Before
    fun setUp() {
        holder = SessionHolder(
            scope = scope,
            transportFactory = { _ ->
                factoryGate?.await()
                createFailure?.let { throw it }
                FakeTransport().also { transports += it }
            },
            clock = time,
            scheduler = time
        )
    }

    @After
    fun tearDown() {
        scope.cancel()
    }

    private fun streaming(observer: RecordingObserver? = null): FakeTransport {
        holder.connect(endpoint, hello)
        val transport = transports.last()
        observer?.let { holder.attach(it) }
        transport.pairingUi(approvedUi())
        transport.configured(config)
        return transport
    }

    private fun approvedUi(permission: Int = DevicePermission.VIEW_ONLY, mode: Int? = null) =
        PairingUiState(
            state = ClientAuthState.Approved,
            permission = permission,
            displayMode = mode
        )

    // ---- state machine -------------------------------------------------

    @Test
    fun startsIdle() {
        assertEquals(SessionState.Idle, holder.state)
    }

    @Test
    fun connectMovesThroughConnectingAuthenticatingStreaming() {
        holder.connect(endpoint, hello)
        assertEquals(SessionState.Connecting(endpoint), holder.state)
        assertEquals(1, transports.size)
        assertEquals(hello, transports.single().helloSeen)

        val connecting = PairingUiState(state = ClientAuthState.Connecting)
        transports.single().pairingUi(connecting)
        assertEquals(SessionState.Authenticating(endpoint, connecting), holder.state)

        transports.single().pairingUi(approvedUi(DevicePermission.CONTROL, 1))
        transports.single().configured(config)
        assertEquals(
            SessionState.Streaming(endpoint, config, DevicePermission.CONTROL, 1),
            holder.state
        )
    }

    @Test
    fun streamingFollowsLaterPermissionAndModeUpdates() {
        val transport = streaming()
        transport.pairingUi(approvedUi(DevicePermission.CONTROL, AuthFrames.DisplayMode.EXTEND))
        assertEquals(
            SessionState.Streaming(
                endpoint,
                config,
                DevicePermission.CONTROL,
                AuthFrames.DisplayMode.EXTEND
            ),
            holder.state
        )
    }

    @Test
    fun hostClosingTheTransportEndsTheSession() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        transport.finish()
        assertEquals(SessionState.Ended(SessionEndReason.HostClosed), holder.state)
        assertEquals(listOf<SessionEndReason>(SessionEndReason.HostClosed), observer.ended)
    }

    @Test
    fun transportFailureEndsTheSessionWithItsMessage() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        transport.fail(java.io.IOException("socket reset"))
        assertEquals(SessionState.Ended(SessionEndReason.Failure("socket reset")), holder.state)
        assertEquals(listOf<SessionEndReason>(SessionEndReason.Failure("socket reset")), observer.ended)
    }

    @Test
    fun factoryFailureEndsTheSession() {
        createFailure = IllegalStateException("keystore unavailable")
        holder.connect(endpoint, hello)
        assertEquals(
            SessionState.Ended(SessionEndReason.Failure("keystore unavailable")),
            holder.state
        )
        assertTrue(transports.isEmpty())
    }

    @Test
    fun holderNeverReconnectsOnItsOwn() {
        val transport = streaming()
        transport.finish()
        time.advance(10 * 60_000L)
        assertEquals(1, transports.size)
        assertEquals(SessionState.Ended(SessionEndReason.HostClosed), holder.state)
    }

    @Test
    fun connectAfterEndedStartsAFreshSession() {
        streaming().finish()
        holder.connect(endpoint, hello)
        assertEquals(2, transports.size)
        assertEquals(SessionState.Connecting(endpoint), holder.state)
    }

    @Test
    fun connectToTheSameLiveEndpointReusesTheSession() {
        val first = streaming()
        holder.connect(endpoint, hello)
        assertEquals(1, transports.size)
        assertEquals(0, first.disconnects.get())
        assertTrue(holder.state is SessionState.Streaming)
    }

    @Test
    fun connectToAnotherEndpointReplacesTheSession() {
        val first = streaming()
        val other = SessionEndpoint("192.168.1.99:7100")
        holder.connect(other, hello)
        assertEquals(1, first.disconnects.get())
        assertEquals(2, transports.size)
        assertEquals(SessionState.Connecting(other), holder.state)
        // The replaced transport finishing late must not end the new session.
        first.finish()
        assertEquals(SessionState.Connecting(other), holder.state)
    }

    @Test
    fun transportCreatedAfterTheSessionWasEndedIsDiscarded() {
        val gate = CompletableDeferred<Unit>()
        factoryGate = gate
        holder.connect(endpoint, hello)
        holder.disconnect()
        assertTrue(transports.isEmpty())
        gate.complete(Unit)
        val late = transports.single()
        assertEquals(1, late.disconnects.get())
        assertEquals(SessionState.Ended(SessionEndReason.UserDisconnect), holder.state)
    }

    @Test
    fun transportCreatedAfterAReplacementIsDiscarded() {
        val gate = CompletableDeferred<Unit>()
        factoryGate = gate
        holder.connect(endpoint, hello)
        val other = SessionEndpoint("192.168.1.99:7100")
        holder.connect(other, hello)
        gate.complete(Unit)
        assertEquals(2, transports.size)
        assertEquals(SessionState.Connecting(other), holder.state)
        assertEquals(1, transports[0].disconnects.get())
        assertEquals(0, transports[1].disconnects.get())
    }

    @Test
    fun cancellingTheHolderScopeDoesNotReportAFailure() {
        factoryGate = CompletableDeferred()
        holder.connect(endpoint, hello)
        scope.cancel()
        assertEquals(SessionState.Connecting(endpoint), holder.state)
    }

    @Test
    fun disconnectWhenIdleDoesNothing() {
        holder.disconnect()
        assertEquals(SessionState.Idle, holder.state)
    }

    @Test
    fun disconnectClosesTransportAndEndsWithUserReason() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        holder.disconnect()
        assertEquals(1, transport.disconnects.get())
        assertEquals(SessionState.Ended(SessionEndReason.UserDisconnect), holder.state)
        assertEquals(listOf<SessionEndReason>(SessionEndReason.UserDisconnect), observer.ended)
    }

    // ---- observer and Activity lifecycle (Spec 011 parity + S0 recreate) ----

    @Test
    fun attachReplaysPairingUiAndConfig() {
        val transport = streaming()
        val observer = RecordingObserver()
        holder.attach(observer)
        assertEquals(listOf(approvedUi()), observer.pairingUis)
        assertEquals(listOf(config), observer.configs)
        assertEquals(0, transport.disconnects.get())
    }

    @Test
    fun attachBeforeConfigReplaysOnlyPairingUi() {
        holder.connect(endpoint, hello)
        val ui = PairingUiState(state = ClientAuthState.Connecting)
        transports.single().pairingUi(ui)
        val observer = RecordingObserver()
        holder.attach(observer)
        assertEquals(listOf(ui), observer.pairingUis)
        assertTrue(observer.configs.isEmpty())
    }

    @Test
    fun attachToEndedSessionDeliversTheEndReason() {
        streaming().finish()
        val observer = RecordingObserver()
        holder.attach(observer)
        assertEquals(listOf<SessionEndReason>(SessionEndReason.HostClosed), observer.ended)
    }

    @Test
    fun attachWhenIdleDeliversNothing() {
        val observer = RecordingObserver()
        holder.attach(observer)
        assertTrue(observer.ended.isEmpty())
        assertTrue(observer.pairingUis.isEmpty())
    }

    @Test
    fun liveCallbacksReachTheAttachedObserver() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        transport.frame(byteArrayOf(1, 2, 3))
        assertEquals(1, observer.frames.size)
        assertEquals(0, holder.droppedVideoFrames)
        assertEquals(listOf(approvedUi()), observer.pairingUis)
        assertEquals(listOf(config), observer.configs)
    }

    @Test
    fun videoFramesAreDroppedWithoutDecodingWhileNoObserverIsAttached() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        holder.detach(observer, dismissed = false)
        transport.frame(byteArrayOf(1))
        transport.frame(byteArrayOf(2))
        assertEquals(2, holder.droppedVideoFrames)
        assertTrue(observer.frames.isEmpty())
        val next = RecordingObserver()
        holder.attach(next)
        transport.frame(byteArrayOf(3))
        assertEquals(1, next.frames.size)
        assertEquals(2, holder.droppedVideoFrames)
    }

    @Test
    fun recreateWithinGraceKeepsTheSession() {
        val old = RecordingObserver()
        val transport = streaming(old)
        holder.detach(old, dismissed = false)
        time.advance(5_000)
        val recreated = RecordingObserver()
        holder.attach(recreated)
        time.advance(60_000)
        assertEquals(0, transport.disconnects.get())
        assertTrue(holder.state is SessionState.Streaming)
        assertEquals(listOf(config), recreated.configs)
    }

    @Test
    fun detachedForGraceClosesTheSession() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        holder.detach(observer, dismissed = false)
        time.advance(SessionLeasePolicy.DETACHED_GRACE_MS - 1)
        assertEquals(0, transport.disconnects.get())
        time.advance(1)
        assertEquals(1, transport.disconnects.get())
        assertEquals(SessionState.Ended(SessionEndReason.DetachedGrace), holder.state)
    }

    @Test
    fun observerAttachingAfterGraceCloseLearnsTheSessionEnded() {
        val observer = RecordingObserver()
        streaming(observer)
        holder.detach(observer, dismissed = false)
        time.advance(SessionLeasePolicy.DETACHED_GRACE_MS)
        val returning = RecordingObserver()
        holder.attach(returning)
        assertEquals(listOf<SessionEndReason>(SessionEndReason.DetachedGrace), returning.ended)
    }

    @Test
    fun dismissedWithNoLeaseClosesImmediatelyLikeToday() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        holder.detach(observer, dismissed = true)
        assertEquals(1, transport.disconnects.get())
        assertEquals(SessionState.Ended(SessionEndReason.UiDismissed), holder.state)
    }

    @Test
    fun staleObserverDetachIsIgnored() {
        val old = RecordingObserver()
        val transport = streaming(old)
        val current = RecordingObserver()
        holder.attach(current)
        holder.detach(old, dismissed = true)
        assertEquals(0, transport.disconnects.get())
        transport.frame(byteArrayOf(9))
        assertEquals(1, current.frames.size)
    }

    @Test
    fun dismissalAfterATransientDetachClosesAtOnce() {
        // Swiping the task away from Recents destroys an already-stopped screen.
        val observer = RecordingObserver()
        val transport = streaming(observer)
        holder.detach(observer, dismissed = false)
        holder.detach(observer, dismissed = true)
        assertEquals(1, transport.disconnects.get())
        assertEquals(SessionState.Ended(SessionEndReason.UiDismissed), holder.state)
    }

    @Test
    fun failedPairingUiDoesNotRewriteTheStreamingState() {
        val transport = streaming()
        transport.pairingUi(
            PairingUiState(
                state = ClientAuthState.Failed,
                message = "Disconnected",
                permission = DevicePermission.CONTROL,
                displayMode = AuthFrames.DisplayMode.EXTEND
            )
        )
        assertEquals(
            SessionState.Streaming(endpoint, config, DevicePermission.VIEW_ONLY, null),
            holder.state
        )
    }

    @Test
    fun attachingANewObserverReplacesTheOldOne() {
        val old = RecordingObserver()
        val transport = streaming(old)
        val current = RecordingObserver()
        holder.attach(current)
        transport.frame(byteArrayOf(9))
        assertTrue(old.frames.isEmpty())
        assertEquals(1, current.frames.size)
    }

    @Test
    fun reattachCancelsThePendingGraceTimer() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        holder.detach(observer, dismissed = false)
        assertEquals(1, time.pendingTasks())
        holder.attach(observer)
        assertEquals(0, time.pendingTasks())
        time.advance(SessionLeasePolicy.DETACHED_GRACE_MS * 2)
        assertEquals(0, transport.disconnects.get())
    }

    // ---- leases -----------------------------------------------------------

    @Test
    fun leaseKeepsTheSessionOpenAfterTheScreenFinishes() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        val lease = holder.acquire(SessionLeaseKind.CAST)
        assertEquals(SessionLeaseKind.CAST, lease.kind)
        holder.detach(observer, dismissed = true)
        time.advance(10 * 60_000L)
        assertEquals(0, transport.disconnects.get())
        assertTrue(holder.state is SessionState.Streaming)
    }

    @Test
    fun releasingTheLastLeaseAfterTheScreenFinishedClosesAtOnce() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        val lease = holder.acquire(SessionLeaseKind.TRANSFER)
        holder.detach(observer, dismissed = true)
        lease.release()
        assertEquals(1, transport.disconnects.get())
        assertEquals(SessionState.Ended(SessionEndReason.UiDismissed), holder.state)
    }

    @Test
    fun releasingALeaseWhileTransientlyDetachedStartsTheGraceFromRelease() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        val lease = holder.acquire(SessionLeaseKind.COMPANION)
        holder.detach(observer, dismissed = false)
        time.advance(60_000)
        lease.release()
        assertEquals(0, transport.disconnects.get())
        time.advance(SessionLeasePolicy.DETACHED_GRACE_MS)
        assertEquals(1, transport.disconnects.get())
        assertEquals(SessionState.Ended(SessionEndReason.DetachedGrace), holder.state)
    }

    @Test
    fun releaseIsIdempotentAndOnlyDropsItsOwnClaim() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        val first = holder.acquire(SessionLeaseKind.CAST)
        val second = holder.acquire(SessionLeaseKind.CAST)
        holder.detach(observer, dismissed = true)
        first.release()
        first.release()
        assertEquals(0, transport.disconnects.get())
        second.release()
        assertEquals(1, transport.disconnects.get())
    }

    @Test
    fun acquiringALeaseWhileDetachedCancelsTheGraceTimer() {
        val observer = RecordingObserver()
        val transport = streaming(observer)
        holder.detach(observer, dismissed = false)
        holder.acquire(SessionLeaseKind.TRANSFER)
        assertEquals(0, time.pendingTasks())
        time.advance(SessionLeasePolicy.DETACHED_GRACE_MS * 2)
        assertEquals(0, transport.disconnects.get())
    }

    @Test
    fun userDisconnectClosesEvenWithLeasesHeld() {
        val transport = streaming(RecordingObserver())
        val lease = holder.acquire(SessionLeaseKind.CAST)
        holder.disconnect()
        assertEquals(1, transport.disconnects.get())
        assertEquals(SessionState.Ended(SessionEndReason.UserDisconnect), holder.state)
        lease.release()
        assertEquals(SessionState.Ended(SessionEndReason.UserDisconnect), holder.state)
    }

    @Test
    fun leaseAcquiredWithNoSessionIsHarmless() {
        val lease = holder.acquire(SessionLeaseKind.AUTO)
        lease.release()
        assertEquals(SessionState.Idle, holder.state)
        assertEquals(0, time.pendingTasks())
    }

    // ---- single writer ----------------------------------------------------

    @Test
    fun touchWritesAreSerialised() {
        val transport = streaming()
        val gate = CountDownLatch(1)
        transport.touchGate = gate
        val first = Thread { holder.writeTouch(TouchEvent(TouchEventType.DOWN, 0.1f, 0.1f)) }
        val second = Thread { holder.writeTouch(TouchEvent(TouchEventType.UP, 0.2f, 0.2f)) }
        first.start()
        assertTrue(transport.touchEntered.await(5, TimeUnit.SECONDS))
        second.start()
        Thread.sleep(200)
        assertEquals(1, transport.maxConcurrentTouchWrites.get())
        gate.countDown()
        first.join(5_000)
        second.join(5_000)
        assertEquals(2, transport.touches.size)
        assertEquals(1, transport.maxConcurrentTouchWrites.get())
    }

    @Test
    fun touchWritesGoToTheLiveTransport() {
        val transport = streaming()
        val event = TouchEvent(TouchEventType.MOVE, 0.5f, 0.5f)
        holder.writeTouch(event)
        assertEquals(listOf(event), transport.touches)
    }

    @Test
    fun touchWritesAreIgnoredBeforeStreamingAndAfterEnd() {
        holder.writeTouch(TouchEvent(TouchEventType.DOWN, 0f, 0f))
        holder.connect(endpoint, hello)
        val transport = transports.single()
        holder.writeTouch(TouchEvent(TouchEventType.DOWN, 0f, 0f))
        assertTrue(transport.touches.isEmpty())
        transport.pairingUi(approvedUi())
        transport.configured(config)
        transport.finish()
        holder.writeTouch(TouchEvent(TouchEventType.DOWN, 0f, 0f))
        assertTrue(transport.touches.isEmpty())
    }

    @Test
    fun leaseHandleExposesItsKind() {
        val lease = holder.acquire(SessionLeaseKind.COMPANION)
        assertNotNull(lease)
        assertSame(SessionLeaseKind.COMPANION, lease.kind)
        assertFalse(holder.state is SessionState.Streaming)
    }
}

internal class FakeTime : SessionClock, SessionScheduler {
    private data class Task(val dueAt: Long, val run: () -> Unit, var cancelled: Boolean = false)

    private var now = 1_000L
    private val tasks = mutableListOf<Task>()

    override fun nowMs(): Long = now

    override fun schedule(delayMs: Long, task: () -> Unit): () -> Unit {
        val entry = Task(now + delayMs, task)
        tasks += entry
        return { entry.cancelled = true }
    }

    fun pendingTasks(): Int = tasks.count { !it.cancelled }

    fun advance(ms: Long) {
        now += ms
        while (true) {
            val due = tasks.firstOrNull { !it.cancelled && it.dueAt <= now } ?: break
            tasks.remove(due)
            due.run()
        }
    }
}

internal class FakeTransport : SessionTransport {
    private val finished = CompletableDeferred<Unit>()
    val disconnects = AtomicInteger()
    val touches = mutableListOf<TouchEvent>()
    val maxConcurrentTouchWrites = AtomicInteger()
    val touchEntered = CountDownLatch(1)
    var touchGate: CountDownLatch? = null
    var helloSeen: HelloMessage? = null
    private val inside = AtomicInteger()

    private var configuredCallback: (HandshakeReply.Config) -> Unit = {}
    private var frameCallback: (ByteArray) -> Unit = {}
    private var pairingCallback: (PairingUiState) -> Unit = {}

    override suspend fun connect(
        hello: HelloMessage,
        onConfigured: (HandshakeReply.Config) -> Unit,
        onVideoFrame: (ByteArray) -> Unit,
        onPairingUi: (PairingUiState) -> Unit
    ) {
        helloSeen = hello
        configuredCallback = onConfigured
        frameCallback = onVideoFrame
        pairingCallback = onPairingUi
        finished.await()
    }

    override fun disconnect() {
        disconnects.incrementAndGet()
        finished.complete(Unit)
    }

    override fun writeTouch(event: TouchEvent) {
        val concurrent = inside.incrementAndGet()
        maxConcurrentTouchWrites.accumulateAndGet(concurrent) { a, b -> maxOf(a, b) }
        touchEntered.countDown()
        touchGate?.await(5, TimeUnit.SECONDS)
        synchronized(touches) { touches += event }
        inside.decrementAndGet()
    }

    fun pairingUi(ui: PairingUiState) = pairingCallback(ui)

    fun configured(config: HandshakeReply.Config) = configuredCallback(config)

    fun frame(data: ByteArray) = frameCallback(data)

    fun finish() {
        finished.complete(Unit)
    }

    fun fail(error: Throwable) {
        finished.completeExceptionally(error)
    }
}

internal class RecordingObserver : SessionObserver {
    val pairingUis = mutableListOf<PairingUiState>()
    val configs = mutableListOf<HandshakeReply.Config>()
    val frames = mutableListOf<ByteArray>()
    val ended = mutableListOf<SessionEndReason>()

    override fun onPairingUi(ui: PairingUiState) {
        pairingUis += ui
    }

    override fun onConfigured(config: HandshakeReply.Config) {
        configs += config
    }

    override fun onVideoFrame(frame: ByteArray) {
        frames += frame
    }

    override fun onEnded(reason: SessionEndReason) {
        ended += reason
    }
}
