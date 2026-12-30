package com.dutoo.dutoo

/**
 * Serializes NSD `resolveService` work (FR-020-03).
 *
 * One resolve at a time, deduped by instance name, retried on
 * `FAILURE_ALREADY_ACTIVE`, removed on lost.
 */
class ResolveQueue {
    data class Request(val instanceName: String, val serviceKey: String)

    private val pending = ArrayDeque<Request>()
    private var active: Request? = null
    private val seen = LinkedHashSet<String>()

    val isBusy: Boolean get() = active != null
    val activeRequest: Request? get() = active
    val pendingCount: Int get() = pending.size

    /** Enqueues [request] unless an identical instance is already queued or active. */
    fun enqueue(request: Request): Boolean {
        if (active?.instanceName == request.instanceName) return false
        if (pending.any { it.instanceName == request.instanceName }) return false
        if (request.instanceName in seen && active == null && pending.isEmpty()) {
            // Allow re-resolve of a previously completed instance.
        }
        pending.addLast(request)
        return true
    }

    /** Starts the next request when idle. */
    fun nextToStart(): Request? {
        if (active != null) return null
        val request = pending.removeFirstOrNull() ?: return null
        active = request
        return request
    }

    fun onResolved(instanceName: String) {
        if (active?.instanceName == instanceName) {
            seen.add(instanceName)
            active = null
        }
    }

    fun onFailed(instanceName: String, alreadyActive: Boolean): Request? {
        if (active?.instanceName != instanceName) return null
        val failed = active
        active = null
        if (alreadyActive && failed != null) {
            pending.addFirst(failed)
        }
        return failed
    }

    fun onLost(instanceName: String) {
        pending.removeAll { it.instanceName == instanceName }
        if (active?.instanceName == instanceName) {
            active = null
        }
        seen.remove(instanceName)
    }

    fun clear() {
        pending.clear()
        active = null
        seen.clear()
    }
}
