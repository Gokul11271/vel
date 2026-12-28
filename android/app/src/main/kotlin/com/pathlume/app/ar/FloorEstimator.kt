package com.pathlume.app.ar

import kotlin.math.abs

/** An upward-facing horizontal plane: its height and rough area in square metres. */
class PlaneSample(val y: Float, val area: Float)

/**
 * Estimates the height of the floor in ARCore world space.
 *
 * Tables and counters are horizontal planes too, so the lowest plane at a
 * plausible distance below the phone wins. Small ones do not count next to a
 * large one: reflections in a shiny floor look like planes below it. Until ARCore finds one, the floor is
 * assumed to be [ASSUMED_PHONE_HEIGHT] below where the phone was first tracked.
 */
class FloorEstimator {
    companion object {
        const val ASSUMED_PHONE_HEIGHT = 1.35f
        private const val MIN_DROP = 0.7f
        private const val MAX_DROP = 2.0f
        private const val MIN_AREA = 0.25f
        private const val MIN_SHARE_OF_LARGEST = 0.2f
        private const val SMOOTHING = 0.2f
        private const val JUMP_THRESHOLD = 0.15f
        private const val FRAMES_BEFORE_JUMP = 15
    }

    var floorY: Float? = null
        private set
    var isDetected = false
        private set
    private var mismatchedFrames = 0

    fun update(cameraY: Float, planes: List<PlaneSample>): Float {
        val plausible = planes.filter { it.area >= MIN_AREA && cameraY - it.y in MIN_DROP..MAX_DROP }
        val largest = plausible.maxOfOrNull { it.area } ?: 0f
        val candidate = plausible.filter { it.area >= largest * MIN_SHARE_OF_LARGEST }.minOfOrNull { it.y }
        val current = floorY

        if (current == null || (!isDetected && candidate != null)) {
            isDetected = candidate != null
            mismatchedFrames = 0
            return (candidate ?: (cameraY - ASSUMED_PHONE_HEIGHT)).also { floorY = it }
        }

        val target = when {
            candidate != null -> candidate
            cameraY - current in 0.4f..MAX_DROP + 0.3f -> return current
            else -> cameraY - ASSUMED_PHONE_HEIGHT // went up or down stairs
        }

        if (abs(target - current) <= JUMP_THRESHOLD) {
            mismatchedFrames = 0
            floorY = current + (target - current) * SMOOTHING
        } else if (++mismatchedFrames >= FRAMES_BEFORE_JUMP) {
            mismatchedFrames = 0
            isDetected = candidate != null
            floorY = target
        }
        return floorY!!
    }

    fun reset() {
        floorY = null
        isDetected = false
        mismatchedFrames = 0
    }
}
