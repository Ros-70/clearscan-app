package com.skeptonic.clearscan

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import java.nio.ByteBuffer
import java.nio.FloatBuffer
import java.nio.channels.FileChannel
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/**
 * Finds the page in a picture with ClearScan's own small neural network, which
 * marks page and corners on a thumbnail, followed by exact geometry.
 *
 * Not thread-safe: each thread needs its own.
 */
class PageFinder(context: Context) : AutoCloseable {
    private val env = OrtEnvironment.getEnvironment()
    private val session: OrtSession = OrtSession.SessionOptions().run {
        setIntraOpNumThreads(2)
        addConfigEntry("session.intra_op.allow_spinning", "0")
        context.assets.openFd("page_finder/model.onnx").use { fd ->
            fd.createInputStream().channel.use {
                env.createSession(it.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength), this)
            }
        }
    }

    /** Quick answer for one live camera frame ([rgba] rows, turned [rotation] degrees clockwise to be upright). */
    fun findInFrame(rgba: ByteBuffer, stride: Int, width: Int, height: Int, rotation: Int): FoundPage? =
        look(uprightPixels(rgba, stride, width, height, rotation), WHOLE, thorough = false)

    /** Best answer for a photo already taken. */
    fun findInPhoto(photo: Bitmap): FoundPage? = find(pixelsOf(photo, DETAIL))

    fun find(picture: Pixels): FoundPage? {
        val first = look(picture, WHOLE, thorough = true) ?: return null
        // A closer second look at just the page gives finer corners.
        val near = around(first.corners, 0.12)
        val second = look(picture, near, thorough = true)
        val best = if (second != null && agree(first, second) && second.confidence > first.confidence - 0.15) {
            FoundPage(second.corners, max(first.confidence, second.confidence))
        } else {
            first
        }
        return PageGeometry.trim(PageGeometry.sharpen(best, picture), picture)
    }

    /** left, top, right, bottom, each 0..1. */
    private class Region(val l: Double, val t: Double, val r: Double, val b: Double)

    private fun around(corners: DoubleArray, margin: Double): Region {
        val xs = corners.filterIndexed { i, _ -> i % 2 == 0 }
        val ys = corners.filterIndexed { i, _ -> i % 2 == 1 }
        val mx = (xs.max() - xs.min()) * margin
        val my = (ys.max() - ys.min()) * margin
        return Region(max(0.0, xs.min() - mx), max(0.0, ys.min() - my), min(1.0, xs.max() + mx), min(1.0, ys.max() + my))
    }

    private fun agree(a: FoundPage, b: FoundPage): Boolean = (0 until 4).any { shift ->
        (0 until 8).all { kotlin.math.abs(a.corners[it] - b.corners[(it + shift * 2) % 8]) < 0.08 }
    }

    private fun look(picture: Pixels, region: Region, thorough: Boolean): FoundPage? {
        // The network expects portrait; turn landscape views a quarter.
        val turned = (region.r - region.l) * picture.width > (region.b - region.t) * picture.height
        val input = thumbnail(picture, region, turned)
        val output = FloatArray(2 * OUT_W * OUT_H)
        val flips = if (thorough) 4 else 1
        for (flip in 0 until flips) run(flipped(input, flip), flip, output, 1f / flips)
        val cells = OUT_W * OUT_H
        val found = PageGeometry.fit(output.copyOfRange(0, cells), output.copyOfRange(cells, 2 * cells), OUT_W, OUT_H) ?: return null
        val c = found.corners
        val placed = DoubleArray(8)
        for (i in 0 until 4) {
            val x = if (turned) 1 - c[i * 2 + 1] else c[i * 2]
            val y = if (turned) c[i * 2] else c[i * 2 + 1]
            // Turning moves "top left" on by one corner; keep the order starting there.
            val to = if (turned) (i + 1) % 4 else i
            placed[to * 2] = region.l + x * (region.r - region.l)
            placed[to * 2 + 1] = region.t + y * (region.b - region.t)
        }
        return FoundPage(placed, found.confidence)
    }

    private fun run(input: FloatArray, flip: Int, sum: FloatArray, weight: Float) {
        val shape = longArrayOf(1, 3, IN_H.toLong(), IN_W.toLong())
        OnnxTensor.createTensor(env, FloatBuffer.wrap(input), shape).use { tensor ->
            session.run(mapOf("image" to tensor)).use { result ->
                val out = (result[0] as OnnxTensor).floatBuffer
                for (c in 0 until 2) for (y in 0 until OUT_H) for (x in 0 until OUT_W) {
                    val fx = if (flip and 1 != 0) OUT_W - 1 - x else x
                    val fy = if (flip and 2 != 0) OUT_H - 1 - y else y
                    sum[(c * OUT_H + y) * OUT_W + x] += out[(c * OUT_H + fy) * OUT_W + fx] * weight
                }
            }
        }
    }

    private fun flipped(input: FloatArray, flip: Int): FloatArray {
        if (flip == 0) return input
        val out = FloatArray(input.size)
        for (c in 0 until 3) for (y in 0 until IN_H) for (x in 0 until IN_W) {
            val fx = if (flip and 1 != 0) IN_W - 1 - x else x
            val fy = if (flip and 2 != 0) IN_H - 1 - y else y
            out[(c * IN_H + y) * IN_W + x] = input[(c * IN_H + fy) * IN_W + fx]
        }
        return out
    }

    /** The network's input: [region] averaged down to a small channel-first picture. */
    private fun thumbnail(p: Pixels, region: Region, turned: Boolean): FloatArray {
        val x0 = region.l * p.width
        val y0 = region.t * p.height
        val w = (region.r - region.l) * p.width
        val h = (region.b - region.t) * p.height
        val outW = if (turned) IN_H else IN_W
        val outH = if (turned) IN_W else IN_H
        val out = FloatArray(3 * IN_W * IN_H)
        for (y in 0 until outH) for (x in 0 until outW) {
            val left = min(p.width - 1, (x0 + w * x / outW).toInt())
            val right = min(p.width, max(left + 1, ceil(x0 + w * (x + 1) / outW - 1e-6).toInt()))
            val top = min(p.height - 1, (y0 + h * y / outH).toInt())
            val bottom = min(p.height, max(top + 1, ceil(y0 + h * (y + 1) / outH - 1e-6).toInt()))
            var r = 0f
            var g = 0f
            var b = 0f
            for (sy in top until bottom) for (sx in left until right) {
                val i = (sy * p.width + sx) * 3
                r += p.rgb[i]
                g += p.rgb[i + 1]
                b += p.rgb[i + 2]
            }
            val n = (right - left) * (bottom - top)
            // A quarter turn anticlockwise when the view is landscape.
            val cell = if (turned) (IN_H - 1 - x) * IN_W + y else y * IN_W + x
            out[cell] = r / n
            out[IN_W * IN_H + cell] = g / n
            out[2 * IN_W * IN_H + cell] = b / n
        }
        return out
    }

    override fun close() = session.close()

    companion object {
        private const val IN_W = 256
        private const val IN_H = 320
        private const val OUT_W = 128
        private const val OUT_H = 160
        private const val DETAIL = 1100
        private val WHOLE = Region(0.0, 0.0, 1.0, 1.0)

        fun pixelsOf(photo: Bitmap, longSide: Int): Pixels {
            var current = photo
            while (true) {
                val scale = min(1.0, longSide.toDouble() / max(current.width, current.height))
                // Halve step by step, so fine edges average out instead of aliasing.
                val step = max(scale, 0.5)
                if (step == 1.0) break
                val next = Bitmap.createScaledBitmap(
                    current, max(1, Math.round(current.width * step).toInt()), max(1, Math.round(current.height * step).toInt()), true,
                )
                if (current !== photo) current.recycle()
                current = next
            }
            val argb = IntArray(current.width * current.height)
            current.getPixels(argb, 0, current.width, 0, 0, current.width, current.height)
            val rgb = FloatArray(argb.size * 3)
            for (i in argb.indices) {
                rgb[i * 3] = ((argb[i] shr 16) and 0xff).toFloat()
                rgb[i * 3 + 1] = ((argb[i] shr 8) and 0xff).toFloat()
                rgb[i * 3 + 2] = (argb[i] and 0xff).toFloat()
            }
            return Pixels(current.width, current.height, rgb).also { if (current !== photo) current.recycle() }
        }

        fun uprightPixels(rgba: ByteBuffer, stride: Int, width: Int, height: Int, rotation: Int): Pixels {
            val sideways = rotation % 180 != 0
            val w = if (sideways) height else width
            val h = if (sideways) width else height
            val rgb = FloatArray(w * h * 3)
            for (y in 0 until height) for (x in 0 until width) {
                val from = y * stride + x * 4
                val to = 3 * when (rotation) {
                    90 -> x * w + (height - 1 - y)
                    180 -> (height - 1 - y) * w + (width - 1 - x)
                    270 -> (width - 1 - x) * w + y
                    else -> y * w + x
                }
                for (c in 0 until 3) rgb[to + c] = (rgba.get(from + c).toInt() and 0xff).toFloat()
            }
            return Pixels(w, h, rgb)
        }
    }
}
