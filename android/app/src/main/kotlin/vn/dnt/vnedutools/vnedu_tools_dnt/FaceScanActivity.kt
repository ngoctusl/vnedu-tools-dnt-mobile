package vn.dnt.vnedutools.vnedu_tools_dnt

import android.Manifest
import android.animation.ValueAnimator
import android.app.Activity
import android.view.animation.DecelerateInterpolator
import android.app.AlertDialog
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.YuvImage
import android.graphics.drawable.GradientDrawable
import android.media.ExifInterface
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
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.view.Surface
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import androidx.activity.ComponentActivity
import androidx.camera.core.AspectRatio
import androidx.activity.result.contract.ActivityResultContracts
import android.view.ScaleGestureDetector
import androidx.camera.core.Camera
import androidx.camera.core.CameraInfo
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceLandmark
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.view.Choreographer
import kotlin.math.atan
import kotlin.math.sqrt

class FaceScanActivity : ComponentActivity() {

    private data class ActiveModelConfig(
        val id: String,
        val name: String,
        val filePath: String,
        val weight: Float
    )

    private data class StudentEntry(
        val hoTen: String,
        val lop: String,
        val embs: MutableMap<String, FloatArray>,
        val extraEmbs: MutableMap<String, MutableList<FloatArray>> = HashMap()
    )

    private data class CandidateMatch(
        val hoTen: String,
        val lop: String,
        val score: Float
    )

    private data class TrackedFace(
        var cx: Float,
        var cy: Float,
        var size: Float,
        var lastSeenMs: Long,
        val history: ArrayDeque<Map<String, FloatArray>>
    )

    private data class OverlayFace(
        val left: Float,
        val top: Float,
        val right: Float,
        val bottom: Float,
        val hoTen: String?,
        val lop: String?,
        val score: Float,
        val isCertain: Boolean = false,
        val candidates: List<CandidateMatch> = emptyList(),
        val qualityHint: String? = null,
        val faceIndex: Int = -1,
        val isPinned: Boolean = false
    )

    private data class PinnedFaceAnchor(
        val key: String,
        val hoTen: String,
        val lop: String,
        var score: Float,
        var cx: Float,
        var cy: Float,
        var w: Float,
        var h: Float,
        var lastMatchedMs: Long,
        var lastVisibleMs: Long,
        var confirmStreak: Int = 1,
        var isLocked: Boolean = false,
        val scannedAtMs: Long = System.currentTimeMillis(),
        var overrideCandidateKey: String = "",
        var overrideStreak: Int = 0
    )

    private data class UnknownFaceCapture(
        val id: String,
        val imagePath: String,
        val vec: FloatArray,
        val detectedAtMs: Long
    )

    private data class UnknownTrackHit(
        var cx: Float,
        var cy: Float,
        var hits: Int,
        var lastSeenMs: Long,
        var vec: FloatArray
    )

    private data class HitTarget(
        val rect: RectF,
        val isCertain: Boolean,
        val candidates: List<CandidateMatch>,
        val faceIndex: Int = -1,
        val isLabelBadge: Boolean = false
    )

    private data class StudentChipHolder(
        val view: TextView,
        val faceIndex: Int,
        val faceKey: String?,
        val isCertain: Boolean,
        val baseLabel: String
    )

    private lateinit var previewView: PreviewView
    private lateinit var frozenImageView: ImageView
    private lateinit var overlayView: FaceOverlayView
    private lateinit var statusLabel: TextView
    private lateinit var hintText: TextView
    private lateinit var captureToggleBtn: TextView
    private lateinit var galleryBtn: TextView
    private lateinit var flipBtn: TextView
    private lateinit var zoomBtn: TextView
    private var lastFrozenIsFromGallery: Boolean = false
    private lateinit var sensitivityBtn: TextView
    private lateinit var farFaceBtn: TextView
    private lateinit var toolBtn: TextView
    private lateinit var savePhotoBtn: TextView
    private lateinit var torchBtn: TextView
    private var torchEnabled: Boolean = false
    private var sensitivityLevel: Int = 1 // 0=Thấp (chặt), 1=Vừa (chuẩn), 2=Cao (nhạy)
    // Hỗ trợ nhận diện mặt xa ở chế độ Live: 0=Tắt, 1=Quét xa ngầm, 2=Tự zoom mượt, 3=Kết hợp cả hai
    private val FAR_FACE_OFF = 0
    private val FAR_FACE_SILENT_ROI = 1
    private val FAR_FACE_AUTO_ZOOM = 2
    private val FAR_FACE_BOTH = 3
    @Volatile private var liveFarFaceMode: Int = 0
    private val mainUiHandler = Handler(Looper.getMainLooper())
    private var autoZoomAnimator: ValueAnimator? = null
    private var autoZoomActive: Boolean = false
    private var autoZoomBaseRatio: Float = 1.0f
    private var autoZoomStartedMs: Long = 0L
    private var autoZoomCooldownUntilMs: Long = 0L
    private var farFaceSteadySinceMs: Long = 0L
    @Volatile private var lastSilentRoiMs: Long = 0L
    private val autoZoomMemoryByKey = LinkedHashMap<String, PinnedFaceAnchor>()
    private val autoZoomReturnRunnable = Runnable { restoreAutoZoomSmoothly() }
    private var allAvailableModels: List<ActiveModelConfig> = listOf(
        ActiveModelConfig("arcface_mbf", "Mức 1 • Nhanh", "", 0.40f)
    )
    private var currentZoomRatio: Float = 1.0f
    private var boundCamera: Camera? = null
    private var imageCaptureUseCase: ImageCapture? = null
    private val freezeEpoch = AtomicInteger(0)
    private lateinit var studentChipScroll: HorizontalScrollView
    private lateinit var studentChipRow: LinearLayout
    private val studentChipHolders = mutableListOf<StudentChipHolder>()
    private var resetZoomChipView: TextView? = null
    private var focusedChipFaceIndex: Int = -1
    private var focusedChipFaceKey: String? = null
    private var lastOverlayFaces: List<OverlayFace> = emptyList()
    private var lastOverlayImgW: Int = 1
    private var lastOverlayImgH: Int = 1
    private var lastOverlayFitCenter: Boolean = false

    private val cameraExecutor = Executors.newSingleThreadExecutor()
    // Luồng 2 tách riêng cho nhận diện ArcFace/AdaFace bất đồng bộ để Luồng 1 (SCRFD) luôn bám mặt 20-30 FPS
    private val recogExecutor = Executors.newSingleThreadExecutor()
    private val isRecogBusy = AtomicBoolean(false)
    private data class AsyncRecogResult(
        val cx: Float,
        val cy: Float,
        val w: Float,
        val h: Float,
        val hoTen: String?,
        val lop: String?,
        val score: Float,
        val isCertain: Boolean,
        val candidates: List<CandidateMatch>,
        val vec: FloatArray?,
        val tsMs: Long
    )
    private val asyncRecogCache = ArrayList<AsyncRecogResult>()
    private val isProcessing = AtomicBoolean(false)
    private val isFrozen = AtomicBoolean(false)
    private val captureRequested = AtomicBoolean(false)

    private var lastFrameMs: Long = 0L
    private var lensFacing: Int = CameraSelector.LENS_FACING_BACK
    private var selectedCameraIndex: Int = 0
    private lateinit var faceZoomBar: LinearLayout
    private var cameraProvider: ProcessCameraProvider? = null
    private var previewUseCase: Preview? = null
    private var analysisUseCase: ImageAnalysis? = null
    private var cameraStarted: Boolean = false
    private var frozenBitmap: Bitmap? = null
    private var embeddingsFilePath: String = ""
    private data class DetectedFaceRef(val box: Rect, val face: Face?, val kps5: FloatArray? = null)
    private var scrfdDetectorId: String = ""
    private var scrfdDetectorPath: String = "" 
    private var lastFrozenRawFaces: List<DetectedFaceRef> = emptyList()
    private var isManualLandscape: Boolean = false
    private lateinit var topContainerRef: LinearLayout
    private lateinit var bottomContainerRef: LinearLayout
    private var isUiHidden: Boolean = false
    private var lastFrozenFaceVecs: List<MutableMap<String, FloatArray>> = emptyList()
    private var lastFrozenImgW: Int = 1
    private var lastFrozenImgH: Int = 1

    private var embedder: FaceEmbedder? = null
    private var fastDetector: FaceDetector? = null
    private var accurateDetector: FaceDetector? = null
    private class FlatModelIndex(
        val dim: Int,
        val studentIndices: IntArray,
        val vectors: FloatArray
    )

    private var allStudents: List<StudentEntry> = emptyList()
    private var students: List<StudentEntry> = emptyList()
    @Volatile
    private var flatIndexByModel: Map<String, FlatModelIndex> = emptyMap()
    private var defaultClassFilter: String = ""
    private var classFilter: String = ""
    private lateinit var classToggleBtn: TextView
    private var startMode: String = "camera"
    private var activeModels: List<ActiveModelConfig> = listOf(
        ActiveModelConfig("arcface_mbf", "Mức 1 • Nhanh", "", 0.40f)
    )
    private var ensembleMode: Boolean = true
    private val liveTracks = mutableListOf<TrackedFace>()
    private var attendanceMode: Boolean = false
    private var attendanceClassName: String = ""
    private var attendanceRosterCount: Int = 0
    private val attendanceSessionId: Long = System.currentTimeMillis()
    private var sensorManager: SensorManager? = null
    private var gyroSensor: Sensor? = null
    private var lastGyroTsNs: Long = 0L
    private var cameraFovLongRad: Float = 1.14f
    private var cameraFovShortRad: Float = 0.87f
    private val stickyPinLock = Any()
    private val pinnedAnchors = LinkedHashMap<String, PinnedFaceAnchor>()
    private val unknownCaptures = ArrayList<UnknownFaceCapture>()
    private val unknownTrackHits = ArrayList<UnknownTrackHit>()
    private var clearPinsBtn: TextView? = null
    // Tích lũy Gyroscope liên tục (0 rơi mẫu) + đồng bộ VSync 60-120 FPS + bù trễ AI (Latency Compensation)
    private var totalGyroX: Float = 0f
    private var totalGyroY: Float = 0f
    private var pendingUiGyroDx: Float = 0f
    private var pendingUiGyroDy: Float = 0f
    private var prevCaptureGyroX: Float = 0f
    private var prevCaptureGyroY: Float = 0f
    private var hasPrevCaptureGyro: Boolean = false
    private var lastFrameAllOnnxSkipped: Boolean = false
    private var vsyncRunning: Boolean = false
    // Optical Flow nhẹ (96x72 luma, <1MB RAM, ~1-2ms/frame) kết hợp Gyroscope đo dịch chuyển tịnh tiến khi bước đi
    private val flowW: Int = 96
    private val flowH: Int = 72
    private val flowPixels = IntArray(96 * 72)
    private var prevFlowGray: ByteArray? = null
    private var currFlowGray: ByteArray = ByteArray(96 * 72)
    private var lastFlowFrameMs: Long = 0L

    private fun refreshHardwareCameraFov() {
        try {
            val cm = getSystemService(Context.CAMERA_SERVICE) as? CameraManager ?: return
            val wantFacing = if (lensFacing == CameraSelector.LENS_FACING_FRONT) {
                CameraCharacteristics.LENS_FACING_FRONT
            } else {
                CameraCharacteristics.LENS_FACING_BACK
            }
            for (camId in cm.cameraIdList) {
                val chars = cm.getCameraCharacteristics(camId)
                val facing = chars.get(CameraCharacteristics.LENS_FACING) ?: continue
                if (facing != wantFacing) continue
                val focals = chars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
                val sensorSize = chars.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
                if (focals != null && focals.isNotEmpty() && sensorSize != null && focals[0] > 0.5f) {
                    val f = focals[0]
                    val longMm = max(sensorSize.width, sensorSize.height)
                    val shortMm = min(sensorSize.width, sensorSize.height)
                    if (longMm > 1f && shortMm > 1f) {
                        cameraFovLongRad = (2.0 * atan((longMm / (2.0 * f)).toDouble())).toFloat().coerceIn(0.65f, 1.85f)
                        cameraFovShortRad = (2.0 * atan((shortMm / (2.0 * f)).toDouble())).toFloat().coerceIn(0.45f, 1.50f)
                        return
                    }
                }
            }
        } catch (_: Throwable) {}
    }

    private val vsyncFrameCallback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (!vsyncRunning) return
            if (!isFrozen.get()) {
                val dx: Float
                val dy: Float
                synchronized(stickyPinLock) {
                    dx = pendingUiGyroDx
                    dy = pendingUiGyroDy
                    pendingUiGyroDx = 0f
                    pendingUiGyroDy = 0f
                }
                if (abs(dx) >= 0.00005f || abs(dy) >= 0.00005f) {
                    overlayView.applyGyroDelta(dx, dy)
                }
            }
            if (vsyncRunning) {
                try { Choreographer.getInstance().postFrameCallback(this) } catch (_: Throwable) {}
            }
        }
    }

    private fun startVsyncGyroLoop() {
        if (vsyncRunning) return
        vsyncRunning = true
        try { Choreographer.getInstance().postFrameCallback(vsyncFrameCallback) } catch (_: Throwable) {}
    }

    private fun stopVsyncGyroLoop() {
        vsyncRunning = false
        try { Choreographer.getInstance().removeFrameCallback(vsyncFrameCallback) } catch (_: Throwable) {}
    }

    private val gyroListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            if (isFrozen.get()) {
                lastGyroTsNs = event.timestamp
                return
            }
            val prev = lastGyroTsNs
            lastGyroTsNs = event.timestamp
            if (prev == 0L) return
            val dt = ((event.timestamp - prev) / 1_000_000_000f).coerceIn(0f, 0.06f)
            if (dt <= 0f) return

            val wx = event.values.getOrNull(0) ?: 0f // quanh trục +X thiết bị (nghiêng lên/xuống ở chế độ dọc)
            val wy = event.values.getOrNull(1) ?: 0f // quanh trục +Y thiết bị (xoay trái/phải ở chế độ dọc)
            val rot = try {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay?.rotation ?: Surface.ROTATION_0
            } catch (_: Throwable) {
                Surface.ROTATION_0
            }
            val isPortrait = (rot == Surface.ROTATION_0 || rot == Surface.ROTATION_180)
            val z = currentZoomRatio.coerceAtLeast(0.5f)
            // Dùng đúng góc nhìn FOV thực tế của cảm biến theo hướng dọc/ngang
            val fovX = (if (isPortrait) cameraFovShortRad else cameraFovLongRad) / z
            val fovY = (if (isPortrait) cameraFovLongRad else cameraFovShortRad) / z

            // Phép chiếu dv = v × dθ đã kiểm chứng dấu cho cả 4 hướng xoay (Canvas +X phải, +Y xuống)
            val screenRateX: Float
            val screenRateY: Float
            when (rot) {
                Surface.ROTATION_90 -> {
                    screenRateX = wx
                    screenRateY = -wy
                }
                Surface.ROTATION_270 -> {
                    screenRateX = -wx
                    screenRateY = wy
                }
                Surface.ROTATION_180 -> {
                    screenRateX = -wy
                    screenRateY = -wx
                }
                else -> {
                    screenRateX = wy
                    screenRateY = wx
                }
            }
            val isFront = (lensFacing == CameraSelector.LENS_FACING_FRONT)
            val dxNorm = (screenRateX * dt / fovX)
            val dyNorm = ((if (isFront) -screenRateY else screenRateY) * dt / fovY)
            if (abs(dxNorm) < 0.00004f && abs(dyNorm) < 0.00004f) return

            synchronized(stickyPinLock) {
                totalGyroX += dxNorm
                totalGyroY += dyNorm
                pendingUiGyroDx += dxNorm
                pendingUiGyroDy += dyNorm
                for (a in pinnedAnchors.values) {
                    a.cx += dxNorm
                    a.cy += dyNorm
                }
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private val requestCameraLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            startCamera()
        } else {
            Toast.makeText(
                this,
                "Cần cấp quyền Camera để quét trực tiếp (vẫn có thể Chọn từ ảnh)",
                Toast.LENGTH_LONG
            ).show()
        }
    }

    private val pickImageLauncher = registerForActivityResult(
        ActivityResultContracts.GetContent()
    ) { uri: Uri? ->
        if (uri != null) {
            loadAndAnalyzeGalleryUri(uri)
        } else if (!cameraStarted && !isFrozen.get()) {
            setResult(Activity.RESULT_CANCELED)
            finish()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val studentsFilePath = intent.getStringExtra("studentsFilePath") ?: ""
        embeddingsFilePath = studentsFilePath
        attendanceMode = intent.getBooleanExtra("attendanceMode", false)
        attendanceClassName = (intent.getStringExtra("attendanceClassName") ?: "").trim()
        attendanceRosterCount = intent.getIntExtra("attendanceRosterCount", 0)
        val rawFilter = (intent.getStringExtra("classFilter") ?: attendanceClassName).trim()
        startMode = (intent.getStringExtra("startMode") ?: "camera").trim()
        ensembleMode = intent.getBooleanExtra("ensembleMode", false)
        try {
            sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
            gyroSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        } catch (_: Throwable) {}
        activeModels = parseActiveModels(intent.getStringExtra("modelsJson") ?: "")
        sensitivityLevel = 1 // Mặc định Độ nhạy: Vừa
        if (activeModels.isEmpty()) {
            val arcfaceLite = allAvailableModels.firstOrNull { it.id == "arcface_mbf" }
            if (arcfaceLite != null) {
                ensembleMode = false
                activeModels = listOf(arcfaceLite)
            }
        }
        allStudents = loadStudentEmbeddings(studentsFilePath, "")
        val hasInClass = rawFilter.isNotEmpty() && rawFilter != "ALL" &&
            allStudents.any { it.lop.equals(rawFilter, ignoreCase = true) }
        defaultClassFilter = if (hasInClass) rawFilter else ""
        classFilter = defaultClassFilter
        students = filterStudentsByClass(allStudents, classFilter)
        rebuildFlatStudentIndex()

        embedder = FaceEmbedder(applicationContext)
        if (scrfdDetectorPath.isEmpty()) {
            val scrfdFile = CoreAiModelManager.ensureModel(applicationContext, CoreAiModelManager.MODEL_SCRFD_10G, allowDownload = false)
            if (scrfdFile != null && scrfdFile.exists()) {
                scrfdDetectorId = "scrfd_10g"
                scrfdDetectorPath = scrfdFile.absolutePath
            }
        }
        // Nạp sẵn mô hình Lite + SCRFD-10G vào RAM ở nền ngay khi mở màn hình quét để chụp/chọn ảnh chạy tức thì
        val warmupSpecs = ArrayList<FaceEmbedder.ModelSpec>()
        val prim = fastPrimaryModel()
        warmupSpecs.add(FaceEmbedder.ModelSpec(prim.id, prim.filePath))
        if (scrfdDetectorPath.isNotEmpty()) {
            warmupSpecs.add(FaceEmbedder.ModelSpec(scrfdDetectorId.ifEmpty { "scrfd_10g" }, scrfdDetectorPath))
        }
        Thread({
            try { embedder?.warmup(warmupSpecs) } catch (_: Throwable) {}
        }, "face-warmup").apply { isDaemon = true }.start()
        fastDetector = FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
                .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
                .setMinFaceSize(0.05f)
                .build()
        )
        accurateDetector = FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
                .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
                .setMinFaceSize(0.03f)
                .build()
        )

        buildUi()

        if (startMode == "gallery") {
            openGalleryPicker()
        } else {
            ensureCameraAndStart()
        }
    }

    private fun dp(v: Float): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, resources.displayMetrics).toInt()

    private fun buildUi() {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        }

        previewView = PreviewView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            scaleType = PreviewView.ScaleType.FIT_CENTER
        }
        root.addView(previewView)

        frozenImageView = ImageView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            scaleType = ImageView.ScaleType.FIT_CENTER
            setBackgroundColor(Color.BLACK)
            visibility = View.GONE
        }
        root.addView(frozenImageView)

        overlayView = FaceOverlayView(this) { isCertain, candidates, faceIdx ->
            handleOverlayFaceTap(isCertain, candidates, faceIdx)
        }.apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }
        root.addView(overlayView)

        // Top control container: gọn 1 hàng duy nhất [✕] [Nhạy | AI | Lớp] [⇄] hơi mờ
        val topContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(8f), dp(34f), dp(8f), dp(4f))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.TOP
            )
        }
        topContainerRef = topContainer
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            alpha = 0.94f
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        val closeBtn = createPillButton("✕") {
            setResult(Activity.RESULT_CANCELED)
            finish()
        }.apply {
            contentDescription = "Đóng"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            setPadding(0, 0, 0, 0)
            background = GradientDrawable().apply {
                setColor(Color.argb(185, 15, 23, 42))
                cornerRadius = dp(20f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(dp(40f), dp(40f)).apply {
                marginEnd = dp(6f)
            }
        }

        // Giữ khởi tạo statusLabel & zoomBtn (không gắn vào topBar để thanh trên gọn 1 hàng)
        statusLabel = TextView(this)
        zoomBtn = TextView(this)

        flipBtn = createPillButton("⇄") {
            if (isFrozen.get()) {
                resumeLiveCamera()
                return@createPillButton
            }
            cancelAutoZoom(restoreBase = false, setCooldown = false)
            lensFacing = if (lensFacing == CameraSelector.LENS_FACING_BACK) {
                CameraSelector.LENS_FACING_FRONT
            } else {
                CameraSelector.LENS_FACING_BACK
            }
            bindCameraUseCases()
        }.apply {
            contentDescription = "Đổi camera"
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 19f)
            setPadding(0, 0, 0, 0)
            background = GradientDrawable().apply {
                setColor(Color.argb(185, 15, 23, 42))
                cornerRadius = dp(20f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(dp(40f), dp(40f)).apply {
                marginStart = dp(6f)
            }
        }

        val centerScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            isFillViewport = true
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
        val toolRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            )
        }

        sensitivityBtn = createPillButton(sensitivityLabel()) {
            sensitivityLevel = (sensitivityLevel + 1) % 3
            sensitivityBtn.text = sensitivityLabel()
            synchronized(liveTracks) { liveTracks.clear() }
            if (isFrozen.get()) {
                recomputeFrozenOverlay()
            }
            val desc = when (sensitivityLevel) {
                0 -> "Độ nhạy Thấp (chặt, ít nhầm)"
                2 -> "Độ nhạy Cao (bắt tốt mặt xa/nghiêng)"
                else -> "Độ nhạy Vừa (cân bằng)"
            }
            Toast.makeText(this, desc, Toast.LENGTH_SHORT).show()
        }.apply {
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            maxLines = 1
            minHeight = dp(38f)
            setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
            background = GradientDrawable().apply {
                setColor(Color.argb(195, 14, 116, 144))
                cornerRadius = dp(19f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(6f) }
        }

        toolBtn = createPillButton(currentToolLabel()) {
            showModelPickerDialog()
        }.apply {
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            maxLines = 1
            minHeight = dp(38f)
            setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
            background = GradientDrawable().apply {
                setColor(Color.argb(195, 79, 70, 229))
                cornerRadius = dp(19f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(6f) }
        }

        classToggleBtn = createPillButton("") {
            showClassPickerDialog()
        }.apply {
            visibility = if (allStudents.isNotEmpty()) View.VISIBLE else View.GONE
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            maxLines = 1
            minHeight = dp(38f)
            setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
            background = GradientDrawable().apply {
                setColor(Color.argb(195, 5, 122, 85))
                cornerRadius = dp(19f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        // Row 1: [X]   [🤖 Model]   [⟳] [⇄]
        // Row 2: [Nhạy: Vừa]  [🏫 Toàn trường ▾]  — all pills visible without clipping
        (toolBtn.layoutParams as? LinearLayout.LayoutParams)?.marginEnd = 0
        val row1Center = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(6f)
                marginEnd = dp(6f)
            }
        }
        row1Center.addView(toolBtn)

        liveFarFaceMode = loadLiveFarFaceMode()
        farFaceBtn = createPillButton(farFaceModeShortLabel()) {
            showFarFaceModeDialog()
        }.apply {
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            maxLines = 1
            minHeight = dp(38f)
            setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(6f) }
        }
        updateFarFaceBtnAppearance()

        toolRow.addView(sensitivityBtn)
        toolRow.addView(farFaceBtn)
        toolRow.addView(classToggleBtn)
        centerScroll.layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            topMargin = dp(6f)
        }
        centerScroll.addView(toolRow)

        val rotateBtn = createPillButton("⟳") {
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
            background = GradientDrawable().apply {
                setColor(Color.argb(185, 15, 23, 42))
                cornerRadius = dp(20f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(dp(40f), dp(40f)).apply {
                marginStart = dp(6f)
            }
        }

        topBar.addView(closeBtn)
        topBar.addView(row1Center)
        topBar.addView(rotateBtn)
        topBar.addView(flipBtn)

        updateClassFilterLabels()
        clearPinsBtn = createPillButton("📌 Đã ghim: 0 • Xoá") {
            resetStickyPins()
        }.apply {
            visibility = View.GONE
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            setPadding(dp(11f), dp(5f), dp(11f), dp(5f))
            background = GradientDrawable().apply {
                setColor(Color.argb(195, 6, 95, 70))
                cornerRadius = dp(16f).toFloat()
                setStroke(dp(1f), Color.argb(210, 52, 211, 153))
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(4f)
            }
        }
        topContainer.addView(topBar)
        topContainer.addView(centerScroll)
        topContainer.addView(clearPinsBtn)
        root.addView(topContainer)

        faceZoomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(dp(6f), dp(4f), dp(6f), dp(6f))
        }

        // Bottom container: hint + action buttons (Gallery & Capture/Resume)
        val bottomBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(14f), dp(8f), dp(14f), dp(26f))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM
            )
        }

        hintText = TextView(this).apply {
            text = "Hướng camera vào học sinh — Chạm tên để xem hồ sơ hoặc ấn Chụp để dừng"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            gravity = Gravity.CENTER
            setPadding(dp(14f), dp(8f), dp(14f), dp(8f))
            background = GradientDrawable().apply {
                setColor(Color.argb(175, 15, 23, 42))
                cornerRadius = dp(18f).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                bottomMargin = dp(12f)
            }
        }
        studentChipRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        studentChipScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            visibility = View.GONE
            addView(studentChipRow)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                bottomMargin = dp(8f)
            }
        }
        bottomBox.addView(studentChipScroll)
        bottomBox.addView(faceZoomBar)
        bottomBox.addView(hintText)

        val btnRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        galleryBtn = createActionButton(
            if (attendanceMode) "Chọn ảnh" else "Chọn từ ảnh",
            Color.argb(215, 30, 41, 59),
            Color.argb(150, 255, 255, 255)
        ) {
            openGalleryPicker()
        }.apply {
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = dp(8f)
            }
        }

        captureToggleBtn = if (attendanceMode) {
            createActionButton("✅ Hoàn tất (0)", Color.parseColor("#059669"), Color.parseColor("#6EE7B7")) {
                finishAttendanceScan()
            }
        } else {
            createActionButton("Chụp / Dừng", Color.parseColor("#0284C7"), Color.parseColor("#7DD3FC")) {
                if (isFrozen.get()) {
                    resumeLiveCamera()
                } else {
                    requestFreezeCurrentFrame()
                }
            }
        }.apply {
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(8f)
            }
        }
        if (attendanceMode) {
            hintText.text = "Lia máy chậm qua lớp — Mặt nhận diện chắc chắn sẽ tự ghim dính"
        }

        torchBtn = createActionButton("🔦 Đèn", Color.argb(195, 30, 41, 59), Color.argb(140, 148, 163, 184)) {
            torchEnabled = !torchEnabled
            try { boundCamera?.cameraControl?.enableTorch(torchEnabled) } catch (_: Throwable) {}
            torchBtn.text = if (torchEnabled) "🔦 Bật" else "🔦 Đèn"
        }.apply {
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(8f)
            }
        }

        savePhotoBtn = createActionButton("💾 Lưu ảnh", Color.argb(215, 14, 116, 144), Color.argb(200, 103, 232, 249)) {
            saveAnnotatedFacePhoto()
        }.apply {
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(8f)
            }
        }

        btnRow.addView(galleryBtn)
        btnRow.addView(captureToggleBtn)
        btnRow.addView(torchBtn)
        btnRow.addView(savePhotoBtn)
        bottomBox.addView(btnRow)
        bottomContainerRef = bottomBox
        root.addView(bottomBox)

        setContentView(root)
    }

    private fun createPillButton(label: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(14f), dp(9f), dp(14f), dp(9f))
            background = GradientDrawable().apply {
                setColor(Color.argb(195, 15, 23, 42))
                cornerRadius = dp(20f).toFloat()
            }
            setOnClickListener { onClick() }
        }
    }

    private fun createActionButton(label: String, fillColor: Int, strokeColor: Int, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(14f), dp(13f), dp(14f), dp(13f))
            background = GradientDrawable().apply {
                setColor(fillColor)
                cornerRadius = dp(24f).toFloat()
                setStroke(dp(1.5f), strokeColor)
            }
            setOnClickListener { onClick() }
        }
    }

    private fun updateActionButtonStyle(btn: TextView, label: String, fillColor: Int, strokeColor: Int) {
        btn.text = label
        btn.background = GradientDrawable().apply {
            setColor(fillColor)
            cornerRadius = dp(24f).toFloat()
            setStroke(dp(1.5f), strokeColor)
        }
    }

    private fun buildFaceFocusKey(f: OverlayFace): String? {
        val nm = f.hoTen?.trim()
        if (nm.isNullOrEmpty()) return null
        return "${nm.lowercase()}|${(f.lop ?: "").trim().lowercase()}"
    }

    private fun refreshStudentChipStyles() {
        val zoomed = isFrozen.get() && overlayView.isZoomedIn()
        resetZoomChipView?.visibility = if (zoomed) View.VISIBLE else View.GONE
        for (h in studentChipHolders) {
            val isFocused = if (isFrozen.get()) {
                focusedChipFaceIndex >= 0 && h.faceIndex == focusedChipFaceIndex && zoomed
            } else {
                focusedChipFaceKey != null && h.faceKey == focusedChipFaceKey
            }
            h.view.text = if (isFocused) "🔍 ${h.baseLabel}" else h.baseLabel
            h.view.background = GradientDrawable().apply {
                if (isFocused) {
                    setColor(Color.argb(235, 3, 105, 161))
                    cornerRadius = dp(18f).toFloat()
                    setStroke(dp(2.0f), Color.parseColor("#38BDF8"))
                } else {
                    setColor(
                        if (h.isCertain) Color.argb(190, 6, 95, 70)
                        else Color.argb(190, 146, 64, 14)
                    )
                    cornerRadius = dp(18f).toFloat()
                    setStroke(
                        dp(1.2f),
                        if (h.isCertain) Color.argb(230, 52, 211, 153)
                        else Color.argb(230, 251, 191, 36)
                    )
                }
            }
        }
    }

    private fun scrollFocusedChipIntoView(faceIndex: Int, faceKey: String?) {
        val target = studentChipHolders.firstOrNull {
            if (isFrozen.get()) (faceIndex >= 0 && it.faceIndex == faceIndex)
            else (faceKey != null && it.faceKey == faceKey)
        }?.view ?: return
        studentChipScroll.post {
            val sx = (target.left - (studentChipScroll.width - target.width) / 2).coerceAtLeast(0)
            studentChipScroll.smoothScrollTo(sx, 0)
        }
    }

    private fun onFaceFocusedFromOverlay(f: OverlayFace) {
        focusedChipFaceIndex = f.faceIndex
        focusedChipFaceKey = buildFaceFocusKey(f)
        refreshStudentChipStyles()
        scrollFocusedChipIntoView(f.faceIndex, focusedChipFaceKey)
        val nm = f.hoTen ?: "học sinh"
        hintText.text = "🔍 Đang phóng tới $nm • Chạm lại tên hoặc khung mặt để mở hồ sơ • Chạm đúp thu nhỏ"
    }

    private fun onOverlayFocusReset() {
        focusedChipFaceIndex = -1
        focusedChipFaceKey = null
        refreshStudentChipStyles()
    }

    private fun applyOverlayAndChips(faces: List<OverlayFace>, imgW: Int, imgH: Int, fitCenter: Boolean) {
        lastOverlayFaces = faces
        lastOverlayImgW = imgW
        lastOverlayImgH = imgH
        lastOverlayFitCenter = fitCenter

        val recognized = faces
            .filter { it.hoTen != null && it.candidates.isNotEmpty() }
            .sortedBy { it.left }

        overlayView.updateFaces(faces, imgW, imgH, fitCenter)

        studentChipRow.removeAllViews()
        studentChipHolders.clear()
        resetZoomChipView = null

        val showChips = recognized.isNotEmpty() && isFrozen.get()
        if (showChips) {
            if (isFrozen.get()) {
                val resetChip = TextView(this).apply {
                    text = "↺ Toàn cảnh"
                    setTextColor(Color.WHITE)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.2f)
                    typeface = Typeface.DEFAULT_BOLD
                    setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
                    background = GradientDrawable().apply {
                        setColor(Color.argb(220, 30, 41, 59))
                        cornerRadius = dp(18f).toFloat()
                        setStroke(dp(1.3f), Color.argb(230, 148, 163, 184))
                    }
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        marginEnd = dp(6f)
                    }
                    visibility = if (overlayView.isZoomedIn()) View.VISIBLE else View.GONE
                    setOnClickListener {
                        overlayView.resetPhotoTransform()
                        hintText.text = "Chạm tên bên dưới để phóng tới đúng khuôn mặt • Chạm khung mặt để mở hồ sơ / sửa tên"
                    }
                }
                resetZoomChipView = resetChip
                studentChipRow.addView(resetChip)
            }

            for ((idx, f) in recognized.withIndex()) {
                val pct = (f.score * 100f).toInt().coerceIn(45, 99)
                val nameText = if (f.isCertain) f.hoTen!! else "${f.hoTen}?"
                val baseLabel = "${idx + 1}. $nameText • $pct%"
                val faceKey = buildFaceFocusKey(f)
                val chip = TextView(this).apply {
                    text = baseLabel
                    setTextColor(Color.WHITE)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
                    typeface = Typeface.DEFAULT_BOLD
                    setPadding(dp(11f), dp(7f), dp(11f), dp(7f))
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        marginEnd = dp(6f)
                    }
                    setOnClickListener {
                        performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                        if (isFrozen.get()) {
                            val alreadyFocused = focusedChipFaceIndex >= 0 &&
                                focusedChipFaceIndex == f.faceIndex &&
                                overlayView.isZoomedIn()
                            if (!alreadyFocused) {
                                focusedChipFaceIndex = f.faceIndex
                                focusedChipFaceKey = faceKey
                                overlayView.focusOnFace(f)
                                refreshStudentChipStyles()
                                scrollFocusedChipIntoView(f.faceIndex, faceKey)
                                hintText.text = "🔍 Đang phóng tới ${f.hoTen} • Chạm lại tên hoặc khung mặt để mở hồ sơ • Chạm đúp thu nhỏ"
                            } else {
                                handleOverlayFaceTap(f.isCertain, f.candidates, f.faceIndex)
                            }
                        } else {
                            val alreadyHighlighted = focusedChipFaceKey != null && focusedChipFaceKey == faceKey
                            if (!alreadyHighlighted) {
                                focusedChipFaceIndex = f.faceIndex
                                focusedChipFaceKey = faceKey
                                overlayView.highlightFaceOnLive(f)
                                refreshStudentChipStyles()
                                hintText.text = "🎯 Đang đánh dấu ${f.hoTen} • Chạm lại tên để mở hồ sơ"
                            } else {
                                handleOverlayFaceTap(f.isCertain, f.candidates, f.faceIndex)
                            }
                        }
                    }
                }
                studentChipHolders.add(StudentChipHolder(chip, f.faceIndex, faceKey, f.isCertain, baseLabel))
                studentChipRow.addView(chip)
            }
            refreshStudentChipStyles()
            studentChipScroll.visibility = View.VISIBLE
        } else {
            studentChipScroll.visibility = View.GONE
        }
    }

    private fun ensureCameraAndStart() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            startCamera()
        } else {
            requestCameraLauncher.launch(Manifest.permission.CAMERA)
        }
    }

    private fun openGalleryPicker() {
        try {
            pickImageLauncher.launch("image/*")
        } catch (_: Throwable) {
            Toast.makeText(this, "Không thể mở thư viện ảnh trên thiết bị này", Toast.LENGTH_SHORT).show()
        }
    }

    private fun rebuildFaceZoomBar(sideCamCount: Int) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        faceZoomBar.removeAllViews()

        val presets = mutableListOf<Float>()
        if (minZ <= 0.85f) presets.add(((minZ * 10f).toInt() / 10f).coerceAtLeast(0.5f))
        presets.add(1.0f)
        if (maxZ >= 1.95f) presets.add(2.0f)
        if (maxZ >= 2.95f) presets.add(3.0f)
        if (maxZ >= 4.95f) presets.add(5.0f)

        for (z in presets) {
            val lbl = if (abs(z - z.toInt()) < 0.05f) "${z.toInt()}×" else String.format("%.1f×", z)
            val active = abs(currentZoomRatio - z) < 0.18f
            val pill = createPillButton(lbl) {
                cancelAutoZoom(restoreBase = false, setCooldown = true)
                applyCameraZoom(z)
            }.apply {
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
                setPadding(dp(10f), dp(4f), dp(10f), dp(4f))
                if (active) {
                    setTextColor(Color.parseColor("#0B1120"))
                    background = GradientDrawable().apply {
                        setColor(Color.parseColor("#FBBF24"))
                        cornerRadius = dp(14f).toFloat()
                    }
                }
            }
            faceZoomBar.addView(pill, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(3f)
                marginEnd = dp(3f)
            })
        }
        if (sideCamCount > 1) {
            val camBtn = createPillButton("📷 ${selectedCameraIndex + 1}/$sideCamCount") {
                selectedCameraIndex = (selectedCameraIndex + 1) % sideCamCount
                bindCameraUseCases()
            }.apply {
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
                setPadding(dp(10f), dp(4f), dp(10f), dp(4f))
            }
            faceZoomBar.addView(camBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
                marginStart = dp(6f)
            })
        }
    }

    private fun applyCameraZoom(targetZoom: Float) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        val clamped = targetZoom.coerceIn(minZ, maxZ)
        currentZoomRatio = clamped
        try { cam.cameraControl.setZoomRatio(clamped) } catch (_: Throwable) {}
        val label = if (abs(clamped - clamped.toInt()) < 0.08f) "${clamped.toInt()}x" else String.format("%.1fx", clamped)
        zoomBtn.text = label
        val cnt = try { cameraProvider?.availableCameraInfos?.count { it.lensFacing == lensFacing } ?: 1 } catch (_: Throwable) { 1 }
        rebuildFaceZoomBar(cnt)
    }

    private fun focusAtScreenPoint(x: Float, y: Float) {
        if (isFrozen.get()) return
        cancelAutoZoom(restoreBase = false, setCooldown = true)
        val cam = boundCamera ?: return
        try {
            val factory = previewView.meteringPointFactory
            val pt = factory.createPoint(x, y)
            val action = FocusMeteringAction.Builder(pt, FocusMeteringAction.FLAG_AF or FocusMeteringAction.FLAG_AE)
                .setAutoCancelDuration(3, TimeUnit.SECONDS)
                .build()
            cam.cameraControl.startFocusAndMetering(action)
            overlayView.showFocusRing(x, y)
        } catch (_: Throwable) {}
    }

    private fun fastPrimaryModel(): ActiveModelConfig {
        return activeModels.firstOrNull { it.id == "arcface_mbf" }
            ?: activeModels.firstOrNull()
            ?: allAvailableModels.firstOrNull()
            ?: ActiveModelConfig("arcface_mbf", "Mức 1 • Nhanh", "", 0.40f)
    }

    private fun requestFreezeCurrentFrame() {
        if (!cameraStarted) {
            ensureCameraAndStart()
            return
        }
        hintText.text = "Đang chụp ảnh nét cao và phân tích..."
        val cap = imageCaptureUseCase
        if (cap == null) {
            captureRequested.set(true)
            return
        }
        cap.takePicture(cameraExecutor, object : ImageCapture.OnImageCapturedCallback() {
            override fun onCaptureSuccess(image: ImageProxy) {
                val bmp = try {
                    val buf = image.planes[0].buffer
                    val bytes = ByteArray(buf.remaining())
                    buf.get(bytes)
                    val optsBounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, optsBounds)
                    val maxD = max(optsBounds.outWidth, optsBounds.outHeight)
                    var sample = 1
                    while (maxD / sample > 1920) sample *= 2
                    val opts = BitmapFactory.Options().apply { inSampleSize = sample }
                    val raw = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
                    if (raw != null) {
                        val rot = image.imageInfo.rotationDegrees
                        val mirror = (lensFacing == CameraSelector.LENS_FACING_FRONT)
                        if (rot == 0 && !mirror) {
                            raw
                        } else {
                            val m = Matrix()
                            if (rot != 0) m.postRotate(rot.toFloat())
                            if (mirror) m.postScale(-1f, 1f)
                            val tr = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
                            if (tr != raw) raw.recycle()
                            tr
                        }
                    } else null
                } catch (_: Throwable) {
                    null
                } finally {
                    image.close()
                }
                if (bmp != null) {
                    freezeAndAnalyzeBitmap(bmp, isFromGallery = false)
                } else {
                    captureRequested.set(true)
                }
            }

            override fun onError(exception: ImageCaptureException) {
                captureRequested.set(true)
            }
        })
    }

    private fun setUiChromeHidden(hidden: Boolean) {
        if (isUiHidden == hidden) return
        isUiHidden = hidden
        overlayView.invalidate()
        val views = listOf(topContainerRef, bottomContainerRef)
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

    private fun resumeLiveCamera() {
        setUiChromeHidden(false)
        freezeEpoch.incrementAndGet()
        isFrozen.set(false)
        captureRequested.set(false)
        frozenImageView.setImageBitmap(null)
        frozenImageView.visibility = View.GONE
        previewView.visibility = View.VISIBLE
        overlayView.resetPhotoTransform()
        cancelAutoZoom(restoreBase = false, setCooldown = false)
        flipBtn.visibility = View.VISIBLE
        farFaceBtn.visibility = View.VISIBLE
        zoomBtn.visibility = View.VISIBLE
        torchBtn.visibility = View.VISIBLE
        savePhotoBtn.visibility = View.GONE
        frozenBitmap = null
        applyOverlayAndChips(emptyList(), 1, 1, true)
        if (attendanceMode) {
            updateStickyPinUi()
        } else {
            updateActionButtonStyle(captureToggleBtn, "Chụp / Dừng", Color.parseColor("#0284C7"), Color.parseColor("#7DD3FC"))
            hintText.text = "Hướng camera vào học sinh — Chạm tên để xem hồ sơ hoặc ấn Chụp để dừng"
        }
        if (!cameraStarted) {
            ensureCameraAndStart()
        }
    }



    private fun loadAndAnalyzeGalleryUri(uri: Uri) {
        isFrozen.set(true)
        captureRequested.set(false)
        runOnUiThread {
            previewView.visibility = View.INVISIBLE
            frozenImageView.visibility = View.VISIBLE
            flipBtn.visibility = View.GONE
            applyOverlayAndChips(emptyList(), 1, 1, true)
            if (!attendanceMode) {
                updateActionButtonStyle(captureToggleBtn, "Quay lại camera", Color.parseColor("#059669"), Color.parseColor("#6EE7B7"))
            }
            hintText.text = "Đang nhận diện khuôn mặt trong ảnh đã chọn..."
        }
        cameraExecutor.execute {
            val bmp = decodeGalleryBitmap(uri)
            if (bmp == null) {
                runOnUiThread {
                    Toast.makeText(this, "Không đọc được ảnh đã chọn", Toast.LENGTH_SHORT).show()
                    resumeLiveCamera()
                }
                return@execute
            }
            freezeAndAnalyzeBitmap(bmp, isFromGallery = true)
        }
    }

    private fun decodeGalleryBitmap(uri: Uri): Bitmap? {
        return try {
            val optsBounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, optsBounds) }
            val maxDim = max(optsBounds.outWidth, optsBounds.outHeight)
            var sample = 1
            while (maxDim / sample > 2400) sample *= 2

            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            val raw = contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, opts) }
                ?: return null

            var rotation = 0f
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                try {
                    contentResolver.openInputStream(uri)?.use { exifStream ->
                        val exif = ExifInterface(exifStream)
                        rotation = when (exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                            else -> 0f
                        }
                    }
                } catch (_: Throwable) {}
            }
            if (rotation == 0f) {
                raw
            } else {
                val m = Matrix().apply { postRotate(rotation) }
                val rotated = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
                if (rotated != raw) raw.recycle()
                rotated
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun returnSelectedStudent(chosen: CandidateMatch) {
        val data = Intent().apply {
            putExtra("hoTen", chosen.hoTen)
            putExtra("lop", chosen.lop)
            putExtra("score", chosen.score.toDouble())
        }
        setResult(Activity.RESULT_OK, data)
        finish()
    }

    private fun handleOverlayFaceTap(isCertain: Boolean, candidates: List<CandidateMatch>, faceIdx: Int) {
        val canTeach = isFrozen.get() && faceIdx in lastFrozenRawFaces.indices
        if (candidates.isEmpty()) {
            if (canTeach) {
                showCorrectAndSaveSampleDialog(faceIdx)
            }
            return
        }
        if (isCertain || candidates.size == 1) {
            val chosen = candidates[0]
            if (attendanceMode) {
                val pct = (chosen.score * 100f).toInt().coerceIn(40, 99)
                val lopStr = if (chosen.lop.isNotBlank()) " • Lớp ${chosen.lop}" else ""
                Toast.makeText(this, "✓ ${chosen.hoTen}$lopStr ($pct%)", Toast.LENGTH_SHORT).show()
                return
            }
            if (!canTeach) {
                returnSelectedStudent(chosen)
                return
            }
            val pct = (chosen.score * 100f).toInt().coerceIn(40, 99)
            val lopStr = if (chosen.lop.isNotBlank()) "Lớp ${chosen.lop}" else "Học sinh"
            AlertDialog.Builder(this)
                .setTitle("${chosen.hoTen} • $lopStr ($pct%)")
                .setItems(
                    arrayOf(
                        "Mở hồ sơ học sinh này",
                        "Lưu thêm ảnh này làm mẫu thật (để nhận chuẩn hơn)",
                        "Nhận nhầm! Chọn đúng tên & lưu mẫu"
                    )
                ) { _, which ->
                    when (which) {
                        0 -> returnSelectedStudent(chosen)
                        1 -> saveRealSampleForStudent(faceIdx, chosen.hoTen, chosen.lop)
                        2 -> showCorrectAndSaveSampleDialog(faceIdx)
                    }
                }
                .setNegativeButton("Đóng", null)
                .show()
        } else {
            showSuspectCandidatesDialog(candidates, faceIdx)
        }
    }

    private fun showSuspectCandidatesDialog(candidates: List<CandidateMatch>, faceIdx: Int = -1) {
        val labels = candidates.mapIndexed { idx, c ->
            val pct = (c.score * 100f).toInt().coerceIn(40, 99)
            val lopStr = if (c.lop.isNotBlank()) "Lớp ${c.lop}" else "Học sinh"
            "${idx + 1}. ${c.hoTen} — $lopStr ($pct%)"
        }.toTypedArray()
        val builder = AlertDialog.Builder(this)
            .setTitle("Chọn học sinh nghi ngờ gần giống nhất")
            .setItems(labels) { _, which ->
                if (which in candidates.indices) {
                    returnSelectedStudent(candidates[which])
                }
            }
            .setNegativeButton("Đóng", null)
        if (isFrozen.get() && faceIdx in lastFrozenRawFaces.indices) {
            builder.setNeutralButton("Sửa tên & Lưu mẫu") { _, _ ->
                showCorrectAndSaveSampleDialog(faceIdx)
            }
        }
        builder.show()
    }

    private fun showCorrectAndSaveSampleDialog(faceIdx: Int) {
        if (students.isEmpty()) {
            Toast.makeText(this, "Chưa có dữ liệu học sinh để gán tên", Toast.LENGTH_SHORT).show()
            return
        }
        val sorted = (if (allStudents.isNotEmpty()) allStudents else students).sortedWith(compareBy<StudentEntry> { it.lop }.thenBy { it.hoTen })
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16f), dp(12f), dp(16f), dp(4f))
        }
        val searchBox = android.widget.EditText(this).apply {
            hint = "Nhập tên hoặc lớp để tìm nhanh..."
            setSingleLine(true)
        }
        container.addView(searchBox)
        val listView = android.widget.ListView(this)
        val filtered = ArrayList<StudentEntry>(sorted)
        val adapter = android.widget.ArrayAdapter(
            this,
            android.R.layout.simple_list_item_1,
            filtered.map { "${it.hoTen} — Lớp ${it.lop}" }.toMutableList()
        )
        listView.adapter = adapter
        container.addView(
            listView,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                dp(320f)
            )
        )
        val dialog = AlertDialog.Builder(this)
            .setTitle("Chọn đúng học sinh để lưu mẫu thật")
            .setView(container)
            .setNegativeButton("Hủy", null)
            .create()

        searchBox.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
            override fun afterTextChanged(s: android.text.Editable?) {
                val q = (s?.toString() ?: "").trim().lowercase()
                filtered.clear()
                if (q.isEmpty()) {
                    filtered.addAll(sorted)
                } else {
                    filtered.addAll(sorted.filter {
                        it.hoTen.lowercase().contains(q) || it.lop.lowercase().contains(q)
                    })
                }
                adapter.clear()
                adapter.addAll(filtered.map { "${it.hoTen} — Lớp ${it.lop}" })
                adapter.notifyDataSetChanged()
            }
        })

        listView.setOnItemClickListener { _, _, pos, _ ->
            if (pos in filtered.indices) {
                val picked = filtered[pos]
                dialog.dismiss()
                saveRealSampleForStudent(faceIdx, picked.hoTen, picked.lop)
            }
        }
        dialog.show()
    }

    private fun saveRealSampleForStudent(faceIdx: Int, hoTen: String, lop: String) {
        val bmp = frozenBitmap ?: return
        val emb = embedder ?: return
        if (faceIdx !in lastFrozenRawFaces.indices || faceIdx !in lastFrozenFaceVecs.indices) return
        val rawFaceRef = lastFrozenRawFaces[faceIdx]
        val vecsMap = lastFrozenFaceVecs[faceIdx]
        val specs = activeModelSpecs()
        hintText.text = "Đang lưu mẫu khuôn mặt thật cho $hoTen..."

        cameraExecutor.execute {
            for (spec in specs) {
                if (!vecsMap.containsKey(spec.id)) {
                    val v = extractEmbeddingWithSilentZoom(emb, bmp, rawFaceRef.box, rawFaceRef.face, spec, true, accurateDetector ?: fastDetector)
                    if (v != null) vecsMap[spec.id] = v
                }
            }
            if (vecsMap.isEmpty()) {
                runOnUiThread {
                    Toast.makeText(this, "Không trích xuất được đặc trưng khuôn mặt này", Toast.LENGTH_SHORT).show()
                }
                return@execute
            }

            val targetStudent = students.firstOrNull {
                it.hoTen.equals(hoTen, ignoreCase = true) && it.lop.equals(lop, ignoreCase = true)
            }
            if (targetStudent != null) {
                for ((mid, vec) in vecsMap) {
                    val list = targetStudent.extraEmbs.getOrPut(mid) { mutableListOf() }
                    list.add(vec)
                    while (list.size > 5) list.removeAt(0)
                }
                rebuildFlatStudentIndex()
            }

            if (embeddingsFilePath.isNotBlank()) {
                try {
                    val f = File(embeddingsFilePath)
                    if (f.exists()) {
                        val rootJson = JSONObject(f.readText(Charsets.UTF_8))
                        val arr = rootJson.optJSONArray("items")
                        if (arr != null) {
                            for (i in 0 until arr.length()) {
                                val obj = arr.optJSONObject(i) ?: continue
                                val n = obj.optString("hoTen", "").trim()
                                val l = obj.optString("lop", "").trim()
                                if (n.equals(hoTen, ignoreCase = true) && l.equals(lop, ignoreCase = true)) {
                                    val extraObj = obj.optJSONObject("extraEmbs") ?: JSONObject().also {
                                        obj.put("extraEmbs", it)
                                    }
                                    for ((mid, vec) in vecsMap) {
                                        val samplesArr = extraObj.optJSONArray(mid) ?: JSONArray().also {
                                            extraObj.put(mid, it)
                                        }
                                        val vecArr = JSONArray()
                                        for (fv in vec) vecArr.put(fv.toDouble())
                                        samplesArr.put(vecArr)
                                        while (samplesArr.length() > 5) {
                                            samplesArr.remove(0)
                                        }
                                    }
                                    break
                                }
                            }
                            f.writeText(rootJson.toString(), Charsets.UTF_8)
                        }
                    }
                } catch (_: Throwable) {}
            }

            val (rebuilt, _, _) = buildOverlayFacesForVecs(lastFrozenRawFaces, lastFrozenFaceVecs)
            runOnUiThread {
                applyOverlayAndChips(rebuilt, lastFrozenImgW, lastFrozenImgH, true)
                Toast.makeText(this, "Đã lưu mẫu mặt thật cho $hoTen ($lop)", Toast.LENGTH_SHORT).show()
                hintText.text = "Đã lưu mẫu thật cho $hoTen — các lần quét sau sẽ nhận chuẩn hơn"
            }
        }
    }

    private fun parseActiveModels(modelsJson: String): List<ActiveModelConfig> {
        val all = mutableListOf<ActiveModelConfig>()
        val enabled = mutableListOf<ActiveModelConfig>()
        try {
            if (modelsJson.isNotBlank()) {
                val arr = JSONArray(modelsJson)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val id = obj.optString("id", "").trim()
                    val name = obj.optString("name", id).trim()
                    val path = obj.optString("path", "").trim()
                    val weight = obj.optDouble("weight", 0.35).toFloat().coerceIn(0.1f, 1.0f)
                    val isEn = obj.optBoolean("enabled", true)
                    val isDet = obj.optBoolean("isDetector", false) || id == "scrfd_10g" || id == "scrfd_500m"
                    if (id.isNotEmpty()) {
                        if (isDet) {
                            if (isEn && path.isNotEmpty() && File(path).exists()) {
                                if (scrfdDetectorId != "scrfd_10g" || id == "scrfd_10g") {
                                    scrfdDetectorId = id
                                    scrfdDetectorPath = path
                                }
                            }
                        } else if (id == "arcface_mbf" || (path.isNotEmpty() && File(path).exists())) {
                            val cfg = ActiveModelConfig(id, name, path, weight)
                            all.add(cfg)
                            if (isEn) enabled.add(cfg)
                        }
                    }
                }
            }
        } catch (_: Throwable) {}
        if (all.isEmpty()) {
            all.add(ActiveModelConfig("arcface_mbf", "Mức 1 • Nhanh", "", 0.40f))
        }
        allAvailableModels = all.toList()
        try {
            val prefs = getSharedPreferences("dnt_face_recog_prefs", Context.MODE_PRIVATE)
            val savedMode = prefs.getString("last_model_mode", "") ?: ""
            val savedId = prefs.getString("last_model_id", "") ?: ""
            if (savedMode == "ensemble" && all.size > 1) {
                ensembleMode = true
                return all.toList()
            } else if (savedMode == "single" && savedId.isNotEmpty()) {
                val matched = all.firstOrNull { it.id == savedId }
                if (matched != null) {
                    ensembleMode = false
                    return listOf(matched)
                }
            }
        } catch (_: Throwable) {}
        val chosen = if (enabled.isNotEmpty()) enabled else all
        return if (!ensembleMode && chosen.size > 1) {
            listOf(chosen.maxByOrNull { it.weight } ?: chosen.first())
        } else {
            chosen
        }
    }

    private fun saveLastSelectedModel() {
        try {
            val prefs = getSharedPreferences("dnt_face_recog_prefs", Context.MODE_PRIVATE)
            val isEns = ensembleMode && activeModels.size > 1
            prefs.edit()
                .putString("last_model_mode", if (isEns) "ensemble" else "single")
                .putString("last_model_id", if (isEns) "__all__" else (activeModels.firstOrNull()?.id ?: ""))
                .apply()
        } catch (_: Throwable) {}
    }

    private fun sensitivityLabel(): String = when (sensitivityLevel) {
        0 -> "Nhạy: Thấp"
        2 -> "Nhạy: Cao"
        else -> "Nhạy: Vừa"
    }

    private fun loadLiveFarFaceMode(): Int {
        return try {
            val prefs = getSharedPreferences("dnt_face_recog_prefs", Context.MODE_PRIVATE)
            prefs.getInt("live_far_face_mode", FAR_FACE_OFF).coerceIn(FAR_FACE_OFF, FAR_FACE_BOTH)
        } catch (_: Throwable) {
            FAR_FACE_OFF
        }
    }

    private fun saveLiveFarFaceMode(mode: Int) {
        try {
            val prefs = getSharedPreferences("dnt_face_recog_prefs", Context.MODE_PRIVATE)
            prefs.edit().putInt("live_far_face_mode", mode.coerceIn(FAR_FACE_OFF, FAR_FACE_BOTH)).apply()
        } catch (_: Throwable) {}
    }

    private fun farFaceModeShortLabel(): String {
        if (autoZoomActive) {
            val zStr = if (abs(currentZoomRatio - currentZoomRatio.toInt()) < 0.08f) {
                "${currentZoomRatio.toInt()}×"
            } else {
                String.format(Locale.US, "%.1f×", currentZoomRatio)
            }
            return "🔭 Zoom $zStr"
        }
        return when (liveFarFaceMode) {
            FAR_FACE_SILENT_ROI -> "🔍 Xa: Ngầm ▾"
            FAR_FACE_AUTO_ZOOM -> "🔭 Xa: Zoom ▾"
            FAR_FACE_BOTH -> "⚡ Xa: Cả 2 ▾"
            else -> "🔍 Xa: Tắt ▾"
        }
    }

    private fun updateFarFaceBtnAppearance() {
        if (!::farFaceBtn.isInitialized) return
        farFaceBtn.text = farFaceModeShortLabel()
        val bgColor = when {
            autoZoomActive -> Color.argb(220, 217, 119, 6)
            liveFarFaceMode == FAR_FACE_SILENT_ROI -> Color.argb(200, 13, 148, 136)
            liveFarFaceMode == FAR_FACE_AUTO_ZOOM -> Color.argb(200, 37, 99, 235)
            liveFarFaceMode == FAR_FACE_BOTH -> Color.argb(205, 124, 58, 237)
            else -> Color.argb(185, 51, 65, 85)
        }
        farFaceBtn.background = GradientDrawable().apply {
            setColor(bgColor)
            cornerRadius = dp(19f).toFloat()
        }
    }

    private fun showFarFaceModeDialog() {
        val options = arrayOf(
            "Tắt (mặc định)\nGiữ nguyên camera 1×, không chạy quét phụ",
            "🔍 Quét xa ngầm (giữ khung 1×)\nTự cắt phóng to ngầm vùng bàn cuối cho AI đọc rõ, không rung khung hình",
            "🔭 Tự zoom mượt (2×–2.5× theo nhịp)\nTự kéo zoom quang/AF vào mặt xa chưa rõ ~2.6s rồi thu về 1×",
            "⚡ Kết hợp cả hai (Quét ngầm + Tự zoom)\nƯu tiên quét ngầm ở 1×, nếu vẫn quá xa/mờ mới tự zoom hỗ trợ"
        )
        AlertDialog.Builder(this)
            .setTitle("Hỗ trợ nhận diện mặt xa (Live)")
            .setSingleChoiceItems(options, liveFarFaceMode) { dialog, which ->
                liveFarFaceMode = which.coerceIn(FAR_FACE_OFF, FAR_FACE_BOTH)
                saveLiveFarFaceMode(liveFarFaceMode)
                cancelAutoZoom(restoreBase = true, setCooldown = false)
                farFaceSteadySinceMs = 0L
                updateFarFaceBtnAppearance()
                val msg = when (liveFarFaceMode) {
                    FAR_FACE_SILENT_ROI -> "Đã bật: Quét xa ngầm (khung hình giữ nguyên 1×)"
                    FAR_FACE_AUTO_ZOOM -> "Đã bật: Tự zoom mượt vào mặt xa (chạm màn hình để hủy)"
                    FAR_FACE_BOTH -> "Đã bật: Kết hợp Quét xa ngầm + Tự zoom mượt"
                    else -> "Đã tắt hỗ trợ mặt xa"
                }
                Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
                dialog.dismiss()
            }
            .setNegativeButton("Đóng", null)
            .show()
    }

    private fun applyCameraZoomSilent(targetZoom: Float) {
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 4.0f, 8.0f)
        val clamped = targetZoom.coerceIn(minZ, maxZ)
        currentZoomRatio = clamped
        try { cam.cameraControl.setZoomRatio(clamped) } catch (_: Throwable) {}
        val label = if (abs(clamped - clamped.toInt()) < 0.08f) "${clamped.toInt()}x" else String.format(Locale.US, "%.1fx", clamped)
        zoomBtn.text = label
    }

    private fun commitAutoZoomMemoryToBaseZoom() {
        if (autoZoomMemoryByKey.isEmpty()) return
        val now = System.currentTimeMillis()
        val snapshot = ArrayList(autoZoomMemoryByKey.values)
        synchronized(stickyPinLock) {
            for (m in snapshot) {
                val existing = pinnedAnchors[m.key]
                val boostedScore = max(m.score, 0.92f)
                if (existing != null) {
                    existing.cx = m.cx
                    existing.cy = m.cy
                    existing.w = m.w
                    existing.h = m.h
                    existing.score = max(existing.score, boostedScore)
                    existing.isLocked = true
                    existing.confirmStreak = max(existing.confirmStreak, 3)
                    existing.lastMatchedMs = now
                    existing.lastVisibleMs = now + 5000L
                } else {
                    pinnedAnchors[m.key] = m.copy(
                        score = boostedScore,
                        isLocked = true,
                        confirmStreak = 3,
                        lastMatchedMs = now,
                        lastVisibleMs = now + 5000L
                    )
                }
                asyncRecogCache.removeAll { it.hoTen == m.hoTen && it.lop == m.lop }
                asyncRecogCache.add(
                    AsyncRecogResult(
                        cx = m.cx,
                        cy = m.cy,
                        w = m.w,
                        h = m.h,
                        hoTen = m.hoTen,
                        lop = m.lop,
                        score = boostedScore,
                        isCertain = true,
                        candidates = listOf(CandidateMatch(m.hoTen, m.lop, boostedScore)),
                        vec = null,
                        tsMs = now + 5000L
                    )
                )
            }
        }
    }

    private fun cancelAutoZoom(restoreBase: Boolean, setCooldown: Boolean) {
        mainUiHandler.removeCallbacks(autoZoomReturnRunnable)
        try { autoZoomAnimator?.cancel() } catch (_: Throwable) {}
        autoZoomAnimator = null
        val wasActive = autoZoomActive
        autoZoomActive = false
        farFaceSteadySinceMs = 0L
        if (setCooldown) {
            autoZoomCooldownUntilMs = System.currentTimeMillis() + 4500L
        }
        if (wasActive && restoreBase && !isFrozen.get()) {
            applyCameraZoom(autoZoomBaseRatio)
            commitAutoZoomMemoryToBaseZoom()
        }
        autoZoomMemoryByKey.clear()
        updateFarFaceBtnAppearance()
    }

    private fun startAutoZoomSmoothly(targetZoom: Float, normCx: Float, normCy: Float) {
        val cam = boundCamera ?: return
        if (isFrozen.get() || isFinishing || isDestroyed) return
        mainUiHandler.removeCallbacks(autoZoomReturnRunnable)
        try { autoZoomAnimator?.cancel() } catch (_: Throwable) {}

        autoZoomMemoryByKey.clear()
        autoZoomBaseRatio = currentZoomRatio
        autoZoomActive = true
        autoZoomStartedMs = System.currentTimeMillis()
        farFaceSteadySinceMs = 0L

        val startZ = currentZoomRatio
        val anim = ValueAnimator.ofFloat(startZ, targetZoom).apply {
            duration = 420L
            interpolator = DecelerateInterpolator()
            addUpdateListener { va ->
                if (!isFrozen.get() && !isFinishing && !isDestroyed) {
                    applyCameraZoomSilent(va.animatedValue as Float)
                    updateFarFaceBtnAppearance()
                }
            }
        }
        autoZoomAnimator = anim
        anim.start()
        updateFarFaceBtnAppearance()

        // Lấy nét & đo sáng nhẹ vào vùng mặt xa (không hiện vòng focus gây rối)
        try {
            if (previewView.width > 0 && previewView.height > 0) {
                val fx = (previewView.width * normCx.coerceIn(0.15f, 0.85f))
                val fy = (previewView.height * normCy.coerceIn(0.15f, 0.85f))
                val pt = previewView.meteringPointFactory.createPoint(fx, fy)
                val action = FocusMeteringAction.Builder(pt, FocusMeteringAction.FLAG_AF or FocusMeteringAction.FLAG_AE)
                    .setAutoCancelDuration(3, TimeUnit.SECONDS)
                    .build()
                cam.cameraControl.startFocusAndMetering(action)
            }
        } catch (_: Throwable) {}

        mainUiHandler.postDelayed(autoZoomReturnRunnable, 2600L)
    }

    private fun restoreAutoZoomSmoothly() {
        mainUiHandler.removeCallbacks(autoZoomReturnRunnable)
        if (!autoZoomActive) return
        try { autoZoomAnimator?.cancel() } catch (_: Throwable) {}
        val startZ = currentZoomRatio
        val endZ = autoZoomBaseRatio
        autoZoomActive = false
        autoZoomCooldownUntilMs = System.currentTimeMillis() + 3500L
        if (isFrozen.get() || isFinishing || isDestroyed) {
            updateFarFaceBtnAppearance()
            return
        }
        val anim = ValueAnimator.ofFloat(startZ, endZ).apply {
            duration = 420L
            interpolator = DecelerateInterpolator()
            addUpdateListener { va ->
                if (!isFrozen.get() && !isFinishing && !isDestroyed) {
                    applyCameraZoomSilent(va.animatedValue as Float)
                }
            }
        }
        autoZoomAnimator = anim
        anim.start()
        commitAutoZoomMemoryToBaseZoom()
        mainUiHandler.postDelayed({
            if (!isFrozen.get() && !isFinishing && !isDestroyed && !autoZoomActive) {
                commitAutoZoomMemoryToBaseZoom()
                autoZoomMemoryByKey.clear()
                val cnt = try { cameraProvider?.availableCameraInfos?.count { it.lensFacing == lensFacing } ?: 1 } catch (_: Throwable) { 1 }
                rebuildFaceZoomBar(cnt)
                updateFarFaceBtnAppearance()
            }
        }, 450L)
        updateFarFaceBtnAppearance()
    }

    private fun maybeHandleLiveAutoZoom(faces: List<OverlayFace>, imgW: Int, imgH: Int, nowMs: Long) {
        val mode = liveFarFaceMode
        if (isFrozen.get() || (mode != FAR_FACE_AUTO_ZOOM && mode != FAR_FACE_BOTH)) {
            if (autoZoomActive) cancelAutoZoom(restoreBase = true, setCooldown = false)
            return
        }
        if (autoZoomActive) {
            // Chiếu ngược tọa độ các khuôn mặt vừa nhận diện được khi đang zoom về tọa độ gốc 1x để giữ ghim sau khi thu zoom!
            val relZ = (currentZoomRatio / autoZoomBaseRatio.coerceAtLeast(0.5f)).coerceAtLeast(1.0f)
            val fw = imgW.coerceAtLeast(1).toFloat()
            val fh = imgH.coerceAtLeast(1).toFloat()
            for (f in faces) {
                val name = f.hoTen
                if (!f.isCertain || name.isNullOrBlank()) continue
                val lop = f.lop ?: ""
                val key = "$name|$lop"
                val cxZoom = ((f.left + f.right) * 0.5f) / fw
                val cyZoom = ((f.top + f.bottom) * 0.5f) / fh
                val wZoom = ((f.right - f.left) / fw).coerceAtLeast(0.01f)
                val hZoom = ((f.bottom - f.top) / fh).coerceAtLeast(0.01f)
                val baseCx = (0.5f + (cxZoom - 0.5f) / relZ).coerceIn(0.02f, 0.98f)
                val baseCy = (0.5f + (cyZoom - 0.5f) / relZ).coerceIn(0.02f, 0.98f)
                val baseW = (wZoom / relZ).coerceAtLeast(0.015f)
                val baseH = (hZoom / relZ).coerceAtLeast(0.015f)
                val prev = autoZoomMemoryByKey[key]
                if (prev == null || f.score >= prev.score - 0.02f) {
                    autoZoomMemoryByKey[key] = PinnedFaceAnchor(
                        key = key,
                        hoTen = name,
                        lop = lop,
                        score = max(f.score, prev?.score ?: 0f),
                        cx = baseCx,
                        cy = baseCy,
                        w = baseW,
                        h = baseH,
                        lastMatchedMs = nowMs,
                        lastVisibleMs = nowMs,
                        confirmStreak = 3,
                        isLocked = true
                    )
                }
            }
            // Nếu đã nhận diện chắc chắn hết các mặt đang thấy -> trả về 1x sớm sau 650ms
            if (faces.isNotEmpty() && faces.all { it.isCertain } && (nowMs - autoZoomStartedMs >= 650L)) {
                restoreAutoZoomSmoothly()
            }
            return
        }
        if (nowMs < autoZoomCooldownUntilMs || currentZoomRatio >= 1.75f) {
            farFaceSteadySinceMs = 0L
            return
        }
        val cam = boundCamera ?: return
        val zs = cam.cameraInfo.zoomState.value
        val minZ = zs?.minZoomRatio ?: 1.0f
        val maxZ = min(zs?.maxZoomRatio ?: 1.0f, 8.0f)
        if (maxZ < 1.55f) return

        val smallThresh = max(imgW * 0.082f, 48f)
        val farFaces = faces.filter { f ->
            val minD = min(f.right - f.left, f.bottom - f.top)
            !f.isCertain && minD >= 14f && minD < smallThresh
        }
        if (farFaces.isEmpty()) {
            farFaceSteadySinceMs = 0L
            return
        }
        if (farFaceSteadySinceMs == 0L) {
            farFaceSteadySinceMs = nowMs
            return
        }
        val dwellMs = if (mode == FAR_FACE_BOTH) 1400L else 950L
        if (nowMs - farFaceSteadySinceMs < dwellMs) return

        val target = farFaces.maxByOrNull { (it.right - it.left) * (it.bottom - it.top) } ?: return
        val minD = min(target.right - target.left, target.bottom - target.top).coerceAtLeast(16f)
        val desired = (max(imgW * 0.145f, 88f) / minD).coerceIn(1.8f, 2.5f)
        val targetZ = desired.coerceIn(minZ, min(2.5f, maxZ))
        if (targetZ <= currentZoomRatio + 0.25f) return

        val normCx = ((target.left + target.right) * 0.5f) / imgW.coerceAtLeast(1).toFloat()
        val normCy = ((target.top + target.bottom) * 0.5f) / imgH.coerceAtLeast(1).toFloat()
        startAutoZoomSmoothly(targetZ, normCx, normCy)
    }

    private fun sensitivityThresholdDelta(): Float = when (sensitivityLevel) {
        0 -> 0.04f   // Chặt hơn -> ít nhận nhầm
        2 -> -0.05f  // Nhạy hơn -> bắt tốt mặt xa/nghiêng
        else -> 0.0f
    }

    private fun currentToolLabel(): String {
        return if (activeModels.size > 1 && ensembleMode) {
            "🤖 Kết hợp (${activeModels.size})"
        } else {
            "🤖 ${activeModels.firstOrNull()?.name ?: "Mức 1 • Nhanh"}"
        }
    }

    private fun showModelPickerDialog() {
        val labels = mutableListOf<String>()
        val actions = mutableListOf<() -> Unit>()
        if (allAvailableModels.size > 1) {
            val isEns = ensembleMode && activeModels.size > 1
            labels.add((if (isEns) "✓ " else "   ") + "Kết hợp tất cả (${allAvailableModels.size} mô hình — chuẩn nhất)")
            actions.add {
                ensembleMode = true
                activeModels = allAvailableModels.toList()
            }
        }
        for (m in allAvailableModels) {
            val isCur = (!ensembleMode || activeModels.size == 1) && activeModels.firstOrNull()?.id == m.id
            labels.add((if (isCur) "✓ " else "   ") + m.name)
            actions.add {
                ensembleMode = false
                activeModels = listOf(m)
            }
        }
        val title = if (allAvailableModels.size > 1) {
            "Chọn Tool nhận diện AI"
        } else {
            "Tool nhận diện AI (cài thêm ở Quản lý AI)"
        }
        AlertDialog.Builder(this)
            .setTitle(title)
            .setItems(labels.toTypedArray()) { _, which ->
                if (which in actions.indices) {
                    actions[which].invoke()
                    saveLastSelectedModel()
                    synchronized(liveTracks) { liveTracks.clear() }
                    toolBtn.text = currentToolLabel()
                    updateClassFilterLabels()
                    val bmp = frozenBitmap
                    if (isFrozen.get() && bmp != null && !bmp.isRecycled) {
                        freezeAndAnalyzeBitmap(bmp, isFromGallery = true)
                    }
                }
            }
            .setNegativeButton("Đóng", null)
            .show()
    }

    private fun recomputeFrozenOverlay() {
        if (!isFrozen.get() || lastFrozenRawFaces.isEmpty()) return
        val (results, certainCnt, suspectCnt) = buildOverlayFacesForVecs(lastFrozenRawFaces, lastFrozenFaceVecs)
        applyOverlayAndChips(results, lastFrozenImgW, lastFrozenImgH, true)
        hintText.text = when {
            certainCnt > 0 && suspectCnt > 0 -> "${sensitivityLabel()} • Chắc chắn $certainCnt, nghi ngờ $suspectCnt • 2 ngón zoom, chạm tên xem hồ sơ"
            certainCnt > 0 -> "${sensitivityLabel()} • Nhận diện $certainCnt/${results.size} HS • 2 ngón zoom, chạm tên xem hồ sơ"
            suspectCnt > 0 -> "${sensitivityLabel()} • Nghi ngờ $suspectCnt HS • 2 ngón zoom, chạm khung vàng xác nhận"
            else -> "${sensitivityLabel()} • Chưa khớp HS nào • Thử tăng độ nhạy hoặc đổi Tool"
        }
    }

    private fun saveAnnotatedFacePhoto() {
        val bmp = frozenBitmap ?: return
        if (bmp.isRecycled) return
        val vw = overlayView.width
        val vh = overlayView.height
        if (vw <= 0 || vh <= 0) return

        savePhotoBtn.isEnabled = false
        savePhotoBtn.text = "⏳ Đang lưu..."

        // Chụp đúng màn hình hiện tại (ảnh + lớp nhãn nhận diện, không dính thanh nút trên/dưới),
        // tự động theo chiều ngang/dọc và mức zoom đang hiển thị.
        val outBmp = try {
            val snapshot = Bitmap.createBitmap(vw, vh, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(snapshot)
            canvas.drawColor(Color.BLACK)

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

            val prevHidden = isUiHidden
            isUiHidden = true
            overlayView.draw(canvas)
            isUiHidden = prevHidden
            snapshot
        } catch (e: Throwable) {
            savePhotoBtn.isEnabled = true
            savePhotoBtn.text = "💾 Lưu ảnh"
            Toast.makeText(this, "❌ Không chụp được màn hình: ${e.message}", Toast.LENGTH_LONG).show()
            return
        }

        cameraExecutor.execute {
            try {
                val fileName = "VnEdu_NhanDien_${SimpleDateFormat("yyyyMMdd_HHmmss", Locale.getDefault()).format(Date())}.jpg"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val cv = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                        put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/VnEdu_Tools_DNT")
                    }
                    val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, cv)
                    if (uri != null) {
                        contentResolver.openOutputStream(uri)?.use { out -> outBmp.compress(Bitmap.CompressFormat.JPEG, 95, out) }
                    }
                } else {
                    val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "VnEdu_Tools_DNT")
                    if (!dir.exists()) dir.mkdirs()
                    FileOutputStream(File(dir, fileName)).use { out -> outBmp.compress(Bitmap.CompressFormat.JPEG, 95, out) }
                }
                outBmp.recycle()
                runOnUiThread {
                    savePhotoBtn.isEnabled = true
                    savePhotoBtn.text = "💾 Lưu ảnh"
                    Toast.makeText(this, "✅ Đã lưu ảnh nhận diện vào Pictures/VnEdu_Tools_DNT", Toast.LENGTH_LONG).show()
                }
            } catch (e: Throwable) {
                try { outBmp.recycle() } catch (_: Throwable) {}
                runOnUiThread {
                    savePhotoBtn.isEnabled = true
                    savePhotoBtn.text = "💾 Lưu ảnh"
                    Toast.makeText(this, "❌ Lưu ảnh lỗi: ${e.message}", Toast.LENGTH_LONG).show()
                }
            }
        }
    }

    private fun activeModelSpecs(): List<FaceEmbedder.ModelSpec> =
        activeModels.map { FaceEmbedder.ModelSpec(it.id, it.filePath) }

    /**
     * Quy đổi điểm cosine thô của từng mô hình về thang tin cậy chung [0.0 .. 0.99]:
     * suspect -> 0.52 | certain -> 0.78 | strong -> 0.94
     */
    private fun bestRawSimForStudent(st: StudentEntry, modelId: String, qVec: FloatArray): Float? {
        var best = -2f
        val primary = st.embs[modelId]
        if (primary != null) {
            best = max(best, FaceEmbedder.cosineSimilarity(qVec, primary))
        }
        val extras = st.extraEmbs[modelId]
        if (extras != null) {
            for (ev in extras) {
                best = max(best, FaceEmbedder.cosineSimilarity(qVec, ev))
            }
        }
        return if (best > -1.5f) best else null
    }

    private fun calibrateScore(modelId: String, rawSim: Float): Float {
        val delta = sensitivityThresholdDelta()
        val (baseSus, baseCer, baseStr) = when (modelId) {
            "arcface_mbf" -> Triple(0.36f, 0.48f, 0.62f)
            "ghostfacenet_v2" -> Triple(0.34f, 0.46f, 0.60f)
            "edgeface_s", "edgeface_xs" -> Triple(0.32f, 0.44f, 0.58f)
            "adaface_ir101_wf12m" -> Triple(0.25f, 0.37f, 0.51f)
            "adaface_ir50", "adaface_ir50_wf4m" -> Triple(0.26f, 0.38f, 0.52f)
            "adaface_ir18_wf4m" -> Triple(0.28f, 0.40f, 0.54f)
            else -> Triple(0.28f, 0.40f, 0.54f)
        }
        val suspect = (baseSus + delta).coerceIn(0.15f, 0.80f)
        val certain = (baseCer + delta).coerceIn(suspect + 0.06f, 0.88f)
        val strong = (baseStr + delta).coerceIn(certain + 0.06f, 0.95f)
        return when {
            rawSim <= 0f -> 0f
            rawSim < suspect -> (rawSim / suspect) * 0.48f
            rawSim < certain -> 0.58f + ((rawSim - suspect) / (certain - suspect)) * 0.20f
            rawSim < strong -> 0.78f + ((rawSim - certain) / (strong - certain)) * 0.14f
            else -> (0.92f + ((rawSim - strong) / (1.0f - strong)) * 0.07f).coerceAtMost(0.99f)
        }
    }

    private fun studentUniqueKey(hoTen: String, lop: String): String =
        "${hoTen.trim().lowercase()}|${lop.trim().lowercase()}"

    private fun normalizeForDot(v: FloatArray): FloatArray {
        var normSq = 0f
        for (x in v) normSq += x * x
        if (normSq <= 1e-12f) return v
        val inv = 1f / sqrt(normSq)
        val out = FloatArray(v.size)
        for (i in v.indices) out[i] = v[i] * inv
        return out
    }

    @Synchronized
    private fun rebuildFlatStudentIndex() {
        val cur = students
        if (cur.isEmpty()) {
            flatIndexByModel = emptyMap()
            return
        }
        val modelIds = HashSet<String>()
        for (st in cur) {
            modelIds.addAll(st.embs.keys)
            modelIds.addAll(st.extraEmbs.keys)
        }
        val built = HashMap<String, FlatModelIndex>(modelIds.size)
        for (mid in modelIds) {
            var dim = 0
            var total = 0
            for (st in cur) {
                val p = st.embs[mid]
                if (p != null && p.size >= 32) {
                    if (dim == 0) dim = p.size
                    if (p.size == dim) total++
                }
                val ex = st.extraEmbs[mid]
                if (ex != null) {
                    for (ev in ex) {
                        if (ev.size >= 32) {
                            if (dim == 0) dim = ev.size
                            if (ev.size == dim) total++
                        }
                    }
                }
            }
            if (dim <= 0 || total <= 0) continue
            val stIdxArr = IntArray(total)
            val vecArr = FloatArray(total * dim)
            var cursor = 0
            for (sIdx in cur.indices) {
                val st = cur[sIdx]
                val p = st.embs[mid]
                if (p != null && p.size == dim) {
                    val norm = normalizeForDot(p)
                    stIdxArr[cursor] = sIdx
                    System.arraycopy(norm, 0, vecArr, cursor * dim, dim)
                    cursor++
                }
                val ex = st.extraEmbs[mid]
                if (ex != null) {
                    for (ev in ex) {
                        if (ev.size == dim) {
                            val norm = normalizeForDot(ev)
                            stIdxArr[cursor] = sIdx
                            System.arraycopy(norm, 0, vecArr, cursor * dim, dim)
                            cursor++
                        }
                    }
                }
            }
            built[mid] = FlatModelIndex(dim, stIdxArr, vecArr)
        }
        flatIndexByModel = built
    }

    private fun computeRawSimsForModel(
        curStudents: List<StudentEntry>,
        curIndex: Map<String, FlatModelIndex>,
        modelId: String,
        qVec: FloatArray
    ): FloatArray {
        val rawArr = FloatArray(curStudents.size) { -2f }
        val flat = curIndex[modelId]
        if (flat != null && flat.dim == qVec.size) {
            val qNorm = normalizeForDot(qVec)
            val dim = flat.dim
            val stIndices = flat.studentIndices
            val vecs = flat.vectors
            val count = stIndices.size
            for (t in 0 until count) {
                val sIdx = stIndices[t]
                if (sIdx < 0 || sIdx >= rawArr.size) continue
                val off = t * dim
                var dot = 0f
                var k = 0
                while (k < dim) {
                    dot += qNorm[k] * vecs[off + k]
                    k++
                }
                if (dot > rawArr[sIdx]) rawArr[sIdx] = dot
            }
            return rawArr
        }
        for (sIdx in curStudents.indices) {
            val sim = bestRawSimForStudent(curStudents[sIdx], modelId, qVec)
            if (sim != null) rawArr[sIdx] = sim
        }
        return rawArr
    }

    private fun effectiveModelWeight(model: ActiveModelConfig, faceMinDim: Int, modelCount: Int): Float {
        if (modelCount < 2 || faceMinDim <= 0) return model.weight
        // Với khuôn mặt nhỏ/xa bàn cuối (< 68px), ưu tiên trọng số cho AdaFace Pro (chuyên ảnh mờ/nhỏ)
        return when {
            faceMinDim <= 68 && (model.id == "adaface_ir101_wf12m" || model.id == "adaface_ir50_wf4m" || model.id == "adaface_ir50") -> model.weight * 1.50f
            faceMinDim <= 68 && model.id == "arcface_mbf" -> model.weight * 0.78f
            faceMinDim in 69..95 && (model.id == "adaface_ir101_wf12m" || model.id == "adaface_ir50_wf4m" || model.id == "adaface_ir50") -> model.weight * 1.22f
            else -> model.weight
        }
    }

    private fun matchTopCandidatesMulti(
        vecsByModel: Map<String, FloatArray>,
        excludedStudentKeys: Set<String> = emptySet(),
        faceMinDim: Int = 0,
        dominantClass: String = "",
        maxCandidates: Int = 3
    ): Triple<Boolean, List<CandidateMatch>, Float> {
        val curStudents = students
        if (curStudents.isEmpty() || vecsByModel.isEmpty()) return Triple(false, emptyList(), -1f)
        val curIndex = flatIndexByModel
        val activeList = activeModels

        // Tính điểm cosine bằng ma trận phẳng 1 lượt duy nhất cho từng mô hình (nhanh gấp >5x khi toàn trường >1000 HS)
        val rawByModel = HashMap<String, FloatArray>(activeList.size + 1)
        for (m in activeList) {
            val qVec = vecsByModel[m.id] ?: continue
            rawByModel[m.id] = computeRawSimsForModel(curStudents, curIndex, m.id, qVec)
        }
        val liteQuery = vecsByModel["arcface_mbf"]
        val liteRawArr = rawByModel["arcface_mbf"]
            ?: if (liteQuery != null) computeRawSimsForModel(curStudents, curIndex, "arcface_mbf", liteQuery) else null

        val perModelTop1 = HashMap<String, StudentEntry>()
        val perModelTop1Score = HashMap<String, Float>()
        for (m in activeList) {
            val rawArr = rawByModel[m.id] ?: continue
            var bestSt: StudentEntry? = null
            var bestCal = -1f
            for (sIdx in curStudents.indices) {
                val rawSim = rawArr[sIdx]
                if (rawSim <= -1.5f) continue
                val st = curStudents[sIdx]
                if (excludedStudentKeys.isNotEmpty() && studentUniqueKey(st.hoTen, st.lop) in excludedStudentKeys) continue
                val cal = calibrateScore(m.id, rawSim)
                if (cal > bestCal) {
                    bestCal = cal
                    bestSt = st
                }
            }
            if (bestSt != null && bestCal >= 0.58f) {
                perModelTop1[m.id] = bestSt
                perModelTop1Score[m.id] = bestCal
            }
        }

        var top1: StudentEntry? = null
        var s1 = -1f
        var top2: StudentEntry? = null
        var s2 = -1f
        var top3: StudentEntry? = null
        var s3 = -1f
        val extraTopPool = if (maxCandidates > 3) ArrayList<CandidateMatch>(16) else ArrayList(0)

        for (sIdx in curStudents.indices) {
            val st = curStudents[sIdx]
            if (excludedStudentKeys.isNotEmpty() && studentUniqueKey(st.hoTen, st.lop) in excludedStudentKeys) continue
            var wSum = 0f
            var scoreSum = 0f
            for (m in activeList) {
                val rawArr = rawByModel[m.id] ?: continue
                val effW = effectiveModelWeight(m, faceMinDim, vecsByModel.size)
                val rawSim = rawArr[sIdx]
                if (rawSim > -1.5f) {
                    val cal = calibrateScore(m.id, rawSim)
                    scoreSum += cal * effW
                    wSum += effW
                } else if (m.id != "arcface_mbf" && liteRawArr != null) {
                    val liteSim = liteRawArr[sIdx]
                    if (liteSim > -1.5f) {
                        val cal = calibrateScore("arcface_mbf", liteSim) * 0.88f
                        scoreSum += cal * effW
                        wSum += effW
                    }
                }
            }
            if (wSum <= 0f) continue
            val baseCombined = scoreSum / wSum
            // Ưu tiên lớp chiếm ưu thế trong ảnh lớp (chế độ Toàn trường): cộng +0.06 cùng lớp, trừ nhẹ -0.045 khác lớp (trừ khi điểm gốc >= 0.90)
            val classAdj = when {
                dominantClass.isEmpty() -> 0f
                isTeacherClass(st.lop) -> 0f
                st.lop.equals(dominantClass, ignoreCase = true) && baseCombined >= 0.48f -> 0.06f
                !st.lop.equals(dominantClass, ignoreCase = true) && baseCombined < 0.90f -> -0.045f
                else -> 0f
            }
            val combined = (baseCombined + classAdj).coerceIn(0f, 0.99f)
            if (maxCandidates > 3 && combined >= 0.50f) {
                extraTopPool.add(CandidateMatch(st.hoTen, st.lop, combined))
            }
            when {
                combined > s1 -> {
                    top3 = top2; s3 = s2
                    top2 = top1; s2 = s1
                    top1 = st; s1 = combined
                }
                combined > s2 -> {
                    top3 = top2; s3 = s2
                    top2 = st; s2 = combined
                }
                combined > s3 -> {
                    top3 = st; s3 = combined
                }
            }
        }

        // Lọc nhiễu khi kho dữ liệu đông (hàng trăm học sinh): người lạ không thể vượt ngưỡng nghi ngờ thật
        val margin = s1 - s2
        if (top1 == null || s1 < 0.58f) {
            return Triple(false, emptyList(), s1)
        }
        if (s1 < 0.72f && margin < 0.025f && perModelTop1.size < 2) {
            return Triple(false, emptyList(), s1)
        }

        // Nếu đã chạy >= 2 mô hình và kết quả không đồng thuận + điểm chưa đủ cao -> loại bỏ thay vì đoán bừa
        var agreeCount = 0
        if (vecsByModel.size >= 2) {
            for ((_, votedSt) in perModelTop1) {
                if (votedSt.hoTen == top1.hoTen && votedSt.lop == top1.lop) {
                    agreeCount++
                }
            }
            if (agreeCount == 0 && s1 < 0.74f) {
                return Triple(false, emptyList(), s1)
            }
        }

        val list = mutableListOf<CandidateMatch>()
        if (maxCandidates > 3 && extraTopPool.isNotEmpty()) {
            extraTopPool.sortByDescending { it.score }
            val limitK = min(maxCandidates, extraTopPool.size)
            for (k in 0 until limitK) {
                list.add(extraTopPool[k])
            }
        } else {
            list.add(CandidateMatch(top1.hoTen, top1.lop, s1))
            if (top2 != null && s2 >= 0.55f && (s1 - s2) <= 0.14f) {
                list.add(CandidateMatch(top2.hoTen, top2.lop, s2))
            }
            if (top3 != null && s3 >= 0.52f && (s1 - s3) <= 0.16f) {
                list.add(CandidateMatch(top3.hoTen, top3.lop, s3))
            }
        }

        // Nới nhẹ ngưỡng cho mặt nhỏ/xa bàn cuối khi độ tách biệt Top-1/Top-2 rất rõ ràng (margin >= 0.14)
        var isCertain = (s1 >= 0.88f && margin >= 0.04f) ||
            (s1 >= 0.78f && margin >= 0.07f) ||
            (faceMinDim in 1..72 && s1 >= 0.72f && margin >= 0.14f)

        if (isCertain && ensembleMode && vecsByModel.size >= 2) {
            val needAgree = if (vecsByModel.size == 2) 2 else ((vecsByModel.size + 1) / 2)
            if (agreeCount < needAgree) {
                isCertain = false
            }
        }

        return Triple(isCertain, list, s1)
    }

    private fun smoothLiveEmbeddings(
        box: Rect,
        rawVecs: Map<String, FloatArray>,
        nowMs: Long
    ): Map<String, FloatArray> {
        liveTracks.removeAll { nowMs - it.lastSeenMs > 1200L }
        val cx = box.exactCenterX()
        val cy = box.exactCenterY()
        val sz = max(box.width(), box.height()).toFloat().coerceAtLeast(1f)

        var matchedTrack: TrackedFace? = null
        var minDist = Float.MAX_VALUE
        for (tr in liveTracks) {
            val dist = hypot((tr.cx - cx).toDouble(), (tr.cy - cy).toDouble()).toFloat()
            if (dist < max(sz, tr.size) * 0.48f && dist < minDist) {
                minDist = dist
                matchedTrack = tr
            }
        }
        if (matchedTrack == null) {
            val dq = ArrayDeque<Map<String, FloatArray>>()
            dq.addLast(rawVecs)
            liveTracks.add(TrackedFace(cx, cy, sz, nowMs, dq))
            return rawVecs
        }
        matchedTrack.cx = cx
        matchedTrack.cy = cy
        matchedTrack.size = sz
        matchedTrack.lastSeenMs = nowMs
        matchedTrack.history.addLast(rawVecs)
        while (matchedTrack.history.size > 3) {
            matchedTrack.history.removeFirst()
        }
        if (matchedTrack.history.size == 1) return rawVecs

        val mergedMap = LinkedHashMap<String, FloatArray>()
        for ((modelId, curVec) in rawVecs) {
            val merged = FloatArray(curVec.size)
            var count = 0
            for (hMap in matchedTrack.history) {
                val hv = hMap[modelId]
                if (hv != null && hv.size == curVec.size) {
                    for (i in merged.indices) merged[i] += hv[i]
                    count++
                }
            }
            mergedMap[modelId] = if (count > 1) FaceEmbedder.l2Normalize(merged) else curVec
        }
        return mergedMap
    }

    private fun computeRectIoU(a: Rect, b: Rect): Float {
        val interL = max(a.left, b.left)
        val interT = max(a.top, b.top)
        val interR = min(a.right, b.right)
        val interB = min(a.bottom, b.bottom)
        val iw = (interR - interL).coerceAtLeast(0)
        val ih = (interB - interT).coerceAtLeast(0)
        val inter = iw * ih
        if (inter <= 0) return 0f
        val areaA = (a.width().coerceAtLeast(1) * a.height().coerceAtLeast(1))
        val areaB = (b.width().coerceAtLeast(1) * b.height().coerceAtLeast(1))
        return inter.toFloat() / (areaA + areaB - inter).coerceAtLeast(1).toFloat()
    }

    /**
     * Tự động zoom ngầm cục bộ 2x-3x cho khuôn mặt nhỏ/xa:
     * Cắt vùng quanh mặt từ ảnh gốc độ phân giải cao, phóng to bicubic và định vị lại 5 điểm mốc
     * để ArcFace căn chỉnh chuẩn 112x112 sắc nét như khi người dùng zoom camera sát vào.
     */
    private fun extractEmbeddingWithSilentZoom(
        emb: FaceEmbedder,
        fullBmp: Bitmap,
        faceBox: Rect,
        fallbackFace: Face?,
        spec: FaceEmbedder.ModelSpec,
        useFlipTta: Boolean,
        det: FaceDetector?,
        kps5: FloatArray? = null
    ): FloatArray? {
        val minDim = min(faceBox.width(), faceBox.height())
        if (kps5 != null || det == null || minDim >= 120 || minDim < 14) {
            return emb.extractSingleModelEmbedding(fullBmp, fallbackFace, spec, useFlipTta = useFlipTta, faceRect = faceBox, kps5 = kps5)
        }
        var cropBmp: Bitmap? = null
        var zoomedBmp: Bitmap? = null
        try {
            val padX = (faceBox.width() * 0.72f).toInt().coerceAtLeast(24)
            val padY = (faceBox.height() * 0.72f).toInt().coerceAtLeast(24)
            val left = (faceBox.left - padX).coerceAtLeast(0)
            val top = (faceBox.top - padY).coerceAtLeast(0)
            val right = (faceBox.right + padX).coerceAtMost(fullBmp.width)
            val bottom = (faceBox.bottom + padY).coerceAtMost(fullBmp.height)
            val cw = right - left
            val ch = bottom - top
            if (cw < 24 || ch < 24) {
                return emb.extractSingleModelEmbedding(fullBmp, fallbackFace, spec, useFlipTta = useFlipTta, faceRect = faceBox, kps5 = kps5)
            }
            cropBmp = Bitmap.createBitmap(fullBmp, left, top, cw, ch)
            val scale = (210f / minDim.toFloat()).coerceIn(1.5f, 3.2f)
            val zw = (cw * scale).toInt().coerceIn(cw, 640)
            val zh = (ch * scale).toInt().coerceIn(ch, 640)
            zoomedBmp = Bitmap.createScaledBitmap(cropBmp, zw, zh, true)
            val reFaces = Tasks.await(det.process(InputImage.fromBitmap(zoomedBmp, 0)), 900, TimeUnit.MILLISECONDS)
            val cx = zw * 0.5f
            val cy = zh * 0.5f
            val bestZoomFace = reFaces.minByOrNull { f ->
                val dx = f.boundingBox.exactCenterX() - cx
                val dy = f.boundingBox.exactCenterY() - cy
                dx * dx + dy * dy
            }
            if (bestZoomFace != null) {
                val vec = emb.extractSingleModelEmbedding(zoomedBmp, bestZoomFace, spec, useFlipTta = useFlipTta)
                if (vec != null) return vec
            }
        } catch (_: Throwable) {
        } finally {
            try { if (zoomedBmp != null && zoomedBmp != cropBmp) zoomedBmp.recycle() } catch (_: Throwable) {}
            try { cropBmp?.recycle() } catch (_: Throwable) {}
        }
        return emb.extractSingleModelEmbedding(fullBmp, fallbackFace, spec, useFlipTta = useFlipTta, faceRect = faceBox, kps5 = kps5)
    }

    /**
     * Quét đa tầng kết hợp SCRFD-10G (nếu bật) + tự động zoom ngầm 4 góc chồng lấn (~1.8x)
     * cho ảnh chụp/ảnh thư viện để bắt thêm học sinh ngồi bàn cuối bị bỏ sót ở khung hình rộng 1x.
     */
    private fun mapFaceLandmarksToKps5(face: Face, offsetX: Float, offsetY: Float, scale: Float): FloatArray? {
        val lEye = face.getLandmark(FaceLandmark.LEFT_EYE)?.position ?: return null
        val rEye = face.getLandmark(FaceLandmark.RIGHT_EYE)?.position ?: return null
        val nose = face.getLandmark(FaceLandmark.NOSE_BASE)?.position ?: return null
        val mLeftRaw = face.getLandmark(FaceLandmark.MOUTH_LEFT)?.position ?: return null
        val mRightRaw = face.getLandmark(FaceLandmark.MOUTH_RIGHT)?.position ?: return null
        val leftEye = if (lEye.x <= rEye.x) lEye else rEye
        val rightEye = if (lEye.x <= rEye.x) rEye else lEye
        val mLeft = if (mLeftRaw.x <= mRightRaw.x) mLeftRaw else mRightRaw
        val mRight = if (mLeftRaw.x <= mRightRaw.x) mRightRaw else mLeftRaw
        val inv = if (scale > 0.01f) 1f / scale else 1f
        return floatArrayOf(
            offsetX + leftEye.x * inv, offsetY + leftEye.y * inv,
            offsetX + rightEye.x * inv, offsetY + rightEye.y * inv,
            offsetX + nose.x * inv, offsetY + nose.y * inv,
            offsetX + mLeft.x * inv, offsetY + mLeft.y * inv,
            offsetX + mRight.x * inv, offsetY + mRight.y * inv
        )
    }

    private fun detectFacesWithSilentZoom(bmp: Bitmap, det: FaceDetector): List<DetectedFaceRef> {
        val merged = mutableListOf<DetectedFaceRef>()
        if (scrfdDetectorPath.isEmpty()) {
            val scrfdFile = CoreAiModelManager.ensureModel(applicationContext, CoreAiModelManager.MODEL_SCRFD_10G, allowDownload = false)
            if (scrfdFile != null && scrfdFile.exists()) {
                scrfdDetectorId = "scrfd_10g"
                scrfdDetectorPath = scrfdFile.absolutePath
            }
        }
        if (scrfdDetectorPath.isNotEmpty()) {
            try {
                val detId = scrfdDetectorId.ifEmpty { "scrfd_10g" }
                val scrfdFaces = embedder?.detectFacesScrfd(bmp, scrfdDetectorPath, detId) ?: emptyList()
                for (sf in scrfdFaces) {
                    merged.add(DetectedFaceRef(sf.box, null, sf.kps5))
                }
                // Tầng 2 siêu nhanh (~55ms): quét thêm dải 55% phía trên ảnh (dãy bàn cuối) để phóng to gấp ~2x mặt nhỏ < 20px
                if (bmp.width >= 900 && bmp.height >= 640) {
                    val stripH = (bmp.height * 0.56f).toInt().coerceAtLeast(320).coerceAtMost(bmp.height)
                    var topStrip: Bitmap? = null
                    try {
                        topStrip = Bitmap.createBitmap(bmp, 0, 0, bmp.width, stripH)
                        val stripFaces = embedder?.detectFacesScrfd(topStrip, scrfdDetectorPath, detId, scoreThresh = 0.38f) ?: emptyList()
                        for (sf in stripFaces) {
                            val dup = merged.any { computeRectIoU(it.box, sf.box) > 0.34f }
                            if (!dup) {
                                merged.add(DetectedFaceRef(sf.box, null, sf.kps5))
                            }
                        }
                    } catch (_: Throwable) {
                    } finally {
                        try { topStrip?.recycle() } catch (_: Throwable) {}
                    }
                }
                // SCRFD-10G 2 tầng bắt sạch từ bàn đầu đến bàn cuối + trả sẵn 5 điểm mốc chuẩn ArcFace -> bỏ qua 5 lượt ML Kit!
                if (merged.isNotEmpty()) {
                    return merged.sortedByDescending { it.box.width() * it.box.height() }.take(45)
                }
            } catch (_: Throwable) {}
        }
        try {
            val fullFaces = Tasks.await(det.process(InputImage.fromBitmap(bmp, 0)), 4000, TimeUnit.MILLISECONDS)
            for (f in fullFaces) {
                val box = Rect(f.boundingBox)
                val dup = merged.any { computeRectIoU(it.box, box) > 0.34f }
                if (!dup) {
                    val k5 = mapFaceLandmarksToKps5(f, 0f, 0f, 1f)
                    merged.add(DetectedFaceRef(box, f, k5))
                }
            }
        } catch (_: Throwable) {}

        val w = bmp.width
        val h = bmp.height
        if (w >= 820 && h >= 620) {
            val tileW = (w * 0.58f).toInt().coerceAtLeast(320)
            val tileH = (h * 0.58f).toInt().coerceAtLeast(320)
            val xs = listOf(0, (w - tileW).coerceAtLeast(0))
            val ys = listOf(0, (h - tileH).coerceAtLeast(0))
            data class PendingTile(
                val tx: Int,
                val ty: Int,
                val upScale: Float,
                val tileBmp: Bitmap,
                val upBmp: Bitmap?,
                val task: Task<List<Face>>
            )
            val pendingTiles = ArrayList<PendingTile>(4)
            try {
                // Bắn song song cả 4 góc vào ML Kit thay vì chờ tuần tự từng góc (giảm ~3x thời gian phát hiện mặt)
                for (ty in ys) {
                    for (tx in xs) {
                        var tileBmp: Bitmap? = null
                        var upBmp: Bitmap? = null
                        try {
                            tileBmp = Bitmap.createBitmap(bmp, tx, ty, tileW, tileH)
                            val shortSide = min(tileW, tileH)
                            val upScale = if (shortSide < 900) (900f / shortSide.toFloat()).coerceAtMost(2.0f) else 1.0f
                            val workBmp = if (upScale > 1.08f) {
                                upBmp = Bitmap.createScaledBitmap(tileBmp, (tileW * upScale).toInt(), (tileH * upScale).toInt(), true)
                                upBmp
                            } else {
                                tileBmp
                            }
                            val task = det.process(InputImage.fromBitmap(workBmp, 0))
                            pendingTiles.add(PendingTile(tx, ty, upScale, tileBmp, upBmp, task))
                        } catch (_: Throwable) {
                            try { upBmp?.recycle() } catch (_: Throwable) {}
                            try { tileBmp?.recycle() } catch (_: Throwable) {}
                        }
                    }
                }
                if (pendingTiles.isNotEmpty()) {
                    try {
                        Tasks.await(Tasks.whenAllComplete(pendingTiles.map { it.task }), 3500, TimeUnit.MILLISECONDS)
                    } catch (_: Throwable) {}
                    for (pt in pendingTiles) {
                        if (!pt.task.isSuccessful) continue
                        val tileFaces = pt.task.result ?: continue
                        for (tf in tileFaces) {
                            val tb = tf.boundingBox
                            val mapped = Rect(
                                (pt.tx + tb.left / pt.upScale).toInt().coerceIn(0, w),
                                (pt.ty + tb.top / pt.upScale).toInt().coerceIn(0, h),
                                (pt.tx + tb.right / pt.upScale).toInt().coerceIn(0, w),
                                (pt.ty + tb.bottom / pt.upScale).toInt().coerceIn(0, h)
                            )
                            if (mapped.width() < 16 || mapped.height() < 16) continue
                            val dup = merged.any { computeRectIoU(it.box, mapped) > 0.34f }
                            if (!dup) {
                                // Map landmark từ hệ tọa độ tile về hệ tọa độ ảnh gốc fullBmp; KHÔNG truyền raw tile Face `tf`
                                val k5 = mapFaceLandmarksToKps5(tf, pt.tx.toFloat(), pt.ty.toFloat(), pt.upScale)
                                merged.add(DetectedFaceRef(mapped, null, k5))
                            }
                        }
                    }
                }
            } finally {
                for (pt in pendingTiles) {
                    try { pt.upBmp?.recycle() } catch (_: Throwable) {}
                    try { pt.tileBmp.recycle() } catch (_: Throwable) {}
                }
            }
        }
        return merged.sortedByDescending { it.box.width() * it.box.height() }.take(45)
    }

    /**
     * Thuật toán Hungarian (Kuhn-Munkres) tìm phép ghép 1-1 tối đa tổng trọng số trong O(N^2 * M).
     * Với N <= 45 khuôn mặt trong ảnh lớp, thời gian chạy < 0.5ms.
     */
    private fun solveHungarianMaxWeight(weights: Array<DoubleArray>, n: Int, m: Int): IntArray {
        val u = DoubleArray(n + 1)
        val v = DoubleArray(m + 1)
        val p = IntArray(m + 1)
        val way = IntArray(m + 1)
        for (i in 1..n) {
            p[0] = i
            var j0 = 0
            val minv = DoubleArray(m + 1) { Double.POSITIVE_INFINITY }
            val used = BooleanArray(m + 1)
            var guardSteps = 0
            do {
                if (++guardSteps > m + 2) break
                used[j0] = true
                val i0 = p[j0]
                var delta = Double.POSITIVE_INFINITY
                var j1 = 0
                for (j in 1..m) {
                    if (!used[j]) {
                        val cur = -weights[i0 - 1][j - 1] - u[i0] - v[j]
                        if (cur < minv[j]) {
                            minv[j] = cur
                            way[j] = j0
                        }
                        if (minv[j] < delta) {
                            delta = minv[j]
                            j1 = j
                        }
                    }
                }
                for (j in 0..m) {
                    if (used[j]) {
                        u[p[j]] += delta
                        v[j] -= delta
                    } else {
                        minv[j] -= delta
                    }
                }
                j0 = j1
            } while (p[j0] != 0)
            do {
                val j1 = way[j0]
                p[j0] = p[j1]
                j0 = j1
            } while (j0 != 0)
        }
        val ans = IntArray(n) { -1 }
        for (j in 1..m) {
            if (p[j] in 1..n) {
                ans[p[j] - 1] = j - 1
            }
        }
        return ans
    }

    private fun buildOverlayFacesForVecs(
        faces: List<DetectedFaceRef>,
        faceVecsList: List<MutableMap<String, FloatArray>>
    ): Triple<List<OverlayFace>, Int, Int> {
        val n = faces.size
        val isCertainArr = BooleanArray(n)
        val candsArr = Array<List<CandidateMatch>>(n) { emptyList() }
        val scoreArr = FloatArray(n) { -1f }

        if (students.isNotEmpty()) {
            for (i in 0 until n) {
                val vecs = faceVecsList[i]
                if (vecs.isNotEmpty()) {
                    val fMinDim = min(faces[i].box.width(), faces[i].box.height())
                    val (cert, topList, topScore) = matchTopCandidatesMulti(vecs, faceMinDim = fMinDim)
                    isCertainArr[i] = cert
                    candsArr[i] = topList
                    scoreArr[i] = topScore
                }
            }

            // Bước 1: Tự nhận diện Lớp chiếm ưu thế (Dominant-Class Prior) khi đang quét chế độ Toàn trường
            var dominantClass = ""
            if (classFilter.isEmpty() && n >= 5) {
                val classCounts = HashMap<String, Int>()
                var totalCertain = 0
                for (i in 0 until n) {
                    if (isCertainArr[i]) {
                        val lop = candsArr[i].firstOrNull()?.lop?.trim().orEmpty()
                        if (lop.isNotEmpty() && !isTeacherClass(lop)) {
                            classCounts[lop] = (classCounts[lop] ?: 0) + 1
                            totalCertain++
                        }
                    }
                }
                val topClassEntry = classCounts.maxByOrNull { it.value }
                if (topClassEntry != null && topClassEntry.value >= 4 &&
                    topClassEntry.value.toFloat() >= totalCertain.toFloat() * 0.65f
                ) {
                    dominantClass = topClassEntry.key
                    // Chấm lại các mặt chưa chắc chắn với ưu tiên lớp chiếm ưu thế để cứu mặt bàn cuối
                    for (i in 0 until n) {
                        if (isCertainArr[i] || faceVecsList[i].isEmpty()) continue
                        val fMinDim = min(faces[i].box.width(), faces[i].box.height())
                        val (cert, topList, topScore) = matchTopCandidatesMulti(
                            faceVecsList[i],
                            faceMinDim = fMinDim,
                            dominantClass = dominantClass
                        )
                        isCertainArr[i] = cert
                        candsArr[i] = topList
                        scoreArr[i] = topScore
                    }
                }
            }

            // Bước 2: Ghép cặp 1-1 tối ưu toàn cục bằng thuật toán Hungarian (Kuhn-Munkres, < 0.5ms cho <= 45 mặt)
            if (n >= 2) {
                val poolList = Array<List<CandidateMatch>>(n) { emptyList() }
                val activeRows = ArrayList<Int>(n)
                val studentKeyToCol = LinkedHashMap<String, Int>()
                val colToCand = ArrayList<CandidateMatch>()

                for (i in 0 until n) {
                    if (faceVecsList[i].isEmpty()) continue
                    val fMinDim = min(faces[i].box.width(), faces[i].box.height())
                    val (_, topK, _) = matchTopCandidatesMulti(
                        faceVecsList[i],
                        faceMinDim = fMinDim,
                        dominantClass = dominantClass,
                        maxCandidates = 8
                    )
                    if (topK.isNotEmpty()) {
                        poolList[i] = topK
                        activeRows.add(i)
                        for (c in topK) {
                            val k = studentUniqueKey(c.hoTen, c.lop)
                            if (k !in studentKeyToCol) {
                                studentKeyToCol[k] = colToCand.size
                                colToCand.add(c)
                            }
                        }
                    }
                }

                val numRows = activeRows.size
                val numCols = colToCand.size
                if (numRows >= 2 && numCols >= 1) {
                    // Mở rộng thêm numRows cột "không gán" (trọng số 0) để Hungarian luôn có lời giải hợp lệ ngay cả khi numCols < numRows
                    val totalCols = numCols + numRows
                    val weights = Array(numRows) { DoubleArray(totalCols) { 0.0 } }
                    for (r in 0 until numRows) {
                        val faceIdx = activeRows[r]
                        for (c in poolList[faceIdx]) {
                            val col = studentKeyToCol[studentUniqueKey(c.hoTen, c.lop)] ?: continue
                            if (c.score.isFinite() && c.score >= 0.56f) {
                                // Thưởng nhẹ trọng số cho ca chắc chắn để ưu tiên giữ chắc chắn khi tổng điểm xấp xỉ
                                val bonus = if (isCertainArr[faceIdx] && c == poolList[faceIdx].first()) 0.08 else 0.0
                                weights[r][col] = c.score.toDouble() + bonus
                            }
                        }
                    }

                    val assignment = solveHungarianMaxWeight(weights, numRows, totalCols)
                    val claimedKeys = HashSet<String>(numRows)
                    for (r in 0 until numRows) {
                        val faceIdx = activeRows[r]
                        val assignedCol = assignment[r]
                        if (assignedCol in 0 until numCols && weights[r][assignedCol] > 0.0) {
                            val assignedBase = colToCand[assignedCol]
                            val assignedKey = studentUniqueKey(assignedBase.hoTen, assignedBase.lop)
                            claimedKeys.add(assignedKey)
                            val matchedCand = poolList[faceIdx].firstOrNull {
                                studentUniqueKey(it.hoTen, it.lop) == assignedKey
                            } ?: continue
                            val altCands = poolList[faceIdx].filter {
                                studentUniqueKey(it.hoTen, it.lop) != assignedKey
                            }
                            val secondScore = altCands.firstOrNull()?.score ?: 0f
                            val margin = matchedCand.score - secondScore
                            val fMinDim = min(faces[faceIdx].box.width(), faces[faceIdx].box.height())

                            val finalList = mutableListOf(matchedCand)
                            for (alt in altCands.take(2)) {
                                if (alt.score >= 0.54f && (matchedCand.score - alt.score) <= 0.16f) {
                                    finalList.add(alt)
                                }
                            }
                            candsArr[faceIdx] = finalList
                            scoreArr[faceIdx] = matchedCand.score
                            val wasTop1 = candsArr[faceIdx].isNotEmpty() &&
                                studentUniqueKey(matchedCand.hoTen, matchedCand.lop) ==
                                studentUniqueKey(poolList[faceIdx].first().hoTen, poolList[faceIdx].first().lop)
                            val promoteCertain = (matchedCand.score >= 0.88f && margin >= 0.04f) ||
                                (matchedCand.score >= 0.78f && margin >= 0.07f) ||
                                (fMinDim in 1..72 && matchedCand.score >= 0.72f && margin >= 0.14f)
                            isCertainArr[faceIdx] = if (wasTop1) (isCertainArr[faceIdx] || promoteCertain) else promoteCertain
                        } else {
                            isCertainArr[faceIdx] = false
                            candsArr[faceIdx] = emptyList()
                            scoreArr[faceIdx] = -1f
                        }
                    }
                }
            }
        }

        val results = ArrayList<OverlayFace>(n)
        var certainCount = 0
        var suspectCount = 0
        for (i in 0 until n) {
            val box = faces[i].box
            val isCertain = isCertainArr[i]
            val cands = candsArr[i]
            val bestScore = scoreArr[i]
            if (isCertain) certainCount++
            else if (cands.isNotEmpty()) suspectCount++
            val best = cands.firstOrNull()
            results.add(
                OverlayFace(
                    left = box.left.toFloat(),
                    top = box.top.toFloat(),
                    right = box.right.toFloat(),
                    bottom = box.bottom.toFloat(),
                    hoTen = best?.hoTen,
                    lop = best?.lop,
                    score = bestScore,
                    isCertain = isCertain,
                    candidates = cands,
                    faceIndex = i
                )
            )
        }
        return Triple(results, certainCount, suspectCount)
    }

    /**
     * Tự học mẫu khuôn mặt thực tế an toàn:
     * Chỉ tự lưu khi khuôn mặt rõ (>= 48px), độ tin cậy cực cao (>= 93%, hoặc >= 90% đồng thuận >= 2 mô hình),
     * khác biệt vừa đủ so với mẫu cũ (< 0.96) và cùng người (>= 0.56), tối đa 3 mẫu tự học/mô hình.
     */
    @Synchronized
    private fun autoLearnHighConfidenceFaces(
        overlayFaces: List<OverlayFace>,
        rawFaces: List<DetectedFaceRef>,
        faceVecsList: List<MutableMap<String, FloatArray>>
    ) {
        if (overlayFaces.isEmpty() || students.isEmpty()) return
        val updatesByKey = LinkedHashMap<String, MutableMap<String, MutableList<FloatArray>>>()
        var learnedCount = 0

        for (ov in overlayFaces) {
            if (!ov.isCertain) continue
            val idx = ov.faceIndex
            if (idx !in rawFaces.indices || idx !in faceVecsList.indices) continue
            val box = rawFaces[idx].box
            if (box.width() < 48 || box.height() < 48) continue
            val vecs = faceVecsList[idx]
            if (vecs.isEmpty()) continue
            val minReqScore = if (vecs.size >= 2) 0.90f else 0.93f
            if (ov.score < minReqScore) continue
            val cands = ov.candidates
            if (cands.size >= 2 && (ov.score - cands[1].score) < 0.12f) continue
            val hoTen = ov.hoTen?.takeIf { it.isNotBlank() } ?: continue
            val lop = ov.lop?.takeIf { it.isNotBlank() } ?: continue

            val st = students.firstOrNull {
                it.hoTen.equals(hoTen, ignoreCase = true) && it.lop.equals(lop, ignoreCase = true)
            } ?: continue
            val key = studentUniqueKey(st.hoTen, st.lop)

            for ((mid, vec) in vecs) {
                val primaryVec = st.embs[mid] ?: continue
                if (primaryVec.size != vec.size) continue
                val simPrimary = FaceEmbedder.cosineSimilarity(vec, primaryVec)
                if (simPrimary < 0.56f || simPrimary > 0.96f) continue
                val existingExtras = st.extraEmbs.getOrPut(mid) { mutableListOf() }
                if (existingExtras.size >= 3) continue
                val tooSimilar = existingExtras.any { ev ->
                    ev.size == vec.size && FaceEmbedder.cosineSimilarity(vec, ev) > 0.96f
                }
                if (tooSimilar) continue
                existingExtras.add(vec)
                val modelMap = updatesByKey.getOrPut(key) { LinkedHashMap() }
                modelMap.getOrPut(mid) { mutableListOf() }.add(vec)
                learnedCount++
            }
        }

        if (learnedCount == 0) return
        rebuildFlatStudentIndex()

        val path = embeddingsFilePath
        if (path.isBlank()) return
        Thread({
            try {
                val f = File(path)
                if (!f.exists()) return@Thread
                val rootJson = JSONObject(f.readText(Charsets.UTF_8))
                val arr = rootJson.optJSONArray("items") ?: return@Thread
                var changed = false
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val n = obj.optString("hoTen", "").trim()
                    val l = obj.optString("lop", "").trim()
                    val upd = updatesByKey[studentUniqueKey(n, l)] ?: continue
                    val extraObj = obj.optJSONObject("extraEmbs") ?: JSONObject().also { obj.put("extraEmbs", it) }
                    for ((mid, newVecs) in upd) {
                        val listArr = extraObj.optJSONArray(mid) ?: JSONArray().also { extraObj.put(mid, it) }
                        for (vec in newVecs) {
                            if (listArr.length() >= 3) break
                            val ja = JSONArray()
                            for (v in vec) ja.put(v.toDouble())
                            listArr.put(ja)
                            changed = true
                        }
                    }
                }
                if (changed) {
                    f.writeText(rootJson.toString(), Charsets.UTF_8)
                }
            } catch (_: Throwable) {}
        }, "face-autolearn").apply { isDaemon = true }.start()
    }

    private fun syncFrozenResultsToAttendance(
        results: List<OverlayFace>,
        bmp: Bitmap,
        faceVecsList: List<MutableMap<String, FloatArray>>
    ) {
        if (!attendanceMode || bmp.isRecycled) return
        val nowMs = System.currentTimeMillis()
        val fw = max(1f, bmp.width.toFloat())
        val fh = max(1f, bmp.height.toFloat())
        val fastId = fastPrimaryModel().id
        synchronized(stickyPinLock) {
            for (f in results) {
                val vec = if (f.faceIndex in faceVecsList.indices) {
                    faceVecsList[f.faceIndex][fastId] ?: faceVecsList[f.faceIndex].values.firstOrNull()
                } else null
                val cx = ((f.left + f.right) * 0.5f / fw).coerceIn(0f, 1f)
                val cy = ((f.top + f.bottom) * 0.5f / fh).coerceIn(0f, 1f)
                val wn = ((f.right - f.left) / fw).coerceAtLeast(0.01f)
                val hn = ((f.bottom - f.top) / fh).coerceAtLeast(0.01f)
                if (f.isCertain && !f.hoTen.isNullOrBlank()) {
                    val key = "${f.hoTen.trim().lowercase()}|${(f.lop ?: "").trim().lowercase()}"
                    val existing = pinnedAnchors[key]
                    if (existing != null) {
                        existing.score = max(existing.score, f.score)
                        existing.isLocked = true
                        existing.lastMatchedMs = nowMs
                        existing.lastVisibleMs = nowMs
                    } else {
                        pinnedAnchors[key] = PinnedFaceAnchor(
                            key = key,
                            hoTen = f.hoTen,
                            lop = f.lop ?: "",
                            score = f.score,
                            cx = cx,
                            cy = cy,
                            w = wn,
                            h = hn,
                            lastMatchedMs = nowMs,
                            lastVisibleMs = nowMs,
                            confirmStreak = 3,
                            isLocked = true,
                            scannedAtMs = nowMs
                        )
                    }
                    if (vec != null && unknownCaptures.isNotEmpty()) {
                        unknownCaptures.removeAll { cosineSimVec(it.vec, vec) >= 0.56f }
                    }
                } else if (vec != null && min(f.right - f.left, f.bottom - f.top) >= 24f && unknownCaptures.size < 25) {
                    val alreadySaved = unknownCaptures.any { cosineSimVec(it.vec, vec) >= 0.56f }
                    if (!alreadySaved) {
                        val idx = unknownCaptures.size + 1
                        val path = saveUnknownFaceThumbnail(bmp, f, idx)
                        if (path.isNotEmpty()) {
                            unknownCaptures.add(
                                UnknownFaceCapture(
                                    id = "unk_$idx",
                                    imagePath = path,
                                    vec = vec.copyOf(),
                                    detectedAtMs = nowMs
                                )
                            )
                        }
                    }
                }
            }
        }
        runOnUiThread { updateStickyPinUi() }
    }

    private fun freezeAndAnalyzeBitmap(bmp: Bitmap, isFromGallery: Boolean) {
        val myEpoch = freezeEpoch.incrementAndGet()
        isFrozen.set(true)
        lastFrozenIsFromGallery = isFromGallery
        val oldFrozen = frozenBitmap
        frozenBitmap = bmp
        val imgW = bmp.width
        val imgH = bmp.height

        runOnUiThread {
            previewView.visibility = View.INVISIBLE
            frozenImageView.scaleType = ImageView.ScaleType.FIT_CENTER
            frozenImageView.setImageBitmap(bmp)
            frozenImageView.visibility = View.VISIBLE
            overlayView.resetPhotoTransform()
            cancelAutoZoom(restoreBase = false, setCooldown = false)
            flipBtn.visibility = if (attendanceMode) View.VISIBLE else View.GONE
            farFaceBtn.visibility = View.GONE
            zoomBtn.visibility = View.GONE
            torchBtn.visibility = View.GONE
            savePhotoBtn.visibility = View.VISIBLE
            applyOverlayAndChips(emptyList(), imgW, imgH, true)
            // Không recycle oldFrozen ngay trên UI thread khi cameraExecutor có thể vẫn đang đọc (tránh văng native Skia)
            if (attendanceMode) {
                updateStickyPinUi()
            } else {
                updateActionButtonStyle(
                    captureToggleBtn,
                    if (isFromGallery) "Quay lại camera" else "Tiếp tục quét",
                    Color.parseColor("#059669"),
                    Color.parseColor("#6EE7B7")
                )
            }
            hintText.text = "Đang nhận diện nhanh..."
        }

        val det = accurateDetector ?: fastDetector
        val emb = embedder
        if (det == null || emb == null) return

        val requestedPrimary = fastPrimaryModel()
        val missingPrimaryIndex = students.isNotEmpty() && !flatIndexByModel.containsKey(requestedPrimary.id)
        val liteFallbackModel = allAvailableModels.firstOrNull { it.id == "arcface_mbf" }
        val primary = if (missingPrimaryIndex && requestedPrimary.id != "arcface_mbf" && liteFallbackModel != null && flatIndexByModel.containsKey("arcface_mbf")) {
            liteFallbackModel
        } else {
            requestedPrimary
        }
        val usedLiteFallbackForPro = (primary.id != requestedPrimary.id)
        val primarySpec = FaceEmbedder.ModelSpec(primary.id, primary.filePath)
        val extraModels = if (ensembleMode && activeModels.size > 1) {
            activeModels.filter { it.id != primary.id }
        } else {
            emptyList()
        }

        cameraExecutor.execute {
            try {
                if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                val limited = detectFacesWithSilentZoom(bmp, det)
                if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                val faceVecsList = List(limited.size) { LinkedHashMap<String, FloatArray>() }
                lastFrozenRawFaces = limited
                lastFrozenFaceVecs = faceVecsList
                lastFrozenImgW = imgW
                lastFrozenImgH = imgH

                // Pha 1 siêu nhanh: chạy Batch ONNX (8 mặt/lượt) + đẩy tên lên UI cuốn chiếu ngay sau mỗi lô
                val lockedCertainFaces = BooleanArray(limited.size)
                val batchSize = 8
                if (students.isNotEmpty() && limited.isNotEmpty()) {
                    var start = 0
                    while (start < limited.size) {
                        if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                        val end = min(start + batchSize, limited.size)
                        val batchIndices = ArrayList<Int>(end - start)
                        val batchInputs = ArrayList<FaceEmbedder.BatchFaceInput>(end - start)
                        val zoomFallbackIndices = ArrayList<Int>()
                        for (i in start until end) {
                            val ref = limited[i]
                            val minDim = min(ref.box.width(), ref.box.height())
                            if (ref.kps5 == null && minDim in 14..119) {
                                zoomFallbackIndices.add(i)
                            } else {
                                batchIndices.add(i)
                                batchInputs.add(FaceEmbedder.BatchFaceInput(ref.face, ref.box, ref.kps5))
                            }
                        }
                        if (batchInputs.isNotEmpty()) {
                            val batchVecs = emb.extractBatchEmbeddings(bmp, batchInputs, primarySpec, useFlipTta = false)
                            for (k in batchIndices.indices) {
                                val idx = batchIndices[k]
                                val fastVec = batchVecs.getOrNull(k)
                                if (fastVec != null) {
                                    faceVecsList[idx][primary.id] = fastVec
                                    val (cert1, top1, score1) = matchTopCandidatesMulti(faceVecsList[idx])
                                    val margin1 = if (top1.size >= 2) (score1 - top1[1].score) else 1.0f
                                    if (cert1 && score1 >= 0.62f && margin1 >= 0.10f) {
                                        lockedCertainFaces[idx] = true
                                    }
                                }
                            }
                        }
                        for (idx in zoomFallbackIndices) {
                            if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                            val ref = limited[idx]
                            val fastVec = extractEmbeddingWithSilentZoom(emb, bmp, ref.box, ref.face, primarySpec, false, det, ref.kps5)
                            if (fastVec != null) {
                                faceVecsList[idx][primary.id] = fastVec
                                val (cert1, top1, score1) = matchTopCandidatesMulti(faceVecsList[idx])
                                val margin1 = if (top1.size >= 2) (score1 - top1[1].score) else 1.0f
                                if (cert1 && score1 >= 0.62f && margin1 >= 0.10f) {
                                    lockedCertainFaces[idx] = true
                                }
                            }
                        }
                        // Hiện tên cuốn chiếu ngay sau mỗi lô 8 mặt để người dùng thấy kết quả tức thì
                        if (end < limited.size) {
                            val (streamResults, _, _) = buildOverlayFacesForVecs(limited, faceVecsList)
                            val doneSoFar = end
                            val totalFaces = limited.size
                            runOnUiThread {
                                if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@runOnUiThread
                                applyOverlayAndChips(streamResults, imgW, imgH, true)
                                hintText.text = "Đang nhận diện nhanh ($doneSoFar/$totalFaces)..."
                            }
                        }
                        start = end
                    }
                }

                val (phase1Results, p1Certain, p1Suspect) = buildOverlayFacesForVecs(limited, faceVecsList)
                if (attendanceMode && freezeEpoch.get() == myEpoch && isFrozen.get()) {
                    syncFrozenResultsToAttendance(phase1Results, bmp, faceVecsList)
                }
                val needRefineCount = lockedCertainFaces.count { !it }
                runOnUiThread {
                    if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@runOnUiThread
                    applyOverlayAndChips(phase1Results, imgW, imgH, true)
                    hintText.text = if (extraModels.isNotEmpty() && needRefineCount > 0) {
                        "Đã hiện nhanh • Tinh chỉnh $needRefineCount mặt phân vân bằng ${extraModels.size} mô hình..."
                    } else {
                        when {
                            usedLiteFallbackForPro && (p1Certain > 0 || p1Suspect > 0) -> "Tạm dùng Lite ($p1Certain/${phase1Results.size}) — mở Tra cứu để đồng bộ thêm mẫu ${requestedPrimary.name}"
                            p1Certain > 0 && p1Suspect > 0 -> "Nhận diện chắc chắn $p1Certain, nghi ngờ $p1Suspect — Chạm vào tên để xem"
                            p1Certain > 0 -> "Đã nhận diện $p1Certain/${phase1Results.size} học sinh — Chạm vào tên để mở hồ sơ"
                            p1Suspect > 0 -> "Có $p1Suspect trường hợp nghi ngờ — Chạm vào nhãn cam để chọn gợi ý"
                            phase1Results.isNotEmpty() && faceVecsList.all { it.isEmpty() } -> "⚠️ ${emb.lastLoadError ?: "Chưa nạp được mô hình AI — vui lòng đợi tải xong rồi thử lại"}"
                            phase1Results.isNotEmpty() && missingPrimaryIndex -> "Chưa đồng bộ mẫu cho ${requestedPrimary.name} — hãy mở tab Tra cứu để tự đồng bộ bù"
                            phase1Results.isNotEmpty() -> "Thấy ${phase1Results.size} khuôn mặt nhưng chưa khớp dữ liệu đã đồng bộ"
                            else -> "Không tìm thấy khuôn mặt rõ trong ảnh này"
                        }
                    }
                }

                // Pha 2 (Cascade thông minh theo Batch): bỏ qua mặt đã chắc chắn tuyệt đối ở Pha 1, chỉ chạy Batch cho mặt phân vân
                if (extraModels.isNotEmpty() && needRefineCount > 0 && limited.isNotEmpty() && students.isNotEmpty()) {
                    for ((mIdx, extra) in extraModels.withIndex()) {
                        if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                        val spec = FaceEmbedder.ModelSpec(extra.id, extra.filePath)
                        val uncertainIndices = limited.indices.filter { !lockedCertainFaces[it] }
                        var updatedAny = false
                        // Giới hạn batch = 2 cho mô hình nặng (IR-101/IR-50) để tránh tăng đột biến RAM native gây văng app trên máy 4-6GB RAM
                        val isHeavyPro = extra.id == "adaface_ir101_wf12m" || extra.id == "adaface_ir50_wf4m" || extra.id == "adaface_ir50"
                        val proBatchSize = if (isHeavyPro) 2 else batchSize
                        var uStart = 0
                        while (uStart < uncertainIndices.size) {
                            if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                            val uEnd = min(uStart + proBatchSize, uncertainIndices.size)
                            val chunkIndices = uncertainIndices.subList(uStart, uEnd)
                            val chunkInputs = chunkIndices.map { idx ->
                                val ref = limited[idx]
                                FaceEmbedder.BatchFaceInput(ref.face, ref.box, ref.kps5)
                            }
                            val chunkVecs = emb.extractBatchEmbeddings(bmp, chunkInputs, spec, useFlipTta = false)
                            val ttaIndices = ArrayList<Int>()
                            for (k in chunkIndices.indices) {
                                val idx = chunkIndices[k]
                                val vec1 = chunkVecs.getOrNull(k)
                                if (vec1 != null) {
                                    faceVecsList[idx][extra.id] = vec1
                                    updatedAny = true
                                    val (cNow, tNow, sNow) = matchTopCandidatesMulti(faceVecsList[idx])
                                    val mNow = if (tNow.size >= 2) (sNow - tNow[1].score) else 1.0f
                                    if (cNow && sNow >= 0.62f && mNow >= 0.10f) {
                                        lockedCertainFaces[idx] = true
                                    } else {
                                        ttaIndices.add(idx)
                                    }
                                }
                            }
                            if (ttaIndices.isNotEmpty()) {
                                if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                                val ttaInputs = ttaIndices.map { idx ->
                                    val ref = limited[idx]
                                    FaceEmbedder.BatchFaceInput(ref.face, ref.box, ref.kps5)
                                }
                                val ttaVecs = emb.extractBatchEmbeddings(bmp, ttaInputs, spec, useFlipTta = true)
                                for (k in ttaIndices.indices) {
                                    val vecTta = ttaVecs.getOrNull(k)
                                    if (vecTta != null) {
                                        faceVecsList[ttaIndices[k]][extra.id] = vecTta
                                        updatedAny = true
                                    }
                                }
                            }
                            if (updatedAny && uEnd < uncertainIndices.size) {
                                val (streamRefined, _, _) = buildOverlayFacesForVecs(limited, faceVecsList)
                                val doneU = uEnd
                                val totalU = uncertainIndices.size
                                runOnUiThread {
                                    if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@runOnUiThread
                                    applyOverlayAndChips(streamRefined, imgW, imgH, true)
                                    hintText.text = "Đang tinh chỉnh ${extra.name} ($doneU/$totalU)..."
                                }
                            }
                            uStart = uEnd
                        }
                        if (!updatedAny) continue
                        if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@execute
                        val (refinedResults, rCertain, rSuspect) = buildOverlayFacesForVecs(limited, faceVecsList)
                        val isLast = (mIdx == extraModels.lastIndex)
                        runOnUiThread {
                            if (freezeEpoch.get() != myEpoch || !isFrozen.get()) return@runOnUiThread
                            applyOverlayAndChips(refinedResults, imgW, imgH, true)
                            hintText.text = if (!isLast) {
                                "Đã cập nhật thêm ${extra.name} • Đang tinh chỉnh tiếp..."
                            } else {
                                when {
                                    rCertain > 0 && rSuspect > 0 -> "Đã tinh chỉnh (${1 + extraModels.size} mô hình): chắc chắn $rCertain, nghi ngờ $rSuspect"
                                    rCertain > 0 -> "Đã tinh chỉnh (${1 + extraModels.size} mô hình): nhận diện $rCertain/${refinedResults.size} học sinh"
                                    rSuspect > 0 -> "Đã tinh chỉnh (${1 + extraModels.size} mô hình): $rSuspect nghi ngờ — Chạm để chọn"
                                    else -> "Thấy ${refinedResults.size} khuôn mặt nhưng chưa khớp dữ liệu đã đồng bộ"
                                }
                            }
                        }
                    }
                }
                // Tự học an toàn các mẫu mặt rõ, độ tin cậy cực cao (>= 90-93%) để các lần quét sau chuẩn hơn nữa
                if (freezeEpoch.get() == myEpoch && isFrozen.get() && students.isNotEmpty()) {
                    val (finalAutoFaces, _, _) = buildOverlayFacesForVecs(limited, faceVecsList)
                    if (attendanceMode) {
                        syncFrozenResultsToAttendance(finalAutoFaces, bmp, faceVecsList)
                    }
                    autoLearnHighConfidenceFaces(finalAutoFaces, limited, faceVecsList)
                }
            } catch (_: Throwable) {
                runOnUiThread {
                    if (freezeEpoch.get() == myEpoch && isFrozen.get()) {
                        hintText.text = "Không thể phân tích ảnh này"
                    }
                }
            }
        }
    }

    private fun isTeacherClass(lop: String): Boolean {
        val l = lop.trim().lowercase()
        return l == "giáo viên" || l == "giao vien" || l == "gv"
    }

    private fun filterStudentsByClass(source: List<StudentEntry>, filterLop: String): List<StudentEntry> {
        val fl = filterLop.trim().lowercase()
        if (fl.isEmpty() || fl == "all") return source
        if (isTeacherClass(fl)) return source.filter { isTeacherClass(it.lop) }
        return source.filter { !isTeacherClass(it.lop) && it.lop.trim().lowercase() == fl }
    }

    private fun updateClassFilterLabels() {
        val modelTag = if (activeModels.size > 1 && ensembleMode) {
            " • ${activeModels.size} mô hình"
        } else {
            " • ${activeModels.first().name}"
        }
        val filterTag = when {
            classFilter.isEmpty() || classFilter.equals("ALL", ignoreCase = true) -> ""
            isTeacherClass(classFilter) -> " • Giáo viên"
            else -> " • Lớp $classFilter"
        }
        if (::statusLabel.isInitialized) {
            statusLabel.text = "Nhận diện (${students.size}$filterTag)$modelTag"
        }
        if (::classToggleBtn.isInitialized) {
            classToggleBtn.visibility = if (allStudents.isNotEmpty()) View.VISIBLE else View.GONE
            classToggleBtn.text = when {
                classFilter.isEmpty() || classFilter.equals("ALL", ignoreCase = true) -> "🏫 Toàn trường ▾"
                isTeacherClass(classFilter) -> "👨‍🏫 Giáo viên ▾"
                else -> "🏫 $classFilter ▾"
            }
        }
    }

    private fun compareClassNameNatural(a: String, b: String): Int {
        val da = a.takeWhile { it.isDigit() }.toIntOrNull()
        val db = b.takeWhile { it.isDigit() }.toIntOrNull()
        if (da != null && db != null && da != db) return da.compareTo(db)
        return a.compareTo(b, ignoreCase = true)
    }

    private fun showClassPickerDialog() {
        if (allStudents.isEmpty()) {
            Toast.makeText(this, "Chưa có dữ liệu khuôn mặt", Toast.LENGTH_SHORT).show()
            return
        }
        val countsByClass = LinkedHashMap<String, Int>()
        val canonicalNames = HashMap<String, String>()
        var teacherCount = 0
        var studentOnlyCount = 0
        for (st in allStudents) {
            val rawLop = st.lop.trim()
            if (isTeacherClass(rawLop)) {
                teacherCount++
                continue
            }
            studentOnlyCount++
            if (rawLop.isEmpty()) continue
            val key = rawLop.lowercase()
            val disp = canonicalNames.getOrPut(key) { rawLop }
            countsByClass[disp] = (countsByClass[disp] ?: 0) + 1
        }
        val sortedClasses = countsByClass.keys.sortedWith { a, b -> compareClassNameNatural(a, b) }
        val labels = mutableListOf<String>()
        val values = mutableListOf<String>()

        val isAll = classFilter.isEmpty() || classFilter.equals("ALL", ignoreCase = true)
        val allSummary = if (teacherCount > 0) {
            "Toàn trường ($studentOnlyCount HS + $teacherCount GV)"
        } else {
            "Toàn trường (${allStudents.size} HS)"
        }
        labels.add((if (isAll) "✓ " else "   ") + allSummary)
        values.add("")
        if (teacherCount > 0) {
            val isTeacherCur = !isAll && isTeacherClass(classFilter)
            labels.add((if (isTeacherCur) "✓ " else "   ") + "👨‍🏫 Giáo viên ($teacherCount GV)")
            values.add("Giáo viên")
        }
        for (cls in sortedClasses) {
            val isCur = !isAll && classFilter.equals(cls, ignoreCase = true)
            val cnt = countsByClass[cls] ?: 0
            labels.add((if (isCur) "✓ " else "   ") + "Lớp $cls ($cnt HS)")
            values.add(cls)
        }

        AlertDialog.Builder(this)
            .setTitle("Chọn đối tượng / lớp nhận diện")
            .setItems(labels.toTypedArray()) { _, which ->
                if (which in values.indices) {
                    classFilter = values[which]
                    if (attendanceMode && classFilter.isNotEmpty() && !isTeacherClass(classFilter)) {
                        attendanceClassName = classFilter
                    }
                    students = filterStudentsByClass(allStudents, classFilter)
                    rebuildFlatStudentIndex()
                    synchronized(stickyPinLock) {
                        liveTracks.clear()
                        pinnedAnchors.clear()
                        unknownCaptures.clear()
                        unknownTrackHits.clear()
                        asyncRecogCache.clear()
                    }
                    updateStickyPinUi()
                    updateClassFilterLabels()
                    if (isFrozen.get()) {
                        val bmp = frozenBitmap
                        if (bmp != null && !bmp.isRecycled) {
                            freezeAndAnalyzeBitmap(bmp, isFromGallery = lastFrozenIsFromGallery)
                        } else if (lastFrozenRawFaces.isNotEmpty()) {
                            recomputeFrozenOverlay()
                        }
                    }
                    val msg = when {
                        classFilter.isEmpty() -> if (teacherCount > 0) "Đang nhận diện Toàn trường ($studentOnlyCount HS + $teacherCount GV)" else "Đang nhận diện Toàn trường (${students.size} HS)"
                        isTeacherClass(classFilter) -> "Đang nhận diện Giáo viên (${students.size} GV)"
                        else -> "Đang lọc Lớp $classFilter (${students.size} HS)"
                    }
                    Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
                }
            }
            .setNegativeButton("Đóng", null)
            .show()
    }

    private fun loadStudentEmbeddings(filePath: String, filterLop: String): List<StudentEntry> {
        if (filePath.isBlank()) return emptyList()
        val f = File(filePath)
        if (!f.exists()) return emptyList()
        val out = mutableListOf<StudentEntry>()
        try {
            val root = JSONObject(f.readText(Charsets.UTF_8))
            val arr = root.optJSONArray("items") ?: return emptyList()
            val filterLower = filterLop.lowercase()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val hoTen = obj.optString("hoTen", "").trim()
                val lop = obj.optString("lop", "").trim()
                val photoUrl = obj.optString("photoUrl", "").trim().lowercase()
                if (hoTen.isEmpty()) continue
                if (photoUrl.contains("no-avatar") || photoUrl.contains("no_avatar") || photoUrl.contains("default_avatar") || photoUrl.contains("default-avatar") || photoUrl.contains("placeholder")) continue
                if (filterLower.isNotEmpty() && filterLower != "all" && lop.lowercase() != filterLower) {
                    continue
                }
                val embsMap = HashMap<String, FloatArray>()
                val embsObj = obj.optJSONObject("embs")
                if (embsObj != null) {
                    val keys = embsObj.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        val a = embsObj.optJSONArray(k) ?: continue
                        if (a.length() < 32) continue
                        val vec = FloatArray(a.length())
                        for (j in 0 until a.length()) {
                            vec[j] = a.optDouble(j, 0.0).toFloat()
                        }
                        embsMap[k] = FaceEmbedder.l2Normalize(vec)
                    }
                }
                embsMap.remove("facenet_512")
                val extraMap = HashMap<String, MutableList<FloatArray>>()
                val extraObj = obj.optJSONObject("extraEmbs")
                if (extraObj != null) {
                    val eKeys = extraObj.keys()
                    while (eKeys.hasNext()) {
                        val k = eKeys.next()
                        val samplesArr = extraObj.optJSONArray(k) ?: continue
                        val list = mutableListOf<FloatArray>()
                        for (sIdx in 0 until samplesArr.length()) {
                            val va = samplesArr.optJSONArray(sIdx) ?: continue
                            if (va.length() < 32) continue
                            val vec = FloatArray(va.length())
                            for (j in 0 until va.length()) {
                                vec[j] = va.optDouble(j, 0.0).toFloat()
                            }
                            list.add(FaceEmbedder.l2Normalize(vec))
                        }
                        if (list.isNotEmpty()) extraMap[k] = list
                    }
                }
                if (embsMap.isNotEmpty()) {
                    out.add(StudentEntry(hoTen, lop, embsMap, extraMap))
                }
            }
        } catch (_: Throwable) {}
        return out
    }



    private fun startCamera() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            try {
                cameraProvider = future.get()
                cameraStarted = true
                bindCameraUseCases()
            } catch (_: Throwable) {
                Toast.makeText(this, "Không thể mở camera trên thiết bị này", Toast.LENGTH_LONG).show()
            }
        }, ContextCompat.getMainExecutor(this))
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
        if (::topContainerRef.isInitialized) {
            topContainerRef.setPadding(dp(8f), dp(if (isLand) 10f else 34f), dp(8f), dp(4f))
        }
        val rot = currentDisplayRotation()
        try { previewUseCase?.targetRotation = rot } catch (_: Throwable) {}
        try { analysisUseCase?.targetRotation = rot } catch (_: Throwable) {}
        synchronized(liveTracks) { liveTracks.clear() }
        try { imageCaptureUseCase?.targetRotation = rot } catch (_: Throwable) {}
        if (!isFrozen.get()) {
            applyOverlayAndChips(emptyList(), 1, 1, true)
        } else {
            overlayView.post { overlayView.invalidate() }
        }
    }

    @Suppress("DEPRECATION")
    private fun bindCameraUseCases() {
        val provider = cameraProvider ?: return
        val displayRot = currentDisplayRotation()
        val sideCams = provider.availableCameraInfos.filter { it.lensFacing == lensFacing }
        val selector = if (sideCams.isNotEmpty()) {
            val idx = selectedCameraIndex.coerceIn(0, sideCams.lastIndex)
            selectedCameraIndex = idx
            val targetCam = sideCams[idx]
            CameraSelector.Builder().addCameraFilter { infos ->
                val matched = infos.filter { it == targetCam }
                if (matched.isNotEmpty()) matched else infos.take(1)
            }.build()
        } else {
            CameraSelector.Builder().requireLensFacing(lensFacing).build()
        }

        val preview = Preview.Builder()
            .setTargetAspectRatio(AspectRatio.RATIO_4_3)
            .setTargetRotation(displayRot)
            .build().also {
                it.setSurfaceProvider(previewView.surfaceProvider)
            }

        val analysis = ImageAnalysis.Builder()
            .setTargetAspectRatio(AspectRatio.RATIO_4_3)
            .setTargetRotation(displayRot)
            .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .build()

        val capture = ImageCapture.Builder()
            .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
            .setTargetAspectRatio(AspectRatio.RATIO_4_3)
            .setTargetRotation(displayRot)
            .build()

        previewUseCase = preview
        analysisUseCase = analysis
        imageCaptureUseCase = capture

        analysis.setAnalyzer(cameraExecutor) { imageProxy ->
            processImageProxy(imageProxy)
        }

        try {
            provider.unbindAll()
            boundCamera = provider.bindToLifecycle(this, selector, preview, analysis, capture)
            refreshHardwareCameraFov()
            applyCameraZoom(currentZoomRatio)
        } catch (_: Throwable) {
            // Fallback an toàn sang YUV_420_888 nếu thiết bị không hỗ trợ RGBA_8888 song song Preview + Capture
            try {
                val yuvAnalysis = ImageAnalysis.Builder()
                    .setTargetAspectRatio(AspectRatio.RATIO_4_3)
                    .setTargetRotation(displayRot)
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .build()
                analysisUseCase = yuvAnalysis
                yuvAnalysis.setAnalyzer(cameraExecutor) { imageProxy ->
                    processImageProxy(imageProxy)
                }
                provider.unbindAll()
                boundCamera = provider.bindToLifecycle(this, selector, preview, yuvAnalysis, capture)
                refreshHardwareCameraFov()
                applyCameraZoom(currentZoomRatio)
            } catch (_: Throwable) {}
        }
    }

    private fun processImageProxy(imageProxy: ImageProxy) {
        if (isFrozen.get()) {
            imageProxy.close()
            return
        }
        val wantCapture = captureRequested.compareAndSet(true, false)
        val now = System.currentTimeMillis()
        val fastId = fastPrimaryModel().id
        val isHeavyLive = fastId == "adaface_ir101_wf12m" || fastId == "adaface_ir50_wf4m" || fastId == "adaface_ir50" || fastId == "adaface_ir18_wf4m" || fastId == "arcface_r50" || fastId == "arcface_r100" || fastId == "auraface_v1"
        val frameGap = when {
            scrfdDetectorPath.isNotEmpty() -> 40L
            lastFrameAllOnnxSkipped -> 45L
            isHeavyLive -> 240L
            else -> 48L
        }
        if (!wantCapture && (now - lastFrameMs < frameGap || !isProcessing.compareAndSet(false, true))) {
            imageProxy.close()
            return
        }
        if (wantCapture && !isProcessing.compareAndSet(false, true)) {
            captureRequested.set(true)
            imageProxy.close()
            return
        }
        lastFrameMs = now

        val det = fastDetector
        val emb = embedder
        if (det == null || emb == null) {
            isProcessing.set(false)
            imageProxy.close()
            return
        }

        val uprightBmp = try {
            imageProxyToUprightBitmap(imageProxy, lensFacing == CameraSelector.LENS_FACING_FRONT)
        } catch (_: Throwable) {
            null
        }
        imageProxy.close()

        if (uprightBmp == null) {
            isProcessing.set(false)
            return
        }

        if (wantCapture) {
            isProcessing.set(false)
            freezeAndAnalyzeBitmap(uprightBmp, isFromGallery = false)
            return
        }

        val imgW = uprightBmp.width
        val imgH = uprightBmp.height
        val captureGyroX: Float
        val captureGyroY: Float
        synchronized(stickyPinLock) {
            captureGyroX = totalGyroX
            captureGyroY = totalGyroY
        }

        // Nếu đã có SCRFD-10G -> quét camera trực tiếp bằng SCRFD (320x320, ~25ms) + Batch ONNX cho tối đa 6 mặt
        if (scrfdDetectorPath.isNotEmpty()) {
            try {
                val scrfdFaces = emb.detectFacesScrfd(
                    uprightBmp,
                    scrfdDetectorPath,
                    scrfdDetectorId.ifEmpty { "scrfd_10g" },
                    scoreThresh = 0.45f,
                    nmsThresh = 0.40f,
                    inSize = 320
                )
                val results = mutableListOf<OverlayFace>()
                val limited = scrfdFaces.sortedByDescending { it.box.width() * it.box.height() }.take(6)
                val frameNow = System.currentTimeMillis()
                val validIdx = ArrayList<Int>(limited.size)
                val batchInputs = ArrayList<FaceEmbedder.BatchFaceInput>(limited.size)
                for (i in limited.indices) {
                    val box = limited[i].box
                    if (min(box.width(), box.height()) < 18) {
                        results.add(
                            OverlayFace(
                                left = box.left.toFloat(),
                                top = box.top.toFloat(),
                                right = box.right.toFloat(),
                                bottom = box.bottom.toFloat(),
                                hoTen = null,
                                lop = null,
                                score = -1f,
                                qualityHint = "Đưa lại gần hơn"
                            )
                        )
                    } else if (students.isNotEmpty()) {
                        val ultraPinned = findUltraCertainPinnedAnchorForBox(box, imgW, imgH, frameNow, captureGyroX, captureGyroY)
                        if (ultraPinned != null) {
                            results.add(
                                OverlayFace(
                                    left = box.left.toFloat(),
                                    top = box.top.toFloat(),
                                    right = box.right.toFloat(),
                                    bottom = box.bottom.toFloat(),
                                    hoTen = ultraPinned.hoTen,
                                    lop = ultraPinned.lop,
                                    score = ultraPinned.score,
                                    isCertain = true,
                                    candidates = listOf(CandidateMatch(ultraPinned.hoTen, ultraPinned.lop, ultraPinned.score)),
                                    isPinned = true
                                )
                            )
                        } else {
                            validIdx.add(i)
                            batchInputs.add(FaceEmbedder.BatchFaceInput(null, box, limited[i].kps5))
                        }
                    } else {
                        results.add(
                            OverlayFace(
                                left = box.left.toFloat(),
                                top = box.top.toFloat(),
                                right = box.right.toFloat(),
                                bottom = box.bottom.toFloat(),
                                hoTen = null,
                                lop = null,
                                score = -1f
                            )
                        )
                    }
                }
                val rawPairs = ArrayList<Pair<OverlayFace, FloatArray?>>(results.size + validIdx.size)
                for (rf in results) rawPairs.add(Pair(rf, null))

                // Đọc kết quả nhận diện mới nhất từ Luồng 2 (recogExecutor) mà không chặn Luồng 1
                val cachedSnapshot: List<AsyncRecogResult> = synchronized(stickyPinLock) {
                    asyncRecogCache.removeAll { frameNow - it.tsMs > 1200L }
                    ArrayList(asyncRecogCache)
                }
                val needAsyncInputs = ArrayList<FaceEmbedder.BatchFaceInput>(batchInputs.size)
                val needAsyncBoxes = ArrayList<Rect>(batchInputs.size)

                for (k in validIdx.indices) {
                    val box = limited[validIdx[k]].box
                    val nCx = box.exactCenterX() / imgW.coerceAtLeast(1).toFloat()
                    val nCy = box.exactCenterY() / imgH.coerceAtLeast(1).toFloat()
                    val nW = box.width().toFloat() / imgW.coerceAtLeast(1).toFloat()
                    val nH = box.height().toFloat() / imgH.coerceAtLeast(1).toFloat()
                    val diag = kotlin.math.hypot(nW.toDouble(), nH.toDouble()).toFloat().coerceAtLeast(0.05f)
                    var bestCached: AsyncRecogResult? = null
                    var bestDist = Float.MAX_VALUE
                    for (cr in cachedSnapshot) {
                        val d = kotlin.math.hypot((cr.cx - nCx).toDouble(), (cr.cy - nCy).toDouble()).toFloat()
                        if (d < diag * 0.72f && d < bestDist) {
                            bestDist = d
                            bestCached = cr
                        }
                    }
                    if (bestCached != null) {
                        rawPairs.add(
                            Pair(
                                OverlayFace(
                                    left = box.left.toFloat(),
                                    top = box.top.toFloat(),
                                    right = box.right.toFloat(),
                                    bottom = box.bottom.toFloat(),
                                    hoTen = bestCached.hoTen,
                                    lop = bestCached.lop,
                                    score = bestCached.score,
                                    isCertain = bestCached.isCertain,
                                    candidates = bestCached.candidates
                                ),
                                bestCached.vec
                            )
                        )
                        // Nếu đã có kết quả tươi < 280ms thì chưa cần đẩy lại sang Luồng 2
                        if (frameNow - bestCached.tsMs > 280L) {
                            needAsyncInputs.add(batchInputs[k])
                            needAsyncBoxes.add(Rect(box))
                        }
                    } else {
                        rawPairs.add(
                            Pair(
                                OverlayFace(
                                    left = box.left.toFloat(),
                                    top = box.top.toFloat(),
                                    right = box.right.toFloat(),
                                    bottom = box.bottom.toFloat(),
                                    hoTen = null,
                                    lop = null,
                                    score = -1f
                                ),
                                null
                            )
                        )
                        needAsyncInputs.add(batchInputs[k])
                        needAsyncBoxes.add(Rect(box))
                    }
                }

                // Đẩy các mặt chưa có tên sang Luồng 2 (recogExecutor) chạy song song bất đồng bộ
                if (needAsyncInputs.isNotEmpty() && isRecogBusy.compareAndSet(false, true)) {
                    val bmpCopy = try { uprightBmp.copy(Bitmap.Config.ARGB_8888, false) } catch (_: Throwable) { null }
                    if (bmpCopy != null) {
                        val fastModel = fastPrimaryModel()
                        val fastSpec = FaceEmbedder.ModelSpec(fastModel.id, fastModel.filePath)
                        val snapW = imgW.coerceAtLeast(1).toFloat()
                        val snapH = imgH.coerceAtLeast(1).toFloat()
                        try {
                          recogExecutor.execute {
                            try {
                                if (!isFrozen.get() && !isFinishing && !isDestroyed) {
                                    val batchVecs = emb.extractBatchEmbeddings(bmpCopy, needAsyncInputs, fastSpec, useFlipTta = false)
                                    val doneNow = System.currentTimeMillis()
                                    val freshList = ArrayList<AsyncRecogResult>(needAsyncBoxes.size)
                                    for (j in needAsyncBoxes.indices) {
                                        val b = needAsyncBoxes[j]
                                        val vec = batchVecs.getOrNull(j)
                                        var isCertain = false
                                        var cands: List<CandidateMatch> = emptyList()
                                        var bestScore = -1f
                                        if (vec != null) {
                                            val smoothed = synchronized(stickyPinLock) {
                                                smoothLiveEmbeddings(b, mapOf(fastModel.id to vec), doneNow)
                                            }
                                            val (cert, topList, topScore) = matchTopCandidatesMulti(smoothed, faceMinDim = min(b.width(), b.height()))
                                            isCertain = cert
                                            cands = topList
                                            bestScore = topScore
                                        }
                                        val best = cands.firstOrNull()
                                        freshList.add(
                                            AsyncRecogResult(
                                                cx = b.exactCenterX() / snapW,
                                                cy = b.exactCenterY() / snapH,
                                                w = b.width().toFloat() / snapW,
                                                h = b.height().toFloat() / snapH,
                                                hoTen = best?.hoTen,
                                                lop = best?.lop,
                                                score = bestScore,
                                                isCertain = isCertain,
                                                candidates = cands,
                                                vec = vec,
                                                tsMs = doneNow
                                            )
                                        )
                                    }
                                    // Quét xa ngầm (Silent ROI): cắt phóng to cục bộ trên frame gốc cho mặt xa chưa chốt tên
                                    val ffMode = liveFarFaceMode
                                    if ((ffMode == FAR_FACE_SILENT_ROI || ffMode == FAR_FACE_BOTH) &&
                                        scrfdDetectorPath.isNotEmpty() &&
                                        (doneNow - lastSilentRoiMs >= 650L)
                                    ) {
                                        val smallPxThresh = max((snapW * 0.095f).toInt(), 56)
                                        val farIndices = ArrayList<Int>(2)
                                        for (j in freshList.indices) {
                                            val b = needAsyncBoxes[j]
                                            val fr = freshList[j]
                                            if (!fr.isCertain && min(b.width(), b.height()) < smallPxThresh && min(b.width(), b.height()) >= 14) {
                                                farIndices.add(j)
                                                if (farIndices.size >= 2) break
                                            }
                                        }
                                        if (farIndices.isNotEmpty()) {
                                            lastSilentRoiMs = doneNow
                                            for (fi in farIndices) {
                                                if (isFrozen.get() || isFinishing || isDestroyed) break
                                                val b = needAsyncBoxes[fi]
                                                val maxSide = max(b.width(), b.height()).coerceAtLeast(24)
                                                val halfRoi = (maxSide * 2.2f).toInt().coerceIn(88, min(bmpCopy.width, bmpCopy.height) / 2)
                                                val rx = (b.centerX() - halfRoi).coerceIn(0, (bmpCopy.width - 64).coerceAtLeast(0))
                                                val ry = (b.centerY() - halfRoi).coerceIn(0, (bmpCopy.height - 64).coerceAtLeast(0))
                                                val rw = (halfRoi * 2).coerceAtMost(bmpCopy.width - rx)
                                                val rh = (halfRoi * 2).coerceAtMost(bmpCopy.height - ry)
                                                if (rw >= 64 && rh >= 64) {
                                                    var roiBmp: Bitmap? = null
                                                    try {
                                                        roiBmp = Bitmap.createBitmap(bmpCopy, rx, ry, rw, rh)
                                                        val roiFaces = emb.detectFacesScrfd(
                                                            roiBmp,
                                                            scrfdDetectorPath,
                                                            scrfdDetectorId.ifEmpty { "scrfd_10g" },
                                                            scoreThresh = 0.36f,
                                                            nmsThresh = 0.40f,
                                                            inSize = 320
                                                        )
                                                        var bestRoiFace: FaceEmbedder.ScrfdFace? = null
                                                        var bestDistPx = Float.MAX_VALUE
                                                        for (rf in roiFaces) {
                                                            val fCx = rf.box.exactCenterX() + rx
                                                            val fCy = rf.box.exactCenterY() + ry
                                                            val d = hypot((fCx - b.exactCenterX()).toDouble(), (fCy - b.exactCenterY()).toDouble()).toFloat()
                                                            if (d < maxSide * 0.9f && d < bestDistPx) {
                                                                bestDistPx = d
                                                                bestRoiFace = rf
                                                            }
                                                        }
                                                        if (bestRoiFace != null) {
                                                            val fullBox = Rect(
                                                                bestRoiFace.box.left + rx,
                                                                bestRoiFace.box.top + ry,
                                                                bestRoiFace.box.right + rx,
                                                                bestRoiFace.box.bottom + ry
                                                            )
                                                            val fullKps = FloatArray(bestRoiFace.kps5.size)
                                                            var p = 0
                                                            while (p + 1 < fullKps.size) {
                                                                fullKps[p] = bestRoiFace.kps5[p] + rx
                                                                fullKps[p + 1] = bestRoiFace.kps5[p + 1] + ry
                                                                p += 2
                                                            }
                                                            val roiVecs = emb.extractBatchEmbeddings(
                                                                bmpCopy,
                                                                listOf(FaceEmbedder.BatchFaceInput(null, fullBox, fullKps)),
                                                                fastSpec,
                                                                useFlipTta = true
                                                            )
                                                            val roiVec = roiVecs.firstOrNull()
                                                            if (roiVec != null) {
                                                                val smoothed2 = synchronized(stickyPinLock) {
                                                                    smoothLiveEmbeddings(fullBox, mapOf(fastModel.id to roiVec), doneNow)
                                                                }
                                                                val (cert2, topList2, topScore2) = matchTopCandidatesMulti(smoothed2, faceMinDim = min(fullBox.width(), fullBox.height()))
                                                                val prev = freshList[fi]
                                                                if (cert2 || topScore2 > prev.score + 0.015f) {
                                                                    val best2 = topList2.firstOrNull()
                                                                    freshList[fi] = AsyncRecogResult(
                                                                        cx = fullBox.exactCenterX() / snapW,
                                                                        cy = fullBox.exactCenterY() / snapH,
                                                                        w = fullBox.width().toFloat() / snapW,
                                                                        h = fullBox.height().toFloat() / snapH,
                                                                        hoTen = best2?.hoTen,
                                                                        lop = best2?.lop,
                                                                        score = topScore2,
                                                                        isCertain = cert2,
                                                                        candidates = topList2,
                                                                        vec = roiVec,
                                                                        tsMs = doneNow
                                                                    )
                                                                }
                                                            }
                                                        }
                                                    } catch (_: Throwable) {
                                                    } finally {
                                                        try { roiBmp?.recycle() } catch (_: Throwable) {}
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    synchronized(stickyPinLock) {
                                        asyncRecogCache.clear()
                                        asyncRecogCache.addAll(freshList)
                                    }
                                }
                            } catch (_: Throwable) {
                            } finally {
                                try { bmpCopy.recycle() } catch (_: Throwable) {}
                                isRecogBusy.set(false)
                            }
                          }
                        } catch (_: Throwable) {
                            try { bmpCopy.recycle() } catch (_: Throwable) {}
                            isRecogBusy.set(false)
                        }
                    } else {
                        isRecogBusy.set(false)
                    }
                }

                lastFrameAllOnnxSkipped = (limited.isNotEmpty() && batchInputs.isEmpty())
                val finalFaces = reconcileLiveStickyPins(rawPairs, uprightBmp, imgW, imgH, frameNow, captureGyroX, captureGyroY)
                try { uprightBmp.recycle() } catch (_: Throwable) {}
                runOnUiThread {
                    if (!isFrozen.get()) {
                        applyOverlayAndChips(finalFaces, imgW, imgH, true)
                        updateStickyPinUi()
                        maybeHandleLiveAutoZoom(finalFaces, imgW, imgH, frameNow)
                    }
                }
                isProcessing.set(false)
                return
            } catch (_: Throwable) {
                // Fallback mượt sang ML Kit nếu có lỗi tức thời
            }
        }

        if (uprightBmp.isRecycled || isFinishing || isDestroyed) {
            isProcessing.set(false)
            return
        }
        val inputImg = try {
            InputImage.fromBitmap(uprightBmp, 0)
        } catch (_: Throwable) {
            try { uprightBmp.recycle() } catch (_: Throwable) {}
            isProcessing.set(false)
            return
        }

        det.process(inputImg)
            .addOnSuccessListener(cameraExecutor) { faces ->
                val rawPairs = ArrayList<Pair<OverlayFace, FloatArray?>>()
                val limited = faces.sortedByDescending { it.boundingBox.width() * it.boundingBox.height() }.take(4)
                val frameNow = System.currentTimeMillis()
                for (face in limited) {
                    val box = face.boundingBox
                    val tooSmall = min(box.width(), box.height()) < 18
                    val tooTurned = abs(face.headEulerAngleY) > 36f || abs(face.headEulerAngleZ) > 35f
                    if (tooTurned) {
                        continue
                    }
                    if (tooSmall) {
                        rawPairs.add(
                            Pair(
                                OverlayFace(
                                    left = box.left.toFloat(),
                                    top = box.top.toFloat(),
                                    right = box.right.toFloat(),
                                    bottom = box.bottom.toFloat(),
                                    hoTen = null,
                                    lop = null,
                                    score = -1f,
                                    qualityHint = "Đưa lại gần hơn"
                                ),
                                null
                            )
                        )
                        continue
                    }

                    var isCertain = false
                    var cands: List<CandidateMatch> = emptyList()
                    var bestScore = -1f
                    var extractedVec: FloatArray? = null
                    if (students.isNotEmpty()) {
                        val fastModel = fastPrimaryModel()
                        val fastSpec = FaceEmbedder.ModelSpec(fastModel.id, fastModel.filePath)
                        val fastVec = extractEmbeddingWithSilentZoom(
                            emb,
                            uprightBmp,
                            box,
                            face,
                            fastSpec,
                            false,
                            fastDetector
                        )
                        extractedVec = fastVec
                        if (fastVec != null) {
                            val rawVecs = mapOf(fastModel.id to fastVec)
                            val smoothed = smoothLiveEmbeddings(box, rawVecs, frameNow)
                            val (cert, topList, topScore) = matchTopCandidatesMulti(smoothed)
                            isCertain = cert
                            cands = topList
                            bestScore = topScore
                        }
                    }
                    val best = cands.firstOrNull()
                    rawPairs.add(
                        Pair(
                            OverlayFace(
                                left = box.left.toFloat(),
                                top = box.top.toFloat(),
                                right = box.right.toFloat(),
                                bottom = box.bottom.toFloat(),
                                hoTen = best?.hoTen,
                                lop = best?.lop,
                                score = bestScore,
                                isCertain = isCertain,
                                candidates = cands
                            ),
                            extractedVec
                        )
                    )
                }
                lastFrameAllOnnxSkipped = false
                val finalFaces = reconcileLiveStickyPins(rawPairs, uprightBmp, imgW, imgH, frameNow, captureGyroX, captureGyroY)
                try { uprightBmp.recycle() } catch (_: Throwable) {}
                runOnUiThread {
                    if (!isFrozen.get()) {
                        applyOverlayAndChips(finalFaces, imgW, imgH, true)
                        updateStickyPinUi()
                        maybeHandleLiveAutoZoom(finalFaces, imgW, imgH, frameNow)
                    }
                }
                isProcessing.set(false)
            }
            .addOnFailureListener {
                try { uprightBmp.recycle() } catch (_: Throwable) {}
                isProcessing.set(false)
            }
    }

    private fun imageProxyToUprightBitmap(image: ImageProxy, mirrorX: Boolean): Bitmap? {
        val raw = try {
            image.toBitmap()
        } catch (_: Throwable) {
            val nv21 = yuv420888ToNv21(image) ?: return null
            val yuv = YuvImage(nv21, ImageFormat.NV21, image.width, image.height, null)
            val baos = ByteArrayOutputStream()
            yuv.compressToJpeg(Rect(0, 0, image.width, image.height), 85, baos)
            val jpegBytes = baos.toByteArray()
            BitmapFactory.decodeByteArray(jpegBytes, 0, jpegBytes.size)
        } ?: return null

        val rotation = image.imageInfo.rotationDegrees
        if (rotation == 0 && !mirrorX) return raw

        val matrix = Matrix()
        if (rotation != 0) matrix.postRotate(rotation.toFloat())
        if (mirrorX) matrix.postScale(-1f, 1f)
        val transformed = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, matrix, true)
        if (transformed != raw) raw.recycle()
        return transformed
    }

    private fun yuv420888ToNv21(image: ImageProxy): ByteArray? {
        if (image.planes.size < 3) return null
        val w = image.width
        val h = image.height
        val ySize = w * h
        val uvSize = w * h / 4
        val nv21 = ByteArray(ySize + uvSize * 2)

        val yPlane = image.planes[0]
        val uPlane = image.planes[1]
        val vPlane = image.planes[2]

        val yBuf = yPlane.buffer
        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer

        val yRowStride = yPlane.rowStride
        val yPixelStride = yPlane.pixelStride
        var pos = 0
        for (row in 0 until h) {
            var colOffset = row * yRowStride
            for (col in 0 until w) {
                nv21[pos++] = yBuf.get(colOffset)
                colOffset += yPixelStride
            }
        }

        val uvRowStride = vPlane.rowStride
        val uvPixelStride = vPlane.pixelStride
        val uRowStride = uPlane.rowStride
        val uPixelStride = uPlane.pixelStride
        val chromaH = h / 2
        val chromaW = w / 2
        for (row in 0 until chromaH) {
            val vRowStart = row * uvRowStride
            val uRowStart = row * uRowStride
            for (col in 0 until chromaW) {
                nv21[pos++] = vBuf.get(vRowStart + col * uvPixelStride)
                nv21[pos++] = uBuf.get(uRowStart + col * uPixelStride)
            }
        }
        return nv21
    }

    override fun onResume() {
        super.onResume()
        try {
            val g = gyroSensor
            if (g != null) {
                lastGyroTsNs = 0L
                sensorManager?.registerListener(gyroListener, g, SensorManager.SENSOR_DELAY_FASTEST)
            }
        } catch (_: Throwable) {}
        startVsyncGyroLoop()
    }

    override fun onPause() {
        cancelAutoZoom(restoreBase = false, setCooldown = false)
        stopVsyncGyroLoop()
        try { sensorManager?.unregisterListener(gyroListener) } catch (_: Throwable) {}
        super.onPause()
    }

    private fun resetStickyPins() {
        synchronized(stickyPinLock) {
            pinnedAnchors.clear()
            unknownCaptures.clear()
            unknownTrackHits.clear()
            liveTracks.clear()
            asyncRecogCache.clear()
            prevFlowGray = null
            pendingUiGyroDx = 0f
            pendingUiGyroDy = 0f
            hasPrevCaptureGyro = false
            lastFrameAllOnnxSkipped = false
            lastFlowFrameMs = 0L
        }
        updateStickyPinUi()
        if (!isFrozen.get()) {
            overlayView.updateFaces(emptyList(), lastOverlayImgW, lastOverlayImgH, lastOverlayFitCenter)
        }
        Toast.makeText(this, "Đã làm mới danh sách ghim", Toast.LENGTH_SHORT).show()
    }

    private fun updateStickyPinUi() {
        if (isFinishing || isDestroyed || !::captureToggleBtn.isInitialized || !::hintText.isInitialized) return
        val pinnedCount: Int
        val unknownCount: Int
        synchronized(stickyPinLock) {
            pinnedCount = pinnedAnchors.values.count { it.isLocked }
            unknownCount = unknownCaptures.size
        }
        if (attendanceMode) {
            captureToggleBtn.text = "✅ Hoàn tất ($pinnedCount)"
            val rosterPart = if (attendanceRosterCount > 0) "/$attendanceRosterCount" else ""
            val clsPart = if (attendanceClassName.isNotEmpty()) "Lớp $attendanceClassName • " else ""
            hintText.text = "${clsPart}📌 Đã ghim: $pinnedCount$rosterPart • Chưa rõ: $unknownCount"
            clearPinsBtn?.let { btn ->
                if (pinnedCount > 0 || unknownCount > 0) {
                    btn.visibility = View.VISIBLE
                    btn.text = "↺ Quét lại ($pinnedCount)"
                } else {
                    btn.visibility = View.GONE
                }
            }
        } else {
            clearPinsBtn?.let { btn ->
                if (!isFrozen.get() && pinnedCount > 0) {
                    btn.visibility = View.VISIBLE
                    btn.text = "📌 Đã ghim: $pinnedCount • Xoá"
                } else {
                    btn.visibility = View.GONE
                }
            }
        }
    }

    private fun finishAttendanceScan() {
        val recognizedArr = JSONArray()
        val unknownArr = JSONArray()
        synchronized(stickyPinLock) {
            for (a in pinnedAnchors.values) {
                if (!a.isLocked) continue
                recognizedArr.put(
                    JSONObject().apply {
                        put("hoTen", a.hoTen)
                        put("lop", a.lop)
                        put("score", a.score.toDouble())
                        put("scannedAtMs", a.scannedAtMs)
                    }
                )
            }
            for (u in unknownCaptures) {
                unknownArr.put(
                    JSONObject().apply {
                        put("id", u.id)
                        put("imagePath", u.imagePath)
                        put("detectedAtMs", u.detectedAtMs)
                    }
                )
            }
        }
        val payload = JSONObject().apply {
            put("attendanceMode", true)
            put("className", attendanceClassName.ifEmpty { classFilter })
            put("rosterCount", attendanceRosterCount)
            put("timestampMs", System.currentTimeMillis())
            put("recognized", recognizedArr)
            put("unknownFaces", unknownArr)
        }
        val out = Intent().apply {
            putExtra("attendanceResultJson", payload.toString())
        }
        setResult(Activity.RESULT_OK, out)
        finish()
    }

    private fun cosineSimVec(a: FloatArray, b: FloatArray): Float {
        if (a.size != b.size || a.isEmpty()) return -1f
        var dot = 0f
        for (i in a.indices) dot += a[i] * b[i]
        return dot
    }

    private fun saveUnknownFaceThumbnail(bmp: Bitmap, f: OverlayFace, idx: Int): String {
        if (bmp.isRecycled || bmp.width < 4 || bmp.height < 4) return ""
        return try {
            val bw = (f.right - f.left).coerceAtLeast(1f)
            val bh = (f.bottom - f.top).coerceAtLeast(1f)
            val padX = bw * 0.28f
            val padY = bh * 0.30f
            val l = (f.left - padX).toInt().coerceIn(0, max(0, bmp.width - 2))
            val t = (f.top - padY).toInt().coerceIn(0, max(0, bmp.height - 2))
            val r = (f.right + padX).toInt().coerceIn(l + 1, bmp.width)
            val b = (f.bottom + padY).toInt().coerceIn(t + 1, bmp.height)
            val crop = Bitmap.createBitmap(bmp, l, t, r - l, b - t)
            val scaled = Bitmap.createScaledBitmap(crop, 112, 112, true)
            if (scaled != crop) crop.recycle()
            val file = File(cacheDir, "att_unk_${attendanceSessionId}_$idx.jpg")
            FileOutputStream(file).use { fos ->
                scaled.compress(Bitmap.CompressFormat.JPEG, 82, fos)
            }
            scaled.recycle()
            file.absolutePath
        } catch (_: Throwable) {
            ""
        }
    }

    private fun extractLumaInto(bmp: Bitmap, dst: ByteArray) {
        val small = Bitmap.createScaledBitmap(bmp, flowW, flowH, false)
        try {
            small.getPixels(flowPixels, 0, flowW, 0, 0, flowW, flowH)
            for (i in flowPixels.indices) {
                val c = flowPixels[i]
                val r = (c shr 16) and 0xFF
                val g = (c shr 8) and 0xFF
                val b = c and 0xFF
                dst[i] = ((r * 77 + g * 150 + b * 29) shr 8).toByte()
            }
        } finally {
            if (small != bmp) {
                try { small.recycle() } catch (_: Throwable) {}
            }
        }
    }

    private fun matchPatchSad(
        prev: ByteArray,
        curr: ByteArray,
        px: Int,
        py: Int,
        predDx: Int,
        predDy: Int,
        halfWin: Int,
        searchR: Int
    ): FloatArray? {
        if (px - halfWin < 0 || px + halfWin >= flowW || py - halfWin < 0 || py + halfWin >= flowH) return null
        // Kiểm tra độ tương phản vùng mẫu (tránh bám vùng tường trắng trơn)
        var sum = 0
        var sumSq = 0
        var cnt = 0
        for (dy in -halfWin..halfWin) {
            val row = (py + dy) * flowW
            for (dx in -halfWin..halfWin) {
                val v = prev[row + px + dx].toInt() and 0xFF
                sum += v
                sumSq += v * v
                cnt++
            }
        }
        if (cnt <= 0) return null
        val mean = sum / cnt
        val variance = (sumSq / cnt) - mean * mean
        if (variance < 64) return null

        val minCx = max(halfWin, px + predDx - searchR)
        val maxCx = min(flowW - 1 - halfWin, px + predDx + searchR)
        val minCy = max(halfWin, py + predDy - searchR)
        val maxCy = min(flowH - 1 - halfWin, py + predDy + searchR)
        if (minCx > maxCx || minCy > maxCy) return null

        var bestSad = Int.MAX_VALUE
        var bestX = px + predDx
        var bestY = py + predDy
        for (cy in minCy..maxCy step 2) {
            for (cx in minCx..maxCx step 2) {
                var sad = 0
                var yOff = -halfWin
                while (yOff <= halfWin) {
                    val pRow = (py + yOff) * flowW
                    val cRow = (cy + yOff) * flowW
                    var xOff = -halfWin
                    while (xOff <= halfWin) {
                        val diff = (prev[pRow + px + xOff].toInt() and 0xFF) - (curr[cRow + cx + xOff].toInt() and 0xFF)
                        sad += if (diff >= 0) diff else -diff
                        xOff++
                    }
                    if (sad >= bestSad) break
                    yOff++
                }
                if (sad < bestSad) {
                    bestSad = sad
                    bestX = cx
                    bestY = cy
                }
            }
        }
        // Tinh chỉnh 1px quanh điểm tốt nhất
        val refMinX = max(halfWin, bestX - 1)
        val refMaxX = min(flowW - 1 - halfWin, bestX + 1)
        val refMinY = max(halfWin, bestY - 1)
        val refMaxY = min(flowH - 1 - halfWin, bestY + 1)
        for (cy in refMinY..refMaxY) {
            for (cx in refMinX..refMaxX) {
                var sad = 0
                var yOff = -halfWin
                while (yOff <= halfWin) {
                    val pRow = (py + yOff) * flowW
                    val cRow = (cy + yOff) * flowW
                    var xOff = -halfWin
                    while (xOff <= halfWin) {
                        val diff = (prev[pRow + px + xOff].toInt() and 0xFF) - (curr[cRow + cx + xOff].toInt() and 0xFF)
                        sad += if (diff >= 0) diff else -diff
                        xOff++
                    }
                    if (sad >= bestSad) break
                    yOff++
                }
                if (sad < bestSad) {
                    bestSad = sad
                    bestX = cx
                    bestY = cy
                }
            }
        }
        val avgDiff = bestSad.toFloat() / cnt.toFloat()
        if (avgDiff > 24f) return null
        return floatArrayOf((bestX - px).toFloat() / flowW.toFloat(), (bestY - py).toFloat() / flowH.toFloat(), avgDiff)
    }

    // Hợp nhất Optical Flow (bám dịch chuyển thực + độ sâu cỡ mặt khi bước đi) với Gyroscope khớp đúng mốc chụp ảnh
    private fun applyOpticalFlowToPinnedAnchors(
        uprightBmp: Bitmap,
        frameNow: Long,
        captureGyroX: Float,
        captureGyroY: Float
    ): Float {
        var walkMagnitude = 0f
        try {
            val hasAnyLocked = pinnedAnchors.values.any { it.isLocked }
            val curr = currFlowGray
            extractLumaInto(uprightBmp, curr)
            val prev = prevFlowGray
            val gDx = if (hasPrevCaptureGyro) (captureGyroX - prevCaptureGyroX) else 0f
            val gDy = if (hasPrevCaptureGyro) (captureGyroY - prevCaptureGyroY) else 0f
            prevCaptureGyroX = captureGyroX
            prevCaptureGyroY = captureGyroY
            hasPrevCaptureGyro = true
            val lagDx = totalGyroX - captureGyroX
            val lagDy = totalGyroY - captureGyroY
            val dtMs = frameNow - lastFlowFrameMs
            lastFlowFrameMs = frameNow

            if (prev != null && hasAnyLocked && dtMs in 15L..650L) {
                val predDxPx = (gDx * flowW).toInt().coerceIn(-16, 16)
                val predDyPx = (gDy * flowH).toInt().coerceIn(-12, 12)

                // 1. Ước lượng dịch chuyển tịnh tiến & tỷ lệ tiến/lùi toàn cảnh (lưới 4x3)
                val gXs = ArrayList<Float>(12)
                val gYs = ArrayList<Float>(12)
                val radialScales = ArrayList<Float>(12)
                val gridX = intArrayOf(18, 38, 58, 78)
                val gridY = intArrayOf(16, 36, 56)
                for (gy in gridY) {
                    for (gx in gridX) {
                        val m = matchPatchSad(prev, curr, gx, gy, predDxPx, predDyPx, halfWin = 3, searchR = 8)
                        if (m != null) {
                            gXs.add(m[0])
                            gYs.add(m[1])
                            val rx = (gx.toFloat() / flowW.toFloat()) - 0.5f
                            val ry = (gy.toFloat() / flowH.toFloat()) - 0.5f
                            val r2 = rx * rx + ry * ry
                            if (r2 > 0.04f) {
                                // Phần lệch hướng tâm sau khi trừ xoay gyro -> đo bước tiến/lùi
                                val resX = m[0] - gDx
                                val resY = m[1] - gDy
                                radialScales.add(((resX * rx + resY * ry) / r2).coerceIn(-0.12f, 0.12f))
                            }
                        }
                    }
                }
                var globalDx = gDx
                var globalDy = gDy
                var scaleDelta = 0f
                if (gXs.size >= 3) {
                    gXs.sort()
                    gYs.sort()
                    globalDx = gXs[gXs.size / 2]
                    globalDy = gYs[gYs.size / 2]
                    if (radialScales.size >= 3) {
                        radialScales.sort()
                        scaleDelta = radialScales[radialScales.size / 2].coerceIn(-0.08f, 0.08f)
                    }
                }
                val walkResX = (globalDx - gDx).coerceIn(-0.14f, 0.14f)
                val walkResY = (globalDy - gDy).coerceIn(-0.12f, 0.12f)
                walkMagnitude = hypot(walkResX, walkResY)

                // 2. Bám riêng từng khuôn mặt đã ghim (hỗ trợ hiệu ứng thị sai: bàn đầu trôi nhanh hơn bàn cuối khi đi ngang!)
                for (a in pinnedAnchors.values) {
                    if (!a.isLocked) continue
                    // Vị trí ở frame trước (trừ ngược phần gyro từ lúc chụp frame trước đến hiện tại)
                    val prevCx = a.cx - lagDx - gDx
                    val prevCy = a.cy - lagDy - gDy
                    val px = (prevCx * flowW).toInt()
                    val py = (prevCy * flowH).toInt()
                    val localMatch = if (px in 8..(flowW - 9) && py in 8..(flowH - 9)) {
                        matchPatchSad(prev, curr, px, py, predDxPx, predDyPx, halfWin = 4, searchR = 9)
                    } else {
                        null
                    }
                    if (localMatch != null) {
                        val locResX = (localMatch[0] - gDx).coerceIn(-0.14f, 0.14f)
                        val locResY = (localMatch[1] - gDy).coerceIn(-0.12f, 0.12f)
                        a.cx += locResX
                        a.cy += locResY
                    } else {
                        // Fallback theo độ sâu ước lượng từ kích thước mặt (mặt gần lớn hơn -> thị sai lớn hơn)
                        val depthGain = (a.w / 0.12f).coerceIn(0.65f, 1.75f)
                        a.cx += walkResX * depthGain
                        a.cy += walkResY * depthGain
                    }
                    // Cập nhật phóng to / thu nhỏ khung mặt khi bước tiến lại gần hoặc lùi ra xa
                    if (abs(scaleDelta) > 0.004f) {
                        val factor = (1f + scaleDelta).coerceIn(0.92f, 1.08f)
                        a.w = (a.w * factor).coerceIn(0.03f, 0.65f)
                        a.h = (a.h * factor).coerceIn(0.03f, 0.75f)
                    }
                }
            }

            // Đổi buffer (Zero-GC)
            val tmp = prevFlowGray ?: ByteArray(flowW * flowH)
            prevFlowGray = curr
            currFlowGray = tmp
        } catch (_: Throwable) {}
        return walkMagnitude
    }

    private fun findUltraCertainPinnedAnchorForBox(
        box: Rect,
        imgW: Int,
        imgH: Int,
        frameNow: Long,
        captureGyroX: Float,
        captureGyroY: Float
    ): PinnedFaceAnchor? {
        val fw = max(1, imgW).toFloat()
        val fh = max(1, imgH).toFloat()
        val wn = (box.width().toFloat() / fw).coerceAtLeast(0.01f)
        synchronized(stickyPinLock) {
            val lagDx = totalGyroX - captureGyroX
            val lagDy = totalGyroY - captureGyroY
            val cx = (box.exactCenterX() / fw) + lagDx
            val cy = (box.exactCenterY() / fh) + lagDy
            var best: PinnedFaceAnchor? = null
            var bestD = Float.MAX_VALUE
            for (a in pinnedAnchors.values) {
                if (!a.isLocked || a.score < 0.90f) continue
                if (frameNow - a.lastVisibleMs > 6000L) continue
                val d = hypot(cx - a.cx, cy - a.cy)
                val tol = max(0.065f, max(wn, a.w) * 1.05f)
                val ratio = wn / max(0.01f, a.w)
                if (d <= tol && ratio in 0.55f..1.85f && d < bestD) {
                    bestD = d
                    best = a
                }
            }
            return best
        }
    }

    private fun reconcileLiveStickyPins(
        rawPairs: List<Pair<OverlayFace, FloatArray?>>,
        uprightBmp: Bitmap,
        imgW: Int,
        imgH: Int,
        frameNow: Long,
        captureGyroX: Float,
        captureGyroY: Float
    ): List<OverlayFace> {
        val fw = max(1, imgW).toFloat()
        val fh = max(1, imgH).toFloat()
        val out = ArrayList<OverlayFace>(rawPairs.size + 8)
        val claimedKeys = HashSet<String>()

        synchronized(stickyPinLock) {
            val walkMag = applyOpticalFlowToPinnedAnchors(uprightBmp, frameNow, captureGyroX, captureGyroY)
            // Bù trễ AI (Latency Compensation): tịnh tiến các khung mặt từ mốc chụp t0 sang mốc hiện tại t1 theo Gyroscope
            val lagDx = (totalGyroX - captureGyroX).coerceIn(-0.45f, 0.45f)
            val lagDy = (totalGyroY - captureGyroY).coerceIn(-0.45f, 0.45f)
            val lagPxX = lagDx * fw
            val lagPxY = lagDy * fh
            unknownTrackHits.removeAll { frameNow - it.lastSeenMs > 2600L }

            for ((rawF, vec) in rawPairs) {
                val f = if (abs(lagPxX) > 0.25f || abs(lagPxY) > 0.25f) {
                    rawF.copy(
                        left = rawF.left + lagPxX,
                        top = rawF.top + lagPxY,
                        right = rawF.right + lagPxX,
                        bottom = rawF.bottom + lagPxY
                    )
                } else {
                    rawF
                }
                val cx = ((f.left + f.right) * 0.5f) / fw
                val cy = ((f.top + f.bottom) * 0.5f) / fh
                val wn = ((f.right - f.left) / fw).coerceAtLeast(0.01f)
                val hn = ((f.bottom - f.top) / fh).coerceAtLeast(0.01f)

                if (f.isCertain && !f.hoTen.isNullOrBlank()) {
                    val key = "${f.hoTen.trim().lowercase()}|${(f.lop ?: "").trim().lowercase()}"

                    // Lớp bảo vệ 2 (Tự sửa ghim thông minh): kiểm tra xem vị trí mặt này có đang mang ghim của em KHÁC không
                    var spatialOther: PinnedFaceAnchor? = null
                    var spatialDist = Float.MAX_VALUE
                    for (a in pinnedAnchors.values) {
                        if (!a.isLocked || a.key == key || claimedKeys.contains(a.key)) continue
                        if (frameNow - a.lastVisibleMs > 15000L) continue
                        val d = hypot(cx - a.cx, cy - a.cy)
                        val tol = max(0.075f, max(wn, a.w) * 1.15f)
                        if (d <= tol && d < spatialDist) {
                            spatialDist = d
                            spatialOther = a
                        }
                    }

                    if (spatialOther != null) {
                        val strongOverrideNow = (f.score >= 0.88f && f.score >= spatialOther.score + 0.06f)
                        val betterBy10 = (f.score >= spatialOther.score + 0.10f)
                        if (strongOverrideNow) {
                            pinnedAnchors.remove(spatialOther.key)
                        } else if (betterBy10) {
                            if (spatialOther.overrideCandidateKey == key) {
                                spatialOther.overrideStreak += 1
                            } else {
                                spatialOther.overrideCandidateKey = key
                                spatialOther.overrideStreak = 1
                            }
                            if (spatialOther.overrideStreak >= 2) {
                                pinnedAnchors.remove(spatialOther.key)
                            } else {
                                // Chưa đủ 2 nhịp liên tiếp -> giữ nguyên ghim cũ
                                spatialOther.cx = spatialOther.cx * 0.15f + cx * 0.85f
                                spatialOther.cy = spatialOther.cy * 0.15f + cy * 0.85f
                                spatialOther.w = spatialOther.w * 0.20f + wn * 0.80f
                                spatialOther.h = spatialOther.h * 0.20f + hn * 0.80f
                                spatialOther.lastVisibleMs = frameNow
                                claimedKeys.add(spatialOther.key)
                                out.add(
                                    OverlayFace(
                                        left = f.left,
                                        top = f.top,
                                        right = f.right,
                                        bottom = f.bottom,
                                        hoTen = spatialOther.hoTen,
                                        lop = spatialOther.lop,
                                        score = spatialOther.score,
                                        isCertain = true,
                                        candidates = listOf(CandidateMatch(spatialOther.hoTen, spatialOther.lop, spatialOther.score)),
                                        isPinned = true
                                    )
                                )
                                continue
                            }
                        } else {
                            // Kết quả mới không mạnh hơn ghim cũ -> giữ nguyên ghim cũ và reset bộ đếm ghi đè
                            spatialOther.overrideCandidateKey = ""
                            spatialOther.overrideStreak = 0
                            spatialOther.cx = spatialOther.cx * 0.35f + cx * 0.65f
                            spatialOther.cy = spatialOther.cy * 0.35f + cy * 0.65f
                            spatialOther.w = spatialOther.w * 0.35f + wn * 0.65f
                            spatialOther.h = spatialOther.h * 0.35f + hn * 0.65f
                            spatialOther.lastVisibleMs = frameNow
                            claimedKeys.add(spatialOther.key)
                            out.add(
                                OverlayFace(
                                    left = f.left,
                                    top = f.top,
                                    right = f.right,
                                    bottom = f.bottom,
                                    hoTen = spatialOther.hoTen,
                                    lop = spatialOther.lop,
                                    score = spatialOther.score,
                                    isCertain = true,
                                    candidates = listOf(CandidateMatch(spatialOther.hoTen, spatialOther.lop, spatialOther.score)),
                                    isPinned = true
                                )
                            )
                            continue
                        }
                    }

                    // Lớp bảo vệ 1 (Khóa ghim 2 tầng): dưới 75% không khóa ghim; >=86% khóa ngay; 75-85% cần 3 nhịp xanh liên tiếp
                    if (f.score < 0.75f) {
                        out.add(f.copy(isCertain = true, isPinned = false))
                        continue
                    }

                    val existing = pinnedAnchors[key]
                    // Lớp bảo vệ 3 (Chống trùng 1 tên ở 2 chỗ ngồi): nếu tên này đã ghim rất chắc ở chỗ khác, không cho điểm yếu cướp ghim
                    if (existing != null && existing.isLocked) {
                        val dist = hypot(cx - existing.cx, cy - existing.cy)
                        val isFar = dist >= max(0.18f, max(wn, existing.w) * 1.8f)
                        if (isFar && (frameNow - existing.lastVisibleMs) < 3500L && f.score < existing.score + 0.04f && f.score < 0.86f) {
                            out.add(f.copy(isCertain = false, isPinned = false))
                            continue
                        }
                    }

                    val anchor = if (existing != null) {
                        val dist = hypot(cx - existing.cx, cy - existing.cy)
                        val near = dist < max(0.14f, max(wn, existing.w) * 1.6f)
                        if (near) {
                            existing.cx = existing.cx * 0.35f + cx * 0.65f
                            existing.cy = existing.cy * 0.35f + cy * 0.65f
                            existing.w = existing.w * 0.35f + wn * 0.65f
                            existing.h = existing.h * 0.35f + hn * 0.65f
                        } else {
                            // Chuyển ghim sang đúng vị trí mới có điểm tin cậy cao hơn
                            existing.cx = cx
                            existing.cy = cy
                            existing.w = wn
                            existing.h = hn
                        }
                        existing.score = max(existing.score, f.score)
                        existing.lastMatchedMs = frameNow
                        existing.lastVisibleMs = frameNow
                        existing.overrideCandidateKey = ""
                        existing.overrideStreak = 0
                        existing.confirmStreak += 1
                        if (existing.score >= 0.86f || existing.confirmStreak >= 3) {
                            existing.isLocked = true
                        }
                        existing
                    } else {
                        val lockNow = f.score >= 0.86f
                        PinnedFaceAnchor(
                            key = key,
                            hoTen = f.hoTen,
                            lop = f.lop ?: "",
                            score = f.score,
                            cx = cx,
                            cy = cy,
                            w = wn,
                            h = hn,
                            lastMatchedMs = frameNow,
                            lastVisibleMs = frameNow,
                            confirmStreak = 1,
                            isLocked = lockNow,
                            scannedAtMs = frameNow
                        ).also { pinnedAnchors[key] = it }
                    }
                    claimedKeys.add(key)

                    // Nếu mặt vừa nhận diện trùng với một ảnh "chưa rõ" trước đó thì gỡ khỏi danh sách chưa rõ
                    if (attendanceMode && anchor.isLocked && vec != null && unknownCaptures.isNotEmpty()) {
                        unknownCaptures.removeAll { cosineSimVec(it.vec, vec) >= 0.56f }
                    }

                    out.add(
                        f.copy(
                            score = anchor.score,
                            isCertain = true,
                            isPinned = anchor.isLocked
                        )
                    )
                } else {
                    // Kiểm tra xem khuôn mặt này có đang nằm đúng vị trí của một học sinh ĐÃ GHIM CHẮC CHẮN hay không
                    var bestAnchor: PinnedFaceAnchor? = null
                    var bestDist = Float.MAX_VALUE
                    for (a in pinnedAnchors.values) {
                        if (!a.isLocked || claimedKeys.contains(a.key)) continue
                        if (frameNow - a.lastVisibleMs > 15000L) continue
                        val d = hypot(cx - a.cx, cy - a.cy)
                        val tol = max(0.075f, max(wn, a.w) * 1.15f)
                        val sizeRatio = wn / max(0.01f, a.w)
                        if (d <= tol && sizeRatio in 0.45f..2.25f && d < bestDist) {
                            bestDist = d
                            bestAnchor = a
                        }
                    }

                    if (bestAnchor != null) {
                        bestAnchor.cx = bestAnchor.cx * 0.15f + cx * 0.85f
                        bestAnchor.cy = bestAnchor.cy * 0.15f + cy * 0.85f
                        bestAnchor.w = bestAnchor.w * 0.20f + wn * 0.80f
                        bestAnchor.h = bestAnchor.h * 0.20f + hn * 0.80f
                        bestAnchor.lastVisibleMs = frameNow
                        claimedKeys.add(bestAnchor.key)
                        out.add(
                            OverlayFace(
                                left = f.left,
                                top = f.top,
                                right = f.right,
                                bottom = f.bottom,
                                hoTen = bestAnchor.hoTen,
                                lop = bestAnchor.lop,
                                score = bestAnchor.score,
                                isCertain = true,
                                candidates = listOf(CandidateMatch(bestAnchor.hoTen, bestAnchor.lop, bestAnchor.score)),
                                isPinned = true
                            )
                        )
                    } else {
                        // Trong chế độ Điểm danh khuôn mặt: tự động lưu ảnh crop khuôn mặt chưa nhận diện được (chống trùng lặp)
                        if (attendanceMode && vec != null && min(f.right - f.left, f.bottom - f.top) >= 24f && unknownCaptures.size < 25) {
                            var matchedTrack: UnknownTrackHit? = null
                            for (ut in unknownTrackHits) {
                                val near = hypot(cx - ut.cx, cy - ut.cy) <= max(0.09f, wn * 1.3f)
                                val sim = cosineSimVec(ut.vec, vec) >= 0.56f
                                if (near || sim) {
                                    matchedTrack = ut
                                    break
                                }
                            }
                            if (matchedTrack != null) {
                                matchedTrack.cx = cx
                                matchedTrack.cy = cy
                                matchedTrack.hits += 1
                                matchedTrack.lastSeenMs = frameNow
                                matchedTrack.vec = vec
                            } else {
                                matchedTrack = UnknownTrackHit(cx, cy, 1, frameNow, vec)
                                unknownTrackHits.add(matchedTrack)
                            }
                            val clearEnough = min(f.right - f.left, f.bottom - f.top) >= 52f
                            if (matchedTrack.hits >= 2 || clearEnough) {
                                val alreadySaved = unknownCaptures.any { cosineSimVec(it.vec, vec) >= 0.56f }
                                if (!alreadySaved) {
                                    val idx = unknownCaptures.size + 1
                                    val path = saveUnknownFaceThumbnail(uprightBmp, rawF, idx)
                                    if (path.isNotEmpty()) {
                                        unknownCaptures.add(
                                            UnknownFaceCapture(
                                                id = "unk_$idx",
                                                imagePath = path,
                                                vec = vec.copyOf(),
                                                detectedAtMs = frameNow
                                            )
                                        )
                                    }
                                }
                            }
                        }
                        out.add(f)
                    }
                }
            }

            // Giữ ghim AR bám theo Optical Flow + Gyroscope ngay cả khi học sinh vừa chớp mắt / khuất nhẹ; rút gọn nếu đang bước đi rất nhanh
            val persistMs = if (walkMag > 0.09f) {
                if (attendanceMode) 3500L else 2200L
            } else {
                if (attendanceMode) 15000L else 12000L
            }
            for (a in pinnedAnchors.values) {
                if (!a.isLocked || claimedKeys.contains(a.key)) continue
                if (frameNow - a.lastVisibleMs > persistMs) continue
                if (a.cx < -0.05f || a.cx > 1.05f || a.cy < -0.05f || a.cy > 1.05f) continue
                val halfW = a.w * fw * 0.5f
                val halfH = a.h * fh * 0.5f
                val px = a.cx * fw
                val py = a.cy * fh
                out.add(
                    OverlayFace(
                        left = px - halfW,
                        top = py - halfH,
                        right = px + halfW,
                        bottom = py + halfH,
                        hoTen = a.hoTen,
                        lop = a.lop,
                        score = a.score,
                        isCertain = true,
                        candidates = listOf(CandidateMatch(a.hoTen, a.lop, a.score)),
                        isPinned = true
                    )
                )
            }
        }
        return out
    }

    override fun onDestroy() {
        cancelAutoZoom(restoreBase = false, setCooldown = false)
        stopVsyncGyroLoop()
        try { sensorManager?.unregisterListener(gyroListener) } catch (_: Throwable) {}
        freezeEpoch.incrementAndGet()
        isFrozen.set(false)
        super.onDestroy()
        try { cameraProvider?.unbindAll() } catch (_: Throwable) {}
        try { embedder?.close() } catch (_: Throwable) {}
        try { fastDetector?.close() } catch (_: Throwable) {}
        try { accurateDetector?.close() } catch (_: Throwable) {}
        try { frozenBitmap?.recycle() } catch (_: Throwable) {}
        try { cameraExecutor.shutdown() } catch (_: Throwable) {}
        try { recogExecutor.shutdownNow() } catch (_: Throwable) {}
    }

    private inner class FaceOverlayView(
        context: Context,
        private val onStudentTapped: (Boolean, List<CandidateMatch>, Int) -> Unit
    ) : View(context) {

        private var faces: List<OverlayFace> = emptyList()
        private var srcW: Int = 1
        private var srcH: Int = 1
        private var isFitCenter: Boolean = false
        private val hitTargets = mutableListOf<HitTarget>()
        private var focusRingX: Float = -1f
        private var focusRingY: Float = -1f
        private var focusRingUntilMs: Long = 0L
        private val focusRingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(225, 250, 204, 21)
            style = Paint.Style.STROKE
            strokeWidth = dp(2f).toFloat()
        }
        private var photoZoom = 1f
        private var photoPanX = 0f
        private var photoPanY = 0f
        private var hadMultiTouch = false
        private var lastTouchX = 0f
        private var lastTouchY = 0f
        private var activePointerId = MotionEvent.INVALID_POINTER_ID
        private var lastPinchEndMs = 0L
        private var focusAnimator: ValueAnimator? = null
        private var targetPhotoZoom: Float = 1f
        var focusedFaceIndex: Int = -1
        var focusedFaceKey: String? = null

        private val focusedGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(125, 56, 189, 248)
            style = Paint.Style.STROKE
            strokeWidth = dp(6.5f).toFloat()
        }
        private val focusedBoxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#38BDF8")
            style = Paint.Style.STROKE
            strokeWidth = dp(2.6f).toFloat()
        }
        private val focusedBadgeBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#38BDF8")
            style = Paint.Style.STROKE
            strokeWidth = dp(2.0f).toFloat()
        }

        fun isZoomedIn(): Boolean = photoZoom > 1.08f || targetPhotoZoom > 1.08f

        private fun isFocusedFace(f: OverlayFace): Boolean {
            return if (isFrozen.get()) {
                focusedFaceIndex >= 0 && f.faceIndex == focusedFaceIndex
            } else {
                focusedFaceKey != null && liveFaceKey(f) == focusedFaceKey
            }
        }

        fun resetPhotoTransform() {
            focusAnimator?.cancel()
            focusAnimator = null
            targetPhotoZoom = 1f
            focusedFaceIndex = -1
            focusedFaceKey = null
            photoZoom = 1f
            photoPanX = 0f
            photoPanY = 0f
            applyFrozenImageTransform()
            invalidate()
            onOverlayFocusReset()
        }

        fun focusOnFace(face: OverlayFace) {
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f) return
            focusAnimator?.cancel()
            focusAnimator = null
            focusedFaceIndex = face.faceIndex
            focusedFaceKey = liveFaceKey(face)

            val baseScale = if (isFitCenter) {
                min(vw / srcW.toFloat(), vh / srcH.toFloat())
            } else {
                max(vw / srcW.toFloat(), vh / srcH.toFloat())
            }
            val baseDx = (vw - srcW * baseScale) / 2f
            val baseDy = (vh - srcH * baseScale) / 2f

            val faceCx = (face.left + face.right) * 0.5f
            val faceCy = (face.top + face.bottom) * 0.5f
            val faceW = max(1f, (face.right - face.left) * baseScale)
            val faceH = max(1f, (face.bottom - face.top) * baseScale)
            val desiredFacePx = min(vw, vh) * 0.30f
            val targetZoom = (desiredFacePx / max(faceW, faceH)).coerceIn(2.0f, 5.5f)

            val baseScreenX = faceCx * baseScale + baseDx
            val baseScreenY = faceCy * baseScale + baseDy
            val targetScreenX = vw * 0.5f
            val targetScreenY = vh * 0.44f

            val rawPanX = (targetScreenX - vw / 2f) - (baseScreenX - vw / 2f) * targetZoom
            val rawPanY = (targetScreenY - vh / 2f) - (baseScreenY - vh / 2f) * targetZoom

            val fitScale = min(vw / srcW.toFloat(), vh / srcH.toFloat())
            val maxPanX = max(0f, (srcW * fitScale * targetZoom - vw) / 2f + dp(40f))
            val maxPanY = max(0f, (srcH * fitScale * targetZoom - vh) / 2f + dp(72f))
            val endPanX = rawPanX.coerceIn(-maxPanX, maxPanX)
            val endPanY = rawPanY.coerceIn(-maxPanY, maxPanY)

            targetPhotoZoom = targetZoom
            val startZoom = photoZoom
            val startPanX = photoPanX
            val startPanY = photoPanY

            val finalScale = baseScale * targetZoom
            val finalDx = vw / 2f + (baseDx - vw / 2f) * targetZoom + endPanX
            val finalDy = vh / 2f + (baseDy - vh / 2f) * targetZoom + endPanY
            val finalFaceScreenX = faceCx * finalScale + finalDx
            val finalFaceScreenY = faceCy * finalScale + finalDy

            val anim = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = 280L
                interpolator = DecelerateInterpolator(2.2f)
                addUpdateListener { va ->
                    val t = va.animatedValue as Float
                    photoZoom = startZoom + (targetZoom - startZoom) * t
                    photoPanX = startPanX + (endPanX - startPanX) * t
                    photoPanY = startPanY + (endPanY - startPanY) * t
                    applyFrozenImageTransform()
                    invalidate()
                }
            }
            focusAnimator = anim
            anim.start()
            postDelayed({
                if (focusedFaceIndex == face.faceIndex) {
                    showFocusRing(finalFaceScreenX, finalFaceScreenY)
                }
            }, 260L)
        }

        fun highlightFaceOnLive(face: OverlayFace) {
            focusedFaceIndex = face.faceIndex
            focusedFaceKey = liveFaceKey(face)
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw > 0f && vh > 0f) {
                val baseScale = if (isFitCenter) {
                    min(vw / srcW.toFloat(), vh / srcH.toFloat())
                } else {
                    max(vw / srcW.toFloat(), vh / srcH.toFloat())
                }
                val baseDx = (vw - srcW * baseScale) / 2f
                val baseDy = (vh - srcH * baseScale) / 2f
                val sx = ((face.left + face.right) * 0.5f) * baseScale + baseDx
                val sy = ((face.top + face.bottom) * 0.5f) * baseScale + baseDy
                showFocusRing(sx, sy)
            }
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
            focusAnimator?.cancel()
            focusAnimator = null
            val vw = width.toFloat()
            val vh = height.toFloat()
            if (vw <= 0f || vh <= 0f) return
            val oldZ = photoZoom
            val newZ = targetZoom.coerceIn(1f, 6f)
            if (newZ <= 1.01f) {
                targetPhotoZoom = 1f
                photoZoom = 1f
                photoPanX = 0f
                photoPanY = 0f
                focusedFaceIndex = -1
                focusedFaceKey = null
                onOverlayFocusReset()
            } else {
                targetPhotoZoom = newZ
                val ratio = newZ / oldZ
                photoPanX = (focusX - vw / 2f) * (1f - ratio) + photoPanX * ratio
                photoPanY = (focusY - vh / 2f) * (1f - ratio) + photoPanY * ratio
                photoZoom = newZ
                clampPhotoPan()
                refreshStudentChipStyles()
            }
            applyFrozenImageTransform()
            invalidate()
        }

        private val scaleDetector = ScaleGestureDetector(context, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScale(detector: ScaleGestureDetector): Boolean {
                if (!isFrozen.get()) {
                    cancelAutoZoom(restoreBase = false, setCooldown = true)
                    applyCameraZoom(currentZoomRatio * detector.scaleFactor)
                } else {
                    zoomPhotoAround(photoZoom * detector.scaleFactor, detector.focusX, detector.focusY)
                }
                return true
            }
        })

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

            override fun onSingleTapConfirmed(e: MotionEvent): Boolean {
                if (hadMultiTouch || scaleDetector.isInProgress || (e.eventTime - lastPinchEndMs < 350L)) return false
                val x = e.x
                val y = e.y
                if (isFrozen.get() && isUiHidden) {
                    setUiChromeHidden(false)
                    return true
                }
                for (t in hitTargets) {
                    if (t.rect.contains(x, y)) {
                        performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                        if (isFrozen.get() && t.isLabelBadge && faces.size >= 2 && t.faceIndex >= 0) {
                            val alreadyFocused = (focusedFaceIndex == t.faceIndex && photoZoom >= 1.35f)
                            if (!alreadyFocused) {
                                val targetFace = faces.firstOrNull { it.faceIndex == t.faceIndex }
                                if (targetFace != null) {
                                    focusOnFace(targetFace)
                                    onFaceFocusedFromOverlay(targetFace)
                                    return true
                                }
                            }
                        }
                        onStudentTapped(t.isCertain, t.candidates, t.faceIndex)
                        return true
                    }
                }
                if (isFrozen.get()) {
                    setUiChromeHidden(true)
                } else {
                    focusAtScreenPoint(x, y)
                }
                return true
            }
        })

        fun showFocusRing(x: Float, y: Float) {
            focusRingX = x
            focusRingY = y
            focusRingUntilMs = System.currentTimeMillis() + 900L
            invalidate()
            postDelayed({ invalidate() }, 920L)
        }

        private val matchedBoxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(210, 16, 185, 129)
            style = Paint.Style.STROKE
            strokeWidth = dp(1.1f).toFloat()
        }
        private val pinnedBoxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(245, 52, 211, 153)
            style = Paint.Style.STROKE
            strokeWidth = dp(1.8f).toFloat()
        }
        private val pinnedBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(192, 6, 78, 59)
            style = Paint.Style.FILL
        }
        private val pinnedBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(235, 110, 231, 183)
            style = Paint.Style.STROKE
            strokeWidth = dp(1.15f).toFloat()
        }
        private val unknownBoxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(150, 251, 191, 36)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.9f).toFloat()
        }
        private val badgeBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(148, 15, 23, 42)
            style = Paint.Style.FILL
        }
        private val badgeBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(165, 52, 211, 153)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.75f).toFloat()
        }
        private val suspectBoxPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(205, 245, 158, 11)
            style = Paint.Style.STROKE
            strokeWidth = dp(1.0f).toFloat()
        }
        private val suspectBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(152, 28, 25, 23)
            style = Paint.Style.FILL
        }
        private val suspectBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(165, 251, 191, 36)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.75f).toFloat()
        }
        private val unknownBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.TRANSPARENT
            style = Paint.Style.FILL
        }
        private val leaderLinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(160, 255, 255, 255)
            style = Paint.Style.STROKE
            strokeWidth = dp(0.75f).toFloat()
        }
        private val leaderDotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(195, 52, 211, 153)
            style = Paint.Style.FILL
        }
        private val nameTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 13.5f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            setShadowLayer(4.5f, 0f, 1.2f, Color.argb(245, 0, 0, 0))
        }
        private val subTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#A7F3D0")
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 10.5f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            setShadowLayer(4.0f, 0f, 1.0f, Color.argb(245, 0, 0, 0))
        }
        private val suspectSubTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#FDE68A")
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 10.5f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            setShadowLayer(4.0f, 0f, 1.0f, Color.argb(245, 0, 0, 0))
        }
        private val pinCertainPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(235, 5, 150, 105)
            style = Paint.Style.FILL
        }
        private val pinSuspectPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(235, 217, 119, 6)
            style = Paint.Style.FILL
        }
        private val pinBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeWidth = dp(1.4f).toFloat()
        }
        private val pinNumPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 12f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            textAlign = Paint.Align.CENTER
        }
        private val unknownTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#FDE68A")
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 11f, resources.displayMetrics)
            typeface = Typeface.DEFAULT_BOLD
            setShadowLayer(3.0f, 0f, 1.2f, Color.argb(220, 0, 0, 0))
        }

        private val smoothLiveBoxByKey = HashMap<String, FloatArray>()

        private fun liveFaceKey(f: OverlayFace): String? {
            val nm = f.hoTen?.trim()
            if (nm.isNullOrEmpty()) return null
            return "${nm.lowercase()}|${(f.lop ?: "").trim().lowercase()}"
        }

        fun updateFaces(newFaces: List<OverlayFace>, imgW: Int, imgH: Int, fitCenter: Boolean) {
            srcW = max(1, imgW)
            srcH = max(1, imgH)
            isFitCenter = fitCenter
            if (isFrozen.get()) {
                smoothLiveBoxByKey.clear()
                faces = newFaces
                invalidate()
                return
            }
            val nowMs = System.currentTimeMillis()
            val activeKeys = HashSet<String>()
            val smoothed = newFaces.map { f ->
                val k = liveFaceKey(f)
                if (k == null) {
                    f
                } else {
                    activeKeys.add(k)
                    val prev = smoothLiveBoxByKey[k]
                    if (prev != null && (nowMs - prev[4].toLong()) < 900L) {
                        val oldCx = (prev[0] + prev[2]) * 0.5f
                        val oldCy = (prev[1] + prev[3]) * 0.5f
                        val newCx = (f.left + f.right) * 0.5f
                        val newCy = (f.top + f.bottom) * 0.5f
                        val jump = hypot(newCx - oldCx, newCy - oldCy)
                        val alpha = when {
                            jump > srcW * 0.12f -> 0.94f
                            jump > srcW * 0.025f -> 0.80f
                            else -> 0.56f
                        }
                        val sl = prev[0] + (f.left - prev[0]) * alpha
                        val st = prev[1] + (f.top - prev[1]) * alpha
                        val sr = prev[2] + (f.right - prev[2]) * alpha
                        val sb = prev[3] + (f.bottom - prev[3]) * alpha
                        prev[0] = sl; prev[1] = st; prev[2] = sr; prev[3] = sb; prev[4] = nowMs.toFloat()
                        f.copy(left = sl, top = st, right = sr, bottom = sb)
                    } else {
                        smoothLiveBoxByKey[k] = floatArrayOf(f.left, f.top, f.right, f.bottom, nowMs.toFloat())
                        f
                    }
                }
            }
            if (smoothLiveBoxByKey.size > 40) {
                smoothLiveBoxByKey.entries.removeAll { !activeKeys.contains(it.key) && (nowMs - it.value[4].toLong()) > 1500L }
            }
            faces = smoothed
            invalidate()
        }

        fun applyGyroDelta(dxNorm: Float, dyNorm: Float) {
            if (faces.isEmpty() || isFrozen.get()) return
            val dxPx = dxNorm * srcW.toFloat()
            val dyPx = dyNorm * srcH.toFloat()
            val shifted = faces.map { f ->
                val nl = f.left + dxPx
                val nt = f.top + dyPx
                val nr = f.right + dxPx
                val nb = f.bottom + dyPx
                val k = liveFaceKey(f)
                if (k != null) {
                    smoothLiveBoxByKey[k]?.let { arr ->
                        arr[0] = nl; arr[1] = nt; arr[2] = nr; arr[3] = nb
                    }
                }
                f.copy(left = nl, top = nt, right = nr, bottom = nb)
            }
            faces = shifted
            invalidate()
        }

        private fun placeNonOverlappingRect(
            preferredLeft: Float,
            preferredTop: Float,
            altBottomTop: Float,
            w: Float,
            h: Float,
            minTop: Float,
            maxBottom: Float,
            placed: MutableList<RectF>,
            faceBoxes: List<RectF> = emptyList(),
            viewW: Float = 0f
        ): RectF {
            val pad = dp(3f).toFloat()
            fun overlapsList(r: RectF, list: List<RectF>, margin: Float): Boolean {
                for (p in list) {
                    if (r.left < p.right + margin &&
                        r.right + margin > p.left &&
                        r.top < p.bottom + margin &&
                        r.bottom + margin > p.top
                    ) {
                        return true
                    }
                }
                return false
            }

            val maxTop = max(minTop, maxBottom - h)
            val step = h + dp(3.5f).toFloat()
            val candidatesY = mutableListOf<Float>()
            val seenY = mutableSetOf<Int>()
            fun addY(yRaw: Float) {
                val y = yRaw.coerceIn(minTop, maxTop)
                val key = (y * 2f).toInt()
                if (seenY.add(key)) candidatesY.add(y)
            }
            addY(preferredTop)
            addY(altBottomTop)
            for (k in 1..18) {
                val up = preferredTop - k * step
                if (up >= minTop) addY(up)
                val down = altBottomTop + k * step
                if (down <= maxTop) addY(down)
            }
            // Sweep full available vertical space (top & bottom bands) if still crowded
            var scanY = minTop
            while (scanY <= maxTop) {
                addY(scanY)
                scanY += step
            }

            val marginX = dp(4f).toFloat()
            val maxLeft = if (viewW > w + marginX * 2f) viewW - w - marginX else preferredLeft
            val xOffsets = floatArrayOf(0f, -w * 0.45f, w * 0.45f, -w * 0.9f, w * 0.9f, -w * 1.35f, w * 1.35f)
            val candidatesX = mutableListOf<Float>()
            val seenX = mutableSetOf<Int>()
            for (off in xOffsets) {
                val cx = (preferredLeft + off).coerceIn(marginX, max(marginX, maxLeft))
                val key = (cx * 2f).toInt()
                if (seenX.add(key)) candidatesX.add(cx)
            }

            // Pass 1: avoid both existing labels AND face boxes
            if (faceBoxes.isNotEmpty()) {
                for (x in candidatesX) {
                    for (y in candidatesY) {
                        val cand = RectF(x, y, x + w, y + h)
                        if (!overlapsList(cand, placed, pad) && !overlapsList(cand, faceBoxes, dp(1f).toFloat())) {
                            placed.add(cand)
                            return cand
                        }
                    }
                }
            }
            // Pass 2: strictly avoid any overlap with other labels (extend line up/down freely)
            for (x in candidatesX) {
                for (y in candidatesY) {
                    val cand = RectF(x, y, x + w, y + h)
                    if (!overlapsList(cand, placed, pad)) {
                        placed.add(cand)
                        return cand
                    }
                }
            }

            // Pass 3: choose candidate with minimum overlap area
            var bestRect = RectF(preferredLeft, preferredTop.coerceIn(minTop, maxTop), preferredLeft + w, preferredTop.coerceIn(minTop, maxTop) + h)
            var bestArea = Float.MAX_VALUE
            for (x in candidatesX) {
                for (y in candidatesY) {
                    val cand = RectF(x, y, x + w, y + h)
                    var area = 0f
                    for (p in placed) {
                        val ox = min(cand.right, p.right) - max(cand.left, p.left)
                        val oy = min(cand.bottom, p.bottom) - max(cand.top, p.top)
                        if (ox > 0f && oy > 0f) area += ox * oy
                    }
                    if (area < bestArea) {
                        bestArea = area
                        bestRect = cand
                    }
                }
            }
            placed.add(bestRect)
            return bestRect
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            hitTargets.clear()
            if (focusRingX >= 0f && System.currentTimeMillis() < focusRingUntilMs) {
                canvas.drawCircle(focusRingX, focusRingY, dp(28f).toFloat(), focusRingPaint)
            }
            if (faces.isEmpty() || width <= 0 || height <= 0) return

            val vw = width.toFloat()
            val vh = height.toFloat()
            val baseScale = if (isFitCenter) {
                min(vw / srcW.toFloat(), vh / srcH.toFloat())
            } else {
                max(vw / srcW.toFloat(), vh / srcH.toFloat())
            }
            val baseDx = (vw - srcW * baseScale) / 2f
            val baseDy = (vh - srcH * baseScale) / 2f
            val scale: Float
            val dx: Float
            val dy: Float
            if (isFrozen.get() && (photoZoom != 1f || photoPanX != 0f || photoPanY != 0f)) {
                scale = baseScale * photoZoom
                dx = vw / 2f + (baseDx - vw / 2f) * photoZoom + photoPanX
                dy = vh / 2f + (baseDy - vh / 2f) * photoZoom + photoPanY
            } else {
                scale = baseScale
                dx = baseDx
                dy = baseDy
            }

            val multiCrowd = faces.size >= 3
            nameTextPaint.textSize = TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_SP,
                if (multiCrowd) 11.5f else 14.5f,
                resources.displayMetrics
            )
            val subSp = if (multiCrowd) 9.5f else 11.5f
            subTextPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, subSp, resources.displayMetrics)
            suspectSubTextPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, subSp, resources.displayMetrics)

            val cornerR = dp(if (multiCrowd) 7f else 10f).toFloat()
            val padH = dp(if (multiCrowd) 5.5f else 8.5f).toFloat()
            val padV = dp(if (multiCrowd) 2.5f else 4.5f).toFloat()
            val gap = dp(if (multiCrowd) 2.5f else 5f).toFloat()
            val touchMargin = dp(if (multiCrowd) 6f else 12f).toFloat()
            val isLandscape = vw > vh
            val minTop = dp(if (isUiHidden) 10f else if (isLandscape) 58f else 80f).toFloat()
            val maxBottom = vh - dp(if (isUiHidden) 10f else if (isLandscape) 94f else 126f).toFloat()
            val placedBadges = mutableListOf<RectF>()
            val allFaceBoxes = mutableListOf<RectF>()

            // Vẽ tất cả khung mặt trước để nhãn nổi rõ ở lớp trên
            var focusedBoxRect: RectF? = null
            for (f in faces) {
                val boxRect = RectF(
                    f.left * scale + dx,
                    f.top * scale + dy,
                    f.right * scale + dx,
                    f.bottom * scale + dy
                )
                allFaceBoxes.add(boxRect)
                if (isFocusedFace(f)) {
                    focusedBoxRect = boxRect
                } else {
                    val boxPaint = if (f.hoTen != null && f.candidates.isNotEmpty()) {
                        if (f.isPinned) pinnedBoxPaint else if (f.isCertain) matchedBoxPaint else suspectBoxPaint
                    } else {
                        unknownBoxPaint
                    }
                    canvas.drawRoundRect(boxRect, cornerR, cornerR, boxPaint)
                }
            }
            focusedBoxRect?.let { fr ->
                canvas.drawRoundRect(fr, cornerR, cornerR, focusedGlowPaint)
                canvas.drawRoundRect(fr, cornerR, cornerR, focusedBoxPaint)
            }

            // CHẾ ĐỘ CAMERA TRỰC TIẾP (không đóng băng): ghim tên cố định ngay trên trán từng khuôn mặt
            // Không đổi cỡ chữ đột ngột, không đổi thứ tự, không chạy bộ xếp dây nối -> KHÔNG BAO GIỜ giật tên đi chỗ khác khi lia máy!
            if (!isFrozen.get()) {
                nameTextPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 12.2f, resources.displayMetrics)
                subTextPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 9.6f, resources.displayMetrics)
                suspectSubTextPaint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 9.6f, resources.displayMetrics)
                val livePadH = dp(6.5f).toFloat()
                val livePadV = dp(3.0f).toFloat()
                val liveGap = dp(4.0f).toFloat()
                val liveCorner = dp(8.0f).toFloat()
                val liveMarginX = dp(4f).toFloat()
                val line1H = nameTextPaint.fontSpacing
                val line2H = subTextPaint.fontSpacing

                for (f in faces) {
                    val left = f.left * scale + dx
                    val top = f.top * scale + dy
                    val right = f.right * scale + dx
                    val bottom = f.bottom * scale + dy
                    val boxRect = RectF(left, top, right, bottom)
                    val centerX = (left + right) * 0.5f

                    if (f.hoTen != null && f.candidates.isNotEmpty()) {
                        val bgPaint = if (f.isPinned) pinnedBgPaint else if (f.isCertain) badgeBgPaint else suspectBgPaint
                        val borderPaint = if (f.isPinned) pinnedBorderPaint else if (f.isCertain) badgeBorderPaint else suspectBorderPaint
                        val sPaint = if (f.isCertain) subTextPaint else suspectSubTextPaint
                        val pct = (f.score * 100f).toInt().coerceIn(45, 99)
                        val title = if (f.isPinned) {
                            if (attendanceMode) "✓ ${f.hoTen}" else "📌 ${f.hoTen}"
                        } else if (f.isCertain) {
                            f.hoTen
                        } else {
                            "${f.hoTen}?"
                        }
                        val lopShort = if (!f.lop.isNullOrBlank()) f.lop else "HS"
                        val sub = if (f.isCertain) "$lopShort • $pct%" else "$lopShort • $pct% ›"

                        val titleW = nameTextPaint.measureText(title)
                        val subW = sPaint.measureText(sub)
                        val badgeW = max(titleW, subW) + livePadH * 2f
                        val badgeH = line1H + line2H + livePadV * 2f

                        val maxLeft = max(liveMarginX, vw - badgeW - liveMarginX)
                        val bx = (centerX - badgeW * 0.5f).coerceIn(liveMarginX, maxLeft)
                        // Ghim cố định ngay trên trán khuôn mặt (chỉ kẹp nhẹ mép trên màn hình, không nhảy xuống dưới)
                        val by = (top - badgeH - liveGap).coerceIn(minTop, max(minTop, maxBottom - badgeH))
                        val badgeRect = RectF(bx, by, bx + badgeW, by + badgeH)

                        canvas.drawRoundRect(badgeRect, liveCorner, liveCorner, bgPaint)
                        canvas.drawRoundRect(badgeRect, liveCorner, liveCorner, borderPaint)
                        val tx = badgeRect.left + livePadH
                        val y1 = badgeRect.top + livePadV - nameTextPaint.ascent()
                        canvas.drawText(title, tx, y1, nameTextPaint)
                        val y2 = badgeRect.top + livePadV + line1H - sPaint.ascent()
                        canvas.drawText(sub, tx, y2, sPaint)

                        hitTargets.add(
                            HitTarget(
                                RectF(
                                    badgeRect.left - touchMargin,
                                    badgeRect.top - touchMargin,
                                    badgeRect.right + touchMargin,
                                    badgeRect.bottom + touchMargin
                                ),
                                f.isCertain,
                                f.candidates,
                                f.faceIndex
                            )
                        )
                        hitTargets.add(
                            HitTarget(
                                RectF(
                                    boxRect.left - touchMargin,
                                    boxRect.top - touchMargin,
                                    boxRect.right + touchMargin,
                                    boxRect.bottom + touchMargin
                                ),
                                f.isCertain,
                                f.candidates,
                                f.faceIndex
                            )
                        )
                    } else if (!f.qualityHint.isNullOrBlank()) {
                        val hintW = unknownTextPaint.measureText(f.qualityHint)
                        val hx = (centerX - hintW * 0.5f).coerceIn(liveMarginX, max(liveMarginX, vw - hintW - liveMarginX))
                        val hy = (top - dp(5f)).coerceIn(minTop + dp(14f), maxBottom)
                        canvas.drawText(f.qualityHint, hx, hy, unknownTextPaint)
                    }
                }
                return
            }

            val hasRecognized = faces.any { it.hoTen != null && it.candidates.isNotEmpty() }

            // Thuật toán sắp xếp bảng tên thông minh: phân vùng hàng trên/dưới, tránh cắt chéo dây nối, tránh đè mặt, vẽ 2 lớp (dây dưới, nhãn trên)
            fun ccw(ax: Float, ay: Float, bx: Float, by: Float, cx: Float, cy: Float): Boolean =
                (cy - ay) * (bx - ax) > (by - ay) * (cx - ax)

            fun segsCross(ax: Float, ay: Float, bx: Float, by: Float, cx: Float, cy: Float, dx2: Float, dy2: Float): Boolean {
                if (max(ax, bx) < min(cx, dx2) || max(cx, dx2) < min(ax, bx) || max(ay, by) < min(cy, dy2) || max(cy, dy2) < min(ay, by)) return false
                return (ccw(ax, ay, cx, cy, dx2, dy2) != ccw(bx, by, cx, cy, dx2, dy2)) &&
                    (ccw(ax, ay, bx, by, cx, cy) != ccw(ax, ay, bx, by, dx2, dy2))
            }

            fun segHitsRect(x1: Float, y1: Float, x2: Float, y2: Float, r: RectF): Boolean {
                if (max(x1, x2) < r.left || min(x1, x2) > r.right || max(y1, y2) < r.top || min(y1, y2) > r.bottom) return false
                if (r.contains(x1, y1) || r.contains(x2, y2)) return true
                return segsCross(x1, y1, x2, y2, r.left, r.top, r.right, r.top) ||
                    segsCross(x1, y1, x2, y2, r.right, r.top, r.right, r.bottom) ||
                    segsCross(x1, y1, x2, y2, r.right, r.bottom, r.left, r.bottom) ||
                    segsCross(x1, y1, x2, y2, r.left, r.bottom, r.left, r.top)
            }

            data class LabelDrawPlan(
                val face: OverlayFace,
                val boxRect: RectF,
                val badgeRect: RectF,
                val title: String,
                val sub: String,
                val bgPaint: Paint,
                val borderPaint: Paint,
                val sPaint: Paint,
                val lineColor: Int,
                val hasLeader: Boolean,
                val ax: Float,
                val ay: Float,
                val fx: Float,
                val fy: Float
            )

            val recognizedScreenY = faces
                .filter { it.hoTen != null && it.candidates.isNotEmpty() }
                .map { ((it.top + it.bottom) * 0.5f) * scale + dy }
                .sorted()
            val splitY = if (recognizedScreenY.size >= 4) {
                recognizedScreenY[(recognizedScreenY.size * 60 / 100).coerceIn(0, recognizedScreenY.lastIndex)]
            } else {
                vh * 0.65f
            }

            // Sắp xếp theo từng hàng: hàng trên cùng đi trước (ưu tiên đặt phía trên), hàng dưới cùng đi sau (ưu tiên đặt phía dưới)
            val orderedFaces = faces.sortedWith(
                compareBy<OverlayFace> { f ->
                    val cy = ((f.top + f.bottom) * 0.5f) * scale + dy
                    if (cy <= splitY) 0 else 1
                }.thenBy { f ->
                    val cy = ((f.top + f.bottom) * 0.5f) * scale + dy
                    val band = (cy / max(1f, dp(42f).toFloat())).toInt()
                    if (cy <= splitY) band else -band
                }.thenBy { it.left }
            )

            val placedSegments = ArrayList<FloatArray>()
            val drawPlans = ArrayList<LabelDrawPlan>()
            val marginX = dp(6f).toFloat()
            val labelPad = dp(4f).toFloat()
            val facePad = dp(2f).toFloat()

            for (f in orderedFaces) {
                val left = f.left * scale + dx
                val top = f.top * scale + dy
                val right = f.right * scale + dx
                val bottom = f.bottom * scale + dy
                val boxRect = RectF(left, top, right, bottom)
                val centerX = (left + right) * 0.5f
                val centerY = (top + bottom) * 0.5f

                if (f.hoTen != null && f.candidates.isNotEmpty()) {
                    val bgPaint = if (f.isPinned) pinnedBgPaint else if (f.isCertain) badgeBgPaint else suspectBgPaint
                    val borderPaint = if (f.isPinned) pinnedBorderPaint else if (f.isCertain) badgeBorderPaint else suspectBorderPaint
                    val sPaint = if (f.isCertain) subTextPaint else suspectSubTextPaint

                    val pct = (f.score * 100f).toInt().coerceIn(45, 99)
                    val title = if (f.isPinned) {
                        if (attendanceMode) "✓ ${f.hoTen}" else "📌 ${f.hoTen}"
                    } else if (f.isCertain) {
                        f.hoTen
                    } else if (multiCrowd) {
                        "${f.hoTen}?"
                    } else {
                        "Có thể: ${f.hoTen}?"
                    }
                    val lopShort = if (!f.lop.isNullOrBlank()) f.lop else "HS"
                    val sub = if (multiCrowd) {
                        if (f.isCertain) "$lopShort • $pct%" else "$lopShort • $pct% ›"
                    } else if (f.isCertain) {
                        "Lớp $lopShort • $pct% • Chạm xem ›"
                    } else if (f.candidates.size > 1) {
                        "Lớp $lopShort • $pct% • ${f.candidates.size} gợi ý ›"
                    } else {
                        "Lớp $lopShort • $pct% • Nghi ngờ ›"
                    }

                    val titleW = nameTextPaint.measureText(title)
                    val subW = sPaint.measureText(sub)
                    val badgeW = max(titleW, subW) + padH * 2f
                    val line1H = nameTextPaint.fontSpacing
                    val line2H = sPaint.fontSpacing
                    val badgeH = line1H + line2H + padV * 2f

                    val maxLeft = max(marginX, vw - badgeW - marginX)
                    val maxTop = max(minTop, maxBottom - badgeH)
                    val baseLeft = (centerX - badgeW * 0.5f).coerceIn(marginX, maxLeft)
                    val preferBelow = (centerY > splitY) && (bottom + gap + badgeH <= maxBottom)

                    val stepY = badgeH * 0.62f
                    val candYs = ArrayList<Pair<Float, Boolean>>() // (y, isPreferredSide)
                    val seenY = HashSet<Int>()
                    fun pushY(rawY: Float, pref: Boolean) {
                        val y = rawY.coerceIn(minTop, maxTop)
                        val k = (y * 2f).toInt()
                        if (seenY.add(k)) candYs.add(Pair(y, pref))
                    }
                    if (preferBelow) {
                        for (k in 0..10) {
                            val yDown = bottom + gap + k * stepY
                            if (yDown <= maxTop) pushY(yDown, true)
                        }
                        for (k in 0..8) {
                            val yUp = top - gap - badgeH - k * stepY
                            if (yUp >= minTop) pushY(yUp, false)
                        }
                    } else {
                        for (k in 0..14) {
                            val yUp = top - gap - badgeH - k * stepY
                            if (yUp >= minTop) pushY(yUp, true)
                        }
                        for (k in 0..8) {
                            val yDown = bottom + gap + k * stepY
                            if (yDown <= maxTop) pushY(yDown, false)
                        }
                    }
                    var sy = minTop
                    while (sy <= maxTop) {
                        pushY(sy, false)
                        sy += stepY
                    }

                    val xShifts = floatArrayOf(0f, -badgeW * 0.30f, badgeW * 0.30f, -badgeW * 0.65f, badgeW * 0.65f, -badgeW * 1.05f, badgeW * 1.05f)
                    val candXs = ArrayList<Float>()
                    val seenX = HashSet<Int>()
                    for (sh in xShifts) {
                        val cx = (baseLeft + sh).coerceIn(marginX, maxLeft)
                        if (seenX.add((cx * 2f).toInt())) candXs.add(cx)
                    }

                    var bestRect: RectF? = null
                    var bestScore = Float.MAX_VALUE
                    for ((y, isPrefSide) in candYs) {
                        for (x in candXs) {
                            val cand = RectF(x, y, x + badgeW, y + badgeH)
                            var labelOverlap = 0f
                            for (p in placedBadges) {
                                val ox = min(cand.right + labelPad, p.right) - max(cand.left - labelPad, p.left)
                                val oy = min(cand.bottom + labelPad, p.bottom) - max(cand.top - labelPad, p.top)
                                if (ox > 0f && oy > 0f) labelOverlap += ox * oy
                            }
                            var faceOverlap = 0f
                            for (fb in allFaceBoxes) {
                                val ox = min(cand.right + facePad, fb.right) - max(cand.left - facePad, fb.left)
                                val oy = min(cand.bottom + facePad, fb.bottom) - max(cand.top - facePad, fb.top)
                                if (ox > 0f && oy > 0f) faceOverlap += ox * oy
                            }

                            val isAbove = cand.centerY() < centerY
                            val ax = centerX.coerceIn(cand.left + dp(8f), cand.right - dp(8f))
                            val ay = if (isAbove) cand.bottom else cand.top
                            val fy = if (isAbove) top else bottom

                            var crossings = 0
                            for (seg in placedSegments) {
                                if (segsCross(ax, ay, centerX, fy, seg[0], seg[1], seg[2], seg[3])) {
                                    crossings++
                                }
                            }
                            var faceHits = 0
                            for (fb in allFaceBoxes) {
                                if (fb.left == boxRect.left && fb.top == boxRect.top && fb.right == boxRect.right && fb.bottom == boxRect.bottom) continue
                                if (segHitsRect(ax, ay, centerX, fy, fb)) faceHits++
                            }

                            val distY = abs(ay - fy)
                            val distX = abs(cand.centerX() - centerX)
                            val sidePenalty = if (isPrefSide) 0f else 3200f
                            val score = labelOverlap * 500f +
                                faceOverlap * 120f +
                                crossings * 80000f +
                                faceHits * 22000f +
                                sidePenalty +
                                distY * 1.15f +
                                distX * 2.6f

                            if (score < bestScore) {
                                bestScore = score
                                bestRect = cand
                                if (labelOverlap == 0f && faceOverlap == 0f && crossings == 0 && faceHits == 0 && isPrefSide && distX < dp(4f) && distY < dp(10f)) {
                                    break
                                }
                            }
                        }
                    }

                    val badgeRect = bestRect ?: RectF(baseLeft, (top - gap - badgeH).coerceIn(minTop, maxTop), baseLeft + badgeW, (top - gap - badgeH).coerceIn(minTop, maxTop) + badgeH)
                    placedBadges.add(badgeRect)

                    val isAboveFace = badgeRect.centerY() < centerY
                    val distFromFace = if (badgeRect.bottom < top) {
                        top - badgeRect.bottom
                    } else if (badgeRect.top > bottom) {
                        badgeRect.top - bottom
                    } else {
                        0f
                    }
                    val horizShift = abs(badgeRect.centerX() - centerX)
                    val hasLeader = distFromFace > dp(3f) || horizShift > dp(6f)
                    val ax = centerX.coerceIn(badgeRect.left + dp(8f), badgeRect.right - dp(8f))
                    val ay = if (isAboveFace) badgeRect.bottom else badgeRect.top
                    val fy = if (isAboveFace) top else bottom
                    if (hasLeader) {
                        placedSegments.add(floatArrayOf(ax, ay, centerX, fy))
                    }

                    val lineColor = if (f.isCertain) {
                        Color.argb(205, 52, 211, 153)
                    } else {
                        Color.argb(205, 251, 191, 36)
                    }
                    drawPlans.add(
                        LabelDrawPlan(
                            face = f,
                            boxRect = boxRect,
                            badgeRect = badgeRect,
                            title = title,
                            sub = sub,
                            bgPaint = bgPaint,
                            borderPaint = borderPaint,
                            sPaint = sPaint,
                            lineColor = lineColor,
                            hasLeader = hasLeader,
                            ax = ax,
                            ay = ay,
                            fx = centerX,
                            fy = fy
                        )
                    )
                } else if (!hasRecognized && (!multiCrowd || f.qualityHint != null)) {
                    val label = f.qualityHint ?: if (students.isEmpty()) "Chưa đồng bộ ảnh HS" else "Chưa nhận diện"
                    val lw = unknownTextPaint.measureText(label) + dp(12f)
                    val lh = unknownTextPaint.fontSpacing + dp(6f)
                    val lx = (centerX - lw / 2f).coerceIn(dp(6f).toFloat(), max(dp(6f).toFloat(), vw - lw - dp(6f)))
                    val lRect = placeNonOverlappingRect(
                        lx, top - gap - lh, bottom + gap, lw, lh,
                        minTop, maxBottom, placedBadges
                    )
                    canvas.drawRoundRect(lRect, dp(8f).toFloat(), dp(8f).toFloat(), unknownBgPaint)
                    canvas.drawText(label, lRect.left + dp(6f), lRect.top + dp(3f) - unknownTextPaint.ascent(), unknownTextPaint)
                    hitTargets.add(
                        HitTarget(
                            RectF(
                                lRect.left - touchMargin,
                                lRect.top - touchMargin,
                                lRect.right + touchMargin,
                                lRect.bottom + touchMargin
                            ),
                            false,
                            emptyList(),
                            f.faceIndex
                        )
                    )
                }
                if (f.candidates.isEmpty() && f.faceIndex >= 0) {
                    hitTargets.add(
                        HitTarget(
                            RectF(
                                boxRect.left - touchMargin,
                                boxRect.top - touchMargin,
                                boxRect.right + touchMargin,
                                boxRect.bottom + touchMargin
                            ),
                            false,
                            emptyList(),
                            f.faceIndex
                        )
                    )
                }
            }

            // Lớp 1: vẽ toàn bộ đường nối ở phía dưới
            for (plan in drawPlans) {
                if (plan.hasLeader) {
                    leaderLinePaint.color = plan.lineColor
                    canvas.drawLine(plan.ax, plan.ay, plan.fx, plan.fy, leaderLinePaint)
                    leaderDotPaint.color = plan.lineColor
                    canvas.drawCircle(plan.fx, plan.fy, dp(2.2f).toFloat(), leaderDotPaint)
                }
            }

            // Lớp 2: vẽ toàn bộ khung tên & chữ sắc nét nổi lên trên
            val line2H = subTextPaint.fontSpacing
            for (plan in drawPlans) {
                val badgeRect = plan.badgeRect
                val isFocused = isFocusedFace(plan.face)
                canvas.drawRoundRect(badgeRect, dp(9f).toFloat(), dp(9f).toFloat(), plan.bgPaint)
                canvas.drawRoundRect(badgeRect, dp(9f).toFloat(), dp(9f).toFloat(), if (isFocused) focusedBadgeBorderPaint else plan.borderPaint)

                val textX = badgeRect.left + padH
                val titleY = badgeRect.top + padV - nameTextPaint.ascent()
                val subY = titleY + line2H
                canvas.drawText(plan.title, textX, titleY, nameTextPaint)
                canvas.drawText(plan.sub, textX, subY, plan.sPaint)

                hitTargets.add(
                    HitTarget(
                        RectF(
                            badgeRect.left - touchMargin,
                            badgeRect.top - touchMargin,
                            badgeRect.right + touchMargin,
                            badgeRect.bottom + touchMargin
                        ),
                        plan.face.isCertain,
                        plan.face.candidates,
                        plan.face.faceIndex,
                        isLabelBadge = true
                    )
                )
                hitTargets.add(
                    HitTarget(
                        RectF(
                            plan.boxRect.left - touchMargin,
                            plan.boxRect.top - touchMargin,
                            plan.boxRect.right + touchMargin,
                            plan.boxRect.bottom + touchMargin
                        ),
                        plan.face.isCertain,
                        plan.face.candidates,
                        plan.face.faceIndex
                    )
                )
            }
        }

        override fun onTouchEvent(event: MotionEvent): Boolean {
            scaleDetector.onTouchEvent(event)
            gestureDetector.onTouchEvent(event)
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    focusAnimator?.cancel()
                    focusAnimator = null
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
                            if (event.eventTime - lastPinchEndMs >= 120L) {
                                photoPanX += (nx - lastTouchX)
                                photoPanY += (ny - lastTouchY)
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
