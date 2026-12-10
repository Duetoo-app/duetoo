package com.dutoo.dutoo

/**
 * Home-screen brand lockup: play the delivered animation once through the
 * connected hold, then settle on the static horizontal lockup. When the system
 * animator duration scale is 0, show the static lockup only.
 */
enum class BrandLockupMode {
    STATIC,
    ANIMATE_ONCE,
}

enum class BrandLockupSettle {
    /** Hold frame already matches static on ink — swap with no fade. */
    SWAP,
    /** Hold frame differs enough that a short cross-fade hides the jump. */
    CROSSFADE,
}

object BrandLockup {
    const val staticDrawableName: String = "ic_lockup"
    const val animationRawName: String = "brand_lockup_anim"
    const val playCount: Int = 1
    const val crossfadeDurationMs: Int = 150

    fun shouldAnimate(animatorDurationScale: Float): Boolean =
        animatorDurationScale > 0f

    fun modeFor(animatorDurationScale: Float): BrandLockupMode =
        if (shouldAnimate(animatorDurationScale)) {
            BrandLockupMode.ANIMATE_ONCE
        } else {
            BrandLockupMode.STATIC
        }

    fun settleMode(holdFrameScore: Double): BrandLockupSettle =
        if (AnimationStopFinder.shouldCrossfadeToStatic(holdFrameScore)) {
            BrandLockupSettle.CROSSFADE
        } else {
            BrandLockupSettle.SWAP
        }
}
