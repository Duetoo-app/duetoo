package com.dutoo.dutoo

/**
 * Decides when a decoder may be bound to a SurfaceView.
 *
 * The view's first surface is the full screen. Letterboxing then recreates
 * it at the fitted size. Binding the full-screen surface, or keeping a
 * decoder after that recreation, draws into a surface the view has dropped.
 */
class DecoderAttach {
    private var fitWidth = 0
    private var fitHeight = 0
    private var boundGeneration = -1

    fun onConfig(fit: FittedVideo) {
        if (fit.width == fitWidth && fit.height == fitHeight) return
        fitWidth = fit.width
        fitHeight = fit.height
        boundGeneration = -1
    }

    fun onSurface(generation: Int, width: Int, height: Int): Boolean {
        if (fitWidth <= 0 || fitHeight <= 0) return false
        if (width != fitWidth || height != fitHeight) return false
        if (generation == boundGeneration) return false
        boundGeneration = generation
        return true
    }
}
