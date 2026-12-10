package com.dutoo.dutoo

/**
 * Home-screen brand lockup: play the delivered animation once, then settle on
 * the static horizontal lockup. When the system animator duration scale is 0,
 * show the static lockup only.
 */
enum class BrandLockupMode {
    STATIC,
    ANIMATE_ONCE,
}

object BrandLockup {
    const val staticDrawableName: String = "ic_lockup"
    const val animationRawName: String = "brand_lockup_anim"
    const val playCount: Int = 1

    fun shouldAnimate(animatorDurationScale: Float): Boolean =
        animatorDurationScale > 0f

    fun modeFor(animatorDurationScale: Float): BrandLockupMode =
        if (shouldAnimate(animatorDurationScale)) {
            BrandLockupMode.ANIMATE_ONCE
        } else {
            BrandLockupMode.STATIC
        }
}
