package vn.dnt.vnedutools.vnedu_tools_dnt

import ai.onnxruntime.OnnxJavaType
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.FloatBuffer
import java.util.Collections
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

class FaceEmbedder(context: Context) {
    data class ModelSpec(
        val id: String,
        val filePath: String = ""
    )

    data class BatchFaceInput(
        val face: Face?,
        val rect: Rect,
        val kps5: FloatArray? = null
    )

    data class ScrfdFace(
        val box: Rect,
        val kps5: FloatArray,
        val score: Float
    )

    private val appCtx = context.applicationContext

    private var ortEnv: OrtEnvironment? = null
    private val onnxSessions = HashMap<String, OrtSession>()
    private val onnxPaths = HashMap<String, String>()
    private var reusableNchwBuf: FloatArray? = null
    private var reusableScrfdBuf: FloatArray? = null
    private var reusableBatchBuf: FloatArray? = null
    // Khóa tách biệt cho SCRFD (tìm mặt) và Nhận diện (ArcFace/AdaFace) để 2 luồng camera trực tiếp chạy song song thật sự
    private val scrfdLock = Any()
    private val recogLock = Any()
    private val alignPool = java.util.concurrent.Executors.newFixedThreadPool(
        (Runtime.getRuntime().availableProcessors() / 2).coerceIn(2, 4)
    )

    private val accurateDetector: FaceDetector by lazy {
        val opts = FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
            .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
            .setMinFaceSize(0.08f)
            .build()
        FaceDetection.getClient(opts)
    }

    @Synchronized
    private fun ensureBuiltInArcFaceLitePath(): String? {
        return try {
            CoreAiModelManager.ensureModel(appCtx, CoreAiModelManager.MODEL_ARCFACE_LITE, allowDownload = true)?.absolutePath
        } catch (_: Throwable) {
            null
        }
    }

    @Volatile
    var lastLoadError: String? = null
    private val failedLoadUntilMs = HashMap<String, Long>()

    @Synchronized
    private fun getOrLoadOnnxSession(modelId: String, filePath: String): OrtSession? {
        val nowMs = System.currentTimeMillis()
        val existing = onnxSessions[modelId]
        val resolvedPath = if (filePath.isNotBlank() && File(filePath).exists()) {
            filePath
        } else if (modelId == "arcface_mbf") {
            ensureBuiltInArcFaceLitePath() ?: run {
                lastLoadError = "Đang tải mô hình Lite từ máy chủ (cần mạng lần đầu)"
                return null
            }
        } else {
            lastLoadError = "Chưa tải xong mô hình $modelId"
            return null
        }
        if (existing != null && onnxPaths[modelId] == resolvedPath) {
            return existing
        }
        val failUntil = failedLoadUntilMs[resolvedPath] ?: 0L
        if (nowMs < failUntil) {
            return null
        }
        val f = File(resolvedPath)
        if (!f.exists() || f.length() < 1024 * 512) {
            lastLoadError = "Tệp mô hình $modelId chưa đầy đủ"
            return null
        }
        val env = try {
            ortEnv ?: OrtEnvironment.getEnvironment().also { ortEnv = it }
        } catch (e: Throwable) {
            lastLoadError = e.message ?: "Lỗi khởi tạo ONNX Runtime"
            failedLoadUntilMs[resolvedPath] = nowMs + 5000L
            return null
        }
        val threads = Runtime.getRuntime().availableProcessors().coerceIn(2, 4)
        // Dùng thuần CPU EP (MLAS ARM64 NEON) — không bật XNNPACK vì ORT Android 1.20.0 gây crash native C++ trên mô hình trục động
        val optLevels = listOf(
            OrtSession.SessionOptions.OptLevel.ALL_OPT,
            OrtSession.SessionOptions.OptLevel.BASIC_OPT,
            OrtSession.SessionOptions.OptLevel.NO_OPT
        )
        var lastErr: Throwable? = null
        for (lvl in optLevels) {
            var opts: OrtSession.SessionOptions? = null
            try {
                opts = OrtSession.SessionOptions().apply {
                    setIntraOpNumThreads(threads)
                    setInterOpNumThreads(1)
                    setOptimizationLevel(lvl)
                }
                val session = env.createSession(f.absolutePath, opts)
                try { existing?.close() } catch (_: Throwable) {}
                onnxSessions[modelId] = session
                onnxPaths[modelId] = resolvedPath
                failedLoadUntilMs.remove(resolvedPath)
                lastLoadError = null
                return session
            } catch (e: Throwable) {
                lastErr = e
            } finally {
                try { opts?.close() } catch (_: Throwable) {}
            }
        }
        lastLoadError = lastErr?.message ?: "Không nạp được mô hình $modelId"
        failedLoadUntilMs[resolvedPath] = nowMs + 5000L
        return null
    }

    /**
     * Tính ma trận biến đổi đồng dạng 2D (Umeyama Similarity Transform) tối ưu bình phương tối thiểu
     * từ 5 điểm mốc (2 mắt, mũi, 2 khóe miệng) sang khung chuẩn 112x112 của AdaFace / ArcFace.
     */
    private fun estimateSimilarityMatrix5Pts(src: FloatArray, dst: FloatArray): Matrix? {
        if (src.size < 10 || dst.size < 10) return null
        val n = 5
        var meanSx = 0.0
        var meanSy = 0.0
        var meanDx = 0.0
        var meanDy = 0.0
        for (i in 0 until n) {
            meanSx += src[i * 2]
            meanSy += src[i * 2 + 1]
            meanDx += dst[i * 2]
            meanDy += dst[i * 2 + 1]
        }
        meanSx /= n
        meanSy /= n
        meanDx /= n
        meanDy /= n

        var denom = 0.0
        var numA = 0.0
        var numB = 0.0
        for (i in 0 until n) {
            val sx = src[i * 2] - meanSx
            val sy = src[i * 2 + 1] - meanSy
            val dx = dst[i * 2] - meanDx
            val dy = dst[i * 2 + 1] - meanDy
            denom += sx * sx + sy * sy
            numA += sx * dx + sy * dy
            numB += sx * dy - sy * dx
        }
        if (denom < 1e-4) return null
        val a = (numA / denom).toFloat()
        val b = (numB / denom).toFloat()
        val scale = sqrt((a * a + b * b).toDouble()).toFloat()
        if (!scale.isFinite() || scale < 0.05f || scale > 20f) return null
        val tx = (meanDx - (a * meanSx - b * meanSy)).toFloat()
        val ty = (meanDy - (b * meanSx + a * meanSy)).toFloat()
        if (!tx.isFinite() || !ty.isFinite()) return null

        val m = Matrix()
        m.setValues(floatArrayOf(a, -b, tx, b, a, ty, 0f, 0f, 1f))
        return m
    }

    /**
     * Căn chỉnh khuôn mặt bằng biến đổi đồng dạng 5 điểm mốc (Umeyama) cho AdaFace / ArcFace
     * và tự lùi về 2 điểm mắt khi thiếu mốc mũi/miệng (đeo khẩu trang, che khuất).
     * - FaceNet-512 (160x160): chuẩn MTCNN (55.2, 66.4) & (104.8, 66.4)
     * - AdaFace / ArcFace ONNX (112x112): chuẩn 5 điểm InsightFace
     */
    private fun createAlignedFaceBitmap(
        bitmap: Bitmap,
        face: Face?,
        faceRect: Rect,
        targetW: Int,
        targetH: Int,
        isArcFace: Boolean,
        kps5: FloatArray? = null
    ): Bitmap? {
        val bw = bitmap.width
        val bh = bitmap.height
        if (bw <= 0 || bh <= 0) return null

        if (isArcFace && kps5 != null && kps5.size >= 10) {
            val sx = targetW / 112.0f
            val sy = targetH / 112.0f
            val dst5 = floatArrayOf(
                38.2946f * sx, 51.6963f * sy,
                73.5318f * sx, 51.5014f * sy,
                56.0252f * sx, 71.7366f * sy,
                41.5493f * sx, 92.3655f * sy,
                70.7299f * sx, 92.2041f * sy
            )
            val m5 = estimateSimilarityMatrix5Pts(kps5, dst5)
            if (m5 != null) {
                val outBmp = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(outBmp)
                val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
                canvas.drawBitmap(bitmap, m5, paint)
                return outBmp
            }
        }

        val lEye = face?.getLandmark(FaceLandmark.LEFT_EYE)?.position
        val rEye = face?.getLandmark(FaceLandmark.RIGHT_EYE)?.position
        if (lEye != null && rEye != null) {
            val leftPt = if (lEye.x <= rEye.x) lEye else rEye
            val rightPt = if (lEye.x <= rEye.x) rEye else lEye
            val eyeDx = rightPt.x - leftPt.x
            val eyeDy = rightPt.y - leftPt.y
            val eyeDist = sqrt((eyeDx * eyeDx + eyeDy * eyeDy).toDouble()).toFloat()
            if (eyeDist >= 10f) {
                if (isArcFace) {
                    val nose = face?.getLandmark(FaceLandmark.NOSE_BASE)?.position
                    val mLeftRaw = face?.getLandmark(FaceLandmark.MOUTH_LEFT)?.position
                    val mRightRaw = face?.getLandmark(FaceLandmark.MOUTH_RIGHT)?.position
                    if (nose != null && mLeftRaw != null && mRightRaw != null) {
                        val mLeft = if (mLeftRaw.x <= mRightRaw.x) mLeftRaw else mRightRaw
                        val mRight = if (mLeftRaw.x <= mRightRaw.x) mRightRaw else mLeftRaw
                        val mouthDx = mRight.x - mLeft.x
                        val mouthDy = mRight.y - mLeft.y
                        val mouthDist = sqrt((mouthDx * mouthDx + mouthDy * mouthDy).toDouble()).toFloat()
                        if (mouthDist >= eyeDist * 0.35f) {
                            val sx = targetW / 112.0f
                            val sy = targetH / 112.0f
                            val src5 = floatArrayOf(
                                leftPt.x, leftPt.y,
                                rightPt.x, rightPt.y,
                                nose.x, nose.y,
                                mLeft.x, mLeft.y,
                                mRight.x, mRight.y
                            )
                            val dst5 = floatArrayOf(
                                38.2946f * sx, 51.6963f * sy,
                                73.5318f * sx, 51.5014f * sy,
                                56.0252f * sx, 71.7366f * sy,
                                41.5493f * sx, 92.3655f * sy,
                                70.7299f * sx, 92.2041f * sy
                            )
                            val m5 = estimateSimilarityMatrix5Pts(src5, dst5)
                            if (m5 != null) {
                                val outBmp = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
                                val canvas = Canvas(outBmp)
                                val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
                                canvas.drawBitmap(bitmap, m5, paint)
                                return outBmp
                            }
                        }
                    }
                }

                val srcPts = floatArrayOf(leftPt.x, leftPt.y, rightPt.x, rightPt.y)
                val dstPts = if (isArcFace) {
                    val sx = targetW / 112.0f
                    val sy = targetH / 112.0f
                    floatArrayOf(
                        38.2946f * sx, 51.6963f * sy,
                        73.5318f * sx, 51.5014f * sy
                    )
                } else {
                    val sx = targetW / 160.0f
                    val sy = targetH / 160.0f
                    floatArrayOf(
                        55.2f * sx, 66.4f * sy,
                        104.8f * sx, 66.4f * sy
                    )
                }
                val matrix = Matrix()
                if (matrix.setPolyToPoly(srcPts, 0, dstPts, 0, 2)) {
                    val outBmp = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(outBmp)
                    val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
                    canvas.drawBitmap(bitmap, matrix, paint)
                    return outBmp
                }
            }
        }

        val side = (max(faceRect.width(), faceRect.height()) * 1.16f).toInt().coerceAtLeast(16)
        val cx = faceRect.centerX()
        val cy = faceRect.centerY()
        val left = max(0, cx - side / 2)
        val top = max(0, cy - side / 2)
        val right = min(bw, left + side)
        val bottom = min(bh, top + side)
        val cropW = right - left
        val cropH = bottom - top
        if (cropW < 12 || cropH < 12) return null

        var cropped: Bitmap? = null
        return try {
            cropped = Bitmap.createBitmap(bitmap, left, top, cropW, cropH)
            Bitmap.createScaledBitmap(cropped, targetW, targetH, true)
        } catch (_: Throwable) {
            null
        } finally {
            try { cropped?.recycle() } catch (_: Throwable) {}
        }
    }

    /**
     * Tự động cân bằng sáng ngược sáng (adaptive gamma trên kênh độ sáng) + làm nét nhẹ 3x3
     * để nhận diện tốt hơn học sinh ngồi ngược sáng cửa sổ hoặc ở bàn cuối.
     */
    private fun enhanceAlignedPixels(pixels: IntArray, w: Int, h: Int) {
        val n = w * h
        if (n <= 0 || pixels.size < n) return
        val hist = IntArray(256)
        var sumL = 0L
        for (i in 0 until n) {
            val px = pixels[i]
            val r = (px shr 16) and 0xFF
            val g = (px shr 8) and 0xFF
            val b = px and 0xFF
            val luma = ((77 * r + 150 * g + 29 * b) shr 8).coerceIn(0, 255)
            hist[luma]++
            sumL += luma
        }
        val meanL = sumL.toFloat() / n.toFloat()

        // Tìm phân vị p2 và p98 để phát hiện mặt bị lóa mù/tương phản thấp do ngược sáng cửa sổ
        val p2Target = (n * 0.02f).toInt()
        val p98Target = (n * 0.98f).toInt()
        var acc = 0
        var p2 = 0
        var p98 = 255
        for (v in 0..255) {
            acc += hist[v]
            if (acc >= p2Target) { p2 = v; break }
        }
        acc = 0
        for (v in 0..255) {
            acc += hist[v]
            if (acc >= p98Target) { p98 = v; break }
        }
        val span = (p98 - p2).coerceAtLeast(1)
        val gamma = when {
            meanL < 60f -> 0.66f
            meanL < 85f -> 0.77f
            meanL < 98f -> 0.88f
            else -> 1.0f
        }
        val needHazeStretch = span < 105 && meanL in 65f..215f
        if (gamma >= 0.99f && !needHazeStretch) return

        // Dùng bảng tra LUT 256 phần tử thay vì Math.pow từng pixel (nhanh gấp ~20 lần)
        val scaleLut = FloatArray(256) { 1.0f }
        for (c in 3..255) {
            var target = c.toFloat()
            if (needHazeStretch) {
                val stretched = ((c - p2).toFloat() / span.toFloat()).coerceIn(0f, 1f) * 235f + 10f
                // Trộn 55% ảnh kéo tương phản + 45% ảnh gốc để không làm gắt nhiễu
                target = target * 0.45f + stretched * 0.55f
            }
            if (gamma < 0.99f) {
                target = (Math.pow((target / 255.0).coerceIn(0.0, 1.0), gamma.toDouble()) * 255.0).toFloat()
            }
            scaleLut[c] = (target / c.toFloat()).coerceIn(0.72f, 1.95f)
        }
        for (i in 0 until n) {
            val px = pixels[i]
            val r = (px shr 16) and 0xFF
            val g = (px shr 8) and 0xFF
            val b = px and 0xFF
            val luma = ((77 * r + 150 * g + 29 * b) shr 8).coerceIn(0, 255)
            val sc = scaleLut[luma]
            val nr = (r * sc).toInt().coerceIn(0, 255)
            val ng = (g * sc).toInt().coerceIn(0, 255)
            val nb = (b * sc).toInt().coerceIn(0, 255)
            pixels[i] = (0xFF shl 24) or (nr shl 16) or (ng shl 8) or nb
        }
    }

    private fun runOnnxArcFaceInference(
        env: OrtEnvironment,
        session: OrtSession,
        modelId: String,
        pixels: IntArray,
        w: Int,
        h: Int,
        flipHorizontal: Boolean
    ): FloatArray? {
        val hw = w * h
        val inputName = session.inputNames.firstOrNull() ?: return null
        val isUint8Nhwc = modelId == "adaface_ir18_wf4m"
        val isFloatNhwc = modelId == "ghostfacenet_v2"
        val isRaw0to255Nchw = modelId == "edgeface_s"
        val isBgr = modelId == "adaface_ir50"

        var tensor: OnnxTensor? = null
        var result: OrtSession.Result? = null
        return try {
            tensor = if (isUint8Nhwc) {
                val buf = ByteBuffer.allocateDirect(hw * 3)
                for (y in 0 until h) {
                    val rowOffset = y * w
                    for (x in 0 until w) {
                        val srcX = if (flipHorizontal) (w - 1 - x) else x
                        val px = pixels[rowOffset + srcX]
                        buf.put(((px shr 16) and 0xFF).toByte())
                        buf.put(((px shr 8) and 0xFF).toByte())
                        buf.put((px and 0xFF).toByte())
                    }
                }
                buf.rewind()
                OnnxTensor.createTensor(env, buf, longArrayOf(1L, h.toLong(), w.toLong(), 3L), OnnxJavaType.UINT8)
            } else if (isFloatNhwc) {
                val data = FloatArray(hw * 3)
                var idx = 0
                for (y in 0 until h) {
                    val rowOffset = y * w
                    for (x in 0 until w) {
                        val srcX = if (flipHorizontal) (w - 1 - x) else x
                        val px = pixels[rowOffset + srcX]
                        data[idx++] = (((px shr 16) and 0xFF).toFloat() - 127.5f) / 127.5f
                        data[idx++] = (((px shr 8) and 0xFF).toFloat() - 127.5f) / 127.5f
                        data[idx++] = ((px and 0xFF).toFloat() - 127.5f) / 127.5f
                    }
                }
                OnnxTensor.createTensor(env, FloatBuffer.wrap(data), longArrayOf(1L, h.toLong(), w.toLong(), 3L))
            } else {
                val needed = 3 * hw
                val data = reusableNchwBuf?.takeIf { it.size == needed }
                    ?: FloatArray(needed).also { reusableNchwBuf = it }
                for (y in 0 until h) {
                    val rowOffset = y * w
                    for (x in 0 until w) {
                        val srcX = if (flipHorizontal) (w - 1 - x) else x
                        val px = pixels[rowOffset + srcX]
                        val outIdx = rowOffset + x
                        val rRaw = ((px shr 16) and 0xFF).toFloat()
                        val gRaw = ((px shr 8) and 0xFF).toFloat()
                        val bRaw = (px and 0xFF).toFloat()
                        val r = if (isRaw0to255Nchw) rRaw else (rRaw - 127.5f) / 127.5f
                        val g = if (isRaw0to255Nchw) gRaw else (gRaw - 127.5f) / 127.5f
                        val b = if (isRaw0to255Nchw) bRaw else (bRaw - 127.5f) / 127.5f
                        if (isBgr) {
                            data[outIdx] = b
                            data[hw + outIdx] = g
                            data[2 * hw + outIdx] = r
                        } else {
                            data[outIdx] = r
                            data[hw + outIdx] = g
                            data[2 * hw + outIdx] = b
                        }
                    }
                }
                OnnxTensor.createTensor(env, FloatBuffer.wrap(data), longArrayOf(1L, 3L, h.toLong(), w.toLong()))
            }
            result = session.run(Collections.singletonMap(inputName, tensor))
            val rawOut = result.get(0).value
            val vec: FloatArray? = when (rawOut) {
                is Array<*> -> (rawOut.firstOrNull() as? FloatArray)
                is FloatArray -> rawOut
                else -> null
            }
            if (vec != null && vec.size >= 32) l2Normalize(vec) else null
        } catch (_: Throwable) {
            null
        } finally {
            try { result?.close() } catch (_: Throwable) {}
            try { tensor?.close() } catch (_: Throwable) {}
        }
    }

    fun detectFacesScrfd(
        bitmap: Bitmap,
        modelPath: String,
        modelId: String = "scrfd_10g",
        scoreThresh: Float = 0.42f,
        nmsThresh: Float = 0.40f,
        inSize: Int = 640
    ): List<ScrfdFace> = synchronized(scrfdLock) {
        val session = getOrLoadOnnxSession(modelId, modelPath) ?: return@synchronized emptyList()
        val env = ortEnv ?: return@synchronized emptyList()
        val srcW = bitmap.width
        val srcH = bitmap.height
        if (srcW < 24 || srcH < 24) return@synchronized emptyList()

        val effSize = if (inSize >= 320 && inSize % 32 == 0) inSize else 640
        val scale = min(effSize.toFloat() / srcW.toFloat(), effSize.toFloat() / srcH.toFloat())
        val newW = (srcW * scale).toInt().coerceIn(1, effSize)
        val newH = (srcH * scale).toInt().coerceIn(1, effSize)
        var resized: Bitmap? = null
        var tensor: OnnxTensor? = null
        var results: OrtSession.Result? = null
        try {
            resized = Bitmap.createScaledBitmap(bitmap, newW, newH, true)
            val pixels = IntArray(newW * newH)
            resized.getPixels(pixels, 0, newW, 0, 0, newW, newH)
            val area = effSize * effSize
            val neededScrfd = 3 * area
            val data = reusableScrfdBuf?.takeIf { it.size == neededScrfd }
                ?: FloatArray(neededScrfd).also { reusableScrfdBuf = it }
            val padVal = -127.5f / 128.0f
            java.util.Arrays.fill(data, padVal)
            for (y in 0 until newH) {
                val srcRow = y * newW
                val dstRow = y * effSize
                for (x in 0 until newW) {
                    val px = pixels[srcRow + x]
                    val outIdx = dstRow + x
                    data[outIdx] = (((px shr 16) and 0xFF).toFloat() - 127.5f) / 128.0f
                    data[area + outIdx] = (((px shr 8) and 0xFF).toFloat() - 127.5f) / 128.0f
                    data[2 * area + outIdx] = ((px and 0xFF).toFloat() - 127.5f) / 128.0f
                }
            }
            val inputName = session.inputNames.firstOrNull() ?: return emptyList()
            tensor = OnnxTensor.createTensor(env, FloatBuffer.wrap(data), longArrayOf(1L, 3L, effSize.toLong(), effSize.toLong()))
            results = session.run(Collections.singletonMap(inputName, tensor))
            if (results.size() < 9) return emptyList()

            val strides = intArrayOf(8, 16, 32)
            val rawList = mutableListOf<ScrfdFace>()
            for (sIdx in 0..2) {
                val stride = strides[sIdx]
                val fmW = effSize / stride
                val fmH = effSize / stride
                @Suppress("UNCHECKED_CAST")
                val scores = results.get(sIdx).value as? Array<FloatArray> ?: continue
                @Suppress("UNCHECKED_CAST")
                val bboxes = results.get(sIdx + 3).value as? Array<FloatArray> ?: continue
                @Suppress("UNCHECKED_CAST")
                val kpss = results.get(sIdx + 6).value as? Array<FloatArray> ?: continue
                val total = min(scores.size, min(bboxes.size, kpss.size))
                var idx = 0
                for (y in 0 until fmH) {
                    val cy = (y * stride).toFloat()
                    for (x in 0 until fmW) {
                        val cx = (x * stride).toFloat()
                        for (a in 0 until 2) {
                            if (idx >= total) break
                            val sc = scores[idx][0]
                            if (sc >= scoreThresh) {
                                val bb = bboxes[idx]
                                val x1 = ((cx - bb[0] * stride) / scale).toInt().coerceIn(0, srcW - 1)
                                val y1 = ((cy - bb[1] * stride) / scale).toInt().coerceIn(0, srcH - 1)
                                val x2 = ((cx + bb[2] * stride) / scale).toInt().coerceIn(x1 + 1, srcW)
                                val y2 = ((cy + bb[3] * stride) / scale).toInt().coerceIn(y1 + 1, srcH)
                                if (x2 - x1 >= 14 && y2 - y1 >= 14) {
                                    val kp = kpss[idx]
                                    val pts = FloatArray(10)
                                    for (k in 0 until 5) {
                                        pts[k * 2] = (cx + kp[k * 2] * stride) / scale
                                        pts[k * 2 + 1] = (cy + kp[k * 2 + 1] * stride) / scale
                                    }
                                    rawList.add(ScrfdFace(Rect(x1, y1, x2, y2), pts, sc))
                                }
                            }
                            idx++
                        }
                    }
                }
            }
            if (rawList.isEmpty()) return emptyList()
            rawList.sortByDescending { it.score }
            val kept = mutableListOf<ScrfdFace>()
            for (cand in rawList) {
                var suppressed = false
                for (k in kept) {
                    val il = max(cand.box.left, k.box.left)
                    val it = max(cand.box.top, k.box.top)
                    val ir = min(cand.box.right, k.box.right)
                    val ib = min(cand.box.bottom, k.box.bottom)
                    val inter = (ir - il).coerceAtLeast(0) * (ib - it).coerceAtLeast(0)
                    if (inter > 0) {
                        val a1 = cand.box.width() * cand.box.height()
                        val a2 = k.box.width() * k.box.height()
                        val iou = inter.toFloat() / (a1 + a2 - inter).coerceAtLeast(1).toFloat()
                        if (iou > nmsThresh) {
                            suppressed = true
                            break
                        }
                    }
                }
                if (!suppressed) kept.add(cand)
                if (kept.size >= 50) break
            }
            kept
        } catch (_: Throwable) {
            emptyList()
        } finally {
            try { results?.close() } catch (_: Throwable) {}
            try { tensor?.close() } catch (_: Throwable) {}
            try { if (resized != null && resized != bitmap) resized.recycle() } catch (_: Throwable) {}
        }
    }

    @Synchronized
    fun extractEmbedding(bitmap: Bitmap, face: Face, useFlipTta: Boolean = true): FloatArray? {
        return extractEmbeddingsMulti(bitmap, face, listOf(ModelSpec("arcface_mbf", "")), useFlipTta)["arcface_mbf"]
    }

    @Synchronized
    fun warmup(specs: List<ModelSpec>) {
        for (spec in specs) {
            try {
                getOrLoadOnnxSession(spec.id, spec.filePath)
            } catch (_: Throwable) {}
        }
    }

    private fun runOnnxArcFaceBatchInference(
        env: OrtEnvironment,
        session: OrtSession,
        modelId: String,
        pixelsList: List<IntArray>,
        w: Int,
        h: Int,
        flipHorizontal: Boolean
    ): List<FloatArray?>? {
        val batchSize = pixelsList.size
        if (batchSize < 2) return null
        val isUint8Nhwc = modelId == "adaface_ir18_wf4m"
        val isFloatNhwc = modelId == "ghostfacenet_v2"
        if (isUint8Nhwc || isFloatNhwc) return null

        val hw = w * h
        val stridePerSample = 3 * hw
        val inputName = session.inputNames.firstOrNull() ?: return null
        val isRaw0to255Nchw = modelId == "edgeface_s"
        val isBgr = modelId == "adaface_ir50"

        var tensor: OnnxTensor? = null
        var result: OrtSession.Result? = null
        return try {
            val neededBatch = batchSize * stridePerSample
            val data = reusableBatchBuf?.takeIf { it.size == neededBatch }
                ?: FloatArray(neededBatch).also { reusableBatchBuf = it }
            for (b in 0 until batchSize) {
                val pixels = pixelsList[b]
                val base = b * stridePerSample
                for (y in 0 until h) {
                    val rowOffset = y * w
                    for (x in 0 until w) {
                        val srcX = if (flipHorizontal) (w - 1 - x) else x
                        val px = pixels[rowOffset + srcX]
                        val outIdx = rowOffset + x
                        val rRaw = ((px shr 16) and 0xFF).toFloat()
                        val gRaw = ((px shr 8) and 0xFF).toFloat()
                        val bRaw = (px and 0xFF).toFloat()
                        val r = if (isRaw0to255Nchw) rRaw else (rRaw - 127.5f) / 127.5f
                        val g = if (isRaw0to255Nchw) gRaw else (gRaw - 127.5f) / 127.5f
                        val bl = if (isRaw0to255Nchw) bRaw else (bRaw - 127.5f) / 127.5f
                        if (isBgr) {
                            data[base + outIdx] = bl
                            data[base + hw + outIdx] = g
                            data[base + 2 * hw + outIdx] = r
                        } else {
                            data[base + outIdx] = r
                            data[base + hw + outIdx] = g
                            data[base + 2 * hw + outIdx] = bl
                        }
                    }
                }
            }
            tensor = OnnxTensor.createTensor(
                env,
                FloatBuffer.wrap(data),
                longArrayOf(batchSize.toLong(), 3L, h.toLong(), w.toLong())
            )
            result = session.run(Collections.singletonMap(inputName, tensor))
            val rawOut = result.get(0).value
            when (rawOut) {
                is Array<*> -> {
                    if (rawOut.size != batchSize) return null
                    val outList = ArrayList<FloatArray?>(batchSize)
                    for (b in 0 until batchSize) {
                        val vec = rawOut[b] as? FloatArray
                        outList.add(if (vec != null && vec.size >= 32) l2Normalize(vec) else null)
                    }
                    outList
                }
                is FloatArray -> {
                    if (rawOut.size % batchSize != 0) return null
                    val dim = rawOut.size / batchSize
                    if (dim < 32) return null
                    val outList = ArrayList<FloatArray?>(batchSize)
                    for (b in 0 until batchSize) {
                        val slice = FloatArray(dim)
                        System.arraycopy(rawOut, b * dim, slice, 0, dim)
                        outList.add(l2Normalize(slice))
                    }
                    outList
                }
                else -> null
            }
        } catch (_: Throwable) {
            null
        } finally {
            try { result?.close() } catch (_: Throwable) {}
            try { tensor?.close() } catch (_: Throwable) {}
        }
    }

    fun extractBatchEmbeddings(
        bitmap: Bitmap,
        items: List<BatchFaceInput>,
        spec: ModelSpec,
        useFlipTta: Boolean = false
    ): List<FloatArray?> {
        if (items.isEmpty()) return emptyList()
        val session = getOrLoadOnnxSession(spec.id, spec.filePath) ?: return List(items.size) { null }
        val env = ortEnv ?: return List(items.size) { null }

        // Cắt & căn chỉnh 5 điểm song song đa luồng khi có >= 3 khuôn mặt (ảnh tập thể / nhiều mặt)
        val alignedArr = arrayOfNulls<IntArray>(items.size)
        if (items.size >= 3 && !alignPool.isShutdown) {
            try {
                val tasks = items.indices.map { idx ->
                    java.util.concurrent.Callable<Unit> {
                        val item = items[idx]
                        val aligned = createAlignedFaceBitmap(bitmap, item.face, item.rect, 112, 112, isArcFace = true, kps5 = item.kps5)
                        if (aligned != null) {
                            val px = IntArray(112 * 112)
                            aligned.getPixels(px, 0, 112, 0, 0, 112, 112)
                            enhanceAlignedPixels(px, 112, 112)
                            try { aligned.recycle() } catch (_: Throwable) {}
                            alignedArr[idx] = px
                        }
                    }
                }
                val futures = alignPool.invokeAll(tasks)
                for (ft in futures) {
                    try { ft.get() } catch (_: Throwable) {}
                }
            } catch (_: Throwable) {
                for (i in items.indices) {
                    if (alignedArr[i] != null) continue
                    val item = items[i]
                    val aligned = createAlignedFaceBitmap(bitmap, item.face, item.rect, 112, 112, isArcFace = true, kps5 = item.kps5)
                    if (aligned != null) {
                        val px = IntArray(112 * 112)
                        aligned.getPixels(px, 0, 112, 0, 0, 112, 112)
                        enhanceAlignedPixels(px, 112, 112)
                        try { aligned.recycle() } catch (_: Throwable) {}
                        alignedArr[i] = px
                    }
                }
            }
        } else {
            for (i in items.indices) {
                val item = items[i]
                val aligned = createAlignedFaceBitmap(bitmap, item.face, item.rect, 112, 112, isArcFace = true, kps5 = item.kps5)
                if (aligned != null) {
                    val px = IntArray(112 * 112)
                    aligned.getPixels(px, 0, 112, 0, 0, 112, 112)
                    enhanceAlignedPixels(px, 112, 112)
                    try { aligned.recycle() } catch (_: Throwable) {}
                    alignedArr[i] = px
                }
            }
        }

        val validIdx = ArrayList<Int>(items.size)
        val validPixels = ArrayList<IntArray>(items.size)
        for (i in items.indices) {
            val px = alignedArr[i]
            if (px != null) {
                validIdx.add(i)
                validPixels.add(px)
            }
        }

        val out = MutableList<FloatArray?>(items.size) { null }
        if (validPixels.isEmpty()) return out

        synchronized(recogLock) {
            val batchV1 = if (validPixels.size >= 2) {
                runOnnxArcFaceBatchInference(env, session, spec.id, validPixels, 112, 112, false)
            } else {
                null
            }

            if (batchV1 != null && batchV1.size == validPixels.size) {
                val batchV2 = if (useFlipTta) {
                    runOnnxArcFaceBatchInference(env, session, spec.id, validPixels, 112, 112, true)
                } else {
                    null
                }
                for (k in validIdx.indices) {
                    val v1 = batchV1[k] ?: continue
                    if (batchV2 != null && k < batchV2.size) {
                        val v2 = batchV2[k]
                        if (v2 != null && v2.size == v1.size) {
                            val merged = FloatArray(v1.size)
                            for (j in v1.indices) merged[j] = v1[j] + v2[j]
                            out[validIdx[k]] = l2Normalize(merged)
                            continue
                        }
                    }
                    out[validIdx[k]] = v1
                }
                return out
            }

            // Fallback an toàn từng khuôn mặt nếu mô hình không hỗ trợ batch động
            for (k in validIdx.indices) {
                val px = validPixels[k]
                val v1 = runOnnxArcFaceInference(env, session, spec.id, px, 112, 112, false) ?: continue
                if (!useFlipTta) {
                    out[validIdx[k]] = v1
                } else {
                    val v2 = runOnnxArcFaceInference(env, session, spec.id, px, 112, 112, true)
                    if (v2 != null && v2.size == v1.size) {
                        val merged = FloatArray(v1.size)
                        for (j in v1.indices) merged[j] = v1[j] + v2[j]
                        out[validIdx[k]] = l2Normalize(merged)
                    } else {
                        out[validIdx[k]] = v1
                    }
                }
            }
            return out
        }
    }

    @Synchronized
    fun extractSingleModelEmbedding(
        bitmap: Bitmap,
        face: Face?,
        spec: ModelSpec,
        useFlipTta: Boolean = true,
        faceRect: Rect? = null,
        kps5: FloatArray? = null
    ): FloatArray? {
        val rect = faceRect ?: face?.boundingBox ?: return null
        return extractEmbeddingsMulti(bitmap, face, listOf(spec), useFlipTta, rect, kps5)[spec.id]
    }

    @Synchronized
    fun extractEmbeddingsMulti(
        bitmap: Bitmap,
        face: Face?,
        specs: List<ModelSpec>,
        useFlipTta: Boolean = true,
        faceRect: Rect? = null,
        kps5: FloatArray? = null
    ): Map<String, FloatArray> {
        val out = LinkedHashMap<String, FloatArray>()
        val rect = faceRect ?: face?.boundingBox ?: return out
        var arcAlignedPixels: IntArray? = null

        for (spec in specs) {
            val session = getOrLoadOnnxSession(spec.id, spec.filePath) ?: continue
            val env = ortEnv ?: continue
            if (arcAlignedPixels == null) {
                val aligned = createAlignedFaceBitmap(bitmap, face, rect, 112, 112, isArcFace = true, kps5 = kps5)
                if (aligned != null) {
                    val px = IntArray(112 * 112)
                    aligned.getPixels(px, 0, 112, 0, 0, 112, 112)
                    enhanceAlignedPixels(px, 112, 112)
                    try { aligned.recycle() } catch (_: Throwable) {}
                    arcAlignedPixels = px
                }
            }
            val px = arcAlignedPixels ?: continue
            if (!useFlipTta) {
                val v1 = runOnnxArcFaceInference(env, session, spec.id, px, 112, 112, false) ?: continue
                out[spec.id] = v1
            } else {
                // Gộp [ảnh gốc + ảnh lật ngang] vào 1 lượt Batch=2 ONNX (giảm gần nửa thời gian nạp mẫu ảnh thẻ)
                val pxFlip = IntArray(112 * 112)
                for (y in 0 until 112) {
                    val rowOff = y * 112
                    for (x in 0 until 112) {
                        pxFlip[rowOff + x] = px[rowOff + (111 - x)]
                    }
                }
                val pair = runOnnxArcFaceBatchInference(env, session, spec.id, listOf(px, pxFlip), 112, 112, false)
                if (pair != null && pair.size == 2 && pair[0] != null) {
                    val v1 = pair[0]!!
                    val v2 = pair[1]
                    if (v2 != null && v2.size == v1.size) {
                        val merged = FloatArray(v1.size)
                        for (i in v1.indices) merged[i] = v1[i] + v2[i]
                        out[spec.id] = l2Normalize(merged)
                    } else {
                        out[spec.id] = v1
                    }
                } else {
                    val v1 = runOnnxArcFaceInference(env, session, spec.id, px, 112, 112, false) ?: continue
                    val v2 = runOnnxArcFaceInference(env, session, spec.id, px, 112, 112, true)
                    if (v2 != null && v2.size == v1.size) {
                        val merged = FloatArray(v1.size)
                        for (i in v1.indices) merged[i] = v1[i] + v2[i]
                        out[spec.id] = l2Normalize(merged)
                    } else {
                        out[spec.id] = v1
                    }
                }
            }
        }
        return out
    }

    fun detectAndExtractFromBytes(bytes: ByteArray, onComplete: (FloatArray?) -> Unit) {
        detectAndExtractMultiFromBytes(bytes, listOf(ModelSpec("arcface_mbf", ""))) { map ->
            onComplete(map["arcface_mbf"])
        }
    }

    fun detectAndExtractMultiFromBytes(
        bytes: ByteArray,
        specs: List<ModelSpec>,
        onComplete: (Map<String, FloatArray>) -> Unit
    ) {
        val rawBmp = try {
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        } catch (_: Throwable) {
            null
        }
        if (rawBmp == null || rawBmp.width < 20 || rawBmp.height < 20) {
            onComplete(emptyMap())
            return
        }

        val workBmp = if (rawBmp.width < 240 || rawBmp.height < 240) {
            val scaled = Bitmap.createScaledBitmap(rawBmp, rawBmp.width * 2, rawBmp.height * 2, true)
            rawBmp.recycle()
            scaled
        } else {
            rawBmp
        }

        // Ưu tiên SCRFD-10G (320x320, ~20ms) để đồng nhất 100% hệ 5 điểm mốc với lúc quét ảnh lớp; fallback ML Kit nếu chưa tải
        val scrfdPath = try {
            CoreAiModelManager.ensureModel(appCtx, CoreAiModelManager.MODEL_SCRFD_10G, allowDownload = false)?.absolutePath
        } catch (_: Throwable) {
            null
        }
        if (!scrfdPath.isNullOrBlank()) {
            try {
                val scrfdFaces = detectFacesScrfd(workBmp, scrfdPath, "scrfd_10g", scoreThresh = 0.30f, nmsThresh = 0.40f, inSize = 320)
                val bestScrfd = scrfdFaces.maxByOrNull { it.box.width() * it.box.height() }
                if (bestScrfd != null) {
                    val res = extractEmbeddingsMulti(workBmp, null, specs, useFlipTta = true, faceRect = bestScrfd.box, kps5 = bestScrfd.kps5)
                    if (res.isNotEmpty()) {
                        try { workBmp.recycle() } catch (_: Throwable) {}
                        onComplete(res)
                        return
                    }
                }
            } catch (_: Throwable) {}
        }

        try {
            val inputImg = InputImage.fromBitmap(workBmp, 0)
            accurateDetector.process(inputImg)
                .addOnSuccessListener { faces ->
                    val best = faces.maxByOrNull { it.boundingBox.width() * it.boundingBox.height() }
                    val res = if (best != null) {
                        extractEmbeddingsMulti(workBmp, best, specs, useFlipTta = true)
                    } else {
                        emptyMap()
                    }
                    try { workBmp.recycle() } catch (_: Throwable) {}
                    onComplete(res)
                }
                .addOnFailureListener {
                    try { workBmp.recycle() } catch (_: Throwable) {}
                    onComplete(emptyMap())
                }
        } catch (_: Throwable) {
            try { workBmp.recycle() } catch (_: Throwable) {}
            onComplete(emptyMap())
        }
    }

    @Synchronized
    fun close() {
        try { alignPool.shutdownNow() } catch (_: Throwable) {}
        for (sess in onnxSessions.values) {
            try { sess.close() } catch (_: Throwable) {}
        }
        onnxSessions.clear()
        onnxPaths.clear()
    }

    companion object {
        fun l2Normalize(vec: FloatArray): FloatArray {
            var sumSq = 0.0
            for (v in vec) sumSq += (v * v).toDouble()
            val norm = sqrt(sumSq).toFloat()
            if (norm <= 1e-6f) return vec
            val out = FloatArray(vec.size)
            for (i in vec.indices) out[i] = vec[i] / norm
            return out
        }

        fun cosineSimilarity(a: FloatArray, b: FloatArray): Float {
            val n = min(a.size, b.size)
            var dot = 0.0f
            for (i in 0 until n) dot += a[i] * b[i]
            return dot
        }
    }
}
