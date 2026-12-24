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
    fun arrowsAreAboutAMetreApartAndPointAlongTheRoute() {
        val arrows = RouteLayout.arrows(listOf(p(0f, 0f), p(0f, -10f)))
        assertEquals(9, arrows.size)
        arrows.forEach { assertEquals(180f, Math.abs(it.yawDegrees), 1e-3f) } // towards -Z
        assertEquals(1f, arrows[0].z - arrows[1].z, 1e-3f)
    }

    @Test
    fun arrowsBendThroughACorner() {
        val yaws = RouteLayout.arrows(listOf(p(0f, 0f), p(0f, 3.6f), p(5f, 3.6f))).map { it.yawDegrees }
        assertEquals(0f, yaws.first(), 1e-3f)
        assertEquals(90f, yaws.last(), 1e-3f)
        assertTrue("an arrow at the corner is diagonal: $yaws", yaws.any { it > 30f && it < 60f })
    }

    @Test
    fun degenerateRoutesAreSafe() {
        assertTrue(RouteLayout.arrows(emptyList()).isEmpty())
        assertTrue(RouteLayout.arrows(listOf(p(1f, 1f), p(1f, 1f))).isEmpty())
        assertEquals(0, RouteLayout.ribbon(listOf(p(1f, 1f)), 0.1f).size)
        val hairpin = RouteLayout.arrows(listOf(p(0f, 0f), p(0f, 3f), p(0f, 0f)))
        assertFalse(hairpin.any { it.yawDegrees.isNaN() })
    }

    @Test
    fun ribbonLiesFlatWithTheRequestedWidth() {
        val v = RouteLayout.ribbon(listOf(p(0f, 0f), p(0f, 4f)), 0.12f)
        assertEquals(18, v.size)
        for (i in v.indices step 3) {
            assertEquals(0.06f, Math.abs(v[i]), 1e-5f)
            assertEquals(0f, v[i + 1], 0f)
        }
    }

    @Test
    fun arrowMeshPointsAlongPositiveZ() {
        val top = ArrowMesh.top
        val tip = (top.indices step 3).maxByOrNull { top[it + 2] }!!
        assertEquals(0f, top[tip], 0f)
        val widest = (top.indices step 3).maxByOrNull { top[it] }!!
        assertTrue("the head is ahead of the tail", top[widest + 2] > -0.25f)
        assertEquals(9 * 3, top.size)
        assertEquals(7 * 6 * 3, ArrowMesh.sides.size)
    }

    private fun p(x: Float, z: Float) = floatArrayOf(x, 1.4f, z)
}
