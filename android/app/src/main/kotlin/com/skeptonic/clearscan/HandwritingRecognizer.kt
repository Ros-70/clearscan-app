package com.skeptonic.clearscan

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Rect
import java.nio.FloatBuffer
import java.nio.LongBuffer
import java.nio.channels.FileChannel

/**
 * Reads one line of cursive handwriting at a time with TrOCR (Microsoft's
 * handwriting model), bundled in the APK and run entirely on the phone.
 *
 * Not thread-safe: call from a single background thread.
 */
class HandwritingRecognizer(private val context: Context) : AutoCloseable {
    private val env = OrtEnvironment.getEnvironment()
    private val encoder = session("encoder.onnx")
    private val decoder = session("decoder.onnx")
    private val vocab: List<String> = context.assets.open("trocr/vocab.txt").bufferedReader().readLines()

    private fun session(name: String): OrtSession {
        val options = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(Runtime.getRuntime().availableProcessors().coerceIn(1, 4))
            // Let idle threads sleep instead of busy-waiting: kinder to the battery.
            addConfigEntry("session.intra_op.allow_spinning", "0")
        }
        // Stored uncompressed (see build.gradle), so it maps straight from the
        // APK instead of being copied into the app's limited heap.
        context.assets.openFd("trocr/$name").use { fd ->
            fd.createInputStream().channel.use { channel ->
                val model = channel.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
                return env.createSession(model, options)
            }
        }
    }

    fun recognizeLine(path: String, left: Int, top: Int, right: Int, bottom: Int): String {
        val pixels = loadLine(path, left, top, right, bottom)
        val shape = longArrayOf(1, 3, SIZE.toLong(), SIZE.toLong())
        OnnxTensor.createTensor(env, FloatBuffer.wrap(pixels), shape).use { image ->
            encoder.run(mapOf("pixel_values" to image)).use { encoded ->
                return decode(encoded[0] as OnnxTensor)
            }
        }
    }

    private fun loadLine(path: String, left: Int, top: Int, right: Int, bottom: Int): FloatArray {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        val area = Rect(left, top, right, bottom)
        require(area.intersect(0, 0, bounds.outWidth, bounds.outHeight)) { "Line is outside the picture" }

        @Suppress("DEPRECATION")
        val regions = BitmapRegionDecoder.newInstance(path, false)
        val line = regions!!.decodeRegion(area, null)
        regions.recycle()
        // The model was trained on lines squashed to a square; do the same.
        val square = shrink(line)

        val argb = IntArray(SIZE * SIZE)
        square.getPixels(argb, 0, SIZE, 0, 0, SIZE, SIZE)
        square.recycle()
        val out = FloatArray(3 * SIZE * SIZE)
        for (i in argb.indices) {
            out[i] = ((argb[i] shr 16) and 0xff) / 127.5f - 1f
            out[SIZE * SIZE + i] = ((argb[i] shr 8) and 0xff) / 127.5f - 1f
            out[2 * SIZE * SIZE + i] = (argb[i] and 0xff) / 127.5f - 1f
        }
        return out
    }

    /** Halves repeatedly first, so thin pen strokes aren't skipped over. */
    private fun shrink(source: Bitmap): Bitmap {
        var current = source
        while (true) {
            val w = if (current.width >= SIZE * 2) current.width / 2 else current.width
            val h = if (current.height >= SIZE * 2) current.height / 2 else current.height
            val last = w == current.width && h == current.height
            val next = Bitmap.createScaledBitmap(current, if (last) SIZE else w, if (last) SIZE else h, true)
            if (next !== current) current.recycle()
            if (last) return next
            current = next
        }
    }

    private fun decode(encoded: OnnxTensor): String {
        val tokens = ArrayList<Long>(MAX_TOKENS).apply { add(END) }
        while (tokens.size < MAX_TOKENS) {
            val ids = OnnxTensor.createTensor(
                env, LongBuffer.wrap(tokens.toLongArray()), longArrayOf(1, tokens.size.toLong()),
            )
            val next = ids.use {
                decoder.run(mapOf("input_ids" to it, "encoder_hidden_states" to encoded), setOf("logits")).use { output ->
                    val logits = output[0] as OnnxTensor
                    val scores = logits.floatBuffer
                    val size = logits.info.shape[2].toInt()
                    val offset = (tokens.size - 1) * size
                    var best = 0
                    for (i in 1 until size) if (scores[offset + i] > scores[offset + best]) best = i
                    best.toLong()
                }
            }
            if (next == END || isLooping(tokens, next)) break
            tokens.add(next)
        }
        return tokens.drop(1)
            .filter { it > 3 }
            .joinToString("") { vocab.getOrElse(it.toInt()) { "" } }
            .replace('\u2581', ' ')
            .trim()
    }

    /** The model can get stuck repeating itself on smudges and blank paper. */
    private fun isLooping(tokens: List<Long>, next: Long): Boolean {
        val all = tokens + next
        return (1..4).any { size ->
            val repeats = if (size == 1) 6 else 4
            all.size > size * repeats && all.takeLast(size * repeats).chunked(size).distinct().size == 1
        }
    }

    override fun close() {
        encoder.close()
        decoder.close()
    }

    private companion object {
        const val SIZE = 384
        const val MAX_TOKENS = 96
        const val END = 2L
    }
}
