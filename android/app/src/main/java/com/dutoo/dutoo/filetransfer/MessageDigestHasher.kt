package com.dutoo.dutoo.filetransfer

import com.dutoo.dutoo.protocol.IncrementalHasher
import com.dutoo.dutoo.protocol.IncrementalHasherFactory
import java.security.MessageDigest

/** Platform SHA-256 hasher for Spec 021 streaming transfers. */
class MessageDigestHasher : IncrementalHasher {
    private val digest = MessageDigest.getInstance("SHA-256")

    override fun update(data: ByteArray) {
        digest.update(data)
    }

    override fun finalize(): ByteArray = digest.digest()
}

class MessageDigestHasherFactory : IncrementalHasherFactory {
    override fun make(): IncrementalHasher = MessageDigestHasher()
}
