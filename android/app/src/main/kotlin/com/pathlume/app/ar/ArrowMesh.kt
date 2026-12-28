package com.pathlume.app.ar

/** A solid chevron, 0.5 m long and wide, lying flat with its base at y = 0 and pointing along +Z. */
object ArrowMesh {
    private const val HEIGHT = 0.04f

    // Outline as (x, z), starting at the tip.
    private val outline = arrayOf(
        floatArrayOf(0f, 0.25f),
        floatArrayOf(0.25f, -0.25f),
        floatArrayOf(0.11f, -0.25f),
        floatArrayOf(0f, 0f),
        floatArrayOf(-0.11f, -0.25f),
        floatArrayOf(-0.25f, -0.25f)
    )

    val top: FloatArray = listOf(0, 1, 2, 0, 2, 3, 0, 3, 4, 0, 4, 5)
        .flatMap { listOf(outline[it][0], HEIGHT, outline[it][1]) }
        .toFloatArray()

    val sides: FloatArray = outline.indices.flatMap { i ->
        val a = outline[i]
        val b = outline[(i + 1) % outline.size]
        listOf(
            a[0], 0f, a[1], b[0], 0f, b[1], a[0], HEIGHT, a[1],
            b[0], 0f, b[1], b[0], HEIGHT, b[1], a[0], HEIGHT, a[1]
        )
    }.toFloatArray()
}
