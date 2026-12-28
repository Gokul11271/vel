package com.pathlume.app.ar

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** An arrow lying on the floor. [yawDegrees] turns a mesh that points along +Z. */
class FloorArrow(val x: Float, val z: Float, val yawDegrees: Float)

/** Turns a route of (x, y, z) points into floor geometry. Heights are ignored. */
object RouteLayout {
    private const val SPACING = 0.7f
    private const val FIRST_ARROW = 0.6f
    private const val END_GAP = 0.5f
    private const val DIRECTION_REACH = 0.35f
    private const val MIN_SEGMENT = 0.02f
    private const val VISIBLE_DISTANCE = 12f
    private const val CORNER_DEGREES = 60f
    private const val ARROWS_AFTER_CORNER = 2

    /** One arrow every 0.7 m, turning smoothly through corners. */
    fun arrows(route: List<FloatArray>): List<FloorArrow> {
        val points = distinct(route)
        if (points.size < 2) return emptyList()

        val distances = FloatArray(points.size)
        for (i in 1 until points.size) distances[i] = distances[i - 1] + length(points[i - 1], points[i])
        val total = distances.last()
        if (total < 0.3f) return emptyList()

        val result = ArrayList<FloorArrow>()
        var s = min(FIRST_ARROW, total / 2)
        do {
            val position = pointAt(points, distances, s)
            val behind = pointAt(points, distances, max(0f, s - DIRECTION_REACH))
            val ahead = pointAt(points, distances, min(total, s + DIRECTION_REACH))
            var dx = ahead[0] - behind[0]
            var dz = ahead[2] - behind[2]
            if (sqrt(dx * dx + dz * dz) < 0.05f) { // hairpin: both ends coincide
                dx = ahead[0] - position[0]
                dz = ahead[2] - position[2]
            }
            val yaw = Math.toDegrees(atan2(dx.toDouble(), dz.toDouble())).toFloat()
            result.add(FloorArrow(position[0], position[2], yaw))
            s += SPACING
        } while (s <= total - END_GAP)
        return result
    }

    /**
     * The arrows to show from (x, z). They end shortly after the next corner in
     * both directions: the phone does not know the walls and would draw the rest
     * through them. With [showAll], for mapping, only the distance counts.
     */
    fun visible(arrows: List<FloorArrow>, x: Float, z: Float, showAll: Boolean = false): List<FloorArrow> {
        fun distance(a: FloorArrow) = sqrt((a.x - x) * (a.x - x) + (a.z - z) * (a.z - z))
        val nearest = arrows.indices.minByOrNull { distance(arrows[it]) } ?: return emptyList()
        fun isPastCorner(i: Int): Boolean {
            val turn = abs(arrows[i].yawDegrees - arrows[nearest].yawDegrees) % 360f
            return min(turn, 360f - turn) > CORNER_DEGREES
        }
        val next = (nearest until arrows.size).firstOrNull(::isPastCorner) ?: arrows.size
        val previous = (nearest downTo 0).firstOrNull(::isPastCorner) ?: -1
        val shown = if (showAll) arrows else arrows.subList(
            max(0, previous - ARROWS_AFTER_CORNER + 1),
            min(arrows.size, next + ARROWS_AFTER_CORNER)
        )
        return shown.filter { distance(it) <= VISIBLE_DISTANCE }
    }

    private fun distinct(route: List<FloatArray>): List<FloatArray> {
        val result = ArrayList<FloatArray>()
        for (p in route) if (result.isEmpty() || length(result.last(), p) >= MIN_SEGMENT) result.add(p)
        return result
    }

    private fun length(a: FloatArray, b: FloatArray): Float {
        val dx = b[0] - a[0]
        val dz = b[2] - a[2]
        return sqrt(dx * dx + dz * dz)
    }

    private fun pointAt(points: List<FloatArray>, distances: FloatArray, s: Float): FloatArray {
        var i = 1
        while (i < points.size - 1 && distances[i] < s) i++
        val t = ((s - distances[i - 1]) / (distances[i] - distances[i - 1])).coerceIn(0f, 1f)
        val a = points[i - 1]
        val b = points[i]
        return floatArrayOf(a[0] + (b[0] - a[0]) * t, 0f, a[2] + (b[2] - a[2]) * t)
    }
}
