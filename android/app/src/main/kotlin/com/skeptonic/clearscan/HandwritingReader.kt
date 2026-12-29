package com.skeptonic.clearscan

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.IOException
import java.nio.FloatBuffer
import java.nio.channels.FileChannel
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Reads handwriting (and print) with two small neural networks bundled in the
 * APK and run entirely on the phone: one marks where the writing is, the other
 * reads one piece at a time. See assets/handwriting/README.md.
 *
 * Not thread-safe: call from a single background thread.
 */
class HandwritingReader(private val context: Context) : AutoCloseable {
    private val env = OrtEnvironment.getEnvironment()
    private val finder = session("finder.onnx")
    private val reader = session("reader.onnx")
    private val decoder = LineDecoder(list("letters.txt") + " ", list("words.txt"))

    private var page: Picture? = null
    private var lines: List<List<TextBox>> = emptyList()

    private fun list(name: String) =
        context.assets.open("handwriting/$name").bufferedReader().readLines().filter { it.isNotEmpty() }

    private fun session(name: String): OrtSession {
        val options = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(Runtime.getRuntime().availableProcessors().coerceIn(1, 4))
            // Let idle threads sleep instead of busy-waiting: kinder to the battery.
            addConfigEntry("session.intra_op.allow_spinning", "0")
        }
        // Stored uncompressed (see build.gradle), so it maps straight from the
        // APK instead of being copied into the app's limited heap.
        context.assets.openFd("handwriting/$name").use { fd ->
            fd.createInputStream().channel.use { channel ->
                val model = channel.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
                return env.createSession(model, options)
            }
        }
    }

    /** Loads a page and finds its lines of writing. Returns how many there are. */
    fun open(path: String): Int = open(load(path))

    fun open(picture: Picture): Int {
        page = picture
        lines = TextLayout.readingOrder(find(picture))
        return lines.size
    }

    /** Reads line [index] of the open page. */
    fun readLine(index: Int): String {
        val page = page ?: throw IOException("No page is open.")
        return lines[index].map { read(page, it) }.filter { it.isNotEmpty() }.joinToString(" ")
    }

    private fun find(page: Picture): List<TextBox> {
        val scale = FINDER_SIDE.toDouble() / max(page.width, page.height)
        val w = max(1, (page.width * scale / 32).roundToInt()) * 32
        val h = max(1, (page.height * scale / 32).roundToInt()) * 32
        val whole = TextBox(page.width / 2.0, page.height / 2.0, page.width.toDouble(), page.height.toDouble(), 0.0)
        val input = TextLayout.sample(page, whole, w, h)
        // This network wants each colour centred on what is usual in photos.
        for (c in 0 until 3) for (i in 0 until w * h) {
            val at = c * w * h + i
            input[at] = ((input[at] + 1) / 2 - USUAL[c]) / SPREAD[c]
        }
        return run(finder, input, h, w) { TextLayout.boxes(it.toArray(w * h), w, h, page.width, page.height) }
    }

    private fun read(page: Picture, box: TextBox): String {
        val width = (box.width * STRETCH * READER_HEIGHT / box.height).roundToInt().coerceIn(24, 2400)
        val input = TextLayout.sample(page, box, width, READER_HEIGHT)
        return run(reader, input, READER_HEIGHT, width) { decoder.decode(it.toArray(it.remaining())) }
    }

    private fun <T> run(network: OrtSession, input: FloatArray, height: Int, width: Int, use: (FloatBuffer) -> T): T =
        OnnxTensor.createTensor(env, FloatBuffer.wrap(input), longArrayOf(1, 3, height.toLong(), width.toLong())).use { tensor ->
            network.run(mapOf("x" to tensor)).use { use((it[0] as OnnxTensor).floatBuffer) }
        }

    private fun FloatBuffer.toArray(size: Int) = FloatArray(size).also { get(it) }

    private fun load(path: String): Picture {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, options)
        if (options.outWidth <= 0) throw IOException("This picture could not be read.")
        options.inSampleSize = 1
        while (max(options.outWidth, options.outHeight) / (options.inSampleSize * 2) >= PAGE_SIDE) options.inSampleSize *= 2
        options.inJustDecodeBounds = false
        val bitmap = BitmapFactory.decodeFile(path, options) ?: throw IOException("This picture could not be read.")
        return pictureOf(bitmap).also { bitmap.recycle() }
    }

    override fun close() {
        page = null
        finder.close()
        reader.close()
    }

    companion object {
        /** Enough detail for small writing; sharper photos only cost memory. */
        private const val PAGE_SIDE = 2400
        private const val FINDER_SIDE = 1280
        private const val READER_HEIGHT = 48

        /** Slightly widened, tight handwriting keeps its gaps between words. */
        private const val STRETCH = 1.15
        // Blue, green, red.
        private val USUAL = floatArrayOf(0.485f, 0.456f, 0.406f)
        private val SPREAD = floatArrayOf(0.229f, 0.224f, 0.225f)

        fun pictureOf(bitmap: Bitmap): Picture {
            val argb = IntArray(bitmap.width * bitmap.height)
            bitmap.getPixels(argb, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
            return Picture(bitmap.width, bitmap.height, argb)
        }
    }
}
