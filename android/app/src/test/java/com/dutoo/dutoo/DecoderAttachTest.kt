package com.dutoo.dutoo

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DecoderAttachTest {
    @Test
    fun surfaceBeforeConfigIsNotAttached() {
        val attach = DecoderAttach()
        assertFalse(attach.onSurface(generation = 1, width = 2456, height = 1600))
    }

    @Test
    fun fullScreenSurfaceIsIgnoredUntilItMatchesTheFit() {
        val attach = DecoderAttach()
        val fit = VideoLayout.fit(2456, 1600, 2560, 1600)
        attach.onConfig(fit)
        assertFalse(attach.onSurface(generation = 1, width = 2456, height = 1600))
        assertTrue(attach.onSurface(generation = 2, width = fit.width, height = fit.height))
    }

    @Test
    fun aNewSurfaceAtTheFittedSizeMustBeAttachedAgain() {
        val attach = DecoderAttach()
        val fit = VideoLayout.fit(2456, 1600, 2456, 1600)
        attach.onConfig(fit)
        assertTrue(attach.onSurface(generation = 1, width = 2456, height = 1600))
        assertFalse(attach.onSurface(generation = 1, width = 2456, height = 1600))
        assertTrue(attach.onSurface(generation = 2, width = 2456, height = 1600))
    }

    @Test
    fun repeatingTheSameFitDoesNotDropTheBinding() {
        val attach = DecoderAttach()
        val fit = VideoLayout.fit(2456, 1600, 2560, 1600)
        attach.onConfig(fit)
        assertTrue(attach.onSurface(generation = 1, width = fit.width, height = fit.height))
        attach.onConfig(fit)
        assertFalse(attach.onSurface(generation = 1, width = fit.width, height = fit.height))
    }
}
