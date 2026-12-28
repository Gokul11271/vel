package com.pathlume.app.ar

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FloorGeometryTest {
    private val floor = PlaneSample(-1.4f, 4f)
    private val table = PlaneSample(-0.75f, 1f)

    @Test
    fun assumesAFixedFloorUntilOneIsFound() {
        val estimator = FloorEstimator()
        assertEquals(-1.35f, estimator.update(0f, emptyList()), 1e-4f)
        assertEquals("must not bob with the phone", -1.35f, estimator.update(0.2f, emptyList()), 1e-4f)
        assertEquals(-1.4f, estimator.update(0f, listOf(floor)), 1e-4f)
    }

    @Test
    fun prefersTheFloorOverTablesAndIgnoresImplausiblePlanes() {
        val planes = listOf(table, floor, PlaneSample(-3.5f, 9f), PlaneSample(-1.9f, 0.05f))
        assertEquals(-1.4f, FloorEstimator().update(0f, planes), 1e-4f)
    }

    @Test
    fun aBriefWrongPlaneDoesNotMoveTheFloor() {
        val estimator = FloorEstimator()
        estimator.update(0f, listOf(floor))
        repeat(10) { assertEquals(-1.4f, estimator.update(0f, listOf(table)), 1e-4f) }
        estimator.update(0f, listOf(floor))
        repeat(10) { assertEquals(-1.4f, estimator.update(0f, listOf(table)), 1e-4f) }
    }

    @Test
    fun correctsAFirstGuessThatWasATable() {
        val estimator = FloorEstimator()
        estimator.update(0f, listOf(table))
        repeat(20) { estimator.update(0f, listOf(table, floor)) }
        assertEquals(-1.4f, estimator.floorY!!, 1e-3f)
    }

    @Test
    fun arrowsAreEvenlySpacedAndPointAlongTheRoute() {
        val arrows = RouteLayout.arrows(listOf(p(0f, 0f), p(0f, -10f)))
        assertEquals(13, arrows.size)
        arrows.forEach { assertEquals(180f, Math.abs(it.yawDegrees), 1e-3f) } // towards -Z
        assertEquals(0.7f, arrows[0].z - arrows[1].z, 1e-3f)
    }

    @Test
    fun arrowsBendThroughACorner() {
        val yaws = RouteLayout.arrows(listOf(p(0f, 0f), p(0f, 3.4f), p(5f, 3.4f))).map { it.yawDegrees }
        assertEquals(0f, yaws.first(), 1e-3f)
        assertEquals(90f, yaws.last(), 1e-3f)
        assertTrue("an arrow at the corner is diagonal: $yaws", yaws.any { it > 30f && it < 60f })
    }

    @Test
    fun arrowsEndShortlyAfterTheNextCorner() {
        val arrows = RouteLayout.arrows(listOf(p(0f, 0f), p(0f, 8f), p(9f, 8f)))
        val before = RouteLayout.visible(arrows, 0f, 0f)
        assertTrue("the turn is visible", before.last().x > 0.3f)
        assertTrue("nothing far behind the wall: ${before.last().x}", before.last().x < 2f)
        val after = RouteLayout.visible(arrows, 1.5f, 8f)
        assertTrue("the rest appears after turning", after.last().x > 7f)
        assertTrue(RouteLayout.visible(emptyList(), 0f, 0f).isEmpty())
    }

    @Test
    fun arrowsBehindTheVisitorStay() {
        val arrows = RouteLayout.arrows(listOf(p(0f, 0f), p(0f, 8f), p(9f, 8f)))
        val halfway = RouteLayout.visible(arrows, 0f, 5f)
        assertEquals("looking back shows the way walked", arrows.first().z, halfway.first().z, 0f)
        val afterTurn = RouteLayout.visible(arrows, 6f, 8f)
        assertTrue("not through the wall: ${afterTurn.first().z}", afterTurn.first().z > 6f)
        assertTrue("mapping shows everything nearby", RouteLayout.visible(arrows, 3f, 8f, true).first().z < 1f)
    }

    @Test
    fun smallReflectionsBelowTheFloorAreIgnored() {
        val estimator = FloorEstimator()
        repeat(40) { estimator.update(0f, listOf(floor, PlaneSample(-1.8f, 0.4f))) }
        assertEquals(-1.4f, estimator.floorY!!, 1e-3f)
    }

    @Test
    fun levelRotationKeepsOnlyTheDirection() {
        fun product(a: DoubleArray, b: DoubleArray) = doubleArrayOf(
            a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
            a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
            a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
            a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2]
        )
        fun about(axis: Int, degrees: Double) = DoubleArray(4).also {
            it[axis] = Math.sin(Math.toRadians(degrees / 2)); it[3] = Math.cos(Math.toRadians(degrees / 2))
        }
        // A phone held upright reports its camera turned by 90 degrees.
        for (roll in listOf(0.0, 90.0)) for (heading in listOf(-120.0, 0.0, 70.0)) {
            val q = product(product(about(1, heading), about(0, -35.0)), about(2, roll))
            val r = levelRotation(q[0].toFloat(), q[1].toFloat(), q[2].toFloat(), q[3].toFloat())
            assertEquals(heading, Math.toDegrees(2 * Math.atan2(r[1].toDouble(), r[3].toDouble())), 1e-3)
        }
    }

    @Test
    fun degenerateRoutesAreSafe() {
        assertTrue(RouteLayout.arrows(emptyList()).isEmpty())
        assertTrue(RouteLayout.arrows(listOf(p(1f, 1f), p(1f, 1f))).isEmpty())
        val hairpin = RouteLayout.arrows(listOf(p(0f, 0f), p(0f, 3f), p(0f, 0f)))
        assertFalse(hairpin.any { it.yawDegrees.isNaN() })
    }

    @Test
    fun arrowMeshPointsAlongPositiveZ() {
        val top = ArrowMesh.top
        val tip = (top.indices step 3).maxByOrNull { top[it + 2] }!!
        assertEquals(0f, top[tip], 0f)
        val widest = (top.indices step 3).maxByOrNull { top[it] }!!
        assertTrue("the tip is ahead of the wings", top[tip + 2] > top[widest + 2])
        assertEquals(4 * 3 * 3, top.size)
        assertEquals(6 * 6 * 3, ArrowMesh.sides.size)
    }

    private fun p(x: Float, z: Float) = floatArrayOf(x, 1.4f, z)
}
