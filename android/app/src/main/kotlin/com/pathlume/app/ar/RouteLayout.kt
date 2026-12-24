package com.pathlume.app.ar

import kotlin.math.atan2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** An arrow lying on the floor. [yawDegrees] turns a mesh that points along +Z. */
class FloorArrow(val x: Float, val z: Float, val yawDegrees: Float)

/** Turns a route of (x, y, z) points into floor geometry. Heights are ignored. */
object RouteLayout {
    private const val SPACING = 1.0f
    private const val FIRST_ARROW = 0.6f
    private const val END_GAP = 0.5f
    private const val DIRECTION_REACH = 0.35f
    private const val MIN_SEGMENT = 0.02f

    /** One arrow about every metre, turning smoothly through corners. */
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

    /** Triangles (x, y, z) of a flat strip at y = 0 following the route. */
    fun ribbon(route: List<FloatArray>, width: Float): FloatArray {
        val points = distinct(route)
        val vertices = ArrayList<Float>()
        fun add(x: Float, z: Float) {
            vertices.add(x); vertices.add(0f); vertices.add(z)
        }
        for (i in 0 until points.size - 1) {
            val a = points[i]
            val b = points[i + 1]
            val len = length(a, b)
            val nx = -(b[2] - a[2]) / len * width / 2
            val nz = (b[0] - a[0]) / len * width / 2
            add(a[0] + nx, a[2] + nz); add(a[0] - nx, a[2] - nz); add(b[0] + nx, b[2] + nz)
            add(a[0] - nx, a[2] - nz); add(b[0] - nx, b[2] - nz); add(b[0] + nx, b[2] + nz)
        }
        return vertices.toFloatArray()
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
