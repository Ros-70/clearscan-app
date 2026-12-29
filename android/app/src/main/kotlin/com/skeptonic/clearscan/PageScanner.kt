package com.skeptonic.clearscan

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import androidx.exifinterface.media.ExifInterface
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Turns a photo of a page into the page itself: finds the corners (unless given
 * them), then flattens and crops. Call from a single background thread.
 */
class PageScanner(private val context: Context) : AutoCloseable {
    private var finder: PageFinder? = null

    /** Replaces [photo], a temporary file, with an upright copy and the flat page. */
    fun scan(photo: String): Map<String, Any?> {
        val upright = loadUpright(photo)
        try {
            val found = finder().findInPhoto(upright)
            val keep = File.createTempFile("photo", ".jpg", context.cacheDir)
            save(upright, keep)
            val page = if (found == null) keep.path else flatten(upright, found.corners).path
            File(photo).delete()
            return mapOf(
                "photo" to keep.path,
                "page" to page,
                "corners" to found?.corners,
                "confidence" to (found?.confidence ?: 0.0),
            )
        } finally {
            upright.recycle()
        }
    }

    private fun finder() = finder ?: PageFinder(context).also { finder = it }

    fun findEdges(photo: String): DoubleArray? {
        val upright = loadUpright(photo)
        try {
            return finder().findInPhoto(upright)?.corners
        } finally {
            upright.recycle()
        }
    }

    fun crop(photo: String, corners: DoubleArray): String {
        val upright = loadUpright(photo)
        try {
            return flatten(upright, corners).path
        } finally {
            upright.recycle()
        }
    }

    private fun flatten(photo: Bitmap, corners: DoubleArray): File {
        val px = FloatArray(8) { (corners[it] * if (it % 2 == 0) photo.width else photo.height).toFloat() }
        val (width, height) = PageGeometry.pageSize(DoubleArray(8) { px[it].toDouble() }, photo.width, photo.height, MAX_SIDE)
        val target = floatArrayOf(0f, 0f, width.toFloat(), 0f, width.toFloat(), height.toFloat(), 0f, height.toFloat())
        val matrix = Matrix()
        if (!matrix.setPolyToPoly(px, 0, target, 0, 4)) throw IOException("Those corners don't make a page.")
        val page = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            Canvas(page).apply {
                drawColor(Color.WHITE)
                drawBitmap(photo, matrix, Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG))
            }
            whitenCorners(page)
            return File.createTempFile("page", ".jpg", context.cacheDir).also { save(page, it) }
        } finally {
            page.recycle()
        }
    }

    /** Paints out the bits of table left in the corners of a rounded card. */
    private fun whitenCorners(page: Bitmap) {
        val found = PageGeometry.roundedCorners(PageFinder.pixelsOf(page, 900)) ?: return
        val short = min(page.width, page.height)
        // A touch rounder than measured, so no dark hairline is left along the curve.
        val radius = (found.radius * 1.08 * short).toFloat()
        val out = (found.inset * short).toFloat()
        val card = RectF(-out, -out, page.width + out, page.height + out)
        val outside = Path().apply {
            fillType = Path.FillType.INVERSE_WINDING
            addRoundRect(card, radius, radius, Path.Direction.CW)
        }
        Canvas(page).drawPath(outside, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })
    }

    private fun loadUpright(path: String): Bitmap {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, options)
        if (options.outWidth <= 0) throw IOException("This picture could not be read.")
        // Beyond about 16 megapixels there is no more detail in a page, only
        // memory use; halve oversized sensors' output.
        options.inSampleSize = 1
        while (max(options.outWidth, options.outHeight) / options.inSampleSize > MAX_PHOTO_SIDE) options.inSampleSize *= 2
        options.inJustDecodeBounds = false
        val bitmap = BitmapFactory.decodeFile(path, options) ?: throw IOException("This picture could not be read.")
        val exif = ExifInterface(path)
        if (exif.rotationDegrees == 0 && !exif.isFlipped) return bitmap
        val matrix = Matrix().apply {
            if (exif.isFlipped) postScale(-1f, 1f)
            postRotate(exif.rotationDegrees.toFloat())
        }
        return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
            .also { if (it !== bitmap) bitmap.recycle() }
    }

    private fun save(bitmap: Bitmap, file: File) = FileOutputStream(file).use {
        if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 93, it)) throw IOException("The page could not be saved.")
    }

    override fun close() {
        finder?.close()
        finder = null
    }

    private companion object {
        const val MAX_PHOTO_SIDE = 5000
        const val MAX_SIDE = 4000
    }
}
