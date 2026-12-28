package com.skeptonic.clearscan

import android.Manifest
import android.content.pm.PackageManager
import android.os.SystemClock
import android.util.Size
import android.view.Surface
import androidx.camera.core.AspectRatio
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.SurfaceOrientedMeteringPointFactory
import androidx.camera.core.SurfaceRequest
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/**
 * The document scanner's camera: a live preview that reports where the page is
 * several times a second, and takes full-quality photos on request.
 */
class ScannerCamera(private val activity: MainActivity, private val textures: TextureRegistry) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private var session: Session? = null
    private var events: EventChannel.EventSink? = null
    private var permission: MethodChannel.Result? = null

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
        events = sink
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val session = session
        when (call.method) {
            "hasPermission" -> result.success(hasPermission())
            "requestPermission" -> requestPermission(result)
            "start" -> {
                session?.close()
                this.session = Session().also { it.start(result) }
            }
            "stop" -> {
                close()
                result.success(null)
            }
            else -> when {
                session?.camera == null -> result.error("CLOSED", "The camera isn't open.", null)
                call.method == "capture" -> session.capture(result)
                call.method == "setFlash" -> session.setFlash(call.arguments as String, result)
                call.method == "setExposure" -> session.setExposure(call.arguments as Double, result)
                call.method == "focus" -> session.focus(call.argument("x")!!, call.argument("y")!!, result)
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        session?.close()
        session = null
    }

    private fun hasPermission() =
        ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    private fun requestPermission(result: MethodChannel.Result) {
        if (hasPermission()) {
            result.success(true)
            return
        }
        permission?.success(false)
        permission = result
        ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.CAMERA), PERMISSION_REQUEST)
    }

    fun onPermissionResult(requestCode: Int, grants: IntArray) {
        if (requestCode != PERMISSION_REQUEST) return
        permission?.success(grants.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        permission = null
    }

    private inner class Session {
        var camera: Camera? = null
            private set

        private val main = ContextCompat.getMainExecutor(activity)
        // CameraX may hand over one last frame while closing; drop it rather than crash.
        private val analysis: ExecutorService =
            ThreadPoolExecutor(1, 1, 0, TimeUnit.SECONDS, LinkedBlockingQueue(), ThreadPoolExecutor.DiscardPolicy())
        private val texture = textures.createSurfaceProducer()
        private var provider: ProcessCameraProvider? = null
        private var closed = false

        private val preview = Preview.Builder().setResolutionSelector(fourByThree(near(1440, 1080))).build()
        private val capture = ImageCapture.Builder()
            .setResolutionSelector(fourByThree(ResolutionStrategy.HIGHEST_AVAILABLE_STRATEGY))
            .setCaptureMode(ImageCapture.CAPTURE_MODE_MAXIMIZE_QUALITY)
            .build()
        private val frames = ImageAnalysis.Builder()
            .setResolutionSelector(fourByThree(near(640, 480)))
            .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .build()

        // Used only on the analysis thread.
        private var finder: PageFinder? = null
        private var lastFrame = 0L

        private fun near(width: Int, height: Int) =
            ResolutionStrategy(Size(width, height), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)

        private fun fourByThree(strategy: ResolutionStrategy) = ResolutionSelector.Builder()
            .setAspectRatioStrategy(AspectRatioStrategy(AspectRatio.RATIO_4_3, AspectRatioStrategy.FALLBACK_RULE_AUTO))
            .setResolutionStrategy(strategy)
            .build()

        fun start(result: MethodChannel.Result) {
            val future = ProcessCameraProvider.getInstance(activity)
            future.addListener({
                try {
                    if (closed) {
                        result.error("CLOSED", "The camera was closed.", null)
                        return@addListener
                    }
                    val provider = future.get().also { provider = it }
                    if (!provider.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA)) {
                        result.error("CAMERA", "This phone has no back camera.", null)
                        return@addListener
                    }
                    // The screen is locked upright while scanning.
                    for (set in listOf(preview::setTargetRotation, capture::setTargetRotation, frames::setTargetRotation)) {
                        set(Surface.ROTATION_0)
                    }
                    preview.setSurfaceProvider(main, ::provideSurface)
                    frames.setAnalyzer(analysis, ::analyze)
                    provider.unbindAll()
                    val camera = provider.bindToLifecycle(activity, CameraSelector.DEFAULT_BACK_CAMERA, preview, capture, frames)
                    this.camera = camera
                    val exposure = camera.cameraInfo.exposureState
                    val step = exposure.exposureCompensationStep.toDouble()
                    val range = exposure.exposureCompensationRange.takeIf { exposure.isExposureCompensationSupported }
                    // Some Android versions turn the picture upright for us.
                    val turn = if (texture.handlesCropAndRotation()) 0 else camera.cameraInfo.getSensorRotationDegrees(Surface.ROTATION_0) / 90
                    result.success(
                        mapOf(
                            "texture" to texture.id(),
                            "quarterTurns" to turn,
                            "hasFlash" to camera.cameraInfo.hasFlashUnit(),
                            "minExposure" to (range?.lower ?: 0) * step,
                            "maxExposure" to (range?.upper ?: 0) * step,
                        ),
                    )
                } catch (e: Exception) {
                    result.error("CAMERA", "The camera could not be opened. ${e.message ?: ""}".trim(), null)
                }
            }, main)
        }

        private fun provideSurface(request: SurfaceRequest) {
            if (closed) {
                request.willNotProvideSurface()
                return
            }
            texture.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
                // Android frees the surface while the app is in the background;
                // this makes CameraX ask for a new one.
                @Deprecated("Replaced by onSurfaceCleanup in later Flutter versions.")
                override fun onSurfaceDestroyed() {
                    request.invalidate()
                }
            })
            texture.setSize(request.resolution.width, request.resolution.height)
            val surface = texture.surface
            request.provideSurface(surface, main) { surface.release() }
        }

        private fun analyze(frame: ImageProxy) {
            frame.use {
                val now = SystemClock.elapsedRealtime()
                if (closed || now - lastFrame < MIN_FRAME_GAP_MS) return
                lastFrame = now
                val message = try {
                    val finder = finder ?: PageFinder(activity.applicationContext).also { finder = it }
                    val plane = it.planes[0]
                    val found = finder.findInFrame(plane.buffer, plane.rowStride, it.width, it.height, it.imageInfo.rotationDegrees)
                    mapOf("corners" to found?.corners, "confidence" to (found?.confidence ?: 0.0), "time" to now)
                } catch (e: Throwable) {
                    mapOf("error" to (e.message ?: e.javaClass.simpleName))
                }
                main.execute { events?.success(message) }
            }
        }

        fun capture(result: MethodChannel.Result) {
            val file = File.createTempFile("scan", ".jpg", activity.cacheDir)
            val options = ImageCapture.OutputFileOptions.Builder(file).build()
            capture.takePicture(options, main, object : ImageCapture.OnImageSavedCallback {
                override fun onImageSaved(output: ImageCapture.OutputFileResults) = result.success(file.path)

                override fun onError(e: ImageCaptureException) {
                    file.delete()
                    result.error("CAPTURE", "That photo didn't work. Please try again.", e.message)
                }
            })
        }

        fun setFlash(mode: String, result: MethodChannel.Result) {
            camera?.cameraControl?.enableTorch(mode == "torch")
            capture.flashMode = when (mode) {
                "auto" -> ImageCapture.FLASH_MODE_AUTO
                "always" -> ImageCapture.FLASH_MODE_ON
                else -> ImageCapture.FLASH_MODE_OFF
            }
            result.success(null)
        }

        fun setExposure(ev: Double, result: MethodChannel.Result) {
            val state = camera!!.cameraInfo.exposureState
            if (state.isExposureCompensationSupported) {
                val index = Math.round(ev / state.exposureCompensationStep.toDouble()).toInt()
                camera!!.cameraControl.setExposureCompensationIndex(
                    index.coerceIn(state.exposureCompensationRange.lower, state.exposureCompensationRange.upper),
                )
            }
            result.success(null)
        }

        /** [x], [y] are 0..1 across the upright picture. */
        fun focus(x: Double, y: Double, result: MethodChannel.Result) {
            // Metering works in the sensor's own, sideways, coordinates.
            val (sx, sy) = when (camera!!.cameraInfo.getSensorRotationDegrees(Surface.ROTATION_0)) {
                90 -> y to 1 - x
                180 -> 1 - x to 1 - y
                270 -> 1 - y to x
                else -> x to y
            }
            val point = SurfaceOrientedMeteringPointFactory(1f, 1f, frames).createPoint(sx.toFloat(), sy.toFloat())
            camera!!.cameraControl.startFocusAndMetering(FocusMeteringAction.Builder(point).build())
            result.success(null)
        }

        fun close() {
            closed = true
            frames.clearAnalyzer()
            provider?.unbind(preview, capture, frames)
            camera = null
            texture.release()
            analysis.execute {
                finder?.close()
                finder = null
            }
            analysis.shutdown()
        }
    }

    private companion object {
        const val PERMISSION_REQUEST = 7393
        const val MIN_FRAME_GAP_MS = 90L
    }
}
