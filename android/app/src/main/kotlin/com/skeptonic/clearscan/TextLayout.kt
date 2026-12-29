package com.skeptonic.clearscan

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/** A picture as plain ARGB pixels. */
class Picture(val width: Int, val height: Int, val argb: IntArray)

/** A piece of writing: a rectangle around ([x], [y]), its text running along [angle] (radians, clockwise). */
class TextBox(val x: Double, val y: Double, val width: Double, val height: Double, val angle: Double)

/** Where writing is on a page, and the order to read it in. */
object TextLayout {
    /** Turns the finder network's map (0..1, [w] x [h]) into boxes on a page of [pageWidth] x [pageHeight]. */
    fun boxes(map: FloatArray, w: Int, h: Int, pageWidth: Int, pageHeight: Int): List<TextBox> {
        val seen = BooleanArray(map.size)
        val stack = IntArray(map.size)
        val found = ArrayList<TextBox>()
        for (start in map.indices) {
            if (seen[start] || map[start] <= INK) continue
            var filled = 0
            var sum = 0.0
            var pending = 0
            val first = HashMap<Int, Int>()
            val last = HashMap<Int, Int>()
            stack[pending++] = start
            seen[start] = true
            while (pending > 0) {
                val p = stack[--pending]
                val x = p % w
                val y = p / w
                filled++
                sum += map[p]
                first[y] = min(first[y] ?: x, x)
                last[y] = max(last[y] ?: x, x)
                for (ny in max(0, y - 1)..min(h - 1, y + 1)) for (nx in max(0, x - 1)..min(w - 1, x + 1)) {
                    val n = ny * w + nx
                    if (!seen[n] && map[n] > INK) {
                        seen[n] = true
                        stack[pending++] = n
                    }
                }
            }
            if (filled < 12 || sum / filled < SURE) continue
            val points = first.keys.sorted().flatMap { y -> listOf(first[y]!!.toDouble() to y.toDouble(), last[y]!!.toDouble() to y.toDouble()) }
            tightest(points)?.let { found += grown(it, pageWidth.toDouble() / w, pageHeight.toDouble() / h) }
        }
        return upright(found)
    }

    /** The smallest rectangle, at any angle, around [points]. */
    private fun tightest(points: List<Pair<Double, Double>>): TextBox? {
        val hull = hull(points)
        if (hull.size < 3) return null
        var best: TextBox? = null
        for (i in hull.indices) {
            val (ax, ay) = hull[i]
            val (bx, by) = hull[(i + 1) % hull.size]
            val length = hypot(bx - ax, by - ay)
            if (length < 1e-9) continue
            val ux = (bx - ax) / length
            val uy = (by - ay) / length
            var left = Double.MAX_VALUE
            var right = -Double.MAX_VALUE
            var top = Double.MAX_VALUE
            var bottom = -Double.MAX_VALUE
            for ((x, y) in hull) {
                val along = x * ux + y * uy
                val across = y * ux - x * uy
                left = min(left, along)
                right = max(right, along)
                top = min(top, across)
                bottom = max(bottom, across)
            }
            if (best == null || (right - left) * (bottom - top) < best.width * best.height) {
                val along = (left + right) / 2
                val across = (top + bottom) / 2
                best = TextBox(along * ux - across * uy, along * uy + across * ux, right - left, bottom - top, atan2(uy, ux))
            }
        }
        return best?.takeIf { min(it.width, it.height) >= 3 }
    }

    private fun hull(points: List<Pair<Double, Double>>): List<Pair<Double, Double>> {
        val sorted = points.distinct().sortedWith(compareBy({ it.first }, { it.second }))
        fun half(source: List<Pair<Double, Double>>): List<Pair<Double, Double>> {
            val out = ArrayList<Pair<Double, Double>>()
            for (p in source) {
                while (out.size >= 2) {
                    val a = out[out.size - 2]
                    val b = out[out.size - 1]
                    if ((b.first - a.first) * (p.second - a.second) - (b.second - a.second) * (p.first - a.first) > 0) break
                    out.removeAt(out.size - 1)
                }
                out += p
            }
            return out.dropLast(1)
        }
        return half(sorted) + half(sorted.reversed())
    }

    /** The network marks only the core of each line; grow it back to full size, in page pixels. */
    private fun grown(core: TextBox, scaleX: Double, scaleY: Double): TextBox {
        val margin = core.width * core.height * GROW / (core.width + core.height)
        val c = cos(core.angle)
        val s = sin(core.angle)
        return TextBox(
            (core.x + 0.5) * scaleX,
            (core.y + 0.5) * scaleY,
            (core.width + margin) * hypot(c * scaleX, s * scaleY),
            (core.height + margin) * hypot(s * scaleX, c * scaleY),
            atan2(s * scaleY, c * scaleX),
        )
    }

    /** Points every box along the writing. A lone "I" is taller than wide, so the long boxes decide for all. */
    private fun upright(boxes: List<TextBox>): List<TextBox> {
        fun turned(b: TextBox, quarters: Int) =
            if (quarters % 2 == 0) TextBox(b.x, b.y, b.width, b.height, tidy(b.angle)) else TextBox(b.x, b.y, b.height, b.width, tidy(b.angle + PI / 2))
        val flat = boxes.map { if (it.width >= it.height) turned(it, 0) else turned(it, 1) }
        val slope = slope(flat)
        return flat.map { b ->
            if (b.width > b.height * 2.5) return@map b
            val other = turned(b, 1)
            if (abs(tidy(other.angle - slope)) < abs(tidy(b.angle - slope))) other else b
        }
    }

    /** The same direction as [angle], between -90 and 90 degrees: never upside down. */
    private fun tidy(angle: Double): Double {
        var a = angle
        while (a >= PI / 2) a -= PI
        while (a < -PI / 2) a += PI
        return a
    }

    /** The page's usual writing angle, by its longer lines. */
    private fun slope(boxes: List<TextBox>): Double {
        val long = boxes.filter { it.width > it.height * 2 }.ifEmpty { boxes }
        if (long.isEmpty()) return 0.0
        return long.map { it.angle }.sorted()[long.size / 2]
    }

    /** Groups boxes into lines of text, top to bottom, each left to right. */
    fun readingOrder(boxes: List<TextBox>): List<List<TextBox>> {
        val slope = slope(boxes)
        val c = cos(slope)
        val s = sin(slope)
        class Placed(val box: TextBox) {
            val along = box.x * c + box.y * s
            val across = box.y * c - box.x * s
        }
        val rows = ArrayList<MutableList<Placed>>()
        for (item in boxes.map(::Placed).sortedBy { it.across }) {
            val row = rows.takeLast(4).mapNotNull { row ->
                val neighbour = row.minByOrNull { abs(it.along - item.along) }!!
                val level = 1 - abs(neighbour.across - item.across) / ((neighbour.box.height + item.box.height) / 2)
                val clash = row.any { abs(it.along - item.along) < 0.4 * (it.box.width + item.box.width) }
                if (level > 0.45 && !clash) row to level else null
            }.maxByOrNull { it.second }?.first
            if (row != null) row += item else rows += mutableListOf(item)
        }
        return rows.sortedBy { row -> row.sumOf { it.across } / row.size }.map { row -> row.sortedBy { it.along }.map { it.box } }
    }

    /**
     * Cuts [box] out of [page], straightened and resized to [width] x [height],
     * as the networks want it: blue, green, red planes from -1 to 1.
     */
    fun sample(page: Picture, box: TextBox, width: Int, height: Int): FloatArray {
        val stepX = box.width / width
        val stepY = box.height / height
        // Average several spots per pixel when shrinking, so thin strokes survive.
        val nx = ceil(stepX).toInt().coerceIn(1, 8)
        val ny = ceil(stepY).toInt().coerceIn(1, 8)
        val c = cos(box.angle)
        val s = sin(box.angle)
        val out = FloatArray(3 * width * height)
        val scale = 1f / (nx * ny * 127.5f)
        for (y in 0 until height) for (x in 0 until width) {
            var r = 0f
            var g = 0f
            var b = 0f
            for (j in 0 until ny) for (i in 0 until nx) {
                val u = (x + (i + 0.5) / nx) * stepX - box.width / 2
                val v = (y + (j + 0.5) / ny) * stepY - box.height / 2
                val px = (box.x + u * c - v * s - 0.5).coerceIn(0.0, page.width - 1.001)
                val py = (box.y + u * s + v * c - 0.5).coerceIn(0.0, page.height - 1.001)
                val x0 = px.toInt()
                val y0 = py.toInt()
                val fx = (px - x0).toFloat()
                val fy = (py - y0).toFloat()
                val at = y0 * page.width + x0
                val below = if (y0 + 1 < page.height) page.width else 0
                val next = if (x0 + 1 < page.width) 1 else 0
                val p00 = page.argb[at]
                val p01 = page.argb[at + next]
                val p10 = page.argb[at + below]
                val p11 = page.argb[at + below + next]
                val w00 = (1 - fx) * (1 - fy)
                val w01 = fx * (1 - fy)
                val w10 = (1 - fx) * fy
                val w11 = fx * fy
                r += (p00 shr 16 and 255) * w00 + (p01 shr 16 and 255) * w01 + (p10 shr 16 and 255) * w10 + (p11 shr 16 and 255) * w11
                g += (p00 shr 8 and 255) * w00 + (p01 shr 8 and 255) * w01 + (p10 shr 8 and 255) * w10 + (p11 shr 8 and 255) * w11
                b += (p00 and 255) * w00 + (p01 and 255) * w01 + (p10 and 255) * w10 + (p11 and 255) * w11
            }
            val cell = y * width + x
            out[cell] = b * scale - 1f
            out[width * height + cell] = g * scale - 1f
            out[2 * width * height + cell] = r * scale - 1f
        }
        return out
    }

    private const val INK = 0.2f
    private const val SURE = 0.45
    private const val GROW = 1.4
}
