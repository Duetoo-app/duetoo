package com.dutoo.dutoo.protocol

/**
 * Whether this connect is a user-driven manual pairing or an automatic
 * trusted reconnect (FR-020-16).
 */
enum class AuthIntent {
    Manual,
    AutoReconnect
}
