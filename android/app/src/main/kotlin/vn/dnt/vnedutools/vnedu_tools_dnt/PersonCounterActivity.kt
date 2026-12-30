package vn.dnt.vnedutools.vnedu_tools_dnt

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.Manifest
import android.app.Activity
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.view.Surface
import android.content.Context
import android.content.ContentValues
import android.widget.Toast
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PointF
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Size
import android.util.TypedValue
import android.view.GestureDetector
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.AspectRatio
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import java.io.File
import java.io.FileOutputStream
import java.nio.FloatBuffer
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.min

class PersonCounterActivity : ComponentActivity() {

    private data class PersonBox(
        val left: Float,
        val top: Float,
        val right: Float,
        val bottom: Float,
        val score: Float
    )

    private lateinit var previewView: PreviewView
    private lateinit var frozenImageView: ImageView
    private lateinit var overlayView: PersonOverlayView
    private lateinit var classTitleView: TextView
    private lateinit var countPillView: TextView
    private lateinit var hintTextView: TextView
    private lateinit var captureBtn: TextView
    private lateinit var galleryBtn: TextView
    private lateinit var sensitivityBtn: TextView
    private lateinit var undoBtn: TextView
    private lateinit var saveBtn: TextView
    private lateinit var torchBtn: TextView
    private lateinit var switchCamBtn: TextView
    private lateinit var savePhotoBtn: TextView

    private val aiExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val isProcessingFrame = AtomicBoolean(false)
    private val isFrozen = AtomicBoolean(false)
    private val isDestroyedFlag = AtomicBoolean(false)

    private var cameraProvider: ProcessCameraProvider? = null
    private var boundCamera: Camera? = null
    private var previewUseCase: Preview? = null
    private var analysisUseCase: ImageAnalysis? = null
    private var imageCapture: ImageCapture? = null
    private var isManualLandscape: Boolean = false
    private lateinit var topBarContainer: LinearLayout
    private lateinit var bottomBarContainer: LinearLayout
    private var isUiHidden: Boolean = false
    private var useFrontCamera: Boolean = false
    private var torchEnabled: Boolean = false
    private var currentZoomRatio: Float = 1f
    private var selectedCameraIndex: Int = 0
    private lateinit var pcZoomBar: LinearLayout
    private var cameraStarted: Boolean = false

    private var className: String = ""
    private var totalRoster: Int = 0
    private var startMode: String = "camera"

    private var ortEnv: OrtEnvironment? = null
    private var ortSession: OrtSession? = null
    private val mlFaceDetector: FaceDetector by lazy {
        val opts = FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
            .setMinFaceSize(0.03f)
            .build()
        FaceDetection.getClient(opts)
    }
    private var ortInputName: String = "images"
    private val modelReady = AtomicBoolean(false)
    private var modelLoadError: String? = null

    private var sensitivityLevel: Int = 1 // 0=Thấp (0.42), 1=Vừa (0.32), 2=Cao (0.24)
    private fun currentConfThreshold(): Float = when (sensitivityLevel) {
        0 -> 0.42f
        2 -> 0.24f
        else -> 0.32f
    }
    private fun sensitivityLabel(): String = when (sensitivityLevel) {
        0 -> "Nhạy: Thấp"
        2 -> "Nhạy: Cao"
        else -> "Nhạy: Vừa"
    }

    private var frozenBitmap: Bitmap? = null
    private var detectedBoxes: MutableList<PersonBox> = mutableListOf()
    private var removedIndices: MutableSet<Int> = mutableSetOf()
    private var manualPoints: MutableList<PointF> = mutableListOf()
    private val undoStack: MutableList<String> = mutableListOf() // "add" or "rem:<idx>"
    private var currentImgW: Int = 1
    private var currentImgH: Int = 1

    private val permissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            if (startMode == "gallery") {
                galleryLauncher.launch("image/*")
            } else {
                startCamera()
            }
        } else {
            hintTextView.text = "Cần cấp quyền Camera để đếm học sinh (hoặc chọn ảnh sẵn)"
        }
    }

    private val galleryLauncher = registerForActivityResult(
        ActivityResultContracts.GetContent()
    ) { uri: Uri? ->
        if (uri != null) {
            analyzeGalleryUri(uri)
        } else if (!isFrozen.get() && !cameraStarted) {
            startCamera()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        className = (intent.getStringExtra("className") ?: "").trim()
        totalRoster = max(0, intent.getIntExtra("rosterCount", 0))
        startMode = (intent.getStringExtra("startMode") ?: "camera").trim()

        buildUi()
        loadYoloModelAsync()

        if (startMode == "gallery") {
            galleryLauncher.launch("image/*")
        } else if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            startCamera()
        } else {
            permissionLauncher.launch(Manifest.permission.CAMERA)
        }
    }

    private fun dp(v: Float): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, v, resources.displayMetrics
    ).toInt()

    private fun makePillBtn(label: String, bgColor: Int, strokeColor: Int, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(13f), dp(9f), dp(13f), dp(9f))
            background = GradientDrawable().apply {
                setColor(bgColor)
                cornerRadius = dp(20f).toFloat()
            }
            setOnClickListener { onClick() }
        }
    }

    private fun buildUi() {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
        }

        previewView = PreviewView(this).apply {
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            scaleType = PreviewView.ScaleType.FIT_CENTER
        }
        root.addView(previewView)

        frozenImageView = ImageView(this).apply {
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.BLACK)
            visibility = View.GONE
        }
        root.addView(frozenImageView)

        overlayView = PersonOverlayView(this).apply {
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        root.addView(overlayView)

        // Top Bar
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12f), dp(36f), dp(12f), dp(10f))
            setBackgroundColor(Color.argb(140, 15, 23, 42))
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP)
        }
        topBarContainer = topBar

        val topRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val backBtn = makePillBtn("←", Color.argb(200, 30, 41, 59), Color.TRANSPARENT) {
            setResult(Activity.RESULT_CANCELED)
            finish()
        }.apply {
            contentDescription = "Quay lại"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 19f)
            setPadding(0, 0, 0, 0)
        }
        topRow.addView(backBtn, LinearLayout.LayoutParams(dp(40f), dp(40f)))

        classTitleView = TextView(this).apply {
            text = if (className.isNotEmpty()) {
                if (totalRoster > 0) "Đếm HS • Lớp $className (Sỹ số $totalRoster)" else "Đếm HS • Lớp $className"
            } else {
                "Đếm học sinh (AI Phát hiện người)"
            }
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(10f), 0, dp(8f), 0)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        topRow.addView(classTitleView)

        sensitivityBtn = makePillBtn(sensitivityLabel(), Color.argb(180, 14, 116, 144), Color.argb(200, 56, 189, 248)) {
            sensitivityLevel = (sensitivityLevel + 1) % 3
            sensitivityBtn.text = sensitivityLabel()
            val bmp = frozenBitmap
            if (isFrozen.get() && bmp != null) {
                runFrozenDetection(bmp)
            }
        }
        topRow.addView(sensitivityBtn)
        val rotateBtn = makePillBtn("⟳", Color.argb(200, 30, 41, 59), Color.TRANSPARENT) {
            isManualLandscape = !isManualLandscape
            requestedOrientation = if (isManualLandscape) {
                ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            } else {
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            }
        }.apply {
            contentDescription = "Xoay màn hình"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 19f)
            setPadding(0, 0, 0, 0)
        }
        topRow.addView(rotateBtn, LinearLayout.LayoutParams(dp(40f), dp(40f)).apply {
            leftMargin = dp(8f)
        })
        topBar.addView(topRow)

        val statRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(8f), 0, 0)
        }

        countPillView = TextView(this).apply {
            text = "⏳ Đang khởi động AI đếm người..."
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(12f), dp(6f), dp(12f), dp(6f))
            background = GradientDrawable().apply {
                setColor(Color.argb(210, 15, 118, 110))
                cornerRadius = dp(16f).toFloat()
                setStroke(dp(1f), Color.argb(200, 94, 234, 212))
            }
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        statRow.addView(countPillView)

        undoBtn = makePillBtn("↩ Hoàn tác", Color.argb(185, 71, 85, 105), Color.argb(180, 203, 213, 225)) {
            performUndo()
        }.apply {
            visibility = View.GONE
            (layoutParams as? LinearLayout.LayoutParams)?.leftMargin = dp(8f)
        }
        val undoLp = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            leftMargin = dp(8f)
        }
        statRow.addView(undoBtn, undoLp)
        topBar.addView(statRow)

        hintTextView = TextView(this).apply {
            text = "Đếm trực tiếp toàn khung hình • Bấm Chụp đếm để dừng hình & chỉnh tay (±1)"
            setTextColor(Color.parseColor("#CBD5E1"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            setPadding(dp(2f), dp(5f), dp(2f), 0)
        }
        topBar.addView(hintTextView)
        root.addView(topBar)

        // Bottom Bar
        val bottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12f), dp(10f), dp(12f), dp(24f))
            setBackgroundColor(Color.argb(165, 15, 23, 42))
            layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM)
        }
        bottomBarContainer = bottomBar

        pcZoomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(6f), dp(4f), dp(6f), dp(8f))
        }
        bottomBar.addView(pcZoomBar)

        val row1 = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }

        galleryBtn = makePillBtn("🖼️ Chọn ảnh", Color.argb(200, 51, 65, 85), Color.argb(180, 148, 163, 184)) {
            galleryLauncher.launch("image/*")
        }
        captureBtn = makePillBtn("📷 Chụp đếm", Color.argb(235, 2, 132, 199), Color.argb(220, 125, 211, 252)) {
            if (isFrozen.get()) {
                resumeLiveCamera()
            } else {
                captureHighResPhoto()
            }
        }
        saveBtn = makePillBtn("✅ Lưu kết quả", Color.argb(235, 5, 150, 105), Color.argb(220, 110, 231, 183)) {
            finishAndReturnCount()
        }

        val btnLp = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
            marginStart = dp(4f)
            marginEnd = dp(4f)
        }
        row1.addView(galleryBtn, btnLp)
        row1.addView(captureBtn, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1.15f).apply {
            marginStart = dp(4f)
            marginEnd = dp(4f)
        })
        row1.addView(saveBtn, btnLp)
        bottomBar.addView(row1)

        val row2 = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, dp(8f), 0, 0)
        }
        torchBtn = makePillBtn("🔦 Đèn tắt", Color.argb(170, 30, 41, 59), Color.argb(150, 148, 163, 184)) {
            toggleTorch()
        }
        switchCamBtn = makePillBtn("🔄 Đổi camera", Color.argb(170, 30, 41, 59), Color.argb(150, 148, 163, 184)) {
            if (isFrozen.get()) resumeLiveCamera()
            useFrontCamera = !useFrontCamera
            startCamera()
        }
        savePhotoBtn = makePillBtn("💾 Lưu ảnh", Color.argb(215, 14, 116, 144), Color.argb(200, 103, 232, 249)) {
            saveAnnotatedPhoto()
        }
        val row2Lp = LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            marginStart = dp(5f)
            marginEnd = dp(5f)
        }
        row2.addView(torchBtn, row2Lp)
        row2.addView(switchCamBtn, row2Lp)
        row2.addView(savePhotoBtn, row2Lp)
        bottomBar.addView(row2)

        root.addView(bottomBar)
        setContentView(root)
    }

    private fun loadYoloModelAsync() {
        aiExecutor.execute {
            try {
                if (!CoreAiModelManager.isModelReady(this, CoreAiModelManager.MODEL_YOLO_HEAD)) {
                    mainHandler.post {
                        countPillView.text = "⏳ Đang tải mô hình đếm người AI (~36 MB)..."
                    }
                }
                val modelFile = CoreAiModelManager.ensureModel(this, CoreAiModelManager.MODEL_YOLO_HEAD, allowDownload = true)
                    ?: throw IllegalStateException("Không tải được mô hình đếm người AI (cần kết nối mạng lần đầu)")
                val env = OrtEnvironment.getEnvironment()
                val opts = OrtSession.SessionOptions().apply {
                    setIntraOpNumThreads(4)
                    setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                }
                val session = env.createSession(modelFile.absolutePath, opts)
                ortEnv = env
                ortSession = session
                ortInputName = session.inputNames.firstOrNull() ?: "images"
                modelReady.set(true)
                mainHandler.post {
                    updateCountBanner()
                    val bmp = frozenBitmap
                    if (isFrozen.get() && bmp != null) {
                        runFrozenDetection(bmp)
                    }
                }
            } catch (e: Throwable) {
                modelLoadError = e.message ?: "Lỗi nạp mô hình AI"
                mainHandler.post {
                    countPillView.text = "⚠️ Lỗi AI: $modelLoadError"
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun currentDisplayRotation(): Int {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display?.rotation ?: Surface.ROTATION_0
            } else {
                windowManager.defaultDisplay?.rotation ?: Surface.ROTATION_0
            }
        } catch (_: Throwable) {
            Surface.ROTATION_0
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val isLand = newConfig.orientation == Configuration.ORIENTATION_LANDSCAPE
        if (::topBarContainer.isInitialized) {
            topBarContainer.setPadding(dp(10f), dp(if (isLand) 8f else 36f), dp(10f), dp(if (isLand) 6f else 10f))
        }
        if (::bottomBarContainer.isInitialized) {
            bottomBarContainer.setPadding(dp(10f), dp(if (isLand) 6f else 10f), dp(10f), dp(if (isLand) 8f else 24f))
        }
        if (::hintTextView.isInitialized) {
            hintTextView.visibility = if (isLand) View.GONE else View.VISIBLE
        }
        val rot = currentDisplayRotation()
        try { previewUseCase?.targetRotation = rot } catch (_: Throwable) {}
        try { imageCapture?.targetRotation = rot } catch (_: Throwable) {}
        try { analysisUseCase?.targetRotation = rot } catch (_: Throwable) {}
        if (!isFrozen.get() && cameraStarted) {
            mainHandler.postDelayed({
                if (!isDestroyedFlag.get() && !isFrozen.get()) {
                    startCamera()
                }
            }, 140L)
        } else if (::overlayView.isInitialized) {
            overlayView.post { overlayView.invalidate() }
        }
    }

    private fun startCamera() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            if (isDestroyedFlag.get()) return@addListener
            try {
                val provider = future.get()
                cameraProvider = provider
                provider.unbindAll()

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
                val displayRot = currentDisplayRotation()
                val preview = Preview.Builder()
                    .setTargetAspectRatio(AspectRatio.RATIO_4_3)
                    .setTargetRotation(displayRot)
                    .build()
                    .also { it.setSurfaceProvider(previewView.surfaceProvider) }
                previewUseCase = preview

                val capture = ImageCapture.Builder()
                    .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                    .setTargetAspectRatio(AspectRatio.RATIO_4_3)
                    .setTargetRotation(displayRot)
                    .build()
                imageCapture = capture

                val analysis = ImageAnalysis.Builder()
                    .setTargetResolution(Size(1280, 960))
                    .setTargetRotation(displayRot)
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                    .build()
                analysisUseCase = analysis

                analysis.setAnalyzer(aiExecutor) { imageProxy ->
                    processLiveFrame(imageProxy)
                }

                boundCamera = provider.bindToLifecycle(this, selector, preview, capture, analysis)
                currentZoomRatio = 1f
                rebuildPcZoomBar(sideCams.size)
                torchEnabled = false
                torchBtn.text = "🔦 Đèn tắt"
                cameraStarted = true
            } catch (e: Throwable) {
                hintTextView.text = "Không mở được camera: ${e.message}"
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun toggleTorch() {
        val cam = boundCamera ?: return
        if (!cam.cameraInfo.hasFlashUnit()) return
        torchEnabled = !torchEnabled
        cam.cameraControl.enableTorch(torchEnabled)
        torchBtn.text = if (torchEnabled) "🔦 Đèn bật" else "🔦 Đèn tắt"
    }

    private fun rebuildPcZoomBar(sideCamCount: Int) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        pcZoomBar.removeAllViews()

        val presets = mutableListOf<Float>()
        if (minZ <= 0.85f) presets.add(((minZ * 10f).toInt() / 10f).coerceAtLeast(0.5f))
        presets.add(1.0f)
        if (maxZ >= 1.95f) presets.add(2.0f)
        if (maxZ >= 2.95f) presets.add(3.0f)
        if (maxZ >= 4.95f) presets.add(5.0f)

        for (z in presets) {
            val lbl = if (kotlin.math.abs(z - z.toInt()) < 0.05f) "${z.toInt()}×" else String.format("%.1f×", z)
            val active = kotlin.math.abs(currentZoomRatio - z) < 0.18f
            val pill = makePillBtn(
                lbl,
                if (active) Color.argb(240, 251, 191, 36) else Color.argb(170, 30, 41, 59),
                if (active) Color.argb(255, 253, 224, 71) else Color.argb(140, 148, 163, 184)
            ) {
                applyCameraZoom(z)
            }.apply {
                if (active) setTextColor(Color.parseColor("#0B1120"))
                setPadding(dp(10f), dp(4f), dp(10f), dp(4f))
            }
            pcZoomBar.addView(pill, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(3f)
                marginEnd = dp(3f)
            })
        }
        if (sideCamCount > 1) {
            val camBtn = makePillBtn("📷 ${selectedCameraIndex + 1}/$sideCamCount", Color.argb(180, 14, 116, 144), Color.argb(200, 56, 189, 248)) {
                selectedCameraIndex = (selectedCameraIndex + 1) % sideCamCount
                startCamera()
            }.apply { setPadding(dp(10f), dp(4f), dp(10f), dp(4f)) }
            pcZoomBar.addView(camBtn, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(6f)
            })
        }
    }

    private fun applyCameraZoom(targetRatio: Float) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value ?: return
        val clamped = targetRatio.coerceIn(zs.minZoomRatio, min(zs.maxZoomRatio, 8f))
        currentZoomRatio = clamped
        cam.cameraControl.setZoomRatio(clamped)
        val wantedFacing = if (useFrontCamera) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK
        val cnt = try { cameraProvider?.availableCameraInfos?.count { it.lensFacing == wantedFacing } ?: 1 } catch (_: Throwable) { 1 }
        rebuildPcZoomBar(cnt)
    }

    private fun imageProxyToBitmap(imageProxy: ImageProxy): Bitmap? {
        return try {
            val plane = imageProxy.planes[0]
            val buf = plane.buffer
            val pixelStride = plane.pixelStride
            val rowStride = plane.rowStride
            val w = imageProxy.width
            val h = imageProxy.height
            val rowPadding = rowStride - pixelStride * w
            val bmp = Bitmap.createBitmap(w + rowPadding / pixelStride, h, Bitmap.Config.ARGB_8888)
            buf.rewind()
            bmp.copyPixelsFromBuffer(buf)
            val cropped = if (rowPadding > 0) Bitmap.createBitmap(bmp, 0, 0, w, h) else bmp
            if (cropped !== bmp) bmp.recycle()
            val rot = imageProxy.imageInfo.rotationDegrees
            if (rot != 0) {
                val m = Matrix().apply { postRotate(rot.toFloat()) }
                val rotated = Bitmap.createBitmap(cropped, 0, 0, cropped.width, cropped.height, m, true)
                cropped.recycle()
                rotated
            } else {
                cropped
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun processLiveFrame(imageProxy: ImageProxy) {
        if (isFrozen.get() || !modelReady.get() || isDestroyedFlag.get() || !isProcessingFrame.compareAndSet(false, true)) {
            imageProxy.close()
            return
        }
        try {
            val bmp = imageProxyToBitmap(imageProxy)
            imageProxy.close()
            if (bmp != null) {
                val boxes = detectPersonsLive(bmp, currentConfThreshold())
                val bw = bmp.width
                val bh = bmp.height
                bmp.recycle()
                if (!isFrozen.get() && !isDestroyedFlag.get()) {
                    mainHandler.post {
                        if (isFrozen.get()) return@post
                        detectedBoxes = boxes.toMutableList()
                        removedIndices.clear()
                        manualPoints.clear()
                        undoStack.clear()
                        currentImgW = bw
                        currentImgH = bh
                        overlayView.updateState(detectedBoxes, removedIndices, manualPoints, bw, bh, true)
                        updateCountBanner()
                    }
                }
            }
        } catch (_: Throwable) {
            try { imageProxy.close() } catch (_: Throwable) {}
        } finally {
            isProcessingFrame.set(false)
        }
    }

    private fun captureHighResPhoto() {
        val cap = imageCapture ?: return
        hintTextView.text = "⏳ Đang chụp & quét mật độ cao toàn lớp..."
        val tmpFile = File(cacheDir, "person_count_capture.jpg")
        val opts = ImageCapture.OutputFileOptions.Builder(tmpFile).build()
        cap.takePicture(opts, aiExecutor, object : ImageCapture.OnImageSavedCallback {
            override fun onImageSaved(outputFileResults: ImageCapture.OutputFileResults) {
                val bmp = decodeOrientedBitmap(tmpFile.absolutePath, 1920)
                if (bmp != null) {
                    mainHandler.post {
                        enterFrozenMode(bmp)
                        runFrozenDetection(bmp)
                    }
                }
            }
            override fun onError(exception: ImageCaptureException) {
                mainHandler.post {
                    hintTextView.text = "Lỗi chụp ảnh: ${exception.message}"
                }
            }
        })
    }

    private fun analyzeGalleryUri(uri: Uri) {
        hintTextView.text = "⏳ Đang nạp ảnh & đếm người..."
        aiExecutor.execute {
            try {
                val tmpFile = File(cacheDir, "person_count_gallery.jpg")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(tmpFile).use { output -> input.copyTo(output) }
                }
                val bmp = decodeOrientedBitmap(tmpFile.absolutePath, 1920)
                if (bmp != null) {
                    mainHandler.post {
                        enterFrozenMode(bmp)
                        if (modelReady.get()) {
                            runFrozenDetection(bmp)
                        } else {
                            hintTextView.text = "⏳ Đang khởi động mô hình AI đếm người..."
                        }
                    }
                }
            } catch (e: Throwable) {
                mainHandler.post {
                    hintTextView.text = "Không đọc được ảnh: ${e.message}"
                }
            }
        }
    }

    private fun decodeOrientedBitmap(path: String, maxSide: Int): Bitmap? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            var sample = 1
            while (max(bounds.outWidth / sample, bounds.outHeight / sample) > maxSide * 2) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            var bmp = BitmapFactory.decodeFile(path, opts) ?: return null
            val exif = android.media.ExifInterface(path)
            val ori = exif.getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, android.media.ExifInterface.ORIENTATION_NORMAL)
            val rot = when (ori) {
                android.media.ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                android.media.ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                android.media.ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
            if (rot != 0f) {
                val m = Matrix().apply { postRotate(rot) }
                val rotated = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
                bmp.recycle()
                bmp = rotated
            }
            if (max(bmp.width, bmp.height) > maxSide) {
                val sc = maxSide.toFloat() / max(bmp.width, bmp.height).toFloat()
                val scaled = Bitmap.createScaledBitmap(bmp, max(1, (bmp.width * sc).toInt()), max(1, (bmp.height * sc).toInt()), true)
                bmp.recycle()
                bmp = scaled
            }
            bmp
        } catch (_: Throwable) {
            null
        }
    }

    private fun setUiChromeHidden(hidden: Boolean) {
        if (isUiHidden == hidden) return
        isUiHidden = hidden
        val views = listOf(topBarContainer, bottomBarContainer)
        for (v in views) {
            v.animate().cancel()
            if (hidden) {
                v.animate()
                    .alpha(0f)
                    .setDuration(160L)
                    .withEndAction { if (isUiHidden) v.visibility = View.GONE }
                    .start()
            } else {
                v.visibility = View.VISIBLE
                v.animate()
                    .alpha(1f)
                    .setDuration(160L)
                    .start()
            }
        }
    }

    private fun enterFrozenMode(bmp: Bitmap) {
        isFrozen.set(true)
        frozenBitmap?.let { if (!it.isRecycled && it !== bmp) it.recycle() }
        frozenBitmap = bmp
        overlayView.resetPhotoTransform()
        frozenImageView.setImageBitmap(bmp)
        frozenImageView.visibility = View.VISIBLE
        previewView.visibility = View.INVISIBLE
        captureBtn.text = "🔄 Quét lại"
        hintTextView.text = "Chạm ảnh ẩn/hiện nút • 2 ngón/chạm đúp zoom • Giữ lì để xóa (-1) hoặc thêm (+1)"
    }

    private fun resumeLiveCamera() {
        setUiChromeHidden(false)
        isFrozen.set(false)
        overlayView.resetPhotoTransform()
        frozenImageView.visibility = View.GONE
        previewView.visibility = View.VISIBLE
        captureBtn.text = "📷 Chụp đếm"
        removedIndices.clear()
        manualPoints.clear()
        undoStack.clear()
        undoBtn.visibility = View.GONE
        hintTextView.text = "Đếm trực tiếp toàn khung hình • Bấm Chụp đếm để dừng hình & chỉnh tay (±1)"
        if (!cameraStarted && ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            startCamera()
        }
    }

    private fun runFrozenDetection(bmp: Bitmap) {
        if (!modelReady.get()) return
        val conf = currentConfThreshold()
        hintTextView.text = "⏳ Đang quét mật độ cao toàn lớp..."
        aiExecutor.execute {
            val boxes = detectPersonsHighDensity(bmp, conf)
            val bw = bmp.width
            val bh = bmp.height
            mainHandler.post {
                if (!isFrozen.get()) return@post
                detectedBoxes = boxes.toMutableList()
                removedIndices.clear()
                manualPoints.clear()
                undoStack.clear()
                currentImgW = bw
                currentImgH = bh
                overlayView.updateState(detectedBoxes, removedIndices, manualPoints, bw, bh, true)
                updateCountBanner()
                hintTextView.text = "2 ngón/chạm đúp để zoom • Kéo để soi ảnh • Giữ lì để xóa (-1) hoặc thêm (+1)"
            }
        }
    }

    private fun detectPersonsLive(bmp: Bitmap, confThreshold: Float): List<PersonBox> {
        val allHeads = mutableListOf<PersonBox>()
        val allPersons = mutableListOf<PersonBox>()
        val w = bmp.width
        val h = bmp.height
        val personConf = (confThreshold + 0.08f).coerceAtMost(0.55f)
        val (h0, p0) = detectPhdSingle(bmp, confThreshold, personConf)
        allHeads.addAll(h0)
        allPersons.addAll(p0)
        if (w >= 640 && h >= 400) {
            val tileW = (w * 0.55f).toInt().coerceAtMost(w)
            val leftCrop = Bitmap.createBitmap(bmp, 0, 0, tileW, h)
            val (hl, pl) = detectPhdSingle(leftCrop, confThreshold, personConf)
            allHeads.addAll(hl)
            allPersons.addAll(pl)
            leftCrop.recycle()

            val rightStart = (w - tileW).coerceAtLeast(0)
            val rightCrop = Bitmap.createBitmap(bmp, rightStart, 0, tileW, h)
            val (hr, pr) = detectPhdSingle(rightCrop, confThreshold, personConf)
            allHeads.addAll(hr.map { PersonBox(it.left + rightStart, it.top, it.right + rightStart, it.bottom, it.score) })
            allPersons.addAll(pr.map { PersonBox(it.left + rightStart, it.top, it.right + rightStart, it.bottom, it.score) })
            rightCrop.recycle()
        }
        return fuseHeadsAndPersons(allHeads, allPersons, w, h)
    }

    private fun detectPersonsHighDensity(bmp: Bitmap, confThreshold: Float): List<PersonBox> {
        val allHeads = mutableListOf<PersonBox>()
        val allPersons = mutableListOf<PersonBox>()
        val w = bmp.width
        val h = bmp.height
        val personConf = (confThreshold + 0.08f).coerceAtMost(0.55f)
        val (h0, p0) = detectPhdSingle(bmp, confThreshold, personConf)
        allHeads.addAll(h0)
        allPersons.addAll(p0)

        // 3 mảnh cắt ngang chồng lấn + 2 mảnh zoom hàng ghế sau (nửa trên ảnh)
        if (w >= 640 && h >= 360) {
            val tileHeadConf = (confThreshold + 0.03f).coerceAtMost(0.50f)
            val tilePersonConf = (confThreshold + 0.10f).coerceAtMost(0.58f)
            val hTiles = listOf(0.0f to 0.44f, 0.28f to 0.72f, 0.56f to 1.0f)
            for ((sf, ef) in hTiles) {
                val x0 = (w * sf).toInt().coerceIn(0, w - 1)
                val x1 = (w * ef).toInt().coerceIn(x0 + 1, w)
                val crop = Bitmap.createBitmap(bmp, x0, 0, x1 - x0, h)
                val (ht, pt) = detectPhdSingle(crop, tileHeadConf, tilePersonConf)
                allHeads.addAll(ht.map { PersonBox(it.left + x0, it.top, it.right + x0, it.bottom, it.score) })
                allPersons.addAll(pt.map { PersonBox(it.left + x0, it.top, it.right + x0, it.bottom, it.score) })
                crop.recycle()
            }
            val y0 = (h * 0.08f).toInt().coerceIn(0, h - 1)
            val y1 = (h * 0.60f).toInt().coerceIn(y0 + 1, h)
            if (y1 - y0 >= 140) {
                val backTiles = listOf(0.0f to 0.54f, 0.46f to 1.0f)
                for ((sf, ef) in backTiles) {
                    val x0 = (w * sf).toInt().coerceIn(0, w - 1)
                    val x1 = (w * ef).toInt().coerceIn(x0 + 1, w)
                    val crop = Bitmap.createBitmap(bmp, x0, y0, x1 - x0, y1 - y0)
                    val (hb, pb) = detectPhdSingle(crop, tileHeadConf, tilePersonConf)
                    allHeads.addAll(hb.map { PersonBox(it.left + x0, it.top + y0, it.right + x0, it.bottom + y0, it.score) })
                    allPersons.addAll(pb.map { PersonBox(it.left + x0, it.top + y0, it.right + x0, it.bottom + y0, it.score) })
                    crop.recycle()
                }
            }
        }
        // Kết hợp thêm ML Kit Face Detection để bắt chắc các gương mặt rõ ở bàn đầu/mép ảnh (kể cả khi chống cằm)
        allHeads.addAll(detectFacesWithMlKit(bmp))
        return fuseHeadsAndPersons(allHeads, allPersons, w, h)
    }

    private fun detectFacesWithMlKit(bmp: Bitmap): List<PersonBox> {
        return try {
            val img = InputImage.fromBitmap(bmp, 0)
            val faces = Tasks.await(mlFaceDetector.process(img), 3500, TimeUnit.MILLISECONDS)
            val wF = bmp.width.toFloat()
            val hF = bmp.height.toFloat()
            faces.mapNotNull { face ->
                val b = face.boundingBox
                val bw = b.width().toFloat()
                val bh = b.height().toFloat()
                if (bw < 10f || bh < 10f) return@mapNotNull null
                val l = (b.left - bw * 0.12f).coerceIn(0f, wF)
                val t = (b.top - bh * 0.25f).coerceIn(0f, hF)
                val r = (b.right + bw * 0.12f).coerceIn(0f, wF)
                val bt = (b.bottom + bh * 0.08f).coerceIn(0f, hF)
                PersonBox(l, t, r, bt, 0.82f)
            }
        } catch (_: Throwable) {
            emptyList()
        }
    }

    private fun detectPhdSingle(
        bmp: Bitmap,
        headConf: Float,
        personConf: Float
    ): Pair<List<PersonBox>, List<PersonBox>> {
        val env = ortEnv ?: return Pair(emptyList(), emptyList())
        val session = ortSession ?: return Pair(emptyList(), emptyList())
        val inputSize = 640
        val srcW = bmp.width
        val srcH = bmp.height
        val scale = min(inputSize.toFloat() / srcW.toFloat(), inputSize.toFloat() / srcH.toFloat())
        val newW = max(1, (srcW * scale).toInt())
        val newH = max(1, (srcH * scale).toInt())
        val padX = (inputSize - newW) / 2
        val padY = (inputSize - newH) / 2

        val letterbox = Bitmap.createBitmap(inputSize, inputSize, Bitmap.Config.ARGB_8888)
        val c = Canvas(letterbox)
        c.drawColor(Color.rgb(114, 114, 114))
        val scaled = Bitmap.createScaledBitmap(bmp, newW, newH, true)
        c.drawBitmap(scaled, padX.toFloat(), padY.toFloat(), null)
        if (scaled !== bmp) scaled.recycle()

        val pixels = IntArray(inputSize * inputSize)
        letterbox.getPixels(pixels, 0, inputSize, 0, 0, inputSize, inputSize)
        letterbox.recycle()

        val area = inputSize * inputSize
        val floatBuf = FloatBuffer.allocate(3 * area)
        val arr = floatBuf.array()
        for (i in 0 until area) {
            val px = pixels[i]
            arr[i] = ((px shr 16) and 0xFF) / 255.0f
            arr[area + i] = ((px shr 8) and 0xFF) / 255.0f
            arr[area * 2 + i] = (px and 0xFF) / 255.0f
        }
        floatBuf.rewind()

        val shape = longArrayOf(1L, 3L, inputSize.toLong(), inputSize.toLong())
        val heads = mutableListOf<PersonBox>()
        val persons = mutableListOf<PersonBox>()
        OnnxTensor.createTensor(env, floatBuf, shape).use { tensor ->
            session.run(mapOf(ortInputName to tensor)).use { results ->
                if (results.size() >= 3) {
                    // yolov11_phd_s.onnx: boxes[1,8400,4], scores[1,8400,1], classes[1,8400,1] (0=person, 1=head)
                    @Suppress("UNCHECKED_CAST")
                    val boxes3d = results[0].value as? Array<Array<FloatArray>> ?: return Pair(emptyList(), emptyList())
                    @Suppress("UNCHECKED_CAST")
                    val scores3d = results[1].value as? Array<Array<FloatArray>> ?: return Pair(emptyList(), emptyList())
                    @Suppress("UNCHECKED_CAST")
                    val classes3d = results[2].value as? Array<Array<FloatArray>> ?: return Pair(emptyList(), emptyList())
                    val bArr = boxes3d[0]
                    val sArr = scores3d[0]
                    val cArr = classes3d[0]
                    val count = min(bArr.size, min(sArr.size, cArr.size))
                    for (i in 0 until count) {
                        val score = sArr[i][0]
                        val clsId = cArr[i][0].toInt()
                        val thr = if (clsId == 1) headConf else personConf
                        if (score < thr) continue
                        val box = bArr[i]
                        if (box.size < 4) continue
                        val cx = box[0]
                        val cy = box[1]
                        val bw = box[2]
                        val bh = box[3]
                        val cl = (((cx - bw / 2f) - padX) / scale).coerceIn(0f, srcW.toFloat())
                        val ct = (((cy - bh / 2f) - padY) / scale).coerceIn(0f, srcH.toFloat())
                        val cr = (((cx + bw / 2f) - padX) / scale).coerceIn(0f, srcW.toFloat())
                        val cb = (((cy + bh / 2f) - padY) / scale).coerceIn(0f, srcH.toFloat())
                        if (cr - cl < 8f || cb - ct < 8f) continue
                        if (clsId == 1) {
                            heads.add(PersonBox(cl, ct, cr, cb, score))
                        } else if (clsId == 0) {
                            persons.add(PersonBox(cl, ct, cr, cb, score))
                        }
                    }
                }
            }
        }
        return Pair(applyHeadOrPersonNms(heads), applyHeadOrPersonNms(persons))
    }

    private fun applyHeadOrPersonNms(boxes: List<PersonBox>): List<PersonBox> {
        if (boxes.size <= 1) return boxes
        val sorted = boxes.sortedByDescending { it.score }
        val kept = mutableListOf<PersonBox>()
        for (cand in sorted) {
            val cw = cand.right - cand.left
            val ch = cand.bottom - cand.top
            val ccx = (cand.left + cand.right) * 0.5f
            val ccy = (cand.top + cand.bottom) * 0.5f
            var suppressed = false
            for (k in kept) {
                val kw = k.right - k.left
                val kcx = (k.left + k.right) * 0.5f
                val kcy = (k.top + k.bottom) * 0.5f
                val iv = iou(cand, k)
                val im = ioMin(cand, k)
                val dist = kotlin.math.sqrt((ccx - kcx) * (ccx - kcx) + (ccy - kcy) * (ccy - kcy))
                if (iv > 0.30f || im > 0.55f || dist < min(cw, kw) * 0.70f) {
                    suppressed = true
                    break
                }
            }
            if (!suppressed) kept.add(cand)
        }
        return kept
    }

    private fun fuseHeadsAndPersons(
        rawHeads: List<PersonBox>,
        rawPersons: List<PersonBox>,
        srcW: Int,
        srcH: Int
    ): List<PersonBox> {
        val minHead = max(8f, min(srcW, srcH) * 0.010f)
        val filteredHeads = rawHeads.filter { b ->
            (b.right - b.left) >= minHead && (b.bottom - b.top) >= minHead
        }
        val heads = applyHeadOrPersonNms(filteredHeads)

        val minPw = max(14f, srcW * 0.020f)
        val minPh = max(18f, srcH * 0.030f)
        val filteredPersons = rawPersons.filter { b ->
            val bw = b.right - b.left
            val bh = b.bottom - b.top
            val aspect = bw / max(1f, bh)
            bw >= minPw && bh >= minPh && aspect <= 2.2f && !(bw > srcW * 0.55f && bh > srcH * 0.78f)
        }
        val persons = applyHeadOrPersonNms(filteredPersons)

        val result = heads.toMutableList()
        for (p in persons) {
            if (p.score < 0.50f) continue
            val pw = p.right - p.left
            val ph = p.bottom - p.top
            var hasHead = false
            for (h in heads) {
                val hcx = (h.left + h.right) * 0.5f
                val hcy = (h.top + h.bottom) * 0.5f
                if ((hcx in (p.left - pw * 0.25f)..(p.right + pw * 0.25f) &&
                    hcy in (p.top - ph * 0.22f)..(p.top + ph * 0.75f)) ||
                    ioMin(h, p) > 0.18f
                ) {
                    hasHead = true
                    break
                }
            }
            if (!hasHead) {
                var overlapsExisting = false
                for (k in result) {
                    if (iou(p, k) > 0.25f || ioMin(p, k) > 0.40f) {
                        overlapsExisting = true
                        break
                    }
                }
                if (!overlapsExisting) {
                    result.add(p)
                }
            }
        }
        return result.sortedBy { (it.left + it.right) * 0.5f }
    }

    private fun saveAnnotatedPhoto() {
        val vw = overlayView.width
        val vh = overlayView.height
        val liveBmp = if (!isFrozen.get()) previewView.bitmap else null
        if (vw <= 0 || vh <= 0 || (isFrozen.get() && (frozenBitmap == null || frozenBitmap!!.isRecycled)) || (!isFrozen.get() && (liveBmp == null || liveBmp.isRecycled))) {
            Toast.makeText(this, "Chưa có ảnh để lưu. Hãy chụp hoặc chọn ảnh trước.", Toast.LENGTH_SHORT).show()
            return
        }
        val cls = className.trim()

        savePhotoBtn.isEnabled = false
        savePhotoBtn.text = "⏳ Đang lưu..."

        // Chụp đúng màn hình hiện tại (ảnh + lớp chấm đếm, không dính thanh nút trên/dưới),
        // tự động theo chiều ngang/dọc và mức zoom đang hiển thị.
        val copyBmp = try {
            val snapshot = Bitmap.createBitmap(vw, vh, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(snapshot)
            canvas.drawColor(Color.BLACK)
            if (isFrozen.get()) {
                canvas.save()
                canvas.translate(frozenImageView.translationX, frozenImageView.translationY)
                canvas.scale(
                    frozenImageView.scaleX,
                    frozenImageView.scaleY,
                    frozenImageView.pivotX,
                    frozenImageView.pivotY
                )
                frozenImageView.draw(canvas)
                canvas.restore()
            } else if (liveBmp != null) {
                val sc = min(vw.toFloat() / max(1, liveBmp.width), vh.toFloat() / max(1, liveBmp.height))
                val dw = liveBmp.width * sc
                val dh = liveBmp.height * sc
                val dl = (vw - dw) * 0.5f
                val dt = (vh - dh) * 0.5f
                canvas.drawBitmap(liveBmp, null, RectF(dl, dt, dl + dw, dt + dh), Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG))
            }
            overlayView.draw(canvas)
            snapshot
        } catch (_: Throwable) {
            null
        }
        if (copyBmp == null) {
            savePhotoBtn.isEnabled = true
            savePhotoBtn.text = "💾 Lưu ảnh"
            Toast.makeText(this, "Không tạo được ảnh để lưu.", Toast.LENGTH_SHORT).show()
            return
        }

        aiExecutor.execute {
            try {
                val tsFile = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.getDefault()).format(Date())
                val safeCls = cls.replace(Regex("[^a-zA-Z0-9_-]"), "")
                val fileName = if (safeCls.isNotEmpty()) "DiemDanh_${safeCls}_$tsFile.jpg" else "DiemDanh_$tsFile.jpg"

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                        put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/VnEdu_DiemDanh")
                        put(MediaStore.Images.Media.IS_PENDING, 1)
                    }
                    val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                        ?: throw IllegalStateException("Không tạo được tệp ảnh trong Thư viện.")
                    contentResolver.openOutputStream(uri)?.use { out ->
                        copyBmp.compress(Bitmap.CompressFormat.JPEG, 95, out)
                    } ?: throw IllegalStateException("Không ghi được dữ liệu ảnh.")
                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    contentResolver.update(uri, values, null, null)
                } else {
                    @Suppress("DEPRECATION")
                    val picDir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "VnEdu_DiemDanh")
                    if (!picDir.exists()) picDir.mkdirs()
                    val outFile = File(picDir, fileName)
                    FileOutputStream(outFile).use { out ->
                        copyBmp.compress(Bitmap.CompressFormat.JPEG, 95, out)
                    }
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DATA, outFile.absolutePath)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                    }
                    try { contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) } catch (_: Throwable) {}
                }
                copyBmp.recycle()

                mainHandler.post {
                    if (!isDestroyedFlag.get()) {
                        savePhotoBtn.isEnabled = true
                        savePhotoBtn.text = "💾 Lưu ảnh"
                        Toast.makeText(this, "✅ Đã lưu ảnh vào Thư viện (Pictures/VnEdu_DiemDanh)", Toast.LENGTH_LONG).show()
                    }
                }
            } catch (e: Throwable) {
                try { copyBmp.recycle() } catch (_: Throwable) {}
                mainHandler.post {
                    if (!isDestroyedFlag.get()) {
                        savePhotoBtn.isEnabled = true
                        savePhotoBtn.text = "💾 Lưu ảnh"
                        Toast.makeText(this, "❌ Lưu ảnh thất bại: ${e.message ?: "Lỗi không xác định"}", Toast.LENGTH_LONG).show()
                    }
                }
            }
        }
    }

    private fun iou(a: PersonBox, b: PersonBox): Float {
        val ix1 = max(a.left, b.left)
        val iy1 = max(a.top, b.top)
        val ix2 = min(a.right, b.right)
        val iy2 = min(a.bottom, b.bottom)
        val iw = max(0f, ix2 - ix1)
        val ih = max(0f, iy2 - iy1)
        val inter = iw * ih
        if (inter <= 0f) return 0f
        val areaA = max(1f, (a.right - a.left) * (a.bottom - a.top))
        val areaB = max(1f, (b.right - b.left) * (b.bottom - b.top))
        return inter / (areaA + areaB - inter)
    }

    private fun ioMin(a: PersonBox, b: PersonBox): Float {
        val ix1 = max(a.left, b.left)
        val iy1 = max(a.top, b.top)
        val ix2 = min(a.right, b.right)
        val iy2 = min(a.bottom, b.bottom)
        val iw = max(0f, ix2 - ix1)
        val ih = max(0f, iy2 - iy1)
        val inter = iw * ih
        if (inter <= 0f) return 0f
        val areaA = max(1f, (a.right - a.left) * (a.bottom - a.top))
        val areaB = max(1f, (b.right - b.left) * (b.bottom - b.top))
        return inter / min(areaA, areaB)
    }

    private fun currentFinalCount(): Int {
        val aiKept = max(0, detectedBoxes.size - removedIndices.size)
        return aiKept + manualPoints.size
    }

    private fun updateCountBanner() {
        val finalCount = currentFinalCount()
        val bg = countPillView.background as? GradientDrawable
        if (totalRoster > 0) {
            val absent = totalRoster - finalCount
            val statusTxt = when {
                absent > 0 -> "Vắng: $absent"
                absent == 0 -> "Đủ sỹ số!"
                else -> "Dư: +${-absent}"
            }
            countPillView.text = "👥 Có mặt: $finalCount / $totalRoster • $statusTxt"
            val fill = when {
                absent > 0 -> Color.argb(220, 180, 83, 9)
                absent == 0 -> Color.argb(220, 4, 120, 87)
                else -> Color.argb(220, 3, 105, 161)
            }
            bg?.setColor(fill)
        } else {
            countPillView.text = "👥 Phát hiện: $finalCount người"
            bg?.setColor(Color.argb(220, 15, 118, 110))
        }
        undoBtn.visibility = if (undoStack.isNotEmpty() && isFrozen.get()) View.VISIBLE else View.GONE
    }

    private fun performUndo() {
        if (undoStack.isEmpty()) return
        val last = undoStack.removeAt(undoStack.size - 1)
        if (last == "add" && manualPoints.isNotEmpty()) {
            manualPoints.removeAt(manualPoints.size - 1)
        } else if (last.startsWith("rem:")) {
            val idx = last.removePrefix("rem:").toIntOrNull()
            if (idx != null) removedIndices.remove(idx)
        }
        overlayView.updateState(detectedBoxes, removedIndices, manualPoints, currentImgW, currentImgH, true)
        updateCountBanner()
    }

    private fun finishAndReturnCount() {
        val finalCount = currentFinalCount()
        val absentCount = if (totalRoster > 0) max(0, totalRoster - finalCount) else 0
        val data = Intent().apply {
            putExtra("className", className)
            putExtra("totalRoster", totalRoster)
            putExtra("detectedCount", detectedBoxes.size)
            putExtra("manualAdded", manualPoints.size)
            putExtra("manualRemoved", removedIndices.size)
            putExtra("finalCount", finalCount)
            putExtra("absentCount", absentCount)
            putExtra("timestampMs", System.currentTimeMillis())
        }
        setResult(Activity.RESULT_OK, data)
        finish()
    }

    override fun onDestroy() {
        isDestroyedFlag.set(true)
        super.onDestroy()
        try { cameraProvider?.unbindAll() } catch (_: Throwable) {}
        try { mlFaceDetector.close() } catch (_: Throwable) {}
        try { ortSession?.close() } catch (_: Throwable) {}
        try { frozenBitmap?.recycle() } catch (_: Throwable) {}
        aiExecutor.shutdownNow()
    }

    private inner class PersonOverlayView(context: Context) : View(context) {
        private var boxes: List<PersonBox> = emptyList()
        private var removed: Set<Int> = emptySet()
        private var manuals: List<PointF> = emptyList()
        private var srcW: Int = 1
        private var srcH: Int = 1
        private var isFitCenter: Boolean = true
        private val renderedBoxDots = mutableListOf<Triple<Int, Float, Float>>()

        private val boxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(175, 16, 185, 129)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.85f).toFloat()
        }
        private val leaderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(190, 167, 243, 208)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.9f).toFloat()
        }
        private val dotFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(225, 5, 150, 105)
            style = Paint.Style.FILL
        }
        private val manualFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(235, 2, 132, 199)
            style = Paint.Style.FILL
        }
        private val dotBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeWidth = dp(0.85f).toFloat()
        }
        private val numPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 8.5f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            textAlign = Paint.Align.CENTER
        }

        private var photoZoom = 1f
        private var photoPanX = 0f
        private var photoPanY = 0f

        fun resetPhotoTransform() {
            photoZoom = 1f
            photoPanX = 0f
            photoPanY = 0f
            applyFrozenImageTransform()
            invalidate()
        }

        private fun clampPhotoPan() {
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f || photoZoom <= 1.01f) {
                photoZoom = 1f
                photoPanX = 0f
                photoPanY = 0f
                return
            }
            val baseScale = min(vw / srcW.toFloat(), vh / srcH.toFloat())
            val scaledW = srcW * baseScale * photoZoom
            val scaledH = srcH * baseScale * photoZoom
            val maxPanX = max(0f, (scaledW - vw) / 2f + dp(40f))
            val maxPanY = max(0f, (scaledH - vh) / 2f + dp(72f))
            photoPanX = photoPanX.coerceIn(-maxPanX, maxPanX)
            photoPanY = photoPanY.coerceIn(-maxPanY, maxPanY)
        }

        private fun applyFrozenImageTransform() {
            val vw = frozenImageView.width.toFloat().let { if (it > 0f) it else width.toFloat() }
            val vh = frozenImageView.height.toFloat().let { if (it > 0f) it else height.toFloat() }
            if (vw > 0f && vh > 0f) {
                frozenImageView.pivotX = vw / 2f
                frozenImageView.pivotY = vh / 2f
            }
            frozenImageView.scaleX = photoZoom
            frozenImageView.scaleY = photoZoom
            frozenImageView.translationX = photoPanX
            frozenImageView.translationY = photoPanY
        }

        private fun zoomPhotoAround(targetZoom: Float, focusX: Float, focusY: Float) {
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f) return
            val oldZ = photoZoom
            val newZ = targetZoom.coerceIn(1f, 6f)
            if (newZ <= 1.01f) {
                photoZoom = 1f
                photoPanX = 0f
                photoPanY = 0f
            } else {
                val ratio = newZ / oldZ
                photoPanX = (focusX - vw / 2f) * (1f - ratio) + photoPanX * ratio
                photoPanY = (focusY - vh / 2f) * (1f - ratio) + photoPanY * ratio
                photoZoom = newZ
                clampPhotoPan()
            }
            applyFrozenImageTransform()
            invalidate()
        }

        private val scaleDetector = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScale(detector: ScaleGestureDetector): Boolean {
                if (!isFrozen.get()) {
                    applyCameraZoom(currentZoomRatio * detector.scaleFactor)
                } else {
                    zoomPhotoAround(photoZoom * detector.scaleFactor, detector.focusX, detector.focusY)
                }
                return true
            }
        })

        private fun performLongPressToggle(tx: Float, ty: Float) {
            if (!isFrozen.get() || scaleDetector.isInProgress) return
            val (scale, dx, dy) = computeTransform()
            val hitR = dp(22f).toFloat()
            // 1. Giữ lì vào điểm thêm tay -> xóa (-1)
            for (mi in manualPoints.indices.reversed()) {
                val mx = manualPoints[mi].x * scale + dx
                val my = manualPoints[mi].y * scale + dy
                if ((tx - mx) * (tx - mx) + (ty - my) * (ty - my) <= hitR * hitR) {
                    performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                    manualPoints.removeAt(mi)
                    updateState(detectedBoxes, removedIndices, manualPoints, srcW, srcH, true)
                    updateCountBanner()
                    return
                }
            }
            // 2. Giữ lì vào số đánh dấu AI -> xóa (-1)
            for ((idx, cx, cy) in renderedBoxDots) {
                if (removedIndices.contains(idx)) continue
                if ((tx - cx) * (tx - cx) + (ty - cy) * (ty - cy) <= hitR * hitR) {
                    performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                    removedIndices.add(idx)
                    undoStack.add("rem:$idx")
                    updateState(detectedBoxes, removedIndices, manualPoints, srcW, srcH, true)
                    updateCountBanner()
                    return
                }
            }
            // 2b. Giữ lì vào trong khung AI -> xóa (-1)
            var bestIdx = -1
            var bestArea = Float.MAX_VALUE
            for (i in detectedBoxes.indices) {
                if (removedIndices.contains(i)) continue
                val b = detectedBoxes[i]
                val rect = RectF(b.left * scale + dx, b.top * scale + dy, b.right * scale + dx, b.bottom * scale + dy)
                if (rect.contains(tx, ty)) {
                    val area = rect.width() * rect.height()
                    if (area < bestArea) {
                        bestArea = area
                        bestIdx = i
                    }
                }
            }
            if (bestIdx >= 0) {
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                removedIndices.add(bestIdx)
                undoStack.add("rem:$bestIdx")
                updateState(detectedBoxes, removedIndices, manualPoints, srcW, srcH, true)
                updateCountBanner()
                return
            }
            // 3. Giữ lì vào vị trí học sinh chưa được đánh dấu -> thêm (+1)
            val edgeGuard = dp(10f).toFloat()
            val imgX = (tx - dx) / scale
            val imgY = (ty - dy) / scale
            if (ty > edgeGuard && ty < (height - edgeGuard) &&
                imgX >= 0f && imgX <= srcW.toFloat() && imgY >= 0f && imgY <= srcH.toFloat()) {
                performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                manualPoints.add(PointF(imgX, imgY))
                undoStack.add("add")
                updateState(detectedBoxes, removedIndices, manualPoints, srcW, srcH, true)
                updateCountBanner()
            }
        }

        private val gestureDetector = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(e: MotionEvent): Boolean = true

            override fun onDoubleTap(e: MotionEvent): Boolean {
                if (!isFrozen.get()) return false
                if (photoZoom > 1.25f) {
                    resetPhotoTransform()
                } else {
                    zoomPhotoAround(2.8f, e.x, e.y)
                }
                return true
            }

            override fun onLongPress(e: MotionEvent) {
                if (!isFrozen.get() || hadMultiTouch || scaleDetector.isInProgress) return
                if (e.eventTime - lastPinchEndMs < 400L) return
                performLongPressToggle(e.x, e.y)
            }

            override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
                if (hadMultiTouch || scaleDetector.isInProgress || (e.eventTime - lastPinchEndMs < 350L)) return false
                if (!isFrozen.get()) {
                    val cam = boundCamera
                    if (cam != null) {
                        val pt = previewView.meteringPointFactory.createPoint(e.x, e.y)
                        val action = FocusMeteringAction.Builder(pt).setAutoCancelDuration(3, TimeUnit.SECONDS).build()
                        cam.cameraControl.startFocusAndMetering(action)
                    }
                    return true
                }
                setUiChromeHidden(!isUiHidden)
                return true
            }
        })

        fun updateState(
            newBoxes: List<PersonBox>,
            newRemoved: Set<Int>,
            newManuals: List<PointF>,
            imgW: Int,
            imgH: Int,
            fitCenter: Boolean
        ) {
            boxes = newBoxes
            removed = newRemoved.toSet()
            manuals = newManuals.toList()
            srcW = max(1, imgW)
            srcH = max(1, imgH)
            isFitCenter = fitCenter
            invalidate()
        }

        private fun computeTransform(): Triple<Float, Float, Float> {
            val vw = width.toFloat()
            val vh = height.toFloat()
            val baseScale = if (isFitCenter) {
                min(vw / srcW.toFloat(), vh / srcH.toFloat())
            } else {
                max(vw / srcW.toFloat(), vh / srcH.toFloat())
            }
            val baseDx = (vw - srcW * baseScale) / 2f
            val baseDy = (vh - srcH * baseScale) / 2f
            if (isFrozen.get() && (photoZoom != 1f || photoPanX != 0f || photoPanY != 0f)) {
                val effScale = baseScale * photoZoom
                val effDx = vw / 2f + (baseDx - vw / 2f) * photoZoom + photoPanX
                val effDy = vh / 2f + (baseDy - vh / 2f) * photoZoom + photoPanY
                return Triple(effScale, effDx, effDy)
            }
            return Triple(baseScale, baseDx, baseDy)
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            if (width <= 0 || height <= 0) return
            val (scale, dx, dy) = computeTransform()
            val dotR = dp(6.8f).toFloat()
            val minSep = dotR * 2.2f
            val cornerR = dp(4f).toFloat()
            val minY = dp(64f).toFloat()
            val maxY = height - dp(76f).toFloat()
            val placed = mutableListOf<PointF>()
            renderedBoxDots.clear()
            var displayNum = 0

            for (i in boxes.indices) {
                if (removed.contains(i)) continue
                displayNum++
                val b = boxes[i]
                val rect = RectF(b.left * scale + dx, b.top * scale + dy, b.right * scale + dx, b.bottom * scale + dy)
                canvas.drawRoundRect(rect, cornerR, cornerR, boxPaint)

                val anchorX = rect.centerX()
                val anchorY = rect.top.coerceIn(minY, maxY)
                var cx = anchorX
                var cy = (rect.top - dotR * 0.35f).coerceIn(minY, maxY)
                var attempts = 0
                while (attempts < 8) {
                    var collides = false
                    for (p in placed) {
                        val ddx = cx - p.x
                        val ddy = cy - p.y
                        if (ddx * ddx + ddy * ddy < minSep * minSep) {
                            collides = true
                            break
                        }
                    }
                    if (!collides) break
                    attempts++
                    val stepY = cy - dotR * 2.15f
                    if (stepY >= minY) {
                        cy = stepY
                    } else {
                        val dir = if (attempts % 2 == 1) 1f else -1f
                        cx = (anchorX + dir * dotR * 2.15f * ((attempts + 1) / 2)).coerceIn(dotR + 4f, width - dotR - 4f)
                    }
                }
                placed.add(PointF(cx, cy))
                renderedBoxDots.add(Triple(i, cx, cy))
                if (kotlin.math.abs(cy - anchorY) > dotR * 1.4f || kotlin.math.abs(cx - anchorX) > dotR * 1.2f) {
                    canvas.drawLine(anchorX, anchorY, cx, cy, leaderPaint)
                }
                canvas.drawCircle(cx, cy, dotR, dotFillPaint)
                canvas.drawCircle(cx, cy, dotR, dotBorderPaint)
                val ty = cy - (numPaint.ascent() + numPaint.descent()) / 2f
                canvas.drawText("$displayNum", cx, ty, numPaint)
            }

            for (pt in manuals) {
                displayNum++
                val cx = pt.x * scale + dx
                val cy = pt.y * scale + dy
                canvas.drawCircle(cx, cy, dotR, manualFillPaint)
                canvas.drawCircle(cx, cy, dotR, dotBorderPaint)
                val ty = cy - (numPaint.ascent() + numPaint.descent()) / 2f
                canvas.drawText("$displayNum", cx, ty, numPaint)
            }
        }

        private var hadMultiTouch = false
        private var lastTouchX = 0f
        private var lastTouchY = 0f
        private var activePointerId = MotionEvent.INVALID_POINTER_ID
        private var lastPinchEndMs = 0L

        override fun onTouchEvent(event: MotionEvent): Boolean {
            scaleDetector.onTouchEvent(event)
            gestureDetector.onTouchEvent(event)
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    hadMultiTouch = false
                    activePointerId = event.getPointerId(0)
                    lastTouchX = event.x
                    lastTouchY = event.y
                }
                MotionEvent.ACTION_POINTER_DOWN -> {
                    hadMultiTouch = true
                    lastPinchEndMs = event.eventTime
                }
                MotionEvent.ACTION_MOVE -> {
                    if (isFrozen.get() && !scaleDetector.isInProgress && event.pointerCount == 1 && photoZoom > 1.01f) {
                        val idx = event.findPointerIndex(activePointerId)
                        if (idx >= 0) {
                            val nx = event.getX(idx)
                            val ny = event.getY(idx)
                            val moveDx = nx - lastTouchX
                            val moveDy = ny - lastTouchY
                            if (event.eventTime - lastPinchEndMs >= 120L) {
                                photoPanX += moveDx
                                photoPanY += moveDy
                                clampPhotoPan()
                                applyFrozenImageTransform()
                                invalidate()
                            }
                            lastTouchX = nx
                            lastTouchY = ny
                        }
                    }
                }
                MotionEvent.ACTION_POINTER_UP -> {
                    hadMultiTouch = true
                    lastPinchEndMs = event.eventTime
                    val upIdx = event.actionIndex
                    val upId = event.getPointerId(upIdx)
                    if (upId == activePointerId) {
                        val newIdx = if (upIdx == 0) 1 else 0
                        if (newIdx < event.pointerCount) {
                            activePointerId = event.getPointerId(newIdx)
                            lastTouchX = event.getX(newIdx)
                            lastTouchY = event.getY(newIdx)
                        }
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    activePointerId = MotionEvent.INVALID_POINTER_ID
                }
            }
            if (scaleDetector.isInProgress) {
                hadMultiTouch = true
                lastPinchEndMs = event.eventTime
            }
            return true
        }
    }
}
