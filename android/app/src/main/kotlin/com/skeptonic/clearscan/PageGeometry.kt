package com.skeptonic.clearscan

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * A page's corners as x, y pairs clockwise from top left, each 0..1 across the
 * picture (slightly outside when the page runs off the edge), and how sure we are.
 */
class FoundPage(val corners: DoubleArray, val confidence: Double)

/** Colour picture as interleaved r, g, b floats. */
class Pixels(val width: Int, val height: Int, val rgb: FloatArray)

/** The maths of turning the network's blurry page outline into four exact corners. */
object PageGeometry {
    private class P(val x: Double, val y: Double) {
        operator fun plus(o: P) = P(x + o.x, y + o.y)
        operator fun minus(o: P) = P(x - o.x, y - o.y)
        operator fun times(k: Double) = P(x * k, y * k)
        fun dot(o: P) = x * o.x + y * o.y
        fun cross(o: P) = x * o.y - y * o.x
        fun length() = hypot(x, y)
        fun unit() = this * (1 / max(1e-9, length()))
        fun normal() = P(-y, x)
    }

    private class Line(val point: P, val direction: P)

    /** @param mask how likely each cell is page; @param heat how likely it is a corner. */
    fun fit(mask: FloatArray, heat: FloatArray, w: Int, h: Int): FoundPage? {
        val usual = fit(mask, heat, w, h, 0.5f)
        // Something beside the page can look faintly like more page; insisting on
        // near certainty leaves it out.
        val strict = fit(mask, heat, w, h, 0.85f)
        return if (usual == null || strict != null && strict.confidence > usual.confidence + 0.03) strict else usual
    }

    private fun fit(mask: FloatArray, heat: FloatArray, w: Int, h: Int, level: Float): FoundPage? {
        val page = largestBlob(mask, w, h, level) ?: return null
        val rough = reduceToFour(hull(page, w, h), w, h) ?: return null
        val edge = outline(mask, page, w, h, level)
        val lines = List(4) { sideLine(rough[it], rough[(it + 1) % 4], edge) ?: return null }
        val support = ArrayList<Double>()
        val corners = List(4) {
            val crossing = intersect(lines[(it + 3) % 4], lines[it])
            val corner = if (crossing == null || (crossing - rough[it]).length() > 0.12 * max(w, h)) rough[it] else crossing
            pullToHeat(corner, heat, w, h, support)
        }

        var both = 0
        var either = 0
        var certainty = 0.0
        var inside = 0
        for (y in 0 until h) for (x in 0 until w) {
            val i = y * w + x
            val inQuad = contains(corners, x.toDouble(), y.toDouble())
            if (inQuad && page[i]) both++
            if (inQuad || page[i]) either++
            if (inQuad) {
                inside++
                certainty += abs(mask[i] - 0.5) * 2
            }
        }
        if (inside == 0) return null
        val overlap = both.toDouble() / either
        val cornerScore = if (support.isEmpty()) 0.0 else support.sumOf { min(1.0, it / 0.5) } / support.size
        val confidence = overlap * overlap * (certainty / inside) * (0.4 + 0.6 * cornerScore)
        val ordered = clockwiseFromTopLeft(corners)
        return FoundPage(DoubleArray(8) { (if (it % 2 == 0) (ordered[it / 2].x + 0.5) / w else (ordered[it / 2].y + 0.5) / h) }, confidence)
    }

    private fun largestBlob(mask: FloatArray, w: Int, h: Int, level: Float): BooleanArray? {
        val seen = BooleanArray(w * h)
        val stack = IntArray(w * h)
        var best: IntArray? = null
        for (start in mask.indices) {
            if (seen[start] || mask[start] <= level) continue
            var top = 0
            val cells = ArrayList<Int>()
            stack[top++] = start
            seen[start] = true
            while (top > 0) {
                val i = stack[--top]
                cells.add(i)
                val x = i % w
                fun visit(n: Int) {
                    if (!seen[n] && mask[n] > level) {
                        seen[n] = true
                        stack[top++] = n
                    }
                }
                if (x > 0) visit(i - 1)
                if (x < w - 1) visit(i + 1)
                if (i >= w) visit(i - w)
                if (i < w * (h - 1)) visit(i + w)
            }
            if (cells.size > (best?.size ?: 0)) best = cells.toIntArray()
        }
        if (best == null || best.size < 0.012 * w * h) return null
        return BooleanArray(w * h).also { b -> best.forEach { b[it] = true } }
    }

    private fun hull(page: BooleanArray, w: Int, h: Int): List<P> {
        val points = ArrayList<P>()
        for (y in 0 until h) {
            val first = (0 until w).firstOrNull { page[y * w + it] } ?: continue
            val last = (w - 1 downTo 0).first { page[y * w + it] }
            points.add(P(first.toDouble(), y.toDouble()))
            if (last != first) points.add(P(last.toDouble(), y.toDouble()))
        }
        points.sortWith(compareBy<P> { it.x }.thenBy { it.y })
        fun half(source: List<P>): MutableList<P> {
            val out = ArrayList<P>()
            for (p in source) {
                while (out.size >= 2 && (out.last() - out[out.size - 2]).cross(p - out.last()) <= 0) out.removeAt(out.size - 1)
                out.add(p)
            }
            out.removeAt(out.size - 1)
            return out
        }
        return if (points.size < 3) points else half(points) + half(points.asReversed())
    }

    /**
     * Repeatedly drops the hull side that costs least and extends its neighbours
     * until they meet, so covered, folded or cut-off corners are rebuilt.
     */
    private fun reduceToFour(hull: List<P>, w: Int, h: Int): List<P>? {
        val points = hull.toMutableList()
        while (points.size > 4) {
            val n = points.size
            var bestCost = Double.MAX_VALUE
            var bestIndex = -1
            var bestPoint: P? = null
            for (i in 0 until n) {
                val a = points[(i + n - 1) % n]
                val b = points[i]
                val c = points[(i + 1) % n]
                val d = points[(i + 2) % n]
                val x = intersect(Line(b, b - a), Line(c, c - d)) ?: continue
                if ((x - b).dot(b - a) < 0 || (x - c).dot(c - d) < 0) continue
                var cost = abs((c - b).cross(x - b)) / 2
                // A side lying along the picture's border is where the page was cut off.
                if (alongBorder(b, c, w, h)) cost *= 0.15
                if (x.x < -0.35 * w || x.x > 1.35 * w || x.y < -0.35 * h || x.y > 1.35 * h) cost += w * h
                if (cost < bestCost) {
                    bestCost = cost
                    bestIndex = i
                    bestPoint = x
                }
            }
            points[if (bestIndex < 0) return null else bestIndex] = bestPoint!!
            points.removeAt((bestIndex + 1) % n)
        }
        return points.takeIf { it.size == 4 }
    }

    private fun alongBorder(a: P, b: P, w: Int, h: Int): Boolean {
        val m = 1.6
        return (a.x < m && b.x < m) || (a.y < m && b.y < m) || (a.x > w - 1 - m && b.x > w - 1 - m) || (a.y > h - 1 - m && b.y > h - 1 - m)
    }

    /** Points between cells where the page's likelihood crosses [level]. */
    private fun outline(mask: FloatArray, page: BooleanArray, w: Int, h: Int, level: Float): List<P> {
        val points = ArrayList<P>()
        for (y in 0 until h) for (x in 0 until w) {
            val i = y * w + x
            if (!page[i]) continue
            for ((dx, dy) in NEIGHBOURS) {
                val nx = x + dx
                val ny = y + dy
                if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue
                val other = mask[ny * w + nx]
                if (other > level) continue
                val t = (mask[i] - level).toDouble() / max(1e-6f, mask[i] - other)
                points.add(P(x + dx * t, y + dy * t))
            }
        }
        return points
    }

    private fun sideLine(a: P, b: P, outline: List<P>): Line? {
        val along = b - a
        val length = along.length()
        if (length < 4) return null
        val u = along.unit()
        val n = u.normal()
        val reach = max(3.0, 0.05 * length)
        val near = outline.filter {
            val d = it - a
            val t = d.dot(u)
            t > 0.06 * length && t < 0.94 * length && abs(d.dot(n)) < reach
        }
        return if (near.size < 6) Line(a, u) else fitLine(near)
    }

    /** Straight line through most of [points], ignoring outliers such as a finger. */
    private fun fitLine(points: List<P>): Line {
        val weights = DoubleArray(points.size) { 1.0 }
        var line = Line(points[0], P(1.0, 0.0))
        repeat(6) {
            val total = weights.sum()
            var cx = 0.0
            var cy = 0.0
            points.forEachIndexed { i, p ->
                cx += p.x * weights[i]
                cy += p.y * weights[i]
            }
            val c = P(cx / total, cy / total)
            var xx = 0.0
            var xy = 0.0
            var yy = 0.0
            points.forEachIndexed { i, p ->
                val d = p - c
                xx += weights[i] * d.x * d.x
                xy += weights[i] * d.x * d.y
                yy += weights[i] * d.y * d.y
            }
            val angle = 0.5 * kotlin.math.atan2(2 * xy, xx - yy)
            line = Line(c, P(kotlin.math.cos(angle), kotlin.math.sin(angle)))
            val n = line.direction.normal()
            val off = DoubleArray(points.size) { abs((points[it] - c).dot(n)) }
            val spread = max(0.25, off.sorted()[off.size / 2] * 1.5)
            for (i in weights.indices) weights[i] = 1 / (1 + (off[i] / spread).pow(2)).pow(2)
        }
        return line
    }

    private fun intersect(a: Line, b: Line): P? {
        val c = a.direction.cross(b.direction)
        if (abs(c) < 1e-9) return null
        return a.point + a.direction * ((b.point - a.point).cross(b.direction) / c)
    }

    private fun pullToHeat(corner: P, heat: FloatArray, w: Int, h: Int, support: MutableList<Double>): P {
        val x0 = max(0, corner.x.roundToInt() - 4)
        val x1 = min(w - 1, corner.x.roundToInt() + 4)
        val y0 = max(0, corner.y.roundToInt() - 4)
        val y1 = min(h - 1, corner.y.roundToInt() + 4)
        if (x1 < x0 || y1 < y0) return corner // off the picture: nothing to check against
        var peak = 0f
        for (y in y0..y1) for (x in x0..x1) peak = max(peak, heat[y * w + x])
        support.add(peak.toDouble())
        if (peak <= 0.3f) return corner
        var sum = 0.0
        var sx = 0.0
        var sy = 0.0
        for (y in y0..y1) for (x in x0..x1) {
            val v = heat[y * w + x]
            if (v <= peak * 0.4f) continue
            sum += v
            sx += v * x
            sy += v * y
        }
        val trust = 0.6 * peak
        return corner * (1 - trust) + P(sx / sum, sy / sum) * trust
    }

    private fun contains(quad: List<P>, x: Double, y: Double): Boolean {
        var positive = false
        var negative = false
        for (i in 0 until 4) {
            val c = (quad[(i + 1) % 4] - quad[i]).cross(P(x, y) - quad[i])
            if (c > 0) positive = true
            if (c < 0) negative = true
        }
        return !(positive && negative)
    }

    private fun clockwiseFromTopLeft(quad: List<P>): List<P> {
        val area = (0 until 4).sumOf { quad[it].cross(quad[(it + 1) % 4]) }
        val clockwise = if (area < 0) quad.reversed() else quad
        val first = clockwise.indices.minByOrNull { clockwise[it].x + clockwise[it].y }!!
        return List(4) { clockwise[(first + it) % 4] }
    }

    /**
     * Slides each side onto the strongest nearby edge in a detailed [picture]:
     * the network sees a thumbnail, so its corners can be a few pixels out.
     */
    fun sharpen(found: FoundPage, picture: Pixels, reach: Double = 0.012): FoundPage {
        val w = picture.width
        val h = picture.height
        val quad = List(4) { P(found.corners[it * 2] * w, found.corners[it * 2 + 1] * h) }
        val diagonal = (quad[0] - quad[2]).length()
        val r = max(4, (reach * diagonal).toInt())
        val centre = quad.reduce(P::plus) * 0.25
        val steps = 2 * r + 1
        val lines = List(4) { side ->
            val a = quad[side]
            val b = quad[(side + 1) % 4]
            var inward = (b - a).unit().normal()
            if (inward.dot(centre - a) < 0) inward = inward * -1.0
            val strength = Array(SAMPLES) { FloatArray(steps) }
            for (s in 0 until SAMPLES) {
                val p = a + (b - a) * (0.05 + 0.9 * s / (SAMPLES - 1))
                val row = strength[s]
                for (k in 0 until steps) {
                    val before = p + inward * (k - r - 2.0)
                    val after = p + inward * (k - r + 2.0)
                    if (inPicture(before, w, h) && inPicture(after, w, h)) row[k] = difference(picture, before, after)
                }
                // Every sample gets one vote, so a dark logo can't outvote the paper's edge.
                val scale = row.sorted()[(steps * 9) / 10] + 12f
                for (k in row.indices) row[k] = min(1.2f, row[k] / scale)
            }
            var best = -1.0
            var from = 0
            var to = 0
            for (d0 in -r..r) for (d1 in max(-r, d0 - r)..min(r, d0 + r)) {
                var sum = 0f
                for (s in 0 until SAMPLES) sum += strength[s][(d0 + (d1 - d0) * s.toDouble() / (SAMPLES - 1)).roundToInt() + r]
                val score = sum / SAMPLES * (1 - 0.18 * (abs(d0) + abs(d1)) / (2.0 * r))
                if (score > best) {
                    best = score
                    from = d0
                    to = d1
                }
            }
            if (best < 0.45) { // no clear edge here: trust the network
                from = 0
                to = 0
            }
            val start = a + (b - a) * 0.05 + inward * from.toDouble()
            val end = a + (b - a) * 0.95 + inward * to.toDouble()
            Line(start, end - start)
        }
        val corners = List(4) {
            val crossing = intersect(lines[(it + 3) % 4], lines[it])
            if (crossing == null || (crossing - quad[it]).length() > 3 * reach * diagonal) quad[it] else crossing
        }
        return FoundPage(DoubleArray(8) { if (it % 2 == 0) corners[it / 2].x / w else corners[it / 2].y / h }, found.confidence)
    }

    /**
     * Moves each side in to where the table really stops showing, so no thin
     * strip of it is left around the page. Never takes more than about 2%.
     */
    fun trim(found: FoundPage, picture: Pixels): FoundPage {
        val w = picture.width
        val h = picture.height
        val quad = List(4) { P(found.corners[it * 2] * w, found.corners[it * 2 + 1] * h) }
        val centre = quad.reduce(P::plus) * 0.25
        val short = (0 until 4).minOf { (quad[it] - quad[(it + 1) % 4]).length() }
        val lines = List(4) { side ->
            val a = quad[side]
            val b = quad[(side + 1) % 4]
            var inward = (b - a).unit().normal()
            if (inward.dot(centre - a) < 0) inward = inward * -1.0
            // Each half of the side is measured on its own, as strips are often wedges.
            val near = tableDepth(picture, a, b, inward, short, 0.07, 0.5)
            val far = tableDepth(picture, a, b, inward, short, 0.5, 0.93)
            val slope = (far - near) / 0.43
            val atStart = (near - slope * 0.285).coerceIn(0.0, MAX_TRIM) + SAFETY
            val atEnd = (far + slope * 0.285).coerceIn(0.0, MAX_TRIM) + SAFETY
            val start = a + inward * (atStart * short)
            Line(start, b + inward * (atEnd * short) - start)
        }
        val corners = List(4) {
            val crossing = intersect(lines[(it + 3) % 4], lines[it])
            if (crossing == null || (crossing - quad[it]).length() > 0.06 * short) quad[it] else crossing
        }
        return FoundPage(DoubleArray(8) { if (it % 2 == 0) corners[it / 2].x / w else corners[it / 2].y / h }, found.confidence)
    }

    /** How far the table reaches in past a side, as a share of the page's short side. */
    private fun tableDepth(picture: Pixels, a: P, b: P, inward: P, short: Double, from: Double, to: Double): Double {
        val depths = ArrayList<Double>()
        for (s in 0 until SAMPLES) {
            val p = a + (b - a) * (from + (to - from) * s / (SAMPLES - 1))
            if (!inPicture(p - inward * (OUTSIDE * short), picture.width, picture.height)) continue
            val table = average(picture, p, inward, short, -OUTSIDE, -OUTSIDE / 2)
            val page = average(picture, p, inward, short, MAX_TRIM, MAX_TRIM * 1.6)
            val contrast = FloatArray(3) { page[it] - table[it] }
            val strength = contrast.sumOf { (it * it).toDouble() }
            if (strength < MIN_CONTRAST * MIN_CONTRAST) continue
            var depth = MAX_TRIM
            while (depth > -OUTSIDE / 2) {
                val q = p + inward * (depth * short)
                val likePage = (0 until 3).sumOf { ((sample(picture, q, it) - table[it]) * contrast[it]).toDouble() } / strength
                if (likePage < 0.6) break
                depth -= 0.001
            }
            depths += depth
        }
        if (depths.size < SAMPLES * 0.4) return 0.0
        depths.sort()
        return depths[(depths.size * 0.8).toInt()]
    }

    private fun average(picture: Pixels, p: P, inward: P, short: Double, from: Double, to: Double): FloatArray {
        val sum = FloatArray(3)
        for (i in 0 until 8) {
            val q = p + inward * ((from + (to - from) * i / 7) * short)
            for (c in 0 until 3) sum[c] += sample(picture, q, c) / 8
        }
        return sum
    }

    /** A card's rounded corners, in shares of its short side: [inset] is how much of the curve the crop has already cut off. */
    class Rounding(val radius: Double, val inset: Double)

    /** Finds the rounded corners of a flat [card], or null if they are square. */
    fun roundedCorners(card: Pixels): Rounding? {
        val short = min(card.width, card.height).toDouble()
        if (max(card.width, card.height) / short !in CARD_SHAPES) return null
        val right = card.width - 1.0
        val bottom = card.height - 1.0
        val corners = listOf(P(0.0, 0.0) to P(1.0, 1.0), P(right, 0.0) to P(-1.0, 1.0), P(right, bottom) to P(-1.0, -1.0), P(0.0, bottom) to P(1.0, -1.0))
        val gap = max(1.2, short * 0.006)
        var best: Rounding? = null
        var bestVotes = 0.0
        for (r in 6..20) for (i in 0..4) {
            val radius = r * 0.005
            val inset = i * 0.004
            // The curve must still be visible inside the picture.
            if ((radius - inset) * sqrt(2.0) - radius < 0.004) continue
            var votes = 0.0
            var agreeing = 0
            for ((tip, way) in corners) {
                val middle = tip + way * ((radius - inset) * short)
                fun ring(distance: Double) = List(9) {
                    val angle = Math.toRadians(30.0 + 30.0 * it / 8)
                    val x = middle.x - way.x * cos(angle) * distance
                    val y = middle.y - way.y * sin(angle) * distance
                    val q = P(x.coerceIn(0.0, card.width - 2.0), y.coerceIn(0.0, card.height - 2.0))
                    FloatArray(3) { c -> sample(card, q, c) }
                }
                val outside = ring(radius * short + gap)
                val inside = ring(radius * short - gap)
                // The change has to be there all along the curve, not just at one spot.
                val steps = List(9) { n -> (0 until 3).sumOf { c -> abs(outside[n][c] - inside[n][c]).toDouble() } }.sorted()
                if (steps[2] > 45) agreeing++
                votes += min(steps[2], 250.0)
            }
            if (agreeing >= 3 && votes > bestVotes) {
                bestVotes = votes
                best = Rounding(radius, inset)
            }
        }
        return best
    }

    private fun inPicture(p: P, w: Int, h: Int) = p.x > 2 && p.y > 2 && p.x < w - 3 && p.y < h - 3

    private fun difference(picture: Pixels, a: P, b: P): Float {
        var sum = 0f
        for (c in 0 until 3) sum += abs(sample(picture, a, c) - sample(picture, b, c))
        return sum
    }

    private fun sample(picture: Pixels, p: P, channel: Int): Float {
        val x = p.x.toInt()
        val y = p.y.toInt()
        val fx = (p.x - x).toFloat()
        val fy = (p.y - y).toFloat()
        val i = (y * picture.width + x) * 3 + channel
        val down = picture.width * 3
        val v = picture.rgb
        return (v[i] * (1 - fx) + v[i + 3] * fx) * (1 - fy) + (v[i + down] * (1 - fx) + v[i + down + 3] * fx) * fy
    }

    /**
     * The flat page's size in pixels. A tilted photo squashes a page, so its true
     * shape is worked out from the perspective, assuming a phone's usual lens.
     */
    fun pageSize(cornersPx: DoubleArray, photoWidth: Int, photoHeight: Int, maxSide: Int): Pair<Int, Int> {
        val q = List(4) { P(cornersPx[it * 2] - photoWidth / 2.0, cornersPx[it * 2 + 1] - photoHeight / 2.0) }
        val width = max((q[1] - q[0]).length(), (q[2] - q[3]).length())
        val height = max((q[3] - q[0]).length(), (q[2] - q[1]).length())
        var ratio = trueRatio(q[0], q[1], q[3], q[2], LENS * max(photoWidth, photoHeight)) ?: (height / max(1.0, width))
        val measured = height / max(1.0, width)
        // Far from what is seen, the assumption (e.g. an uncropped photo) must be wrong.
        if (ratio > measured * 2.2 || ratio < measured / 2.2) ratio = measured
        for (standard in STANDARD_RATIOS) for (r in doubleArrayOf(standard, 1 / standard)) if (abs(ratio / r - 1) < 0.03) ratio = r
        var w = max(width, height / ratio)
        var h = w * ratio
        val shrink = min(1.0, maxSide / max(w, h))
        w *= shrink
        h *= shrink
        return Pair(max(16, w.roundToInt()), max(16, h.roundToInt()))
    }

    /** Height over width, after Zhang and He, "Whiteboard scanning and image enhancement". */
    private fun trueRatio(m1: P, m2: P, m3: P, m4: P, f: Double): Double? {
        fun triple(a: P, b: P, c: P) = (a.y - b.y) * c.x + (b.x - a.x) * c.y + a.cross(b)
        val d2 = triple(m2, m4, m3)
        val d3 = triple(m3, m4, m2)
        if (abs(d2) < 1e-6 || abs(d3) < 1e-6) return null
        val k2 = triple(m1, m4, m3) / d2
        val k3 = triple(m1, m4, m2) / d3
        fun size(k: Double, m: P) = sqrt(((k * m.x - m1.x).pow(2) + (k * m.y - m1.y).pow(2)) / (f * f) + (k - 1).pow(2))
        val across = size(k2, m2)
        return if (across < 1e-9) null else size(k3, m3) / across
    }

    private const val SAMPLES = 48

    // Shares of the page's short side.
    private const val MAX_TRIM = 0.018
    private const val OUTSIDE = 0.03
    private const val SAFETY = 0.002
    private const val MIN_CONTRAST = 40f

    // Long side over short: bank and business cards, but no paper sizes.
    private val CARD_SHAPES = 1.5..1.95

    /** Typical main camera: about 26 mm on a 36 mm wide frame. */
    private const val LENS = 0.72

    /** A4, US Letter, bank card. */
    private val STANDARD_RATIOS = doubleArrayOf(1.4142, 1.2941, 1.5858)
    private val NEIGHBOURS = listOf(-1 to 0, 1 to 0, 0 to -1, 0 to 1)
}
