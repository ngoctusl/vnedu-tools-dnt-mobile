package vn.dnt.vnedutools.vnedu_tools_dnt

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.util.Size
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.exifinterface.media.ExifInterface
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.Segmenter
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.FloatBuffer
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class IdPhotoStudioActivity : ComponentActivity() {
    companion object {
        private const val REQ_CAMERA_PERM = 5201
        private const val REQ_PICK_IMAGE = 5202
    }

    private enum class RatioMode(val label: String, val w: Int, val h: Int) {
        R3X4("3×4", 525, 700),
        R4X6("4×6", 466, 700),
        R2X3("2×3", 466, 700)
    }

    private enum class BgMode(val label: String, val colorTop: Int, val colorBottom: Int) {
        ORIGINAL("Nền gốc", 0, 0),
        STUDIO_BLUE("Xanh thẻ", 0xFF2176C1.toInt(), 0xFF175C9E.toInt()),
        LIGHT_BLUE("Xanh sáng", 0xFF4FA3F7.toInt(), 0xFF2D7FD9.toInt()),
        WHITE("Trắng", 0xFFFFFFFF.toInt(), 0xFFF4F6FA.toInt()),
        RED("Đỏ", 0xFFD32F2F.toInt(), 0xFFB71C1C.toInt())
    }

    private enum class UniformMode(
        val label: String,
        val assetFile: String,
        val collarDip: Float = 0.23f,
        val collarCenterX: Float = 0.500f,
        val collarOpenW: Float = 0.235f,
        val neckDropFactor: Float = 0.22f,
        val widthScale: Float = 1.00f,
        val neckFillDepth: Float = 0.28f
    ) {
        NONE("Không đổi", "", 0.23f, 0.500f, 0.235f, 0.22f, 1.00f, 0.28f),
        AUTO("✨ Tự động", "", 0.25f, 0.500f, 0.235f, 0.22f, 1.00f, 0.28f),
        WHITE_SCARF("Sơ mi nam + Khăn quàng", "white_shirt_scarf.png", 0.295f, 0.500f, 0.245f, 0.215f, 0.99f, 0.30f),
        GIRL_LOTUS_SCARF("Cổ sen nữ + Khăn quàng", "girl_lotus_scarf.png", 0.292f, 0.482f, 0.215f, 0.235f, 1.04f, 0.30f),
        SHIRT_SCARF_GILE("Sơ mi + Gile + Khăn quàng", "shirt_scarf_gile.png", 0.290f, 0.490f, 0.215f, 0.220f, 1.03f, 0.30f),
        BLUE_SCARF("Sơ mi xanh + Khăn quàng", "blue_shirt_scarf.png", 0.292f, 0.496f, 0.223f, 0.215f, 1.01f, 0.30f),
        WHITE_SHIRT_BOY("Sơ mi trắng nam", "white_shirt_boy.png", 0.225f, 0.480f, 0.195f, 0.205f, 1.07f, 0.26f),
        WHITE_SHIRT_GIRL("Sơ mi cổ sen nữ", "white_shirt_girl.png", 0.230f, 0.500f, 0.240f, 0.225f, 0.99f, 0.26f),
        POLO_NAVY("Polo đồng phục", "polo_white_navy.png", 0.295f, 0.500f, 0.250f, 0.265f, 0.97f, 0.42f),
        GILE_NAVY("Sơ mi + Gile len", "gile_navy_shirt.png", 0.340f, 0.500f, 0.225f, 0.310f, 1.01f, 0.46f),
        SHIRT_TIE("Sơ mi + Cà vạt", "white_shirt_tie.png", 0.228f, 0.500f, 0.237f, 0.205f, 0.99f, 0.28f),
        VEST("Vest học sinh", "navy_vest_shirt.png", 0.270f, 0.500f, 0.248f, 0.215f, 0.98f, 0.30f)
    }

    private var studentName: String = ""
    private var className: String = ""
    private var startMode: String = "camera"

    private lateinit var rootLayout: FrameLayout
    private lateinit var cameraContainer: FrameLayout
    private lateinit var editorContainer: LinearLayout
    private lateinit var previewView: PreviewView
    private lateinit var guideOverlay: IdGuideOverlayView
    private lateinit var statusPill: TextView
    private lateinit var flashBtn: TextView

    private lateinit var resultImageView: ImageView
    private lateinit var editorProgress: ProgressBar
    private lateinit var editorStatusText: TextView

    private var cameraProvider: ProcessCameraProvider? = null
    private var currentZoomRatio: Float = 1.0f
    private var selectedCameraIndex: Int = 0
    private lateinit var camZoomBar: LinearLayout
    private lateinit var camZoomBadge: TextView
    private var imageCapture: ImageCapture? = null
    private var boundCamera: Camera? = null
    private var useFrontCamera: Boolean = false
    private var torchEnabled: Boolean = false

    private val workerExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private var faceDetector: FaceDetector? = null
    private var segmenter: Segmenter? = null
    private var modnetSession: OrtSession? = null
    private var faceParsingSession: OrtSession? = null
    private var studioAiActive: Boolean = false

    // Source & cached AI analysis
    private var rawSourceBitmap: Bitmap? = null
    private var croppedPersonBitmap: Bitmap? = null
    private var personMaskAlpha: FloatArray? = null
    private var maskW: Int = 0
    private var maskH: Int = 0
    private var faceParsingKeepMask: FloatArray? = null
    private var faceParsingHairMask: FloatArray? = null
    private var faceParsingClothMask: FloatArray? = null
    private var faceParsingSize: Int = 0
    private var measuredNeckCxNorm: Float = -1f
    private var measuredNeckHalfWNorm: Float = -1f
    private var measuredNeckBotNorm: Float = -1f
    private var detectedSourceFaces: List<RectF> = emptyList()
    private var selectedFaceIndex: Int = -1
    private val renderGeneration = java.util.concurrent.atomic.AtomicInteger(0)
    private lateinit var switchFaceBtn: TextView
    private var faceRectNorm: RectF? = null
    private var detectedAutoGain: Float = 1.0f
    private var detectedAutoOffset: Float = 0.0f
    private var renderedResultBitmap: Bitmap? = null
    private var savedToGallery: Boolean = false

    // User studio parameters
    private var ratioMode: RatioMode = RatioMode.R3X4
    private var bgMode: BgMode = BgMode.LIGHT_BLUE
    private var uniformMode: UniformMode = UniformMode.NONE
    private var autoEnhanceEnabled: Boolean = true
    private var manualBrightness: Float = 0f // -40..+40
    private var manualContrast: Float = 1.0f // 0.75..1.35
    private var manualWarmth: Float = 0f // -20 (lạnh) .. +20 (ấm)
    private var cropZoom: Float = 1.0f       // 0.85..1.35
    private var uniformXOffset: Float = 0f   // -0.25..+0.25
    private var uniformYOffset: Float = 0f   // -0.20..+0.20
    private var uniformScale: Float = 1.0f   // 0.65..1.65
    private var uniformRotationDeg: Float = 0f // -25..+25
    private val uniformBitmapCache = HashMap<String, Bitmap>()
    private var lastTouchRenderMs: Long = 0L
    private var detectedIsFemale: Boolean = false
    private var autoUniformIndex: Int = 0
    private var autoSaveGallery: Boolean = false
    private var skinSmoothEnabled: Boolean = false
    private var gridGuideEnabled: Boolean = true
    private var countdownSec: Int = 0
    private var manualPhotoRotateDeg: Float = 0f
    private var flipHorizontal: Boolean = false
    private var countdownRunning: Boolean = false

    private val ratioButtons = mutableMapOf<RatioMode, TextView>()
    private val bgButtons = mutableMapOf<BgMode, TextView>()
    private val uniformButtons = mutableMapOf<UniformMode, TextView>()
    private lateinit var uniformAdjustRow: LinearLayout

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        studentName = intent.getStringExtra("studentName") ?: ""
        className = intent.getStringExtra("className") ?: ""
        startMode = intent.getStringExtra("startMode") ?: "camera"
        loadStudioPrefs()

        val faceOpts = FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
            .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
            .setMinFaceSize(0.12f)
            .build()
        faceDetector = FaceDetection.getClient(faceOpts)

        val segOpts = SelfieSegmenterOptions.Builder()
            .setDetectorMode(SelfieSegmenterOptions.SINGLE_IMAGE_MODE)
            .enableRawSizeMask()
            .build()
        segmenter = Segmentation.getClient(segOpts)

        buildUi()

        if (startMode == "gallery") {
            showCameraView(false)
            launchGalleryPicker()
        } else {
            showCameraView(true)
            ensureCameraPermissionAndStart()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        try { cameraProvider?.unbindAll() } catch (_: Throwable) {}
        try { faceDetector?.close() } catch (_: Throwable) {}
        try { segmenter?.close() } catch (_: Throwable) {}
        try { modnetSession?.close() } catch (_: Throwable) {}
        try { faceParsingSession?.close() } catch (_: Throwable) {}
        try { workerExecutor.shutdownNow() } catch (_: Throwable) {}
    }

    private fun dp(v: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics
    ).roundToInt()

    private fun roundedBg(color: Int, radiusDp: Int, strokeColor: Int = 0, strokeDp: Int = 0): GradientDrawable {
        return GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(radiusDp).toFloat()
            if (strokeDp > 0 && strokeColor != 0) {
                setStroke(dp(strokeDp), strokeColor)
            }
        }
    }

    private fun buildUi() {
        rootLayout = FrameLayout(this).apply {
            setBackgroundColor(0xFF0B1120.toInt())
        }

        // ==================== CAMERA CONTAINER ====================
        cameraContainer = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
        }
        previewView = PreviewView(this).apply {
            scaleType = PreviewView.ScaleType.FILL_CENTER
        }
        guideOverlay = IdGuideOverlayView(this)
        cameraContainer.addView(
            previewView,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)
        )
        cameraContainer.addView(
            guideOverlay,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)
        )

        // Top bar on camera
        val camTopBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(36), dp(12), dp(12))
            setBackgroundColor(0x880B1120.toInt())
        }
        val backBtn = makePillButton("← Đóng", 0x44FFFFFF, Color.WHITE) {
            setResult(Activity.RESULT_CANCELED)
            finish()
        }
        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(10), 0, dp(10), 0)
        }
        val titleText = TextView(this).apply {
            text = if (studentName.isNotEmpty()) studentName else "Chụp ảnh thẻ AI"
            setTextColor(Color.WHITE)
            textSize = 15f
            setTypeface(null, Typeface.BOLD)
            maxLines = 1
        }
        val subText = TextView(this).apply {
            text = if (className.isNotEmpty()) "Lớp $className • Ảnh thẻ chuẩn 3×4" else "Tự động căn mặt, tách nền & ghép áo"
            setTextColor(0xFFCBD5E1.toInt())
            textSize = 11.5f
        }
        titleCol.addView(titleText)
        titleCol.addView(subText)

        flashBtn = makePillButton("⚡", 0x44FFFFFF, Color.WHITE) {
            torchEnabled = !torchEnabled
            boundCamera?.cameraControl?.enableTorch(torchEnabled)
            flashBtn.background = roundedBg(if (torchEnabled) 0xFFF59E0B.toInt() else 0x44FFFFFF, 18)
        }
        val flipBtn = makePillButton("🔄", 0x44FFFFFF, Color.WHITE) {
            useFrontCamera = !useFrontCamera
            selectedCameraIndex = 0
            torchEnabled = false
            startCamera()
        }
        camTopBar.addView(backBtn)
        camTopBar.addView(titleCol, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        camTopBar.addView(flashBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { marginEnd = dp(6) })
        camTopBar.addView(flipBtn)
        cameraContainer.addView(
            camTopBar,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP)
        )

        statusPill = TextView(this).apply {
            text = "Đặt khuôn mặt học sinh vào khung bầu dục"
            setTextColor(Color.WHITE)
            textSize = 12.5f
            setPadding(dp(14), dp(7), dp(14), dp(7))
            background = roundedBg(0xAA0F172A.toInt(), 20, 0x6638BDF8, 1)
        }
        cameraContainer.addView(
            statusPill,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply {
                topMargin = dp(96)
            }
        )

        // Thanh tùy chọn chụp hàng loạt trên Camera (Hẹn giờ + Lưới căn mắt)
        val camOptRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        val timerBtn = makeSmallNudge(if (countdownSec == 0) "⏱ Hẹn giờ: Tắt" else "⏱ ${countdownSec}s") {}
        timerBtn.setOnClickListener {
            countdownSec = when (countdownSec) {
                0 -> 2
                2 -> 3
                else -> 0
            }
            timerBtn.text = if (countdownSec == 0) "⏱ Hẹn giờ: Tắt" else "⏱ ${countdownSec}s"
            saveStudioPrefs()
        }
        val gridBtn = makeSmallNudge(if (gridGuideEnabled) "📐 Lưới: Bật" else "📐 Lưới: Tắt") {}
        gridBtn.setOnClickListener {
            gridGuideEnabled = !gridGuideEnabled
            gridBtn.text = if (gridGuideEnabled) "📐 Lưới: Bật" else "📐 Lưới: Tắt"
            guideOverlay.setShowGrid(gridGuideEnabled)
            saveStudioPrefs()
        }
        guideOverlay.setShowGrid(gridGuideEnabled)
        guideOverlay.setAspect(ratioMode.w.toFloat() / ratioMode.h.toFloat())
        camOptRow.addView(timerBtn)
        camOptRow.addView(gridBtn)
        cameraContainer.addView(
            camOptRow,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply {
                topMargin = dp(136)
            }
        )

        // Pinch-to-zoom & tap-to-focus on PreviewView
        val camScaleDetector = ScaleGestureDetector(this, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScale(detector: ScaleGestureDetector): Boolean {
                applyIdCameraZoom(currentZoomRatio * detector.scaleFactor)
                return true
            }
        })
        previewView.setOnTouchListener { _, ev ->
            camScaleDetector.onTouchEvent(ev)
            if (ev.action == MotionEvent.ACTION_UP && ev.pointerCount == 1 && !camScaleDetector.isInProgress) {
                focusIdCameraAt(ev.x, ev.y)
            }
            true
        }

        // Phone-camera-style Zoom & Multi-Lens Selector Bar
        val zoomBarWrap = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        camZoomBadge = TextView(this).apply {
            text = "1.0×"
            setTextColor(0xFFFDE68A.toInt())
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(10), dp(3), dp(10), dp(3))
            background = roundedBg(0xAA0F172A.toInt(), 12)
            visibility = View.GONE
        }
        camZoomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(8), dp(5), dp(8), dp(5))
            background = roundedBg(0xAA0F172A.toInt(), 22, 0x55FFFFFF, 1)
        }
        zoomBarWrap.addView(camZoomBadge, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { bottomMargin = dp(5) })
        zoomBarWrap.addView(camZoomBar)
        cameraContainer.addView(
            zoomBarWrap,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply {
                bottomMargin = dp(132)
            }
        )

        // Bottom bar on camera
        val camBottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(20), dp(18), dp(20), dp(30))
            setBackgroundColor(0xB30B1120.toInt())
        }
        val galleryBtn = makePillButton("🖼 Thư viện", 0xFF1E293B.toInt(), Color.WHITE) {
            launchGalleryPicker()
        }
        val shutterOuter = FrameLayout(this).apply {
            background = roundedBg(Color.WHITE, 40, 0xFF38BDF8.toInt(), 3)
            setOnClickListener { triggerCaptureWithTimer() }
        }
        val shutterInner = View(this).apply {
            background = roundedBg(0xFF0EA5E9.toInt(), 32)
        }
        shutterOuter.addView(
            shutterInner,
            FrameLayout.LayoutParams(dp(56), dp(56), Gravity.CENTER)
        )
        val ratioCycleBtn = makePillButton(ratioMode.label, 0xFF1E293B.toInt(), 0xFF38BDF8.toInt()) {
            ratioMode = when (ratioMode) {
                RatioMode.R3X4 -> RatioMode.R4X6
                RatioMode.R4X6 -> RatioMode.R2X3
                RatioMode.R2X3 -> RatioMode.R3X4
            }
            guideOverlay.setAspect(ratioMode.w.toFloat() / ratioMode.h.toFloat())
            (it as? TextView)?.text = ratioMode.label
            saveStudioPrefs()
        }

        camBottomBar.addView(galleryBtn, LinearLayout.LayoutParams(0, dp(44), 1f))
        camBottomBar.addView(shutterOuter, LinearLayout.LayoutParams(dp(74), dp(74)).apply {
            marginStart = dp(18)
            marginEnd = dp(18)
        })
        camBottomBar.addView(ratioCycleBtn, LinearLayout.LayoutParams(0, dp(44), 1f))
        cameraContainer.addView(
            camBottomBar,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM)
        )

        // ==================== EDITOR CONTAINER ====================
        editorContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xFF0B1120.toInt())
            visibility = View.GONE
        }

        val edTopBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(34), dp(12), dp(10))
            setBackgroundColor(0xFF111827.toInt())
        }
        val retakeBtn = makePillButton("📷 Chụp lại", 0xFF1E293B.toInt(), Color.WHITE) {
            showCameraView(true)
            ensureCameraPermissionAndStart()
        }
        val edTitle = TextView(this).apply {
            text = if (studentName.isNotEmpty()) "Ảnh thẻ • $studentName" else "Chỉnh ảnh thẻ AI"
            setTextColor(Color.WHITE)
            textSize = 14.5f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            maxLines = 1
        }
        val pickOtherBtn = makePillButton("🖼 Ảnh khác", 0xFF1E293B.toInt(), Color.WHITE) {
            launchGalleryPicker()
        }
        edTopBar.addView(retakeBtn)
        edTopBar.addView(edTitle, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
            marginStart = dp(6)
            marginEnd = dp(6)
        })
        edTopBar.addView(pickOtherBtn)
        editorContainer.addView(edTopBar)

        // Preview Box
        val previewBox = FrameLayout(this).apply {
            setBackgroundColor(0xFF060B16.toInt())
            setPadding(dp(16), dp(12), dp(16), dp(12))
        }
        var uPrevX = 0f
        var uPrevY = 0f
        var uPrevSpan = 0f
        var uPrevAngle = 0f
        var uMultiTouch = false
        resultImageView = ImageView(this).apply {
            scaleType = ImageView.ScaleType.FIT_CENTER
            background = roundedBg(0xFF111827.toInt(), 12, 0xFF334155.toInt(), 1)
            setPadding(dp(3), dp(3), dp(3), dp(3))
            setOnTouchListener { v, ev ->
                if (uniformMode == UniformMode.NONE) return@setOnTouchListener false
                v.parent?.requestDisallowInterceptTouchEvent(true)
                when (ev.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        uMultiTouch = false
                        uPrevX = ev.x
                        uPrevY = ev.y
                    }
                    MotionEvent.ACTION_POINTER_DOWN -> {
                        if (ev.pointerCount >= 2) {
                            uMultiTouch = true
                            val dx = ev.getX(1) - ev.getX(0)
                            val dy = ev.getY(1) - ev.getY(0)
                            uPrevSpan = kotlin.math.hypot(dx.toDouble(), dy.toDouble()).toFloat().coerceAtLeast(10f)
                            uPrevAngle = Math.toDegrees(kotlin.math.atan2(dy.toDouble(), dx.toDouble())).toFloat()
                        }
                    }
                    MotionEvent.ACTION_MOVE -> {
                        var changed = false
                        if (ev.pointerCount >= 2) {
                            uMultiTouch = true
                            val dx = ev.getX(1) - ev.getX(0)
                            val dy = ev.getY(1) - ev.getY(0)
                            val span = kotlin.math.hypot(dx.toDouble(), dy.toDouble()).toFloat().coerceAtLeast(10f)
                            val angle = Math.toDegrees(kotlin.math.atan2(dy.toDouble(), dx.toDouble())).toFloat()
                            if (uPrevSpan > 10f) {
                                val ratio = (span / uPrevSpan).coerceIn(0.85f, 1.18f)
                                uniformScale = (uniformScale * ratio).coerceIn(0.65f, 1.65f)
                                var dAng = angle - uPrevAngle
                                if (dAng > 180f) dAng -= 360f
                                if (dAng < -180f) dAng += 360f
                                if (abs(dAng) < 30f) {
                                    uniformRotationDeg = (uniformRotationDeg + dAng).coerceIn(-25f, 25f)
                                }
                                changed = true
                            }
                            uPrevSpan = span
                            uPrevAngle = angle
                        } else if (!uMultiTouch && ev.pointerCount == 1) {
                            val vw = max(1f, v.width.toFloat())
                            val vh = max(1f, v.height.toFloat())
                            val moveX = (ev.x - uPrevX) / vw
                            val moveY = (ev.y - uPrevY) / vh
                            uniformXOffset = (uniformXOffset + moveX * 1.15f).coerceIn(-0.25f, 0.25f)
                            uniformYOffset = (uniformYOffset + moveY * 1.15f).coerceIn(-0.20f, 0.20f)
                            uPrevX = ev.x
                            uPrevY = ev.y
                            changed = true
                        }
                        if (changed) {
                            val now = System.currentTimeMillis()
                            if (now - lastTouchRenderMs >= 45L) {
                                lastTouchRenderMs = now
                                renderCompositeAsync()
                            }
                        }
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        uMultiTouch = false
                        uPrevSpan = 0f
                        renderCompositeAsync()
                    }
                }
                true
            }
        }
        editorProgress = ProgressBar(this).apply {
            visibility = View.GONE
        }
        editorStatusText = TextView(this).apply {
            text = "Đang nhận diện khuôn mặt & tách nền..."
            setTextColor(0xFF38BDF8.toInt())
            textSize = 12f
            setPadding(dp(12), dp(5), dp(12), dp(5))
            background = roundedBg(0xCC0F172A.toInt(), 16)
            visibility = View.GONE
        }
        previewBox.addView(
            resultImageView,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT, Gravity.CENTER)
        )
        previewBox.addView(
            editorProgress,
            FrameLayout.LayoutParams(dp(44), dp(44), Gravity.CENTER)
        )
        previewBox.addView(
            editorStatusText,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply {
                bottomMargin = dp(8)
            }
        )
        val compareBtn = TextView(this).apply {
            text = "👁️ Giữ xem gốc"
            setTextColor(Color.WHITE)
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(10), dp(5), dp(10), dp(5))
            background = roundedBg(0xAA0F172A.toInt(), 14, 0x66FFFFFF, 1)
            setOnTouchListener { v, ev ->
                when (ev.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        croppedPersonBitmap?.let { resultImageView.setImageBitmap(it) }
                        v.alpha = 0.7f
                        true
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        renderedResultBitmap?.let { resultImageView.setImageBitmap(it) }
                        v.alpha = 1.0f
                        true
                    }
                    else -> true
                }
            }
        }
        switchFaceBtn = TextView(this).apply {
            text = "👥 Đổi mặt"
            setTextColor(0xFFE0F2FE.toInt())
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(10), dp(5), dp(10), dp(5))
            background = roundedBg(0xCC0369A1.toInt(), 14, 0x9938BDF8.toInt(), 1)
            visibility = View.GONE
            setOnClickListener {
                val raw = rawSourceBitmap
                if (raw != null && detectedSourceFaces.size > 1) {
                    showFacePickerDialog(raw, detectedSourceFaces)
                }
            }
        }
        previewBox.addView(
            switchFaceBtn,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP or Gravity.START).apply {
                topMargin = dp(8)
                marginStart = dp(10)
            }
        )
        previewBox.addView(
            compareBtn,
            FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP or Gravity.END).apply {
                topMargin = dp(8)
                marginEnd = dp(10)
            }
        )
        editorContainer.addView(previewBox, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1.05f))

        // Controls ScrollView
        val controlsScroll = ScrollView(this).apply {
            setBackgroundColor(0xFF0F172A.toInt())
        }
        val controlsCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(14), dp(10), dp(14), dp(10))
        }

        // 1. Ratio selector
        controlsCol.addView(makeSectionLabel("Kích thước ảnh thẻ chuẩn"))
        val ratioRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        for (rm in RatioMode.values()) {
            val btn = makeChipButton(rm.label) {
                if (ratioMode != rm) {
                    ratioMode = rm
                    refreshChipStates()
                    reprocessWithNewCrop()
                }
            }
            ratioButtons[rm] = btn
            ratioRow.addView(btn, LinearLayout.LayoutParams(0, dp(36), 1f).apply { marginEnd = dp(6) })
        }
        controlsCol.addView(ratioRow)

        // 2. Background replacement selector
        controlsCol.addView(makeSectionLabel("Thay đổi nền (AI nhận diện người)"))
        val bgScroll = HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false }
        val bgRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        for (bm in BgMode.values()) {
            val btn = makeChipButton(bm.label) {
                bgMode = bm
                saveStudioPrefs()
                refreshChipStates()
                renderCompositeAsync()
            }
            bgButtons[bm] = btn
            bgRow.addView(btn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(36)).apply { marginEnd = dp(6) })
        }
        bgScroll.addView(bgRow)
        controlsCol.addView(bgScroll)

        // 3. Student uniform overlay selector
        controlsCol.addView(makeSectionLabel("Trang phục học sinh (Tuỳ chọn)"))
        val uniScroll = HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false }
        val uniRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        for (um in UniformMode.values()) {
            val btn = makeChipButton(um.label) {
                if (um == UniformMode.AUTO) {
                    if (uniformMode == UniformMode.AUTO) {
                        autoUniformIndex++
                    } else {
                        autoUniformIndex = 0
                    }
                }
                uniformMode = um
                uniformXOffset = 0f
                uniformYOffset = 0f
                uniformScale = 1.0f
                uniformRotationDeg = 0f
                saveStudioPrefs()
                refreshChipStates()
                uniformAdjustRow.visibility = if (um == UniformMode.NONE) View.GONE else View.VISIBLE
                if (um == UniformMode.AUTO) {
                    val eff = resolveEffectiveUniform()
                    val gLabel = if (detectedIsFemale) "Nữ" else "Nam"
                    Toast.makeText(this, "✨ Tự động ($gLabel): ${eff.label} (bấm lại để đổi mẫu)", Toast.LENGTH_SHORT).show()
                }
                renderCompositeAsync()
            }
            uniformButtons[um] = btn
            uniRow.addView(btn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(36)).apply { marginEnd = dp(6) })
        }
        uniScroll.addView(uniRow)
        controlsCol.addView(uniScroll)

        // Uniform fine-tune buttons (cuộn ngang gọn gàng, thêm ↑ Cổ / ↓ Cổ)
        uniformAdjustRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(8), 0, 0)
            visibility = if (uniformMode == UniformMode.NONE) View.GONE else View.VISIBLE
        }
        val uniformAdjustInner = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        uniformAdjustInner.addView(TextView(this).apply {
            text = "Chỉnh áo:"
            setTextColor(0xFF94A3B8.toInt())
            textSize = 12f
            setPadding(0, 0, dp(8), 0)
        })
        uniformAdjustInner.addView(makeSmallNudge("↺ Tự căn") {
            uniformXOffset = 0f
            uniformYOffset = 0f
            uniformScale = 1.0f
            uniformRotationDeg = 0f
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("↑ Cổ") {
            uniformYOffset = max(-0.20f, uniformYOffset - 0.015f)
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("↓ Cổ") {
            uniformYOffset = min(0.20f, uniformYOffset + 0.015f)
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("− Nhỏ") {
            uniformScale = max(0.65f, uniformScale - 0.05f)
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("+ To") {
            uniformScale = min(1.65f, uniformScale + 0.05f)
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("⟲ -2°") {
            uniformRotationDeg = max(-25f, uniformRotationDeg - 2f)
            renderCompositeAsync()
        })
        uniformAdjustInner.addView(makeSmallNudge("⟳ +2°") {
            uniformRotationDeg = min(25f, uniformRotationDeg + 2f)
            renderCompositeAsync()
        })
        val uniformAdjustScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            addView(uniformAdjustInner)
        }
        uniformAdjustRow.addView(uniformAdjustScroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        controlsCol.addView(uniformAdjustRow)

        // 4. Auto enhance toggle + fine sliders
        val enhanceRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(10), 0, dp(4))
        }
        enhanceRow.addView(TextView(this).apply {
            text = "Tự động cân bằng sáng & làm nét"
            setTextColor(Color.WHITE)
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
        }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        lateinit var enhanceBtn: TextView
        fun styleEnhanceBtn() {
            enhanceBtn.text = if (autoEnhanceEnabled) "✓ Bật" else "Tắt"
            enhanceBtn.setTextColor(if (autoEnhanceEnabled) Color.WHITE else 0xFF94A3B8.toInt())
            enhanceBtn.background = GradientDrawable().apply {
                cornerRadius = dp(14).toFloat()
                setColor(if (autoEnhanceEnabled) 0xFF0284C7.toInt() else 0xFF1E293B.toInt())
                setStroke(dp(1), if (autoEnhanceEnabled) 0xFF38BDF8.toInt() else 0xFF475569.toInt())
            }
        }
        enhanceBtn = TextView(this).apply {
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(14), dp(6), dp(14), dp(6))
            setOnClickListener {
                autoEnhanceEnabled = !autoEnhanceEnabled
                styleEnhanceBtn()
                renderCompositeAsync()
            }
        }
        styleEnhanceBtn()
        enhanceRow.addView(enhanceBtn)
        controlsCol.addView(enhanceRow)

        // Tinh chỉnh nhanh ảnh gốc (Lật ngang, Xoay nhẹ đầu/vai)
        val photoToolRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(4), 0, dp(6))
        }
        photoToolRow.addView(TextView(this).apply {
            text = "Ảnh gốc:"
            setTextColor(0xFF94A3B8.toInt())
            textSize = 12f
            setPadding(0, 0, dp(8), 0)
        })
        photoToolRow.addView(makeSmallNudge("⇄ Lật") {
            flipHorizontal = !flipHorizontal
            reprocessWithNewCrop()
        })
        photoToolRow.addView(makeSmallNudge("⟲ -2°") {
            manualPhotoRotateDeg = (manualPhotoRotateDeg - 2f).coerceIn(-16f, 16f)
            reprocessWithNewCrop()
        })
        photoToolRow.addView(makeSmallNudge("⟳ +2°") {
            manualPhotoRotateDeg = (manualPhotoRotateDeg + 2f).coerceIn(-16f, 16f)
            reprocessWithNewCrop()
        })
        photoToolRow.addView(makeSmallNudge("↺ Chuẩn") {
            manualPhotoRotateDeg = 0f
            flipHorizontal = false
            manualBrightness = 0f
            manualContrast = 1.0f
            manualWarmth = 0f
            cropZoom = 1.0f
            uniformXOffset = 0f
            uniformYOffset = 0f
            uniformScale = 1.0f
            uniformRotationDeg = 0f
            reprocessWithNewCrop()
        })
        controlsCol.addView(photoToolRow)

        val batchRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(2), 0, dp(6))
        }
        val smoothBtn = makeSmallNudge(if (skinSmoothEnabled) "✨ Mịn da: Bật" else "✨ Mịn da: Tắt") {}
        smoothBtn.setOnClickListener {
            skinSmoothEnabled = !skinSmoothEnabled
            smoothBtn.text = if (skinSmoothEnabled) "✨ Mịn da: Bật" else "✨ Mịn da: Tắt"
            saveStudioPrefs()
            renderCompositeAsync()
        }
        val autoSaveBtn = makeSmallNudge(if (autoSaveGallery) "💾 Tự lưu máy: Bật" else "💾 Tự lưu máy: Tắt") {}
        autoSaveBtn.setOnClickListener {
            autoSaveGallery = !autoSaveGallery
            autoSaveBtn.text = if (autoSaveGallery) "💾 Tự lưu máy: Bật" else "💾 Tự lưu máy: Tắt"
            saveStudioPrefs()
        }
        batchRow.addView(smoothBtn)
        batchRow.addView(autoSaveBtn)
        controlsCol.addView(batchRow)

        controlsCol.addView(makeSliderRow("Độ sáng", 50) { progress ->
            manualBrightness = (progress - 50) * 0.9f
            renderCompositeAsync()
        })
        controlsCol.addView(makeSliderRow("Tương phản", 50) { progress ->
            manualContrast = 0.70f + (progress / 100f) * 0.65f
            renderCompositeAsync()
        })
        controlsCol.addView(makeSliderRow("Sắc da (Ấm/Lạnh)", 50) { progress ->
            manualWarmth = (progress - 50) * 0.42f
            renderCompositeAsync()
        })
        controlsCol.addView(makeSliderRow("Thu phóng khung", 35) { progress ->
            val newZoom = 0.85f + (progress / 100f) * 0.50f
            if (abs(newZoom - cropZoom) > 0.03f) {
                cropZoom = newZoom
                reprocessWithNewCrop()
            }
        })

        controlsScroll.addView(controlsCol)
        editorContainer.addView(controlsScroll, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1.0f))

        // Bottom Action Bar in Editor
        val edBottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(10), dp(12), dp(18))
            setBackgroundColor(0xFF111827.toInt())
        }
        val saveGalleryBtn = makePillButton("💾 Lưu", 0xFF1E293B.toInt(), Color.WHITE) {
            saveCurrentToGallery()
        }
        val printSheetBtn = makePillButton("🖨️ Vỉ in", 0xFF1E293B.toInt(), 0xFF38BDF8.toInt()) {
            savePrintSheetToGallery()
        }
        val confirmBtn = makePillButton("✓ Dùng ảnh & Tải lên", 0xFF0284C7.toInt(), Color.WHITE) {
            confirmAndReturn()
        }
        edBottomBar.addView(saveGalleryBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(46)).apply {
            marginEnd = dp(6)
        })
        edBottomBar.addView(printSheetBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(46)).apply {
            marginEnd = dp(6)
        })
        edBottomBar.addView(confirmBtn, LinearLayout.LayoutParams(0, dp(46), 1f))
        editorContainer.addView(edBottomBar)

        rootLayout.addView(cameraContainer, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        rootLayout.addView(editorContainer, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        setContentView(rootLayout)
        refreshChipStates()
    }

    private fun makeSectionLabel(text: String): TextView = TextView(this).apply {
        this.text = text
        setTextColor(0xFF94A3B8.toInt())
        textSize = 11.5f
        setTypeface(null, Typeface.BOLD)
        setPadding(0, dp(8), 0, dp(5))
    }

    private fun makePillButton(label: String, bgColor: Int, textColor: Int, onClick: (View) -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(textColor)
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setPadding(dp(14), dp(8), dp(14), dp(8))
            background = roundedBg(bgColor, 18)
            setOnClickListener { v -> onClick(v) }
        }
    }

    private fun makeChipButton(label: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            textSize = 12f
            setTypeface(null, Typeface.BOLD)
            gravity = Gravity.CENTER
            setPadding(dp(12), dp(6), dp(12), dp(6))
            background = roundedBg(0xFF1E293B.toInt(), 16, 0xFF334155.toInt(), 1)
            setOnClickListener { onClick() }
        }
    }

    private fun makeSmallNudge(label: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(0xFFE2E8F0.toInt())
            textSize = 11.5f
            gravity = Gravity.CENTER
            setPadding(dp(10), dp(5), dp(10), dp(5))
            background = roundedBg(0xFF1E293B.toInt(), 12, 0xFF475569.toInt(), 1)
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginEnd = dp(6)
            }
            setOnClickListener { onClick() }
        }
    }

    private fun makeSliderRow(label: String, initVal: Int, onChanged: (Int) -> Unit): LinearLayout {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(3), 0, dp(3))
        }
        row.addView(TextView(this).apply {
            text = label
            setTextColor(0xFFCBD5E1.toInt())
            textSize = 12f
        }, LinearLayout.LayoutParams(dp(104), LinearLayout.LayoutParams.WRAP_CONTENT))
        val seek = SeekBar(this).apply {
            max = 100
            progress = initVal
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(sb: SeekBar?, p: Int, fromUser: Boolean) {
                    if (fromUser) onChanged(p)
                }
                override fun onStartTrackingTouch(sb: SeekBar?) {}
                override fun onStopTrackingTouch(sb: SeekBar?) {}
            })
        }
        row.addView(seek, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        return row
    }

    private fun refreshChipStates() {
        for ((k, v) in ratioButtons) {
            val active = k == ratioMode
            v.background = roundedBg(if (active) 0xFF0284C7.toInt() else 0xFF1E293B.toInt(), 16, if (active) 0xFF38BDF8.toInt() else 0xFF334155.toInt(), 1)
        }
        for ((k, v) in bgButtons) {
            val active = k == bgMode
            v.background = roundedBg(if (active) 0xFF0284C7.toInt() else 0xFF1E293B.toInt(), 16, if (active) 0xFF38BDF8.toInt() else 0xFF334155.toInt(), 1)
        }
        for ((k, v) in uniformButtons) {
            val active = k == uniformMode
            v.background = roundedBg(if (active) 0xFF0D9488.toInt() else 0xFF1E293B.toInt(), 16, if (active) 0xFF2DD4BF.toInt() else 0xFF334155.toInt(), 1)
        }
    }

    private fun showCameraView(showCam: Boolean) {
        cameraContainer.visibility = if (showCam) View.VISIBLE else View.GONE
        editorContainer.visibility = if (showCam) View.GONE else View.VISIBLE
    }

    private fun ensureCameraPermissionAndStart() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            startCamera()
        } else {
            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.CAMERA), REQ_CAMERA_PERM)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_CAMERA_PERM) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                startCamera()
            } else {
                Toast.makeText(this, "Cần quyền Camera để chụp ảnh thẻ", Toast.LENGTH_LONG).show()
                launchGalleryPicker()
            }
        }
    }

    private fun startCamera() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            try {
                val provider = future.get()
                cameraProvider = provider
                val preview = Preview.Builder().build().also {
                    it.setSurfaceProvider(previewView.surfaceProvider)
                }
                val capture = ImageCapture.Builder()
                    .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                    .setTargetResolution(Size(1200, 1600))
                    .build()
                imageCapture = capture
                val wantedFacing = if (useFrontCamera) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK
                val sideCams = provider.availableCameraInfos.filter { it.lensFacing == wantedFacing }
                val selector = if (sideCams.isNotEmpty()) {
                    val idx = selectedCameraIndex.coerceIn(0, sideCams.lastIndex)
                    selectedCameraIndex = idx
                    val targetCam = sideCams[idx]
                    CameraSelector.Builder().addCameraFilter { infos ->
                        val matched = infos.filter { it == targetCam }
                        if (matched.isNotEmpty()) matched else infos.take(1)
                    }.build()
                } else {
                    if (useFrontCamera) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
                }
                provider.unbindAll()
                boundCamera = provider.bindToLifecycle(this, selector, preview, capture)
                currentZoomRatio = 1.0f
                rebuildIdZoomBar(sideCams.size)
            } catch (e: Throwable) {
                Toast.makeText(this, "Không mở được camera: ${e.message}", Toast.LENGTH_SHORT).show()
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun rebuildIdZoomBar(sideCamCount: Int) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        camZoomBar.removeAllViews()

        val presets = mutableListOf<Float>()
        if (minZ <= 0.85f) presets.add(((minZ * 10f).roundToInt() / 10f).coerceAtLeast(0.5f))
        presets.add(1.0f)
        if (maxZ >= 1.95f) presets.add(2.0f)
        if (maxZ >= 2.95f) presets.add(3.0f)
        if (maxZ >= 4.95f) presets.add(5.0f)

        for (z in presets) {
            val lbl = if (abs(z - z.toInt()) < 0.05f) "${z.toInt()}×" else String.format("%.1f×", z)
            val active = abs(currentZoomRatio - z) < 0.18f
            val pill = TextView(this).apply {
                text = lbl
                setTextColor(if (active) 0xFF0B1120.toInt() else Color.WHITE)
                textSize = 11.5f
                setTypeface(null, Typeface.BOLD)
                gravity = Gravity.CENTER
                setPadding(dp(10), dp(4), dp(10), dp(4))
                background = roundedBg(if (active) 0xFFFBBF24.toInt() else 0x00000000, 14)
                setOnClickListener { applyIdCameraZoom(z) }
            }
            camZoomBar.addView(pill, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(2)
                marginEnd = dp(2)
            })
        }
        if (sideCamCount > 1) {
            val camPill = TextView(this).apply {
                text = "📷 ${selectedCameraIndex + 1}/$sideCamCount"
                setTextColor(0xFF38BDF8.toInt())
                textSize = 11.5f
                setTypeface(null, Typeface.BOLD)
                gravity = Gravity.CENTER
                setPadding(dp(10), dp(4), dp(10), dp(4))
                background = roundedBg(0x4438BDF8, 14)
                setOnClickListener {
                    selectedCameraIndex = (selectedCameraIndex + 1) % sideCamCount
                    startCamera()
                }
            }
            camZoomBar.addView(camPill, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(6)
            })
        }
    }

    private fun applyIdCameraZoom(targetZoom: Float) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        val clamped = targetZoom.coerceIn(minZ, maxZ)
        currentZoomRatio = clamped
        try { cam.cameraControl.setZoomRatio(clamped) } catch (_: Throwable) {}
        camZoomBadge.text = String.format("%.1f×", clamped)
        camZoomBadge.visibility = if (abs(clamped - 1.0f) > 0.08f) View.VISIBLE else View.GONE
        val wantedFacing = if (useFrontCamera) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK
        val cnt = try { cameraProvider?.availableCameraInfos?.count { it.lensFacing == wantedFacing } ?: 1 } catch (_: Throwable) { 1 }
        rebuildIdZoomBar(cnt)
    }

    private fun focusIdCameraAt(x: Float, y: Float) {
        val cam = boundCamera ?: return
        try {
            val pt = previewView.meteringPointFactory.createPoint(x, y)
            val act = FocusMeteringAction.Builder(pt, FocusMeteringAction.FLAG_AF or FocusMeteringAction.FLAG_AE)
                .setAutoCancelDuration(3, TimeUnit.SECONDS)
                .build()
            cam.cameraControl.startFocusAndMetering(act)
        } catch (_: Throwable) {}
    }

    private fun capturePhoto() {
        val cap = imageCapture ?: return
        statusPill.text = "Đang chụp ảnh..."
        val tmpFile = File(cacheDir, "id_capture_raw.jpg")
        val opts = ImageCapture.OutputFileOptions.Builder(tmpFile).build()
        cap.takePicture(opts, ContextCompat.getMainExecutor(this), object : ImageCapture.OnImageSavedCallback {
            override fun onImageSaved(outputFileResults: ImageCapture.OutputFileResults) {
                loadAndProcessFile(tmpFile)
            }
            override fun onError(exception: ImageCaptureException) {
                statusPill.text = "Chụp lỗi, thử lại"
                Toast.makeText(this@IdPhotoStudioActivity, "Lỗi chụp ảnh: ${exception.message}", Toast.LENGTH_SHORT).show()
            }
        })
    }

    private fun launchGalleryPicker() {
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_PICK_IMAGE)
        } catch (_: Throwable) {
            val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                type = "image/*"
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_PICK_IMAGE)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_IMAGE) {
            val uri = data?.data
            if (resultCode == Activity.RESULT_OK && uri != null) {
                loadAndProcessUri(uri)
            } else if (rawSourceBitmap == null) {
                if (startMode == "gallery") {
                    setResult(Activity.RESULT_CANCELED)
                    finish()
                } else {
                    showCameraView(true)
                }
            }
        }
    }

    private fun loadAndProcessFile(file: File) {
        showCameraView(false)
        setEditorBusy(true, "Đang nhận diện khuôn mặt & tách nền...")
        workerExecutor.execute {
            try {
                val bmp = decodeBitmapWithExif(file.absolutePath, null)
                if (bmp == null) {
                    runOnUiThread {
                        setEditorBusy(false, "")
                        Toast.makeText(this, "Không đọc được ảnh vừa chụp", Toast.LENGTH_SHORT).show()
                    }
                    return@execute
                }
                rawSourceBitmap = bmp
                selectedFaceIndex = -1
                detectedSourceFaces = emptyList()
                runOnUiThread { if (::switchFaceBtn.isInitialized) switchFaceBtn.visibility = View.GONE }
                analyzeCropAndSegment(bmp)
            } catch (e: Throwable) {
                runOnUiThread {
                    setEditorBusy(false, "")
                    Toast.makeText(this, "Lỗi xử lý ảnh: ${e.message}", Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    private fun loadAndProcessUri(uri: Uri) {
        showCameraView(false)
        setEditorBusy(true, "Đang phân tích ảnh & tự căn ảnh thẻ...")
        workerExecutor.execute {
            try {
                val bmp = decodeBitmapWithExif(null, uri)
                if (bmp == null) {
                    runOnUiThread {
                        setEditorBusy(false, "")
                        Toast.makeText(this, "Không đọc được file ảnh đã chọn", Toast.LENGTH_SHORT).show()
                    }
                    return@execute
                }
                rawSourceBitmap = bmp
                selectedFaceIndex = -1
                detectedSourceFaces = emptyList()
                runOnUiThread { if (::switchFaceBtn.isInitialized) switchFaceBtn.visibility = View.GONE }
                analyzeCropAndSegment(bmp)
            } catch (e: Throwable) {
                runOnUiThread {
                    setEditorBusy(false, "")
                    Toast.makeText(this, "Lỗi xử lý ảnh: ${e.message}", Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    private fun decodeBitmapWithExif(path: String?, uri: Uri?): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        if (path != null) {
            BitmapFactory.decodeFile(path, bounds)
        } else if (uri != null) {
            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        val maxDim = 1600
        while (bounds.outWidth / sample > maxDim || bounds.outHeight / sample > maxDim) {
            sample *= 2
        }
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val raw = if (path != null) {
            BitmapFactory.decodeFile(path, opts)
        } else {
            contentResolver.openInputStream(uri!!)?.use { BitmapFactory.decodeStream(it, null, opts) }
        } ?: return null

        val orientation = try {
            val exif = if (path != null) ExifInterface(path) else contentResolver.openInputStream(uri!!)?.use { ExifInterface(it) }
            exif?.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) ?: ExifInterface.ORIENTATION_NORMAL
        } catch (_: Throwable) {
            ExifInterface.ORIENTATION_NORMAL
        }

        val m = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> m.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> m.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> m.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.postScale(1f, -1f)
            else -> return raw
        }
        val rotated = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
        if (rotated != raw) raw.recycle()
        return rotated
    }

    private fun reprocessWithNewCrop() {
        val src = rawSourceBitmap ?: return
        setEditorBusy(true, "Đang căn lại khung ảnh thẻ...")
        workerExecutor.execute {
            analyzeCropAndSegment(src)
        }
    }

    private fun showFacePickerDialog(srcBmp: Bitmap, faceBoxes: List<RectF>) {
        if (isFinishing || isDestroyed) return
        val dlgHolder = arrayOfNulls<AlertDialog>(1)
        fun chooseFace(idx: Int) {
            selectedFaceIndex = idx.coerceIn(0, faceBoxes.lastIndex)
            dlgHolder[0]?.dismiss()
            reprocessWithNewCrop()
        }

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xFF0F172A.toInt())
            setPadding(dp(12), dp(12), dp(12), dp(10))
        }
        container.addView(TextView(this).apply {
            text = "Phát hiện ${faceBoxes.size} khuôn mặt — Chạm vào khuôn mặt cần làm ảnh thẻ"
            setTextColor(0xFFE2E8F0.toInt())
            textSize = 13.5f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(4), 0, dp(4), dp(10))
        })

        val pickerView = object : View(this) {
            private val bmpPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            private val boxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = dp(3).toFloat()
            }
            private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.FILL
            }
            private val badgeTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = dp(13).toFloat()
                typeface = Typeface.DEFAULT_BOLD
                textAlign = Paint.Align.CENTER
            }
            private var drawRect = RectF()
            private var scaleF = 1f

            override fun onDraw(canvas: Canvas) {
                super.onDraw(canvas)
                val vw = width.toFloat().coerceAtLeast(1f)
                val vh = height.toFloat().coerceAtLeast(1f)
                val bw = srcBmp.width.toFloat().coerceAtLeast(1f)
                val bh = srcBmp.height.toFloat().coerceAtLeast(1f)
                scaleF = min(vw / bw, vh / bh)
                val dw = bw * scaleF
                val dh = bh * scaleF
                val ox = (vw - dw) / 2f
                val oy = (vh - dh) / 2f
                drawRect.set(ox, oy, ox + dw, oy + dh)
                canvas.drawBitmap(srcBmp, null, drawRect, bmpPaint)

                for ((i, box) in faceBoxes.withIndex()) {
                    val r = RectF(
                        ox + box.left * scaleF,
                        oy + box.top * scaleF,
                        ox + box.right * scaleF,
                        oy + box.bottom * scaleF
                    )
                    val isCur = (i == selectedFaceIndex)
                    val accent = if (isCur) 0xFF10B981.toInt() else 0xFF38BDF8.toInt()
                    fillPaint.color = if (isCur) 0x2A10B981 else 0x2238BDF8
                    canvas.drawRoundRect(r, dp(8).toFloat(), dp(8).toFloat(), fillPaint)
                    boxPaint.color = accent
                    canvas.drawRoundRect(r, dp(8).toFloat(), dp(8).toFloat(), boxPaint)

                    val rad = dp(12).toFloat()
                    val bx = (r.left + rad).coerceIn(rad, vw - rad)
                    val by = (r.top - rad * 0.4f).coerceIn(rad, vh - rad)
                    fillPaint.color = accent
                    canvas.drawCircle(bx, by, rad, fillPaint)
                    canvas.drawText("${i + 1}", bx, by + dp(4).toFloat(), badgeTextPaint)
                }
            }

            override fun onTouchEvent(event: MotionEvent): Boolean {
                if (event.action == MotionEvent.ACTION_UP) {
                    val tx = event.x
                    val ty = event.y
                    val pad = dp(16).toFloat()
                    var hitIdx = -1
                    var bestDist = Float.MAX_VALUE
                    for ((i, box) in faceBoxes.withIndex()) {
                        val r = RectF(
                            drawRect.left + box.left * scaleF - pad,
                            drawRect.top + box.top * scaleF - pad,
                            drawRect.left + box.right * scaleF + pad,
                            drawRect.top + box.bottom * scaleF + pad
                        )
                        if (r.contains(tx, ty)) {
                            val dx = r.centerX() - tx
                            val dy = r.centerY() - ty
                            val d = dx * dx + dy * dy
                            if (d < bestDist) {
                                bestDist = d
                                hitIdx = i
                            }
                        }
                    }
                    if (hitIdx >= 0) {
                        chooseFace(hitIdx)
                    }
                }
                return true
            }
        }
        val maxPreviewH = (resources.displayMetrics.heightPixels * 0.50f).roundToInt().coerceAtLeast(dp(260))
        container.addView(pickerView, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, maxPreviewH))

        val chipScroll = HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false }
        val chipRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(10), 0, dp(2))
        }
        for (i in faceBoxes.indices) {
            val isCur = (i == selectedFaceIndex)
            val chip = makePillButton(
                "👤 Mặt ${i + 1}",
                if (isCur) 0xFF059669.toInt() else 0xFF1E293B.toInt(),
                Color.WHITE
            ) { chooseFace(i) }
            chipRow.addView(chip, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(36)).apply { marginEnd = dp(8) })
        }
        chipScroll.addView(chipRow)
        container.addView(chipScroll)

        val dlg = AlertDialog.Builder(this)
            .setView(container)
            .setNegativeButton("Mặc định (Mặt lớn nhất)") { _, _ ->
                if (selectedFaceIndex !in faceBoxes.indices) {
                    val biggestIdx = faceBoxes.indices.maxByOrNull { idx: Int -> faceBoxes[idx].width() * faceBoxes[idx].height() } ?: 0
                    chooseFace(biggestIdx)
                }
            }
            .setOnCancelListener {
                if (selectedFaceIndex !in faceBoxes.indices) {
                    val biggestIdx = faceBoxes.indices.maxByOrNull { idx: Int -> faceBoxes[idx].width() * faceBoxes[idx].height() } ?: 0
                    chooseFace(biggestIdx)
                }
            }
            .create()
        dlgHolder[0] = dlg
        dlg.show()
    }

    private fun sampleBilinear(arr: FloatArray, w: Int, h: Int, fx: Float, fy: Float): Float {
        val cx = fx.coerceIn(0f, (w - 1).toFloat())
        val cy = fy.coerceIn(0f, (h - 1).toFloat())
        val x0 = cx.toInt()
        val y0 = cy.toInt()
        val x1 = min(x0 + 1, w - 1)
        val y1 = min(y0 + 1, h - 1)
        val dx = cx - x0
        val dy = cy - y0
        val r0 = y0 * w
        val r1 = y1 * w
        val v00 = arr[r0 + x0]
        val v10 = arr[r0 + x1]
        val v01 = arr[r1 + x0]
        val v11 = arr[r1 + x1]
        val top = v00 + (v10 - v00) * dx
        val bot = v01 + (v11 - v01) * dx
        return top + (bot - top) * dy
    }

    private fun analyzeCropAndSegment(src: Bitmap) {
        val outW = ratioMode.w
        val outH = ratioMode.h
        val targetAspect = outW.toFloat() / outH.toFloat()

        // 1. Detect faces: if >= 2 faces and user hasn't picked one yet, let user tap to select the desired face
        var workingBmp = src
        var bestFaceBox: RectF? = null
        try {
            val rawFaces = Tasks.await(faceDetector!!.process(InputImage.fromBitmap(src, 0)))
            val faces = rawFaces.sortedBy { it.boundingBox.centerX() }
            detectedSourceFaces = faces.map { RectF(it.boundingBox) }
            if (faces.size > 1 && selectedFaceIndex !in faces.indices) {
                val boxesCopy = detectedSourceFaces
                runOnUiThread {
                    setEditorBusy(false, "")
                    showFacePickerDialog(src, boxesCopy)
                }
                return
            }
            if (faces.isNotEmpty()) {
                val chosenIdx = if (selectedFaceIndex in faces.indices) selectedFaceIndex else 0
                selectedFaceIndex = chosenIdx
                val primary = faces[chosenIdx]
                val totalFaceCount = faces.size
                runOnUiThread {
                    if (::switchFaceBtn.isInitialized) {
                        if (totalFaceCount > 1) {
                            switchFaceBtn.text = "👥 Mặt ${chosenIdx + 1}/$totalFaceCount"
                            switchFaceBtn.visibility = View.VISIBLE
                        } else {
                            switchFaceBtn.visibility = View.GONE
                        }
                    }
                }
                fun measureFaceTilt(f: com.google.mlkit.vision.face.Face): Float {
                    val lEye = f.getLandmark(FaceLandmark.LEFT_EYE)?.position
                    val rEye = f.getLandmark(FaceLandmark.RIGHT_EYE)?.position
                    return if (lEye != null && rEye != null && abs(rEye.x - lEye.x) > 4f) {
                        val lp = if (lEye.x < rEye.x) lEye else rEye
                        val rp = if (lEye.x < rEye.x) rEye else lEye
                        Math.toDegrees(kotlin.math.atan2((rp.y - lp.y).toDouble(), (rp.x - lp.x).toDouble())).toFloat()
                    } else {
                        f.headEulerAngleZ
                    }
                }
                fun pickTrackedFace(
                    cand: List<com.google.mlkit.vision.face.Face>,
                    m: Matrix,
                    srcW: Int,
                    srcH: Int,
                    origBox: android.graphics.Rect
                ): com.google.mlkit.vision.face.Face? {
                    if (cand.isEmpty()) return null
                    if (cand.size == 1) return cand[0]
                    val bounds = RectF(0f, 0f, srcW.toFloat(), srcH.toFloat())
                    m.mapRect(bounds)
                    val pt = floatArrayOf(origBox.centerX().toFloat(), origBox.centerY().toFloat())
                    m.mapPoints(pt)
                    val tx = pt[0] - bounds.left
                    val ty = pt[1] - bounds.top
                    return cand.minByOrNull { f ->
                        val dx = f.boundingBox.centerX() - tx
                        val dy = f.boundingBox.centerY() - ty
                        dx * dx + dy * dy
                    }
                }
                val rawTilt = measureFaceTilt(primary)
                var autoRot = if (abs(rawTilt) in 1.0f..35f) -rawTilt else 0f
                val totalRot = autoRot + manualPhotoRotateDeg
                if (abs(totalRot) >= 1.0f || flipHorizontal) {
                    val rotM = Matrix().apply {
                        if (flipHorizontal) postScale(-1f, 1f)
                        if (abs(totalRot) >= 1.0f) postRotate(totalRot)
                    }
                    var straightened = Bitmap.createBitmap(src, 0, 0, src.width, src.height, rotM, true)
                    var faces2 = Tasks.await(faceDetector!!.process(InputImage.fromBitmap(straightened, 0)))
                    var p2 = pickTrackedFace(faces2, rotM, src.width, src.height, primary.boundingBox)
                    // Tự kiểm chứng sau khi xoay: nếu độ nghiêng không giảm mà lại tăng -> tự đảo chiều xoay!
                    if (p2 != null && abs(autoRot) >= 3.0f && manualPhotoRotateDeg == 0f) {
                        val remTilt = measureFaceTilt(p2)
                        if (abs(remTilt) > abs(rawTilt) * 0.75f && abs(remTilt) > 4.0f) {
                            autoRot = -autoRot
                            val fixM = Matrix().apply {
                                if (flipHorizontal) postScale(-1f, 1f)
                                postRotate(autoRot)
                            }
                            straightened = Bitmap.createBitmap(src, 0, 0, src.width, src.height, fixM, true)
                            faces2 = Tasks.await(faceDetector!!.process(InputImage.fromBitmap(straightened, 0)))
                            p2 = pickTrackedFace(faces2, fixM, src.width, src.height, primary.boundingBox)
                        }
                    }
                    workingBmp = straightened
                    bestFaceBox = if (p2 != null) RectF(p2.boundingBox) else RectF(primary.boundingBox)
                } else {
                    bestFaceBox = RectF(primary.boundingBox)
                }
                uniformXOffset = 0f
                uniformYOffset = 0f
                uniformScale = 1.0f
                uniformRotationDeg = 0f
            }
        } catch (_: Throwable) {}

        // 2. Compute standard ID crop rectangle (face height ~ 38% of photo height, centered horizontally, eyes ~ 40% from top)
        val w = workingBmp.width.toFloat()
        val h = workingBmp.height.toFloat()
        val cropRect: RectF
        if (bestFaceBox != null) {
            val fCx = bestFaceBox.centerX()
            val fCy = bestFaceBox.centerY()
            val fH = bestFaceBox.height()
            val desiredCropH = (fH / 0.34f) / cropZoom
            val desiredCropW = desiredCropH * targetAspect
            // Cân đối tỉ lệ đầu - cổ - vai chuẩn ảnh thẻ studio (mặt ~34% chiều cao ảnh)
            val centerY = fCy + fH * 0.27f
            var left = fCx - desiredCropW / 2f
            var top = centerY - desiredCropH / 2f
            var right = left + desiredCropW
            var bottom = top + desiredCropH

            // Clamp within image bounds while keeping aspect ratio
            if (desiredCropW > w || desiredCropH > h) {
                val scaleFit = min(w / desiredCropW, h / desiredCropH)
                val fitW = desiredCropW * scaleFit
                val fitH = desiredCropH * scaleFit
                left = (fCx - fitW / 2f).coerceIn(0f, max(0f, w - fitW))
                top = (centerY - fitH / 2f).coerceIn(0f, max(0f, h - fitH))
                right = left + fitW
                bottom = top + fitH
            } else {
                if (left < 0f) { right -= left; left = 0f }
                if (top < 0f) { bottom -= top; top = 0f }
                if (right > w) { left -= (right - w); right = w }
                if (bottom > h) { top -= (bottom - h); bottom = h }
            }
            cropRect = RectF(left.coerceAtLeast(0f), top.coerceAtLeast(0f), right.coerceAtMost(w), bottom.coerceAtMost(h))
        } else {
            // Fallback center portrait crop
            val curAspect = w / h
            val cw: Float
            val ch: Float
            if (curAspect > targetAspect) {
                ch = h / cropZoom
                cw = ch * targetAspect
            } else {
                cw = w / cropZoom
                ch = cw / targetAspect
            }
            val l = ((w - cw) / 2f).coerceAtLeast(0f)
            val t = ((h - ch) * 0.28f).coerceAtLeast(0f)
            cropRect = RectF(l, t, (l + cw).coerceAtMost(w), (t + ch).coerceAtMost(h))
        }

        // Render cropped person to exact output resolution
        val cropped = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
        val cCanvas = Canvas(cropped)
        val cPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val srcRect = android.graphics.Rect(
            cropRect.left.roundToInt(),
            cropRect.top.roundToInt(),
            cropRect.right.roundToInt().coerceAtLeast(cropRect.left.roundToInt() + 1),
            cropRect.bottom.roundToInt().coerceAtLeast(cropRect.top.roundToInt() + 1)
        )
        cCanvas.drawBitmap(workingBmp, srcRect, android.graphics.Rect(0, 0, outW, outH), cPaint)
        croppedPersonBitmap = cropped

        // Normalize face box in output coordinates for uniform placement & auto-exposure
        faceRectNorm = if (bestFaceBox != null) {
            RectF(
                ((bestFaceBox.left - cropRect.left) / cropRect.width()).coerceIn(0.05f, 0.95f),
                ((bestFaceBox.top - cropRect.top) / cropRect.height()).coerceIn(0.05f, 0.95f),
                ((bestFaceBox.right - cropRect.left) / cropRect.width()).coerceIn(0.05f, 0.95f),
                ((bestFaceBox.bottom - cropRect.top) / cropRect.height()).coerceIn(0.05f, 0.95f)
            )
        } else {
            RectF(0.30f, 0.22f, 0.70f, 0.56f)
        }

        // 3. Auto-exposure estimation from face region
        estimateAutoEnhance(cropped, faceRectNorm!!)

        // 4. Studio AI Matting (MODNet 512x512) + Semantic Face Parsing (SegFormer-B0 19 lớp) — tự tải 1 lần từ plugin-Vnedu-Tools, fallback ML Kit
        studioAiActive = false
        faceParsingKeepMask = null
        faceParsingHairMask = null
        faceParsingClothMask = null
        faceParsingSize = 0
        measuredNeckCxNorm = -1f
        measuredNeckHalfWNorm = -1f
        measuredNeckBotNorm = -1f

        val modnetReady = CoreAiModelManager.isModelReady(this, CoreAiModelManager.MODEL_MODNET_PORTRAIT)
        val parseReady = CoreAiModelManager.isModelReady(this, CoreAiModelManager.MODEL_FACE_PARSING)
        if (!modnetReady || !parseReady) {
            runOnUiThread {
                setEditorBusy(true, "Đang tải AI tách tóc Studio (chỉ 1 lần ~40MB)...")
            }
        } else {
            runOnUiThread {
                setEditorBusy(true, "AI Studio đang tách tóc & trang phục...")
            }
        }

        val modnetAlpha = runModnetMatting(cropped)
        if (modnetAlpha != null) {
            personMaskAlpha = modnetAlpha
            maskW = 512
            maskH = 512
            studioAiActive = true
        } else {
            // Fallback ML Kit Selfie Segmentation nếu chưa có mạng để tải MODNet
            try {
                val mask = Tasks.await(segmenter!!.process(InputImage.fromBitmap(cropped, 0)))
                val mw = mask.width
                val mh = mask.height
                val buf: ByteBuffer = mask.buffer
                buf.rewind()
                val rawMask = FloatArray(mw * mh)
                for (i in rawMask.indices) {
                    val conf = buf.getFloat()
                    rawMask[i] = ((conf - 0.38f) / 0.34f).coerceIn(0f, 1f)
                }
                val smooth = FloatArray(mw * mh)
                for (y in 0 until mh) {
                    for (x in 0 until mw) {
                        var sum = 0f
                        var cnt = 0
                        for (dy in -1..1) {
                            val ny = y + dy
                            if (ny < 0 || ny >= mh) continue
                            for (dx in -1..1) {
                                val nx = x + dx
                                if (nx < 0 || nx >= mw) continue
                                sum += rawMask[ny * mw + nx]
                                cnt++
                            }
                        }
                        smooth[y * mw + x] = sum / cnt
                    }
                }
                personMaskAlpha = smooth
                maskW = mw
                maskH = mh
            } catch (_: Throwable) {
                personMaskAlpha = null
            }
        }

        // Chạy Face Parsing (SegFormer-B0 19 lớp) để tách chính xác Đầu + Tai + Cổ + Tóc khỏi Áo cũ & Nền
        runFaceParsing(cropped)

        detectedIsFemale = predictIsFemale()
        autoUniformIndex = 0
        val finalBmp = composeFinalBitmap()
        renderedResultBitmap = finalBmp
        runOnUiThread {
            setEditorBusy(false, "")
            if (finalBmp != null) resultImageView.setImageBitmap(finalBmp)
        }
    }

    private fun boxBlurMask(srcMask: FloatArray, size: Int): FloatArray {
        val dst = FloatArray(size * size)
        for (y in 0 until size) {
            val y0 = max(0, y - 1)
            val y1 = min(size - 1, y + 1)
            for (x in 0 until size) {
                val x0 = max(0, x - 1)
                val x1 = min(size - 1, x + 1)
                var sum = 0f
                var cnt = 0
                for (yy in y0..y1) {
                    val row = yy * size
                    for (xx in x0..x1) {
                        sum += srcMask[row + xx]
                        cnt++
                    }
                }
                dst[y * size + x] = sum / cnt
            }
        }
        return dst
    }

    private fun runModnetMatting(cropped: Bitmap): FloatArray? {
        return try {
            var sess = modnetSession
            if (sess == null) {
                val file = CoreAiModelManager.ensureModel(this, CoreAiModelManager.MODEL_MODNET_PORTRAIT, allowDownload = true)
                    ?: return null
                val env = OrtEnvironment.getEnvironment()
                val opts = OrtSession.SessionOptions().apply {
                    setIntraOpNumThreads(4)
                    setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                }
                sess = env.createSession(file.absolutePath, opts)
                modnetSession = sess
            }
            val inSize = 512
            val scaled = Bitmap.createScaledBitmap(cropped, inSize, inSize, true)
            val px = IntArray(inSize * inSize)
            scaled.getPixels(px, 0, inSize, 0, 0, inSize, inSize)
            if (scaled != cropped) scaled.recycle()

            val plane = inSize * inSize
            val floatArr = FloatArray(3 * plane)
            for (i in 0 until plane) {
                val c = px[i]
                floatArr[i] = (((c shr 16) and 0xFF) / 127.5f) - 1.0f
                floatArr[plane + i] = (((c shr 8) and 0xFF) / 127.5f) - 1.0f
                floatArr[2 * plane + i] = ((c and 0xFF) / 127.5f) - 1.0f
            }

            val env = OrtEnvironment.getEnvironment()
            val inputName = sess.inputNames.first()
            val tensor = OnnxTensor.createTensor(env, FloatBuffer.wrap(floatArr), longArrayOf(1, 3, inSize.toLong(), inSize.toLong()))
            val alphaOut = FloatArray(plane)
            try {
                sess.run(mapOf(inputName to tensor)).use { res ->
                    val outTensor = res[0] as OnnxTensor
                    val fb = outTensor.floatBuffer
                    fb.rewind()
                    val n = min(plane, fb.remaining())
                    for (i in 0 until n) {
                        val v = fb.get()
                        alphaOut[i] = v.coerceIn(0f, 1f)
                    }
                }
            } finally {
                tensor.close()
            }
            alphaOut
        } catch (_: Throwable) {
            null
        }
    }

    private fun runFaceParsing(cropped: Bitmap) {
        try {
            var sess = faceParsingSession
            if (sess == null) {
                val file = CoreAiModelManager.ensureModel(this, CoreAiModelManager.MODEL_FACE_PARSING, allowDownload = true)
                    ?: return
                val env = OrtEnvironment.getEnvironment()
                val opts = OrtSession.SessionOptions().apply {
                    setIntraOpNumThreads(4)
                    setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                }
                sess = env.createSession(file.absolutePath, opts)
                faceParsingSession = sess
            }
            val inSize = 512
            val scaled = Bitmap.createScaledBitmap(cropped, inSize, inSize, true)
            val px = IntArray(inSize * inSize)
            scaled.getPixels(px, 0, inSize, 0, 0, inSize, inSize)
            if (scaled != cropped) scaled.recycle()

            val plane = inSize * inSize
            val floatArr = FloatArray(3 * plane)
            for (i in 0 until plane) {
                val c = px[i]
                val r = ((c shr 16) and 0xFF) / 255f
                val g = ((c shr 8) and 0xFF) / 255f
                val b = (c and 0xFF) / 255f
                floatArr[i] = (r - 0.485f) / 0.229f
                floatArr[plane + i] = (g - 0.456f) / 0.224f
                floatArr[2 * plane + i] = (b - 0.406f) / 0.225f
            }

            val env = OrtEnvironment.getEnvironment()
            val inputName = sess.inputNames.first()
            val tensor = OnnxTensor.createTensor(env, FloatBuffer.wrap(floatArr), longArrayOf(1, 3, inSize.toLong(), inSize.toLong()))
            val rawKeep = FloatArray(plane)
            val rawHair = FloatArray(plane)
            val rawCloth = FloatArray(plane)
            val fNormRef = faceRectNorm ?: RectF(0.30f, 0.22f, 0.70f, 0.56f)
            val neckProbeY0 = ((fNormRef.bottom - fNormRef.height() * 0.04f) * inSize).roundToInt().coerceIn(0, inSize - 1)
            val neckProbeY1 = ((fNormRef.bottom + fNormRef.height() * 0.34f) * inSize).roundToInt().coerceIn(neckProbeY0 + 1, inSize)
            var neckSumX = 0.0
            var neckCnt = 0
            var neckWidthSum = 0.0
            var neckWidthRows = 0
            var neckMaxY = -1
            try {
                sess.run(mapOf(inputName to tensor)).use { res ->
                    val outTensor = res[0] as OnnxTensor
                    val shape = outTensor.info.shape
                    val numClasses = if (shape.size >= 2) shape[1].toInt() else 19
                    val outH = if (shape.size >= 4) shape[2].toInt() else inSize
                    val outW = if (shape.size >= 4) shape[3].toInt() else inSize
                    val outPlane = outH * outW
                    val fb = outTensor.floatBuffer
                    fb.rewind()
                    val logits = FloatArray(min(fb.remaining(), numClasses * outPlane))
                    fb.get(logits)

                    // CelebAMask-HQ 19 classes: 0=bg, 1..13=face/ears/glasses, 14=neck, 15=necklace, 16=cloth, 17=hair, 18=hat
                    for (y in 0 until inSize) {
                        val oy = if (outH == inSize) y else ((y * outH) / inSize).coerceIn(0, outH - 1)
                        val oRow = oy * outW
                        val row = y * inSize
                        var rowMinNeckX = inSize
                        var rowMaxNeckX = -1
                        for (x in 0 until inSize) {
                            val ox = if (outW == inSize) x else ((x * outW) / inSize).coerceIn(0, outW - 1)
                            val oIdx = oRow + ox
                            var bestC = 0
                            var bestV = -1e9f
                            for (c in 0 until numClasses) {
                                val v = logits[c * outPlane + oIdx]
                                if (v > bestV) {
                                    bestV = v
                                    bestC = c
                                }
                            }
                            val idx = row + x
                            if (bestC in 1..14 || bestC == 17 || bestC == 18) {
                                rawKeep[idx] = 1f
                            }
                            if (bestC == 17) {
                                rawHair[idx] = 1f
                            }
                            if (bestC == 15 || bestC == 16) {
                                rawCloth[idx] = 1f
                            }
                            if (bestC == 14 && y in neckProbeY0 until neckProbeY1) {
                                neckSumX += x
                                neckCnt++
                                if (x < rowMinNeckX) rowMinNeckX = x
                                if (x > rowMaxNeckX) rowMaxNeckX = x
                                if (y > neckMaxY) neckMaxY = y
                            }
                        }
                        if (rowMaxNeckX > rowMinNeckX + 4) {
                            neckWidthSum += (rowMaxNeckX - rowMinNeckX)
                            neckWidthRows++
                        }
                    }
                }
            } finally {
                tensor.close()
            }
            faceParsingKeepMask = boxBlurMask(rawKeep, inSize)
            faceParsingHairMask = boxBlurMask(rawHair, inSize)
            faceParsingClothMask = boxBlurMask(rawCloth, inSize)
            faceParsingSize = inSize
            if (neckCnt >= 60 && neckWidthRows >= 4) {
                measuredNeckCxNorm = ((neckSumX / neckCnt) / inSize.toDouble()).toFloat().coerceIn(0.15f, 0.85f)
                measuredNeckHalfWNorm = ((neckWidthSum / neckWidthRows) / (2.0 * inSize.toDouble())).toFloat()
                    .coerceIn(fNormRef.width() * 0.24f, fNormRef.width() * 0.46f)
                measuredNeckBotNorm = (neckMaxY.toFloat() / inSize.toFloat()).coerceIn(fNormRef.bottom, 0.95f)
            } else {
                measuredNeckCxNorm = -1f
                measuredNeckHalfWNorm = -1f
                measuredNeckBotNorm = -1f
            }
        } catch (_: Throwable) {
            faceParsingKeepMask = null
            faceParsingHairMask = null
            faceParsingClothMask = null
            faceParsingSize = 0
            measuredNeckCxNorm = -1f
            measuredNeckHalfWNorm = -1f
            measuredNeckBotNorm = -1f
        }
    }

    private fun estimateAutoEnhance(bmp: Bitmap, faceNorm: RectF) {
        val x0 = (faceNorm.left * bmp.width).roundToInt().coerceIn(0, bmp.width - 1)
        val x1 = (faceNorm.right * bmp.width).roundToInt().coerceIn(x0 + 1, bmp.width)
        val y0 = (faceNorm.top * bmp.height).roundToInt().coerceIn(0, bmp.height - 1)
        val y1 = (faceNorm.bottom * bmp.height).roundToInt().coerceIn(y0 + 1, bmp.height)

        var lumSum = 0.0
        var count = 0
        val step = 4
        var y = y0
        while (y < y1) {
            var x = x0
            while (x < x1) {
                val c = bmp.getPixel(x, y)
                val r = Color.red(c)
                val g = Color.green(c)
                val b = Color.blue(c)
                lumSum += (0.299 * r + 0.587 * g + 0.114 * b)
                count++
                x += step
            }
            y += step
        }
        val avgLum = if (count > 0) (lumSum / count).toFloat() else 135f
        val targetLum = 152f
        val delta = (targetLum - avgLum).coerceIn(-24f, 34f)
        detectedAutoOffset = delta * 0.72f
        detectedAutoGain = if (avgLum < 110f) 1.09f else 1.05f
    }

    private fun renderCompositeAsync() {
        if (croppedPersonBitmap == null) return
        val gen = renderGeneration.incrementAndGet()
        workerExecutor.execute {
            if (gen != renderGeneration.get()) return@execute
            val bmp = composeFinalBitmap()
            if (gen != renderGeneration.get()) {
                bmp?.recycle()
                return@execute
            }
            renderedResultBitmap = bmp
            runOnUiThread {
                if (gen == renderGeneration.get() && bmp != null) {
                    resultImageView.setImageBitmap(bmp)
                }
            }
        }
    }

    private fun composeFinalBitmap(): Bitmap? {
        val person = croppedPersonBitmap ?: return null
        val w = person.width
        val h = person.height

        // Step 1: Apply auto & manual brightness/contrast to person bitmap
        val enhancedPerson = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val epCanvas = Canvas(enhancedPerson)
        val epPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        val totalContrast = (if (autoEnhanceEnabled) detectedAutoGain else 1.0f) * manualContrast
        val totalBright = (if (autoEnhanceEnabled) detectedAutoOffset else 0f) + manualBrightness
        val t = (1f - totalContrast) * 128f + totalBright
        val warmR = manualWarmth * 0.9f
        val warmG = manualWarmth * 0.18f
        val warmB = -manualWarmth * 0.95f
        val cm = ColorMatrix(floatArrayOf(
            totalContrast, 0f, 0f, 0f, t + warmR,
            0f, totalContrast, 0f, 0f, t + warmG,
            0f, 0f, totalContrast, 0f, t + warmB,
            0f, 0f, 0f, 1f, 0f
        ))
        // Slight studio vibrance when auto-enhance is on
        if (autoEnhanceEnabled) {
            val sat = ColorMatrix().apply { setSaturation(1.06f) }
            cm.postConcat(sat)
        }
        epPaint.colorFilter = ColorMatrixColorFilter(cm)
        epCanvas.drawBitmap(person, 0f, 0f, epPaint)
        if (skinSmoothEnabled && faceRectNorm != null) {
            applyGentleSkinSmooth(enhancedPerson, faceRectNorm!!)
        }

        // Step 2: Background replacement using ML Kit segmentation mask
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val mask = personMaskAlpha
        if (bgMode == BgMode.ORIGINAL || mask == null || maskW <= 0 || maskH <= 0) {
            canvas.drawBitmap(enhancedPerson, 0f, 0f, null)
        } else {
            // Draw subtle studio radial/linear gradient background
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = RadialGradient(
                    w * 0.5f, h * 0.36f, h * 0.85f,
                    bgMode.colorTop, bgMode.colorBottom,
                    Shader.TileMode.CLAMP
                )
            }
            canvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), bgPaint)

            // Composite foreground pixels with bilinearly sampled alpha mask
            val bgPixels = IntArray(w * h)
            val fgPixels = IntArray(w * h)
            out.getPixels(bgPixels, 0, w, 0, 0, w, h)
            enhancedPerson.getPixels(fgPixels, 0, w, 0, 0, w, h)

            val fNorm = faceRectNorm ?: RectF(0.30f, 0.22f, 0.70f, 0.56f)
            val fCxPx = fNorm.centerX() * w
            val fCyPx = fNorm.centerY() * h
            val fWPx = fNorm.width() * w
            val fHPx = fNorm.height() * h
            val chinPx = fNorm.bottom * h
            val clipOldClothes = (uniformMode != UniformMode.NONE)
            val effUniform = resolveEffectiveUniform()
            val effBmp = if (clipOldClothes) loadUniformBitmap(effUniform.assetFile) else null
            val placement = if (clipOldClothes) computeUniformPlacement(effUniform, effBmp, w.toFloat(), h.toFloat(), fNorm) else null

            val fpKeep = faceParsingKeepMask
            val fpHairRef = faceParsingHairMask
            val fpClothRef = faceParsingClothMask
            val fpSize = faceParsingSize
            val fpScaleX = if (fpKeep != null && fpSize > 0) fpSize.toFloat() / w.toFloat() else 0f
            val fpScaleY = if (fpKeep != null && fpSize > 0) fpSize.toFloat() / h.toFloat() else 0f

            // Lấy mẫu màu da tổng thể vùng dưới hàm & cổ trên (chuẩn YCbCr)
            var skinR = 196f
            var skinG = 152f
            var skinB = 128f
            val anchorNeckCx = placement?.neckCenterX ?: fCxPx
            if (clipOldClothes) {
                fun sampleSkinRegion(yStart: Float, yEnd: Float, halfW: Float, requireFp: Boolean): Int {
                    val sx0 = (anchorNeckCx - halfW).roundToInt().coerceIn(0, w - 1)
                    val sx1 = (anchorNeckCx + halfW).roundToInt().coerceIn(sx0 + 1, w)
                    val sy0 = yStart.roundToInt().coerceIn(0, h - 1)
                    val sy1 = yEnd.roundToInt().coerceIn(sy0 + 1, h)
                    var srSum = 0.0
                    var sgSum = 0.0
                    var sbSum = 0.0
                    var sCnt = 0
                    var sy = sy0
                    while (sy < sy1) {
                        val rOff = sy * w
                        val fpyOff = if (requireFp && fpKeep != null && fpSize > 0) {
                            (sy * fpScaleY).toInt().coerceIn(0, fpSize - 1) * fpSize
                        } else -1
                        var sx = sx0
                        while (sx < sx1) {
                            if (fpyOff >= 0) {
                                val fpxIdx = fpyOff + (sx * fpScaleX).toInt().coerceIn(0, fpSize - 1)
                                if (fpKeep!![fpxIdx] < 0.85f || (fpHairRef != null && fpHairRef[fpxIdx] > 0.25f)) {
                                    sx += 2
                                    continue
                                }
                            }
                            val px = fgPixels[rOff + sx]
                            val pr = Color.red(px).toFloat()
                            val pg = Color.green(px).toFloat()
                            val pb = Color.blue(px).toFloat()
                            val cb = 128f - 0.168736f * pr - 0.331264f * pg + 0.5f * pb
                            val cr = 128f + 0.5f * pr - 0.418688f * pg - 0.081312f * pb
                            if (pr > 68f && cb in 77f..127f && cr in 133f..173f && pr > pg + 4f && pr > pb + 10f) {
                                srSum += pr
                                sgSum += pg
                                sbSum += pb
                                sCnt++
                            }
                            sx += 2
                        }
                        sy += 2
                    }
                    if (sCnt >= 18) {
                        skinR = (srSum / sCnt).toFloat()
                        skinG = (sgSum / sCnt).toFloat()
                        skinB = (sbSum / sCnt).toFloat()
                    }
                    return sCnt
                }
                val gotNeck = sampleSkinRegion(chinPx - fHPx * 0.10f, chinPx + fHPx * 0.14f, fWPx * 0.24f, fpKeep != null)
                if (gotNeck < 18) {
                    sampleSkinRegion(chinPx - fHPx * 0.30f, chinPx + fHPx * 0.05f, fWPx * 0.24f, false)
                }
            }
            val skinY = 0.299f * skinR + 0.587f * skinG + 0.114f * skinB
            val skinCb = 128f - 0.168736f * skinR - 0.331264f * skinG + 0.5f * skinB
            val skinCr = 128f + 0.5f * skinR - 0.418688f * skinG - 0.081312f * skinB

            // Lấy mẫu màu tóc thật ở nửa đầu trên (để lọc sạch áo cũ/nền/vật thể lẫn vào mask tóc dưới cằm)
            var hairRefLum = 44f
            var hairRefChroma = 18f
            if (fpHairRef != null && fpSize > 0) {
                val hy0 = (fCyPx - fHPx * 0.95f).roundToInt().coerceIn(0, h - 1)
                val hy1 = (fCyPx + fHPx * 0.05f).roundToInt().coerceIn(hy0 + 1, h)
                val hx0 = (fCxPx - fWPx * 0.85f).roundToInt().coerceIn(0, w - 1)
                val hx1 = (fCxPx + fWPx * 0.85f).roundToInt().coerceIn(hx0 + 1, w)
                var hLumSum = 0.0
                var hChrSum = 0.0
                var hCnt = 0
                val mScX = maskW.toFloat() / w.toFloat()
                val mScY = maskH.toFloat() / h.toFloat()
                var hyS = hy0
                while (hyS < hy1) {
                    val rOff = hyS * w
                    val fpy = (hyS * fpScaleY).toInt().coerceIn(0, fpSize - 1) * fpSize
                    val mpy = (hyS * mScY).toInt().coerceIn(0, maskH - 1) * maskW
                    var hxS = hx0
                    while (hxS < hx1) {
                        val haS = fpHairRef[fpy + (hxS * fpScaleX).toInt().coerceIn(0, fpSize - 1)]
                        val maS = mask[mpy + (hxS * mScX).toInt().coerceIn(0, maskW - 1)]
                        if (haS > 0.72f && maS > 0.80f) {
                            val px = fgPixels[rOff + hxS]
                            val r = Color.red(px).toFloat()
                            val g = Color.green(px).toFloat()
                            val b = Color.blue(px).toFloat()
                            hLumSum += 0.299 * r + 0.587 * g + 0.114 * b
                            hChrSum += (max(r, max(g, b)) - min(r, min(g, b)))
                            hCnt++
                        }
                        hxS += 2
                    }
                    hyS += 2
                }
                if (hCnt >= 20) {
                    hairRefLum = (hLumSum / hCnt).toFloat().coerceIn(18f, 180f)
                    hairRefChroma = (hChrSum / hCnt).toFloat().coerceIn(8f, 90f)
                }
            }
            fun hairPixelColorWeight(px: Int): Float {
                val r = Color.red(px).toFloat()
                val g = Color.green(px).toFloat()
                val b = Color.blue(px).toFloat()
                val lum = 0.299f * r + 0.587f * g + 0.114f * b
                val chroma = max(r, max(g, b)) - min(r, min(g, b))
                val maxAllowedLum = if (hairRefLum < 105f) hairRefLum + 48f else hairRefLum + 62f
                val maxAllowedChroma = max(hairRefChroma + 22f, 34f)
                val lumW = ((maxAllowedLum + 22f - lum) / 22f).coerceIn(0f, 1f)
                val chrW = ((maxAllowedChroma + 16f - chroma) / 16f).coerceIn(0f, 1f)
                return lumW * chrW
            }

            val collarTargetY = placement?.collarTargetY ?: (chinPx + fHPx * 0.22f)
            val collarHalfOpenPx = placement?.collarHalfOpenPx ?: (fWPx * 0.36f)

            val headRx = fWPx * (if (detectedIsFemale) 0.92f else 0.68f)
            val headRy = fHPx * 0.86f
            val headCy = fCyPx - fHPx * 0.12f
            val jawRx = fWPx * (if (detectedIsFemale) 0.64f else 0.55f)
            val jawRy = fHPx * 0.49f
            val jawCy = fCyPx + fHPx * 0.015f
            val upperCutY = chinPx - fHPx * (if (detectedIsFemale) 0.20f else 0.30f)
            val upperFadeH = max(10f, fHPx * (if (detectedIsFemale) 0.18f else 0.12f))

            val measuredNeckHalfPx = if (measuredNeckHalfWNorm > 0f) measuredNeckHalfWNorm * w else (fWPx * (if (detectedIsFemale) 0.295f else 0.335f))
            val neckTopW = measuredNeckHalfPx.coerceIn(collarHalfOpenPx * 0.72f, collarHalfOpenPx * 0.96f)
            val neckBotW = max(neckTopW * 1.38f, collarHalfOpenPx * 1.22f)
            val neckTopY = chinPx - fHPx * 0.14f
            val neckBotY = collarTargetY + fHPx * effUniform.neckFillDepth
            val collarStartY = chinPx + fHPx * 0.04f

            // Tạo dải màu da theo TỪNG CỘT X từ chính da cổ/cằm thật -> giữ nguyên ánh sáng trái/phải tự nhiên, nối cổ không lộ vệt giả!
            val colSkinR = FloatArray(w) { skinR }
            val colSkinG = FloatArray(w) { skinG }
            val colSkinB = FloatArray(w) { skinB }
            if (clipOldClothes) {
                val nxStart = (anchorNeckCx - neckBotW - 4f).roundToInt().coerceIn(0, w - 1)
                val nxEnd = (anchorNeckCx + neckBotW + 4f).roundToInt().coerceIn(nxStart, w - 1)
                val scanTop = (chinPx - fHPx * 0.10f).roundToInt().coerceIn(0, h - 1)
                val scanBot = (collarTargetY + fHPx * 0.04f).roundToInt().coerceIn(scanTop + 1, h)
                val rawR = FloatArray(w) { skinR }
                val rawG = FloatArray(w) { skinG }
                val rawB = FloatArray(w) { skinB }
                val hasCol = BooleanArray(w)
                for (x in nxStart..nxEnd) {
                    var sumR = 0f
                    var sumG = 0f
                    var sumB = 0f
                    var cnt = 0
                    var y = scanBot - 1
                    while (y >= scanTop && cnt < 8) {
                        var keepOk = true
                        if (fpKeep != null && fpSize > 0) {
                            val fx = (x * fpScaleX).toInt().coerceIn(0, fpSize - 1)
                            val fy = (y * fpScaleY).toInt().coerceIn(0, fpSize - 1)
                            val fIdx = fy * fpSize + fx
                            if (fpKeep[fIdx] < 0.80f || (fpHairRef != null && fpHairRef[fIdx] > 0.25f)) keepOk = false
                        }
                        if (keepOk) {
                            val px = fgPixels[y * w + x]
                            val pr = Color.red(px).toFloat()
                            val pg = Color.green(px).toFloat()
                            val pb = Color.blue(px).toFloat()
                            val pY = 0.299f * pr + 0.587f * pg + 0.114f * pb
                            val pCb = 128f - 0.168736f * pr - 0.331264f * pg + 0.5f * pb
                            val pCr = 128f + 0.5f * pr - 0.418688f * pg - 0.081312f * pb
                            val cDist = abs(pCb - skinCb) * 1.15f + abs(pCr - skinCr) * 1.05f
                            if (pCb in 75f..130f && pCr in 129f..176f && cDist < 22f && abs(pY - skinY) < 62f) {
                                sumR += pr
                                sumG += pg
                                sumB += pb
                                cnt++
                            }
                        }
                        y -= 2
                    }
                    if (cnt >= 2) {
                        rawR[x] = sumR / cnt
                        rawG[x] = sumG / cnt
                        rawB[x] = sumB / cnt
                        hasCol[x] = true
                    }
                }
                var lastValid = -1
                for (x in nxStart..nxEnd) {
                    if (hasCol[x]) lastValid = x
                    else if (lastValid >= 0) {
                        rawR[x] = rawR[lastValid] * 0.96f + skinR * 0.04f
                        rawG[x] = rawG[lastValid] * 0.96f + skinG * 0.04f
                        rawB[x] = rawB[lastValid] * 0.96f + skinB * 0.04f
                    }
                }
                lastValid = -1
                for (x in nxEnd downTo nxStart) {
                    if (hasCol[x]) lastValid = x
                    else if (lastValid >= 0) {
                        rawR[x] = rawR[lastValid] * 0.96f + skinR * 0.04f
                        rawG[x] = rawG[lastValid] * 0.96f + skinG * 0.04f
                        rawB[x] = rawB[lastValid] * 0.96f + skinB * 0.04f
                    }
                }
                val blurRad = max(8, (neckTopW * 0.18f).roundToInt())
                for (x in nxStart..nxEnd) {
                    val x0 = max(nxStart, x - blurRad)
                    val x1 = min(nxEnd, x + blurRad)
                    var sR = 0f
                    var sG = 0f
                    var sB = 0f
                    val cnt = (x1 - x0 + 1).toFloat()
                    for (xx in x0..x1) {
                        sR += rawR[xx]
                        sG += rawG[xx]
                        sB += rawB[xx]
                    }
                    colSkinR[x] = sR / cnt
                    colSkinG[x] = sG / cnt
                    colSkinB[x] = sB / cnt
                }
            }

            val scaleX = maskW.toFloat() / w.toFloat()
            val scaleY = maskH.toFloat() / h.toFloat()
            val hairPreserveCutY = chinPx - fHPx * 0.08f
            val neckFadeBelowCollarY = collarTargetY + fHPx * 0.04f
            for (y in 0 until h) {
                val fyMask = y * scaleY
                val fyFp = y * fpScaleY
                val rowOff = y * w
                val yf = y.toFloat()
                val upperW = ((upperCutY - yf) / upperFadeH).coerceIn(0f, 1f)
                val neckYMask = (((yf - neckTopY) / 12f).coerceIn(0f, 1f)) * (((neckBotY - yf) / 14f).coerceIn(0f, 1f))
                val yRat = ((yf - chinPx) / max(1f, fHPx * 0.28f)).coerceIn(0f, 1f)
                val midPinch = 1f - 0.02f * kotlin.math.sin((yRat * Math.PI).coerceIn(0.0, Math.PI)).toFloat()
                val flareRat = ((yf - collarStartY) / max(1f, fHPx * 0.28f)).coerceIn(0f, 1f)
                val curNeckHalfW = neckTopW * midPinch + (neckBotW - neckTopW) * (0.40f * flareRat + 0.60f * flareRat * flareRat)
                val realNeckHalfW = neckTopW * (1.04f + 0.06f * yRat)
                val neckRowCx = fCxPx + (anchorNeckCx - fCxPx) * (0.35f + 0.65f * flareRat)
                val hy = (yf - headCy) / max(1f, headRy)
                val jy = (yf - jawCy) / max(1f, jawRy)

                // CHỈ mờ dần cổ thật ở phía DƯỚI mép cổ áo mới -> giữ trọn 100% cổ thật tự nhiên của người dùng!
                val tBelowCollar = ((yf - neckFadeBelowCollarY) / max(14f, fHPx * 0.14f)).coerceIn(0f, 1f)
                val belowCollarFade = 1f - (tBelowCollar * tBelowCollar * (3f - 2f * tBelowCollar))

                for (x in 0 until w) {
                    val idx = rowOff + x
                    val xf = x.toFloat()
                    var bg = bgPixels[idx]

                    // Lớp 2 (khi ghép áo): Đệm nối cổ dùng đúng sắc độ ánh sáng theo từng cột X của cổ thật (chỉ lộ ra khi cổ thật bị áo cũ che hoặc ở khe cổ V sâu)
                    if (clipOldClothes && neckYMask > 0.01f) {
                        val dxNeck = abs(xf - neckRowCx)
                        val neckXMask = ((curNeckHalfW - dxNeck) / 10f).coerceIn(0f, 1f)
                        val nAlpha = neckXMask * neckYMask
                        if (nAlpha > 0.01f) {
                            val xRat = (dxNeck / max(1f, curNeckHalfW)).coerceIn(0f, 1f)
                            val cylShade = 1f - 0.055f * xRat * xRat
                            val grain = ((((x * 73856093) xor (y * 19349663)) and 0xFF) / 255f - 0.5f) * 3.0f
                            val nr = (colSkinR[x] * cylShade + grain).coerceIn(0f, 255f)
                            val ng = (colSkinG[x] * cylShade + grain).coerceIn(0f, 255f)
                            val nb = (colSkinB[x] * cylShade + grain).coerceIn(0f, 255f)
                            if (nAlpha >= 0.99f) {
                                bg = Color.rgb(nr.roundToInt(), ng.roundToInt(), nb.roundToInt())
                            } else {
                                val invN = 1f - nAlpha
                                bg = Color.rgb(
                                    (nr * nAlpha + Color.red(bg) * invN).roundToInt(),
                                    (ng * nAlpha + Color.green(bg) * invN).roundToInt(),
                                    (nb * nAlpha + Color.blue(bg) * invN).roundToInt()
                                )
                            }
                            bgPixels[idx] = bg
                        }
                    }

                    // Lớp 3: Nội suy song tuyến (Bilinear) mặt nạ MODNet để từng sợi tóc mượt, không răng cưa
                    val rawSample = sampleBilinear(mask, maskW, maskH, x * scaleX, fyMask)
                    val rawMaskAlpha = when {
                        rawSample <= 0.035f -> 0f
                        rawSample >= 0.965f -> 1f
                        else -> (rawSample - 0.035f) / 0.93f
                    }
                    var a = rawMaskAlpha
                    val canRescueHead = (clipOldClothes && fpKeep != null && fpSize > 0 && yf < hairPreserveCutY && abs(xf - fCxPx) < fWPx * 0.95f)
                    if (a <= 0.01f && !canRescueHead) continue
                    if (clipOldClothes) {
                        if (fpKeep != null && fpSize > 0) {
                            val fxFp = x * fpScaleX
                            val clothVal = if (fpClothRef != null) sampleBilinear(fpClothRef, fpSize, fpSize, fxFp, fyFp) else 0f
                            if (yf < hairPreserveCutY) {
                                // Phía trên hàm/cằm: giữ nguyên alpha sợi tóc của MODNet + cứu tai/tóc tối khi chụp ban đêm (nền tối làm MODNet tụt alpha)
                                if (a < 0.92f && clothVal < 0.20f) {
                                    val kpVal = sampleBilinear(fpKeep, fpSize, fpSize, fxFp, fyFp)
                                    val hrVal = if (fpHairRef != null) sampleBilinear(fpHairRef, fpSize, fpSize, fxFp, fyFp) else 0f
                                    if (kpVal > 0.62f && hrVal < 0.35f) {
                                        // Cứu mặt/tai bị MODNet cắt hụt trong ảnh tối
                                        val rescue = ((kpVal - 0.55f) / 0.35f).coerceIn(0f, 1f)
                                        a = max(a, rescue * 0.96f)
                                    } else if (hrVal > 0.58f && abs(xf - fCxPx) < fWPx * 0.92f) {
                                        // Cứu lọn tóc tối hòa vào nền đêm nhưng chỉ khi màu pixel đúng màu tóc
                                        val hcW = hairPixelColorWeight(fgPixels[idx])
                                        if (hcW > 0.25f) {
                                            val rescueH = ((hrVal - 0.52f) / 0.36f).coerceIn(0f, 1f) * hcW
                                            a = max(a, rescueH * 0.92f)
                                        }
                                    }
                                }
                                if (clothVal > 0.35f) {
                                    val clothKeep = (1f - (clothVal - 0.35f) / 0.45f).coerceIn(0f, 1f)
                                    a *= clothKeep
                                    if (a <= 0.01f) continue
                                }
                            } else {
                                // Vùng hàm - cổ - vai: dùng SegFormer nội suy song tuyến để cắt sạch áo cũ + vật nền lạc vào mask tóc
                                var semKeep = sampleBilinear(fpKeep, fpSize, fpSize, fxFp, fyFp)
                                val haHere = if (fpHairRef != null) sampleBilinear(fpHairRef, fpSize, fpSize, fxFp, fyFp) else 0f
                                val isHairHere = (haHere > 0.28f)
                                if (isHairHere) {
                                    val hcW = hairPixelColorWeight(fgPixels[idx])
                                    val cRej = ((0.28f - clothVal) / 0.18f).coerceIn(0f, 1f)
                                    val hSide = ((fWPx * 0.95f - abs(xf - fCxPx)) / max(10f, fWPx * 0.12f)).coerceIn(0f, 1f)
                                    semKeep *= (hcW * cRej * hSide)
                                } else if (semKeep > 0.04f && yf > chinPx - fHPx * 0.01f) {
                                    val fpx = fgPixels[idx]
                                    val pr = Color.red(fpx).toFloat()
                                    val pg = Color.green(fpx).toFloat()
                                    val pb = Color.blue(fpx).toFloat()
                                    val pY = 0.299f * pr + 0.587f * pg + 0.114f * pb
                                    val pCb = 128f - 0.168736f * pr - 0.331264f * pg + 0.5f * pb
                                    val pCr = 128f + 0.5f * pr - 0.418688f * pg - 0.081312f * pb
                                    val chromaDist = abs(pCb - skinCb) * 1.15f + abs(pCr - skinCr) * 1.05f
                                    val lumaDist = abs(pY - skinY)
                                    val okSkin = pCb in 75f..126f && pCr in 131f..176f && chromaDist < 22f && lumaDist < 68f
                                    val cRat = ((yf - (chinPx - fHPx * 0.01f)) / max(8f, fHPx * 0.06f)).coerceIn(0f, 1f)
                                    if (!okSkin) {
                                        val sKeep = ((24f - chromaDist) / 10f).coerceIn(0f, 1f) * ((74f - lumaDist) / 24f).coerceIn(0f, 1f)
                                        semKeep *= (1f - cRat) + cRat * sKeep
                                    }
                                    val dxSide = abs(xf - neckRowCx)
                                    if (dxSide > realNeckHalfW * 0.96f) {
                                        val sideClip = ((realNeckHalfW * 1.12f - dxSide) / max(8f, realNeckHalfW * 0.18f)).coerceIn(0f, 1f)
                                        semKeep *= (1f - cRat) + cRat * sideClip
                                    }
                                    semKeep *= belowCollarFade
                                }
                                a *= semKeep
                                if (a <= 0.01f) continue
                            }
                        } else {
                            // Fallback giải phẫu khi chưa tải model Face Parsing
                            val hx = (xf - fCxPx) / max(1f, headRx)
                            val headEll = ((1.05f - kotlin.math.sqrt((hx * hx + hy * hy).toDouble()).toFloat()) * 8f).coerceIn(0f, 1f)
                            val jx = (xf - fCxPx) / max(1f, jawRx)
                            val jawEll = ((1.04f - kotlin.math.sqrt((jx * jx + jy * jy).toDouble()).toFloat()) * 9f).coerceIn(0f, 1f)
                            var headKeep = max(headEll * upperW, jawEll)

                            val fpx = fgPixels[idx]
                            val pr = Color.red(fpx).toFloat()
                            val pg = Color.green(fpx).toFloat()
                            val pb = Color.blue(fpx).toFloat()
                            val pY = 0.299f * pr + 0.587f * pg + 0.114f * pb
                            val pCb = 128f - 0.168736f * pr - 0.331264f * pg + 0.5f * pb
                            val pCr = 128f + 0.5f * pr - 0.418688f * pg - 0.081312f * pb
                            val chromaDist = abs(pCb - skinCb) * 1.15f + abs(pCr - skinCr) * 1.05f
                            val lumaDist = abs(pY - skinY)
                            val isStrictSkin = pCb in 75f..130f && pCr in 129f..176f && chromaDist < 22f && lumaDist < 66f

                            if (yf > chinPx - fHPx * 0.04f) {
                                val underChinRat = ((yf - (chinPx - fHPx * 0.04f)) / max(1f, fHPx * 0.08f)).coerceIn(0f, 1f)
                                val skinKeep = if (isStrictSkin) ((24f - chromaDist) / 10f).coerceIn(0f, 1f) else 0f
                                headKeep *= (1f - underChinRat) + underChinRat * skinKeep
                            }

                            if (neckYMask > 0.05f && headKeep < 0.99f && isStrictSkin) {
                                val dxReal = abs(xf - neckRowCx)
                                val realNeckCorridor = ((realNeckHalfW - dxReal) / 12f).coerceIn(0f, 1f) * neckYMask * belowCollarFade
                                if (realNeckCorridor > 0.05f) {
                                    val skinWeight = ((24f - chromaDist) / 10f).coerceIn(0f, 1f)
                                    headKeep = max(headKeep, realNeckCorridor * skinWeight)
                                }
                            }
                            a *= headKeep
                            if (a <= 0.01f) continue
                        }
                    }

                    if (a <= 0.01f) continue
                    val fg = fgPixels[idx]
                    if (a >= 0.99f) {
                        bgPixels[idx] = fg
                    } else {
                        var fr = Color.red(fg).toFloat()
                        var fgG = Color.green(fg).toFloat()
                        var fbC = Color.blue(fg).toFloat()
                        // Khử viền sáng/xám của nền cũ ở mép tóc bán trong suốt (mở rộng ±6px, ưu tiên kéo về màu tóc tối bên trong)
                        if (rawMaskAlpha in 0.04f..0.90f && (!clipOldClothes || yf < chinPx)) {
                            var sR = 0f
                            var sG = 0f
                            var sB = 0f
                            var sW = 0f
                            var dyD = -6
                            while (dyD <= 6) {
                                val nyD = y + dyD
                                if (nyD in 0 until h) {
                                    val nMy = (nyD * scaleY).toInt().coerceIn(0, maskH - 1) * maskW
                                    val nRow = nyD * w
                                    var dxD = -6
                                    while (dxD <= 6) {
                                        val nxD = x + dxD
                                        if (nxD in 0 until w) {
                                            val na = mask[nMy + (nxD * scaleX).toInt().coerceIn(0, maskW - 1)]
                                            if (na >= 0.92f) {
                                                val np = fgPixels[nRow + nxD]
                                                sR += Color.red(np)
                                                sG += Color.green(np)
                                                sB += Color.blue(np)
                                                sW += 1f
                                            }
                                        }
                                        dxD += 2
                                    }
                                }
                                dyD += 2
                            }
                            if (sW >= 1f) {
                                val avgR = sR / sW
                                val avgG = sG / sW
                                val avgB = sB / sW
                                val avgLum = 0.299f * avgR + 0.587f * avgG + 0.114f * avgB
                                val curLum = 0.299f * fr + 0.587f * fgG + 0.114f * fbC
                                val baseStr = ((0.90f - rawMaskAlpha) / 0.86f).coerceIn(0f, 0.90f)
                                val deStr = if (avgLum < 105f && curLum > avgLum + 24f) max(baseStr, 0.82f) else baseStr
                                fr = fr * (1f - deStr) + avgR * deStr
                                fgG = fgG * (1f - deStr) + avgG * deStr
                                fbC = fbC * (1f - deStr) + avgB * deStr
                            }
                        }
                        val inv = 1f - a
                        val r = (fr * a + Color.red(bg) * inv).roundToInt().coerceIn(0, 255)
                        val g = (fgG * a + Color.green(bg) * inv).roundToInt().coerceIn(0, 255)
                        val b = (fbC * a + Color.blue(bg) * inv).roundToInt().coerceIn(0, 255)
                        bgPixels[idx] = Color.rgb(r, g, b)
                    }
                }
            }
            out.setPixels(bgPixels, 0, w, 0, 0, w, h)
        }

        // Step 3: Optional Student Uniform Overlay aligned to detected face & neck + hair-over-shoulder pass
        if (uniformMode != UniformMode.NONE) {
            val fNorm = faceRectNorm ?: RectF(0.30f, 0.22f, 0.70f, 0.56f)
            drawStudentUniform(canvas, w.toFloat(), h.toFloat(), fNorm)
            if (mask != null && maskW > 0 && maskH > 0) {
                drawHairOverShoulders(out, enhancedPerson, mask, maskW, maskH, fNorm)
            }
        }

        enhancedPerson.recycle()
        return out
    }

    private fun loadUniformBitmap(assetFile: String): Bitmap? {
        if (assetFile.isEmpty()) return null
        uniformBitmapCache[assetFile]?.let { if (!it.isRecycled) return it }
        return try {
            assets.open("flutter_assets/assets/id_photo_uniforms/$assetFile").use { stream ->
                val bmp = BitmapFactory.decodeStream(stream)
                if (bmp != null) uniformBitmapCache[assetFile] = bmp
                bmp
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun measureMaskShoulders(face: RectF, w: Float, h: Float): Pair<Float, Float> {
        val mask = personMaskAlpha
        val fallbackCx = face.centerX() * w
        val fallbackW = face.width() * w * 2.55f
        if (mask == null || maskW <= 0 || maskH <= 0) return Pair(fallbackCx, fallbackW)
        val probeYNorm = (face.bottom + face.height() * 0.42f).coerceIn(0.55f, 0.92f)
        val my = (probeYNorm * maskH).toInt().coerceIn(0, maskH - 1)
        var leftX = -1
        var rightX = -1
        val rowOff = my * maskW
        for (x in 0 until maskW) {
            if (mask[rowOff + x] > 0.45f) {
                if (leftX < 0) leftX = x
                rightX = x
            }
        }
        if (leftX < 0 || rightX <= leftX) return Pair(fallbackCx, fallbackW)
        val sx = w / maskW.toFloat()
        val mLeft = leftX * sx
        val mRight = rightX * sx
        val measuredW = (mRight - mLeft).coerceIn(face.width() * w * 1.9f, w * 1.15f)
        val measuredCx = ((mLeft + mRight) / 2f).coerceIn(fallbackCx - face.width() * w * 0.25f, fallbackCx + face.width() * w * 0.25f)
        return Pair(measuredCx, measuredW)
    }

    private fun predictIsFemale(): Boolean {
        val raw = studentName.trim().lowercase(java.util.Locale.ROOT)
        if (raw.isNotEmpty()) {
            val parts = raw.split(' ').map { it.trim() }.filter { it.isNotEmpty() }
            if (parts.size >= 2) {
                val middle = parts.subList(1, parts.size - 1)
                if (middle.any { it == "thị" || it == "thi" }) return true
                val maleMiddles = setOf(
                    "văn", "van", "đức", "duc", "quang", "đình", "dinh", "hữu", "huu",
                    "mạnh", "manh", "tuấn", "tuan", "tiến", "tien", "duy", "công", "cong",
                    "trung", "đăng", "dang", "bá", "ba", "viết", "viet", "trọng", "trong",
                    "quốc", "quoc", "thế", "the", "xuân", "xuan", "hoàng", "hoang", "minh"
                )
                if (middle.any { it in maleMiddles }) return false
                val femaleMiddles = setOf(
                    "thu", "thảo", "thao", "phương", "phuong", "hồng", "hong", "kim",
                    "thùy", "thuy", "thuỳ", "diệu", "dieu", "mỹ", "my", "kiều", "kieu",
                    "như", "nhu", "tuyết", "tuyet", "nguyệt", "nguyet", "hoài", "hoai"
                )
                if (middle.any { it in femaleMiddles }) return true
            }
            val given = parts.lastOrNull() ?: ""
            val femaleGiven = setOf(
                "mai", "lan", "linh", "yến", "yen", "trang", "hương", "huong", "huyền", "huyen",
                "thảo", "thao", "như", "nhu", "tuyết", "tuyet", "trúc", "truc", "diệu", "dieu",
                "quỳnh", "quynh", "mỹ", "my", "kiều", "kieu", "thùy", "thuỳ", "nguyệt", "nguyet",
                "oanh", "trinh", "nhi", "ngân", "ngan", "nga", "hạnh", "hanh", "liên", "lien",
                "hoa", "hiền", "hien", "nhung", "vy", "trâm", "tram", "thư", "thu", "phượng",
                "phuong", "hằng", "hang", "ngọc", "ngoc", "dung", "nhàn", "nhan", "ly", "chi",
                "vân", "van", "hà", "ha", "nhã", "nha"
            )
            if (given in femaleGiven) return true
            val maleGiven = setOf(
                "hùng", "hung", "dũng", "dung", "cường", "cuong", "tuấn", "tuan", "hải", "hai",
                "nam", "sơn", "son", "tùng", "tung", "quân", "quan", "đạt", "dat", "huy",
                "long", "phong", "thắng", "thang", "khang", "khôi", "khoi", "kiên", "kien",
                "tài", "tai", "toàn", "toan", "thành", "thanh", "trung", "hiếu", "hieu",
                "nghĩa", "nghia", "bình", "binh", "đức", "duc", "vũ", "vu", "tiến", "tien",
                "duy", "lâm", "lam", "thịnh", "thinh", "hưng", "hung", "nhật", "nhat",
                "hoàng", "hoang", "mạnh", "manh", "phúc", "phuc", "tuấn", "việt", "viet"
            )
            if (given in maleGiven) return false
        }
        // Fallback: phân tích độ phủ tóc dài hai bên cổ từ ML Kit Segmentation Mask
        val mask = personMaskAlpha
        val face = faceRectNorm
        if (mask != null && maskW > 0 && maskH > 0 && face != null) {
            val fCx = face.centerX() * maskW
            val fW = face.width() * maskW
            val y0 = ((face.centerY()) * maskH).roundToInt().coerceIn(0, maskH - 1)
            val y1 = ((face.bottom + face.height() * 0.14f) * maskH).roundToInt().coerceIn(y0 + 1, maskH)
            var sum = 0f
            var cnt = 0
            for (y in y0 until y1) {
                val rOff = y * maskW
                val lx0 = (fCx - fW * 0.88f).roundToInt().coerceIn(0, maskW - 1)
                val lx1 = (fCx - fW * 0.50f).roundToInt().coerceIn(lx0, maskW - 1)
                for (x in lx0..lx1) { sum += mask[rOff + x]; cnt++ }
                val rx0 = (fCx + fW * 0.50f).roundToInt().coerceIn(0, maskW - 1)
                val rx1 = (fCx + fW * 0.88f).roundToInt().coerceIn(rx0, maskW - 1)
                for (x in rx0..rx1) { sum += mask[rOff + x]; cnt++ }
            }
            if (cnt > 0 && (sum / cnt) > 0.44f) return true
        }
        return false
    }

    private fun resolveEffectiveUniform(): UniformMode {
        if (uniformMode != UniformMode.AUTO) return uniformMode
        val presets = if (detectedIsFemale) {
            listOf(
                UniformMode.GIRL_LOTUS_SCARF,
                UniformMode.SHIRT_SCARF_GILE,
                UniformMode.BLUE_SCARF,
                UniformMode.WHITE_SHIRT_GIRL
            )
        } else {
            listOf(
                UniformMode.WHITE_SCARF,
                UniformMode.SHIRT_SCARF_GILE,
                UniformMode.BLUE_SCARF,
                UniformMode.WHITE_SHIRT_BOY
            )
        }
        return presets[autoUniformIndex % presets.size]
    }

    private data class UniformPlacement(
        val neckCenterX: Float,
        val shirtDrawCx: Float,
        val collarTargetY: Float,
        val collarTopY: Float,
        val targetShirtW: Float,
        val targetShirtH: Float,
        val collarHalfOpenPx: Float
    )

    private fun computeUniformPlacement(
        effMode: UniformMode,
        uniformBmp: Bitmap?,
        w: Float,
        h: Float,
        face: RectF
    ): UniformPlacement {
        val faceCx = face.centerX() * w
        val faceW = face.width() * w
        val faceH = face.height() * h
        val chinY = face.bottom * h

        val (_, realShoulderW) = measureMaskShoulders(face, w, h)
        val anatW = faceW * (if (detectedIsFemale) 2.75f else 3.00f) * effMode.widthScale
        var targetShirtW = (anatW * 0.76f + realShoulderW * effMode.widthScale * 0.24f).coerceIn(w * 0.96f, w * 1.30f)

        // Tự động căn độ rộng cổ áo khớp với cổ thật đo từ AI Face Parsing (tránh cổ quá chật hoặc quá rộng khi đổi mẫu áo)
        if (measuredNeckHalfWNorm > 0f && effMode.collarOpenW > 0.10f) {
            val realNeckW = measuredNeckHalfWNorm * 2f * w
            val minShirtWForNeck = (realNeckW * 1.08f) / effMode.collarOpenW
            val maxShirtWForNeck = (realNeckW * 1.52f) / effMode.collarOpenW
            targetShirtW = targetShirtW.coerceIn(
                minShirtWForNeck.coerceAtMost(w * 1.32f),
                max(minShirtWForNeck, maxShirtWForNeck).coerceAtLeast(w * 0.96f)
            )
        }
        targetShirtW *= uniformScale

        val bmpAspect = if (uniformBmp != null && uniformBmp.width > 0) {
            uniformBmp.height.toFloat() / uniformBmp.width.toFloat()
        } else {
            384f / 600f
        }

        val genderDropBonus = if (detectedIsFemale) 0.02f else 0f
        val collarTargetY = chinY + faceH * (effMode.neckDropFactor + genderDropBonus) + uniformYOffset * h
        var targetShirtH = targetShirtW * bmpAspect
        var collarTopY = collarTargetY - targetShirtH * effMode.collarDip

        if (collarTopY + targetShirtH < h + 8f) {
            val neededBelowCollar = (h + 8f) - collarTargetY
            val denom = max(0.35f, 1f - effMode.collarDip)
            targetShirtH = max(targetShirtH, neededBelowCollar / denom)
            targetShirtW = max(targetShirtW, targetShirtH / max(0.2f, bmpAspect))
            collarTopY = collarTargetY - targetShirtH * effMode.collarDip
        }

        // Bám trục cổ thật (kết hợp tâm mặt + tâm cổ đo từ AI) và bù lệch tâm riêng của từng file PNG áo
        val autoNeckCx = if (measuredNeckCxNorm > 0f) {
            (faceCx * 0.45f + measuredNeckCxNorm * w * 0.55f)
        } else {
            faceCx
        }
        val neckCenterX = autoNeckCx + uniformXOffset * w
        val shirtDrawCx = neckCenterX + (0.5f - effMode.collarCenterX) * targetShirtW
        val collarHalfOpenPx = targetShirtW * effMode.collarOpenW * 0.5f

        return UniformPlacement(
            neckCenterX = neckCenterX,
            shirtDrawCx = shirtDrawCx,
            collarTargetY = collarTargetY,
            collarTopY = collarTopY,
            targetShirtW = targetShirtW,
            targetShirtH = targetShirtH,
            collarHalfOpenPx = collarHalfOpenPx
        )
    }

    private fun drawStudentUniform(canvas: Canvas, w: Float, h: Float, face: RectF) {
        val effMode = resolveEffectiveUniform()
        val uniformBmp = loadUniformBitmap(effMode.assetFile) ?: return
        val faceW = face.width() * w
        val faceH = face.height() * h
        val p = computeUniformPlacement(effMode, uniformBmp, w, h, face)

        // Bóng tiếp xúc tông ấm cực nhẹ sát mép cổ áo
        val aoRadius = max(14f, faceW * 0.28f)
        val aoPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                p.neckCenterX, p.collarTargetY + faceH * 0.02f, aoRadius,
                intArrayOf(0x1426160D, 0x0826160D, 0x0026160D),
                floatArrayOf(0f, 0.55f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawOval(
            RectF(
                p.neckCenterX - aoRadius * 1.05f,
                p.collarTargetY - aoRadius * 0.20f,
                p.neckCenterX + aoRadius * 1.05f,
                p.collarTargetY + aoRadius * 0.50f
            ),
            aoPaint
        )

        canvas.save()
        if (abs(uniformRotationDeg) > 0.1f) {
            canvas.rotate(uniformRotationDeg, p.neckCenterX, p.collarTargetY)
        }

        val dstRect = RectF(
            p.shirtDrawCx - p.targetShirtW / 2f,
            p.collarTopY,
            p.shirtDrawCx + p.targetShirtW / 2f,
            p.collarTopY + p.targetShirtH
        )

        val shirtPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val extraBright = ((if (autoEnhanceEnabled) detectedAutoOffset * 0.18f else 0f) + manualBrightness * 0.32f).coerceIn(-10f, 16f)
        val sWarmR = (manualWarmth * 0.25f).coerceIn(-6f, 6f)
        val sWarmB = (-manualWarmth * 0.25f).coerceIn(-6f, 6f)
        if (abs(extraBright) > 1.0f || abs(sWarmR) > 0.8f) {
            shirtPaint.colorFilter = ColorMatrixColorFilter(ColorMatrix(floatArrayOf(
                1f, 0f, 0f, 0f, extraBright + sWarmR,
                0f, 1f, 0f, 0f, extraBright,
                0f, 0f, 1f, 0f, extraBright + sWarmB,
                0f, 0f, 0f, 1f, 0f
            )))
        }
        canvas.drawBitmap(uniformBmp, null, dstRect, shirtPaint)
        canvas.restore()
    }

    /**
     * Giữ lại các lọn tóc dài thả xuống 2 bên vai (đặc biệt với học sinh nữ) phủ mềm lên trên cổ áo đồng phục,
     * tránh hiện tượng tóc bị cắt cụt ngang tai gây cảm giác ghép giả.
     */
    private fun drawHairOverShoulders(
        outBmp: Bitmap,
        personBmp: Bitmap,
        mask: FloatArray,
        mW: Int,
        mH: Int,
        face: RectF
    ) {
        val fpHair = faceParsingHairMask
        val fpCloth = faceParsingClothMask
        val fpSz = faceParsingSize
        if (fpHair != null && fpSz > 0) {
            // Dùng mặt nạ lớp tóc (class 17) × MODNet alpha × kiểm tra màu tóc thật + loại bỏ lớp áo cũ -> không bao giờ lem áo xanh/vật nền lên cổ áo trắng!
            val w = outBmp.width
            val h = outBmp.height
            val fCx = face.centerX() * w
            val fCy = face.centerY() * h
            val fW = face.width() * w
            val fH = face.height() * h
            val chinY = face.bottom * h
            val mScaleX = mW.toFloat() / w.toFloat()
            val mScaleY = mH.toFloat() / h.toFloat()
            val fScaleX = fpSz.toFloat() / w.toFloat()
            val fScaleY = fpSz.toFloat() / h.toFloat()

            // Lấy mẫu màu tóc thật ở nửa đầu trên để lọc vật thể/áo sáng màu lạc vào mask tóc ở vùng vai
            var hairRefLum = 44f
            var hairRefChroma = 18f
            val hy0 = (fCy - fH * 0.90f).roundToInt().coerceIn(0, h - 1)
            val hy1 = (fCy + fH * 0.05f).roundToInt().coerceIn(hy0 + 1, h)
            val hx0 = (fCx - fW * 0.85f).roundToInt().coerceIn(0, w - 1)
            val hx1 = (fCx + fW * 0.85f).roundToInt().coerceIn(hx0 + 1, w)
            val headW = hx1 - hx0
            val headH = hy1 - hy0
            if (headW >= 8 && headH >= 8) {
                val headPx = IntArray(headW * headH)
                personBmp.getPixels(headPx, 0, headW, hx0, hy0, headW, headH)
                var hLumSum = 0.0
                var hChrSum = 0.0
                var hCnt = 0
                var ryH = 0
                while (ryH < headH) {
                    val yAbs = hy0 + ryH
                    val fpy = (yAbs * fScaleY).toInt().coerceIn(0, fpSz - 1) * fpSz
                    val mpy = (yAbs * mScaleY).toInt().coerceIn(0, mH - 1) * mW
                    val rOff = ryH * headW
                    var rxH = 0
                    while (rxH < headW) {
                        val xAbs = hx0 + rxH
                        if (fpHair[fpy + (xAbs * fScaleX).toInt().coerceIn(0, fpSz - 1)] > 0.72f &&
                            mask[mpy + (xAbs * mScaleX).toInt().coerceIn(0, mW - 1)] > 0.80f
                        ) {
                            val px = headPx[rOff + rxH]
                            val r = Color.red(px).toFloat()
                            val g = Color.green(px).toFloat()
                            val b = Color.blue(px).toFloat()
                            hLumSum += 0.299 * r + 0.587 * g + 0.114 * b
                            hChrSum += (max(r, max(g, b)) - min(r, min(g, b)))
                            hCnt++
                        }
                        rxH += 2
                    }
                    ryH += 2
                }
                if (hCnt >= 20) {
                    hairRefLum = (hLumSum / hCnt).toFloat().coerceIn(18f, 180f)
                    hairRefChroma = (hChrSum / hCnt).toFloat().coerceIn(8f, 90f)
                }
            }
            val maxAllowedLum = if (hairRefLum < 105f) hairRefLum + 46f else hairRefLum + 60f
            val maxAllowedChroma = max(hairRefChroma + 22f, 34f)

            val yStart = (chinY - fH * 0.12f).roundToInt().coerceIn(0, h - 1)
            val yEnd = (chinY + fH * 0.52f).roundToInt().coerceIn(yStart + 1, h)
            val rh = yEnd - yStart
            if (rh < 4) return
            val outPx = IntArray(w * rh)
            val srcPx = IntArray(w * rh)
            outBmp.getPixels(outPx, 0, w, 0, yStart, w, rh)
            personBmp.getPixels(srcPx, 0, w, 0, yStart, w, rh)
            val maxSideX = fW * 0.92f
            var touched = false
            for (ry in 0 until rh) {
                val y = yStart + ry
                val fyM = y * mScaleY
                val fyF = y * fScaleY
                val rOff = ry * w
                val botFade = ((yEnd - y) / max(12f, fH * 0.10f)).coerceIn(0f, 1f)
                for (x in 0 until w) {
                    val dxHead = abs(x - fCx)
                    if (dxHead > maxSideX) continue
                    val fxF = x * fScaleX
                    val ha = sampleBilinear(fpHair, fpSz, fpSz, fxF, fyF)
                    if (ha <= 0.28f) continue
                    val haRamp = ((ha - 0.28f) / 0.36f).coerceIn(0f, 1f)
                    val clothVal = if (fpCloth != null) sampleBilinear(fpCloth, fpSz, fpSz, fxF, fyF) else 0f
                    if (clothVal >= 0.26f) continue
                    val clothRej = ((0.26f - clothVal) / 0.16f).coerceIn(0f, 1f)
                    val sp = srcPx[rOff + x]
                    val sr = Color.red(sp).toFloat()
                    val sg = Color.green(sp).toFloat()
                    val sb = Color.blue(sp).toFloat()
                    val sLum = 0.299f * sr + 0.587f * sg + 0.114f * sb
                    val sChr = max(sr, max(sg, sb)) - min(sr, min(sg, sb))
                    val colorOk = (((maxAllowedLum + 20f - sLum) / 20f).coerceIn(0f, 1f)) *
                        (((maxAllowedChroma + 14f - sChr) / 14f).coerceIn(0f, 1f))
                    if (colorOk <= 0.05f) continue
                    val ma = sampleBilinear(mask, mW, mH, x * mScaleX, fyM)
                    val sideFade = ((maxSideX - dxHead) / max(10f, fW * 0.10f)).coerceIn(0f, 1f)
                    val alpha = (haRamp * ma * clothRej * colorOk * sideFade * botFade).coerceIn(0f, 0.96f)
                    if (alpha <= 0.05f) continue
                    val op = outPx[rOff + x]
                    val inv = 1f - alpha
                    val nr = (sr * alpha + Color.red(op) * inv).roundToInt().coerceIn(0, 255)
                    val ng = (sg * alpha + Color.green(op) * inv).roundToInt().coerceIn(0, 255)
                    val nb = (sb * alpha + Color.blue(op) * inv).roundToInt().coerceIn(0, 255)
                    outPx[rOff + x] = Color.rgb(nr, ng, nb)
                    touched = true
                }
            }
            if (touched) {
                outBmp.setPixels(outPx, 0, w, 0, yStart, w, rh)
            }
            return
        }
        // Fallback khi chưa có Face Parsing: chỉ chạy cho học sinh nữ có tóc dài thả vai
        if (!detectedIsFemale) return
        val w = outBmp.width
        val h = outBmp.height
        val fCx = face.centerX() * w
        val fCy = face.centerY() * h
        val fW = face.width() * w
        val fH = face.height() * h
        val chinY = face.bottom * h

        val traceTopY = fCy.roundToInt().coerceIn(0, h - 1)
        val drawStartY = (chinY - fH * 0.16f).roundToInt().coerceIn(traceTopY, h - 1)
        val yEnd = (chinY + fH * 0.48f).roundToInt().coerceIn(drawStartY + 1, h)
        val xStart = (fCx - fW * 0.96f).roundToInt().coerceIn(0, w - 1)
        val xEnd = (fCx + fW * 0.96f).roundToInt().coerceIn(xStart + 1, w)
        val rw = xEnd - xStart
        val traceH = yEnd - traceTopY
        val drawOffY = drawStartY - traceTopY
        val drawH = yEnd - drawStartY
        if (rw < 8 || drawH < 8) return

        val outPx = IntArray(rw * drawH)
        val srcPx = IntArray(rw * traceH)
        outBmp.getPixels(outPx, 0, rw, xStart, drawStartY, rw, drawH)
        personBmp.getPixels(srcPx, 0, rw, xStart, traceTopY, rw, traceH)

        val scaleX = mW.toFloat() / w.toFloat()
        val scaleY = mH.toFloat() / h.toFloat()
        val innerHalf = fW * 0.36f
        val outerHalf = fW * 0.92f
        val maxHairLum = 86f
        var touched = false

        // Dò từng cột dọc từ ngang tai (traceTopY) xuống vai: chỉ giữ tóc LIÊN TỤC nối từ đầu xuống, cắt đứt hoàn toàn áo khoác tối màu tách rời
        for (rx in 0 until rw) {
            val x = xStart + rx
            val dx = abs(x - fCx)
            if (dx < innerHalf || dx > outerHalf) continue
            val mx = (x * scaleX).toInt().coerceIn(0, mW - 1)
            val sideWeight = ((dx - innerHalf) / max(6f, fW * 0.10f)).coerceIn(0f, 1f) *
                ((outerHalf - dx) / max(8f, fW * 0.14f)).coerceIn(0f, 1f)

            var hasHeadHairAbove = false
            var gapCount = 0
            val maxGap = max(4, (fH * 0.04f).roundToInt())

            for (ty in 0 until traceH) {
                val y = traceTopY + ty
                val my = (y * scaleY).toInt().coerceIn(0, mH - 1)
                val ma = mask[my * mW + mx]
                val sp = srcPx[ty * rw + rx]
                val sr = Color.red(sp)
                val sg = Color.green(sp)
                val sb = Color.blue(sp)
                val lum = 0.299f * sr + 0.587f * sg + 0.114f * sb
                val sat = (max(sr, max(sg, sb)) - min(sr, min(sg, sb))).toFloat()
                val isDarkHair = (ma >= 0.40f && lum <= maxHairLum && sat <= 38f)

                if (ty < drawOffY) {
                    if (isDarkHair) {
                        hasHeadHairAbove = true
                        gapCount = 0
                    } else if (hasHeadHairAbove) {
                        gapCount++
                        if (gapCount > maxGap) hasHeadHairAbove = false
                    }
                } else {
                    if (!hasHeadHairAbove) break
                    if (!isDarkHair) {
                        gapCount++
                        if (gapCount > maxGap) break
                        continue
                    }
                    gapCount = 0
                    val yFade = ((yEnd - y).toFloat() / max(12f, fH * 0.14f)).coerceIn(0f, 1f)
                    val lumWeight = ((maxHairLum - lum) / 30f).coerceIn(0f, 1f)
                    val alpha = (ma * lumWeight * sideWeight * yFade).coerceIn(0f, 0.92f)
                    if (alpha <= 0.05f) continue

                    val dry = ty - drawOffY
                    val op = outPx[dry * rw + rx]
                    val inv = 1f - alpha
                    val nr = (sr * alpha + Color.red(op) * inv).roundToInt().coerceIn(0, 255)
                    val ng = (sg * alpha + Color.green(op) * inv).roundToInt().coerceIn(0, 255)
                    val nb = (sb * alpha + Color.blue(op) * inv).roundToInt().coerceIn(0, 255)
                    outPx[dry * rw + rx] = Color.rgb(nr, ng, nb)
                    touched = true
                }
            }
        }
        if (touched) {
            outBmp.setPixels(outPx, 0, rw, xStart, drawStartY, rw, drawH)
        }
    }
    private fun loadStudioPrefs() {
        try {
            val sp = getSharedPreferences("vnedu_id_photo_prefs", Context.MODE_PRIVATE)
            ratioMode = RatioMode.values().firstOrNull { it.name == sp.getString("ratioMode", "") } ?: RatioMode.R3X4
            bgMode = BgMode.values().firstOrNull { it.name == sp.getString("bgMode", "") } ?: BgMode.LIGHT_BLUE
            uniformMode = UniformMode.values().firstOrNull { it.name == sp.getString("uniformMode", "") } ?: UniformMode.NONE
            autoEnhanceEnabled = sp.getBoolean("autoEnhance", true)
            skinSmoothEnabled = sp.getBoolean("skinSmooth", false)
            autoSaveGallery = sp.getBoolean("autoSaveGallery", false)
            gridGuideEnabled = sp.getBoolean("gridGuide", true)
            countdownSec = sp.getInt("countdownSec", 0).coerceIn(0, 3)
            useFrontCamera = sp.getBoolean("useFrontCamera", false)
        } catch (_: Throwable) {}
    }

    private fun saveStudioPrefs() {
        try {
            getSharedPreferences("vnedu_id_photo_prefs", Context.MODE_PRIVATE).edit()
                .putString("ratioMode", ratioMode.name)
                .putString("bgMode", bgMode.name)
                .putString("uniformMode", uniformMode.name)
                .putBoolean("autoEnhance", autoEnhanceEnabled)
                .putBoolean("skinSmooth", skinSmoothEnabled)
                .putBoolean("autoSaveGallery", autoSaveGallery)
                .putBoolean("gridGuide", gridGuideEnabled)
                .putInt("countdownSec", countdownSec)
                .putBoolean("useFrontCamera", useFrontCamera)
                .apply()
        } catch (_: Throwable) {}
    }

    private fun triggerCaptureWithTimer() {
        if (countdownRunning) return
        if (countdownSec <= 0) {
            capturePhoto()
            return
        }
        countdownRunning = true
        var remain = countdownSec
        val tick = object : Runnable {
            override fun run() {
                if (isFinishing || isDestroyed) {
                    countdownRunning = false
                    return
                }
                if (remain <= 0) {
                    countdownRunning = false
                    statusPill.text = "Đang chụp..."
                    capturePhoto()
                } else {
                    statusPill.text = "⏱ Chuẩn bị chụp sau ${remain}s..."
                    remain--
                    statusPill.postDelayed(this, 1000L)
                }
            }
        }
        tick.run()
    }

    private fun applyGentleSkinSmooth(bmp: Bitmap, faceNorm: RectF) {
        val w = bmp.width
        val h = bmp.height
        val x0 = (faceNorm.left * w).roundToInt().coerceIn(2, w - 3)
        val x1 = (faceNorm.right * w).roundToInt().coerceIn(x0 + 1, w - 2)
        val y0 = (faceNorm.top * h).roundToInt().coerceIn(2, h - 3)
        val y1 = (faceNorm.bottom * h).roundToInt().coerceIn(y0 + 1, h - 2)
        val rw = x1 - x0
        val rh = y1 - y0
        if (rw < 8 || rh < 8) return
        val pixels = IntArray(rw * rh)
        bmp.getPixels(pixels, 0, rw, x0, y0, rw, rh)
        val out = pixels.clone()
        // Edge-preserving bilateral-like 5x5 skin blur: chỉ làm mịn vùng da phẳng, giữ nguyên nét mắt/mày/môi
        for (y in 2 until rh - 2) {
            val rowOff = y * rw
            for (x in 2 until rw - 2) {
                val c = pixels[rowOff + x]
                val cr = Color.red(c)
                val cg = Color.green(c)
                val cb = Color.blue(c)
                if (!(cr > 65 && cr > cg - 4 && cr > cb + 8 && (cr - cb) < 110)) continue
                var sr = 0
                var sg = 0
                var sb = 0
                var cnt = 0
                for (dy in -2..2 step 2) {
                    val nrOff = (y + dy) * rw
                    for (dx in -2..2 step 2) {
                        val nc = pixels[nrOff + x + dx]
                        val nr = Color.red(nc)
                        val ng = Color.green(nc)
                        val nb = Color.blue(nc)
                        if (abs(nr - cr) + abs(ng - cg) + abs(nb - cb) < 42) {
                            sr += nr
                            sg += ng
                            sb += nb
                            cnt++
                        }
                    }
                }
                if (cnt >= 3) {
                    val br = (cr * 0.45f + (sr / cnt) * 0.55f).roundToInt().coerceIn(0, 255)
                    val bg = (cg * 0.45f + (sg / cnt) * 0.55f).roundToInt().coerceIn(0, 255)
                    val bb = (cb * 0.45f + (sb / cnt) * 0.55f).roundToInt().coerceIn(0, 255)
                    out[rowOff + x] = Color.rgb(br, bg, bb)
                }
            }
        }
        bmp.setPixels(out, 0, rw, x0, y0, rw, rh)
    }

    private fun setEditorBusy(busy: Boolean, msg: String) {
        editorProgress.visibility = if (busy) View.VISIBLE else View.GONE
        editorStatusText.text = msg
        editorStatusText.visibility = if (busy && msg.isNotEmpty()) View.VISIBLE else View.GONE
    }

    private fun saveCurrentToGallery() {
        val bmp = renderedResultBitmap ?: return
        try {
            val cleanName = studentName.map { if (it.isLetterOrDigit() || it == '_' || it == '-') it else '_' }.joinToString("").trim('_').ifEmpty { "HocSinh" }
            val cleanClass = className.replace(Regex("[^A-Za-z0-9_-]+"), "_").trim('_')
            val subFolder = if (cleanClass.isNotEmpty()) "/VnEdu_AnhThe/$cleanClass" else "/VnEdu_AnhThe"
            val fileName = "${cleanName}_${System.currentTimeMillis() % 10000}.jpg"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + subFolder)
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    contentResolver.openOutputStream(uri)?.use { out ->
                        bmp.compress(Bitmap.CompressFormat.JPEG, 94, out)
                    }
                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    contentResolver.update(uri, values, null, null)
                    savedToGallery = true
                    Toast.makeText(this, "Đã lưu ảnh thẻ vào Pictures/VnEdu_AnhThe", Toast.LENGTH_SHORT).show()
                }
            } else {
                @Suppress("DEPRECATION")
                val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "VnEdu_AnhThe")
                dir.mkdirs()
                val outFile = File(dir, fileName)
                FileOutputStream(outFile).use { out ->
                    bmp.compress(Bitmap.CompressFormat.JPEG, 94, out)
                }
                savedToGallery = true
                Toast.makeText(this, "Đã lưu: ${outFile.name}", Toast.LENGTH_SHORT).show()
            }
        } catch (e: Throwable) {
            Toast.makeText(this, "Không lưu được vào thư viện: ${e.message}", Toast.LENGTH_SHORT).show()
        }
    }

    /**
     * Xuất vỉ ảnh thẻ chuẩn khổ in 10x15 cm (1200x1800 px @ 300 DPI) có đường kẻ cắt mờ:
     * - 3x4: 8 ảnh (2 cột x 4 hàng)
     * - 4x6: 4 ảnh (2 cột x 2 hàng)
     * - 2x3: 9 ảnh (3 cột x 3 hàng)
     */
    private fun savePrintSheetToGallery() {
        val src = renderedResultBitmap ?: return
        try {
            val sheetW = 1200
            val sheetH = 1800
            val sheet = Bitmap.createBitmap(sheetW, sheetH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(sheet)
            canvas.drawColor(Color.WHITE)

            val gridCfg = when (ratioMode) {
                RatioMode.R4X6 -> intArrayOf(2, 2, 472, 709)
                RatioMode.R2X3 -> intArrayOf(3, 3, 276, 413)
                RatioMode.R3X4 -> intArrayOf(2, 4, 354, 472)
            }
            val cols = gridCfg[0]
            val rows = gridCfg[1]
            val tileW = gridCfg[2]
            val tileH = gridCfg[3]
            val gap = 24
            val totalW = cols * tileW + (cols - 1) * gap
            val totalH = rows * tileH + (rows - 1) * gap
            val startX = (sheetW - totalW) / 2f
            val startY = (sheetH - totalH) / 2f

            val imgPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            val cutPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = 0xFFCBD5E1.toInt()
                style = Paint.Style.STROKE
                strokeWidth = 2f
            }
            for (r in 0 until rows) {
                for (c in 0 until cols) {
                    val left = startX + c * (tileW + gap)
                    val top = startY + r * (tileH + gap)
                    val dst = RectF(left, top, left + tileW, top + tileH)
                    canvas.drawBitmap(src, null, dst, imgPaint)
                    canvas.drawRect(dst, cutPaint)
                }
            }

            val cleanName = studentName.map { if (it.isLetterOrDigit() || it == '_' || it == '-') it else '_' }.joinToString("").trim('_').ifEmpty { "HocSinh" }
            val cleanClass = className.replace(Regex("[^A-Za-z0-9_-]+"), "_").trim('_')
            val subFolder = if (cleanClass.isNotEmpty()) "/VnEdu_AnhThe/$cleanClass" else "/VnEdu_AnhThe"
            val fileName = "ViIn_${ratioMode.label.replace("×", "x")}_${cleanName}_${System.currentTimeMillis() % 10000}.jpg"
            val totalPhotos = cols * rows
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + subFolder)
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    contentResolver.openOutputStream(uri)?.use { out ->
                        sheet.compress(Bitmap.CompressFormat.JPEG, 95, out)
                    }
                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    contentResolver.update(uri, values, null, null)
                    Toast.makeText(this, "Đã xuất vỉ in 10×15 ($totalPhotos ảnh ${ratioMode.label}) vào Pictures/VnEdu_AnhThe", Toast.LENGTH_LONG).show()
                }
            } else {
                @Suppress("DEPRECATION")
                val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "VnEdu_AnhThe")
                dir.mkdirs()
                val outFile = File(dir, fileName)
                FileOutputStream(outFile).use { out ->
                    sheet.compress(Bitmap.CompressFormat.JPEG, 95, out)
                }
                Toast.makeText(this, "Đã xuất vỉ in 10×15 ($totalPhotos ảnh): ${outFile.name}", Toast.LENGTH_LONG).show()
            }
            sheet.recycle()
        } catch (e: Throwable) {
            Toast.makeText(this, "Không xuất được vỉ in: ${e.message}", Toast.LENGTH_SHORT).show()
        }
    }

    private fun confirmAndReturn() {
        val bmp = renderedResultBitmap ?: return
        if (autoSaveGallery && !savedToGallery) {
            saveCurrentToGallery()
        }
        try {
            val outFile = File(cacheDir, "id_photo_result.jpg")
            FileOutputStream(outFile).use { out ->
                bmp.compress(Bitmap.CompressFormat.JPEG, 92, out)
            }
            val resIntent = Intent().apply {
                putExtra("filePath", outFile.absolutePath)
                putExtra("width", bmp.width)
                putExtra("height", bmp.height)
                putExtra("savedGallery", savedToGallery)
            }
            setResult(Activity.RESULT_OK, resIntent)
            finish()
        } catch (e: Throwable) {
            Toast.makeText(this, "Lỗi xuất ảnh thẻ: ${e.message}", Toast.LENGTH_SHORT).show()
        }
    }

    private class IdGuideOverlayView(ctx: Context) : View(ctx) {
        private var aspect: Float = 3f / 4f
        private var showGrid: Boolean = true
        private val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x5538BDF8
            style = Paint.Style.STROKE
            strokeWidth = 2f
        }
        fun setShowGrid(show: Boolean) {
            showGrid = show
            invalidate()
        }
        private val dimPaint = Paint().apply { color = 0x88000000.toInt() }
        private val framePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF38BDF8.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 4f
        }
        private val guidePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xBBFFFFFF.toInt()
            style = Paint.Style.STROKE
            strokeWidth = 3f
            pathEffect = DashPathEffect(floatArrayOf(14f, 10f), 0f)
        }

        fun setAspect(a: Float) {
            aspect = a
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f) return

            val boxW = vw * 0.74f
            val boxH = min(vh * 0.62f, boxW / aspect)
            val adjW = boxH * aspect
            val left = (vw - adjW) / 2f
            val top = (vh - boxH) * 0.44f
            val rect = RectF(left, top, left + adjW, top + boxH)

            // Dim outside frame
            canvas.drawRect(0f, 0f, vw, rect.top, dimPaint)
            canvas.drawRect(0f, rect.bottom, vw, vh, dimPaint)
            canvas.drawRect(0f, rect.top, rect.left, rect.bottom, dimPaint)
            canvas.drawRect(rect.right, rect.top, vw, rect.bottom, dimPaint)

            // Outer ID frame
            canvas.drawRoundRect(rect, 18f, 18f, framePaint)

            // Head oval guide
            val ovalW = adjW * 0.46f
            val ovalH = boxH * 0.42f
            val ovalRect = RectF(
                rect.centerX() - ovalW / 2f,
                rect.top + boxH * 0.14f,
                rect.centerX() + ovalW / 2f,
                rect.top + boxH * 0.14f + ovalH
            )
            canvas.drawOval(ovalRect, guidePaint)

            // Shoulder arc guide
            val shPath = Path().apply {
                moveTo(rect.left + adjW * 0.08f, rect.bottom - boxH * 0.04f)
                quadTo(rect.centerX(), rect.top + boxH * 0.62f, rect.right - adjW * 0.08f, rect.bottom - boxH * 0.04f)
            }
            canvas.drawPath(shPath, guidePaint)

            if (showGrid) {
                // Trục dọc căn giữa mặt & đường ngang căn tầm mắt chuẩn ảnh thẻ (38% từ đỉnh khung)
                canvas.drawLine(rect.centerX(), rect.top + 8f, rect.centerX(), rect.bottom - 8f, gridPaint)
                val eyeLineY = rect.top + boxH * 0.38f
                canvas.drawLine(rect.left + 8f, eyeLineY, rect.right - 8f, eyeLineY, gridPaint)
            }
        }
    }
}
