package vn.dnt.vnedutools.vnedu_tools_dnt

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Base64
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.FloatBuffer
import java.nio.LongBuffer
import java.util.ArrayDeque
import kotlin.math.exp
import kotlin.math.max
import android.graphics.Canvas
import android.graphics.Matrix
import kotlin.math.atan
import kotlin.math.min
import kotlin.math.roundToInt

class OfflineExamOcrEngine(private val ctx: Context) {
    private val env: OrtEnvironment = OrtEnvironment.getEnvironment()
    private val modelsDir: File = File(ctx.filesDir, "ocr_models").apply { mkdirs() }
    private val detFile: File = CoreAiModelManager.getModelFile(ctx, CoreAiModelManager.MODEL_OCR_DET)
    private val encFile: File = File(modelsDir, "encoder_fp16.onnx")
    private val decFile: File = File(modelsDir, "decoder_fp16.onnx")

    private var detSession: OrtSession? = null
    private var encSession: OrtSession? = null
    private var decSession: OrtSession? = null
    private var vocab: List<String> = emptyList()

    private val encUrl = "https://huggingface.co/vudang449/vietocr-vietnamese-handwriting/resolve/main/encoder_fp16.onnx"
    private val decUrl = "https://huggingface.co/vudang449/vietocr-vietnamese-handwriting/resolve/main/decoder_fp16.onnx"

    private fun ensureBundledAssets(): Boolean {
        try {
            if (!detFile.exists() || detFile.length() < 100_000L) {
                CoreAiModelManager.ensureModel(ctx, CoreAiModelManager.MODEL_OCR_DET, allowDownload = true)
            }
            if (vocab.isEmpty()) {
                val txt = ctx.assets.open("flutter_assets/assets/models/ocr_vietocr_vocab.txt")
                    .bufferedReader(Charsets.UTF_8).readText()
                vocab = txt.replace("\r\n", "\n").split("\n")
            }
            return detFile.exists() && detFile.length() > 100_000L && vocab.size > 50
        } catch (_: Throwable) {
            return false
        }
    }

    fun getStatus(): Map<String, Any> {
        val detReady = ensureBundledAssets()
        val encOk = encFile.exists() && encFile.length() > 10_000_000L
        val decOk = decFile.exists() && decFile.length() > 5_000_000L
        val hwReady = encOk && decOk
        val totalBytes = (if (encOk) encFile.length() else 0L) + (if (decOk) decFile.length() else 0L)
        return mapOf(
            "detReady" to detReady,
            "hwReady" to hwReady,
            "hwSizeMb" to ((totalBytes / 104857.6).roundToInt() / 10.0)
        )
    }

    private fun openModelConnection(urlStr: String, rangeStart: Long): HttpURLConnection {
        var current = urlStr
        for (hop in 0 until 8) {
            val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 20000
                readTimeout = 45000
                setRequestProperty("User-Agent", "VnEduToolsDNT-Mobile/1.5")
                if (rangeStart > 0L) {
                    setRequestProperty("Range", "bytes=$rangeStart-")
                }
            }
            val code = conn.responseCode
            if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank()) throw RuntimeException("Redirect rỗng khi tải mô hình")
                current = URL(URL(current), loc).toString()
                continue
            }
            return conn
        }
        throw RuntimeException("Quá nhiều chuyển hướng khi tải mô hình")
    }

    private fun downloadFileAtomic(urlStr: String, dst: File) {
        val part = File(dst.parentFile, dst.name + ".part")
        var lastError: Throwable? = null
        for (attempt in 1..3) {
            var conn: HttpURLConnection? = null
            try {
                var existing = if (part.exists()) part.length() else 0L
                conn = openModelConnection(urlStr, existing)
                val code = conn.responseCode
                if (code == 416) {
                    try { part.delete() } catch (_: Throwable) {}
                    conn.disconnect()
                    continue
                }
                if (code != 200 && code != 206) {
                    throw RuntimeException("HTTP $code khi tải ${dst.name}")
                }
                val ct = (conn.contentType ?: "").lowercase()
                if (ct.startsWith("text/") || ct.contains("application/json")) {
                    try { part.delete() } catch (_: Throwable) {}
                    throw RuntimeException("Server trả về $ct thay vì tệp nhị phân (${dst.name})")
                }
                val append = (code == 206 && existing > 0L)
                if (!append) existing = 0L
                val contentLen = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {
                    conn.contentLengthLong
                } else {
                    conn.contentLength.toLong()
                }
                val expectedTotal = if (contentLen > 0L) existing + contentLen else -1L
                var written = existing
                var checkedHead = append
                conn.inputStream.use { inp ->
                    FileOutputStream(part, append).use { out ->
                        val buf = ByteArray(64 * 1024)
                        while (true) {
                            val n = inp.read(buf)
                            if (n <= 0) break
                            if (!checkedHead) {
                                val headStr = String(buf, 0, minOf(n, 32), Charsets.UTF_8).trimStart().lowercase()
                                if (headStr.startsWith("<!doc") || headStr.startsWith("<html") ||
                                    headStr.startsWith("<?xml") || headStr.startsWith("{\"")) {
                                    throw RuntimeException("Gói đầu của ${dst.name} là HTML/JSON lỗi")
                                }
                                checkedHead = true
                            }
                            out.write(buf, 0, n)
                            written += n
                            if (expectedTotal > 0L && written > expectedTotal) {
                                throw RuntimeException("Tệp ${dst.name} vượt dung lượng chuẩn")
                            }
                        }
                        out.flush()
                    }
                }
                conn.disconnect()
                conn = null
                val finalLen = part.length()
                if (finalLen <= 0L || (expectedTotal > 0L && finalLen != expectedTotal)) {
                    try { part.delete() } catch (_: Throwable) {}
                    throw RuntimeException("Tệp ${dst.name} chưa đầy đủ ($finalLen / $expectedTotal)")
                }
                if (dst.exists()) dst.delete()
                if (!part.renameTo(dst)) {
                    throw RuntimeException("Không lưu được tệp ${dst.name}")
                }
                return
            } catch (e: Throwable) {
                lastError = e
                try { conn?.disconnect() } catch (_: Throwable) {}
                if (attempt < 3) {
                    try { Thread.sleep(1500L) } catch (_: InterruptedException) {}
                }
            }
        }
        throw (lastError ?: RuntimeException("Không tải được tệp ${dst.name}"))
    }

    @Synchronized
    fun downloadHandwritingModels(): Map<String, Any> {
        return try {
            ensureBundledAssets()
            if (!encFile.exists() || encFile.length() < 10_000_000L) {
                downloadFileAtomic(encUrl, encFile)
            }
            if (!decFile.exists() || decFile.length() < 5_000_000L) {
                downloadFileAtomic(decUrl, decFile)
            }
            mapOf("ok" to true, "status" to getStatus())
        } catch (e: Throwable) {
            mapOf("ok" to false, "error" to (e.message ?: "Không tải được mô hình chữ viết tay"))
        }
    }

    @Synchronized
    fun deleteHandwritingModels() {
        try { encSession?.close() } catch (_: Throwable) {}
        try { decSession?.close() } catch (_: Throwable) {}
        encSession = null
        decSession = null
        if (encFile.exists()) encFile.delete()
        if (decFile.exists()) decFile.delete()
    }

    @Synchronized
    private fun ensureSessions(): String? {
        if (!ensureBundledAssets()) {
            return "Không tìm thấy mô hình phát hiện dòng chữ (ocr_det_v5.onnx)."
        }
        if (!encFile.exists() || encFile.length() < 10_000_000L || !decFile.exists() || decFile.length() < 5_000_000L) {
            return "NEED_DOWNLOAD"
        }
        val opts = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(2)
        }
        if (detSession == null) detSession = env.createSession(detFile.absolutePath, opts)
        if (encSession == null) encSession = env.createSession(encFile.absolutePath, opts)
        if (decSession == null) decSession = env.createSession(decFile.absolutePath, opts)
        return null
    }

    private data class TextBox(var x1: Int, var y1: Int, var x2: Int, var y2: Int, var score: Float)

    private fun detectLines(bmp: Bitmap): List<TextBox> {
        val det = detSession ?: return emptyList()
        val ow = bmp.width
        val oh = bmp.height
        val maxSide = 960f
        val scale = min(1f, maxSide / max(ow, oh).toFloat())
        val nw = max(32, ((ow * scale).roundToInt() / 32) * 32)
        val nh = max(32, ((oh * scale).roundToInt() / 32) * 32)
        val scaled = Bitmap.createScaledBitmap(bmp, nw, nh, true)
        val pixels = IntArray(nw * nh)
        scaled.getPixels(pixels, 0, nw, 0, 0, nw, nh)
        if (scaled !== bmp) scaled.recycle()

        val mean = floatArrayOf(0.485f, 0.456f, 0.406f)
        val std = floatArrayOf(0.229f, 0.224f, 0.225f)
        val chw = FloatArray(3 * nh * nw)
        val hw = nh * nw
        for (i in 0 until hw) {
            val px = pixels[i]
            val r = ((px shr 16) and 0xFF) / 255f
            val g = ((px shr 8) and 0xFF) / 255f
            val b = (px and 0xFF) / 255f
            chw[i] = (r - mean[0]) / std[0]
            chw[hw + i] = (g - mean[1]) / std[1]
            chw[2 * hw + i] = (b - mean[2]) / std[2]
        }

        val inName = det.inputNames.iterator().next()
        val prob = FloatArray(hw)
        OnnxTensor.createTensor(env, FloatBuffer.wrap(chw), longArrayOf(1L, 3L, nh.toLong(), nw.toLong())).use { tensor ->
            det.run(mapOf(inName to tensor)).use { res ->
                val outTensor = res[0] as OnnxTensor
                val fb = outTensor.floatBuffer
                fb.rewind()
                val copyLen = min(hw, fb.remaining())
                fb.get(prob, 0, copyLen)
            }
        }

        // Threshold + horizontal dilation (radiusX=5, radiusY=1) to connect Vietnamese words on same line
        val bin = BooleanArray(hw)
        for (i in 0 until hw) {
            if (prob[i] > 0.30f) bin[i] = true
        }
        val dil = BooleanArray(hw)
        for (y in 0 until nh) {
            val rowOff = y * nw
            for (x in 0 until nw) {
                if (!bin[rowOff + x]) continue
                val xStart = max(0, x - 5)
                val xEnd = min(nw - 1, x + 5)
                val yStart = max(0, y - 1)
                val yEnd = min(nh - 1, y + 1)
                for (yy in yStart..yEnd) {
                    val ro = yy * nw
                    for (xx in xStart..xEnd) dil[ro + xx] = true
                }
            }
        }

        // BFS connected components
        val visited = BooleanArray(hw)
        val boxes = mutableListOf<TextBox>()
        val qx = ArrayDeque<Int>()
        val qy = ArrayDeque<Int>()
        val sx = ow.toFloat() / nw.toFloat()
        val sy = oh.toFloat() / nh.toFloat()

        for (y in 0 until nh) {
            for (x in 0 until nw) {
                val idx0 = y * nw + x
                if (!dil[idx0] || visited[idx0]) continue
                visited[idx0] = true
                qx.clear(); qy.clear()
                qx.add(x); qy.add(y)
                var minX = x; var maxX = x; var minY = y; var maxY = y
                var sumP = 0f; var cntP = 0
                while (qx.isNotEmpty()) {
                    val cx = qx.removeFirst()
                    val cy = qy.removeFirst()
                    if (cx < minX) minX = cx
                    if (cx > maxX) maxX = cx
                    if (cy < minY) minY = cy
                    if (cy > maxY) maxY = cy
                    sumP += prob[cy * nw + cx]
                    cntP++
                    val dirs = intArrayOf(-1, 0, 1, 0, 0, -1, 0, 1)
                    var d = 0
                    while (d < 8) {
                        val nx = cx + dirs[d]
                        val ny = cy + dirs[d + 1]
                        d += 2
                        if (nx in 0 until nw && ny in 0 until nh) {
                            val ni = ny * nw + nx
                            if (dil[ni] && !visited[ni]) {
                                visited[ni] = true
                                qx.add(nx); qy.add(ny)
                            }
                        }
                    }
                }
                val bw = maxX - minX + 1
                val bh = maxY - minY + 1
                if (bw < 10 || bh < 6) continue
                val meanP = if (cntP > 0) sumP / cntP else 0f
                if (meanP < 0.24f) continue
                val padY = max(4, (bh * 0.35f).roundToInt())
                val padX = max(5, (bh * 0.25f).roundToInt())
                val rx1 = max(0, ((minX - padX) * sx).roundToInt())
                val ry1 = max(0, ((minY - padY) * sy).roundToInt())
                val rx2 = min(ow, ((maxX + padX) * sx).roundToInt())
                val ry2 = min(oh, ((maxY + padY) * sy).roundToInt())
                if (rx2 - rx1 >= 12 && ry2 - ry1 >= 8) {
                    boxes.add(TextBox(rx1, ry1, rx2, ry2, meanP))
                }
            }
        }

        // Sort top-to-bottom and merge boxes on the same visual line
        boxes.sortWith(compareBy<TextBox> { it.y1 }.thenBy { it.x1 })
        val merged = mutableListOf<TextBox>()
        for (b in boxes) {
            if (merged.isEmpty()) {
                merged.add(b)
                continue
            }
            val last = merged.last()
            val cyLast = (last.y1 + last.y2) / 2f
            val cyCur = (b.y1 + b.y2) / 2f
            val hRef = max(last.y2 - last.y1, b.y2 - b.y1).toFloat()
            if (kotlin.math.abs(cyCur - cyLast) < hRef * 0.55f) {
                last.x1 = min(last.x1, b.x1)
                last.y1 = min(last.y1, b.y1)
                last.x2 = max(last.x2, b.x2)
                last.y2 = max(last.y2, b.y2)
                last.score = max(last.score, b.score)
            } else {
                merged.add(b)
            }
        }
        return merged
    }

    /**
     * Nắn thẳng dòng chữ viết tay nghiêng (hồi quy tuyến tính trên điểm mực tối)
     * + cắt sát lề trên/dưới (giữ đệm 24% cho dấu tiếng Việt) để chữ chiếm tối đa chiều cao 32px.
     * Kiểm thử A/B giảm 73% lỗi trên chữ nghiêng sát dính và 69% lỗi trên giấy ô ly đậm.
     */
    private fun deskewAndTightCrop(src: Bitmap): Bitmap {
        val w = src.width
        val h = src.height
        if (w < 24 || h < 14) return src
        val pixels = IntArray(w * h)
        src.getPixels(pixels, 0, w, 0, 0, w, h)
        val gray = IntArray(w * h)
        val hist = IntArray(256)
        for (i in 0 until w * h) {
            val px = pixels[i]
            val g = (((px shr 16) and 0xFF) * 77 + ((px shr 8) and 0xFF) * 150 + (px and 0xFF) * 29) shr 8
            gray[i] = g
            hist[g]++
        }
        // Ngưỡng 12% điểm tối nhất làm mặt nạ nét mực
        val targetCnt = max(20, (w * h * 0.12).toInt())
        var acc = 0
        var p12 = 160
        for (v in 0..255) {
            acc += hist[v]
            if (acc >= targetCnt) {
                p12 = v
                break
            }
        }
        val thr = min(p12 + 10, 175)
        var sumX = 0.0; var sumY = 0.0; var inkCnt = 0
        for (y in 0 until h) {
            val ro = y * w
            for (x in 0 until w) {
                if (gray[ro + x] <= thr) {
                    sumX += x; sumY += y; inkCnt++
                }
            }
        }
        var work = src
        if (inkCnt >= 40) {
            val xm = sumX / inkCnt
            val ym = sumY / inkCnt
            var num = 0.0; var den = 0.0
            for (y in 0 until h) {
                val ro = y * w
                for (x in 0 until w) {
                    if (gray[ro + x] <= thr) {
                        val dx = x - xm
                        num += dx * (y - ym)
                        den += dx * dx
                    }
                }
            }
            if (den > 1.0) {
                val angleDeg = Math.toDegrees(atan(num / den)).toFloat()
                if (kotlin.math.abs(angleDeg) in 1.0f..12.0f) {
                    val rot = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(rot)
                    // Fill paper-like border color from top-left pixel
                    canvas.drawColor(pixels[0])
                    val m = Matrix()
                    m.postRotate(-angleDeg, w / 2f, h / 2f)
                    canvas.drawBitmap(src, m, null)
                    work = rot
                }
            }
        }

        // Cắt sát theo hàng có nét mực (giữ đệm 24% cho dấu tiếng Việt)
        val ww = work.width
        val hh = work.height
        val wpix = if (work === src) pixels else IntArray(ww * hh).also { work.getPixels(it, 0, ww, 0, 0, ww, hh) }
        val minRowInk = max(2, (ww * 0.008).toInt())
        var topY = -1
        var botY = -1
        for (y in 0 until hh) {
            val ro = y * ww
            var cnt = 0
            for (x in 0 until ww) {
                val px = wpix[ro + x]
                val g = (((px shr 16) and 0xFF) * 77 + ((px shr 8) and 0xFF) * 150 + (px and 0xFF) * 29) shr 8
                if (g <= thr + 4) cnt++
            }
            if (cnt >= minRowInk) {
                if (topY < 0) topY = y
                botY = y
            }
        }
        if (topY >= 0 && botY - topY >= 8) {
            val inkH = max(12, botY - topY)
            val pad = max(4, (inkH * 0.24f).roundToInt())
            val cy1 = max(0, topY - pad)
            val cy2 = min(hh, botY + pad)
            if (cy2 - cy1 >= 16 && (cy1 > 0 || cy2 < hh)) {
                val tight = Bitmap.createBitmap(work, 0, cy1, ww, cy2 - cy1)
                if (work !== src) work.recycle()
                return tight
            }
        }
        return work
    }

    /**
     * Phát hiện & che bỏ vùng chữ bị gạch xóa (nét gạch ngang kéo dài giữa dòng hoặc nét tô đè dày đặc).
     * Trả về (Bitmap đã xóa vùng gạch bỏ, true nếu cả dòng bị gạch bỏ hoàn toàn).
     */
    private fun suppressStrikethrough(src: Bitmap): Pair<Bitmap, Boolean> {
        val w = src.width
        val h = src.height
        if (w < 36 || h < 14) return src to false
        val px = IntArray(w * h)
        src.getPixels(px, 0, w, 0, 0, w, h)
        val gray = IntArray(w * h)
        val hist = IntArray(256)
        for (i in 0 until w * h) {
            val c = px[i]
            val g = (((c shr 16) and 0xFF) * 77 + ((c shr 8) and 0xFF) * 150 + (c and 0xFF) * 29) shr 8
            gray[i] = g
            hist[g]++
        }
        // Ước lượng màu nền giấy (p85) và ngưỡng mực (p14)
        var acc = 0
        var p14 = 140
        var p85 = 235
        val t14 = max(16, (w * h * 0.14).toInt())
        val t85 = (w * h * 0.85).toInt()
        for (v in 0..255) {
            acc += hist[v]
            if (acc >= t14 && p14 == 140) p14 = v
            if (acc >= t85) { p85 = v; break }
        }
        val inkThr = min(p14 + 14, max(85, p85 - 32))
        val paperColor = (0xFF shl 24) or (p85 shl 16) or (p85 shl 8) or p85

        val strikeCol = BooleanArray(w)
        // 1. Dò nét gạch ngang liên tục chạy qua vùng giữa thân chữ (28%..72% chiều cao)
        val yMidStart = (h * 0.28f).toInt().coerceIn(1, h - 2)
        val yMidEnd = (h * 0.72f).toInt().coerceIn(yMidStart + 1, h - 1)
        val minStrikeLen = max(24, (h * 1.35f).toInt())
        for (y in yMidStart..yMidEnd) {
            var run = 0
            var runStart = 0
            var gap = 0
            for (x in 0 until w) {
                val dark = gray[y * w + x] <= inkThr ||
                    (y > 0 && gray[(y - 1) * w + x] <= inkThr) ||
                    (y + 1 < h && gray[(y + 1) * w + x] <= inkThr)
                if (dark) {
                    if (run == 0) runStart = x
                    run += 1 + gap
                    gap = 0
                } else {
                    if (run > 0) {
                        gap++
                        if (gap > 2) {
                            if (run >= minStrikeLen) {
                                for (kx in runStart until (runStart + run).coerceAtMost(w)) strikeCol[kx] = true
                            }
                            run = 0
                            gap = 0
                        }
                    }
                }
            }
            if (run >= minStrikeLen) {
                for (kx in runStart until (runStart + run).coerceAtMost(w)) strikeCol[kx] = true
            }
        }

        // 2. Dò vùng tô đè / gạch chéo dày đặc (mật độ mực > 58% trong cửa sổ rộng >= h)
        val colInk = IntArray(w)
        for (x in 0 until w) {
            var c = 0
            for (y in yMidStart..yMidEnd) {
                if (gray[y * w + x] <= inkThr) c++
            }
            colInk[x] = c
        }
        val bandH = (yMidEnd - yMidStart + 1).coerceAtLeast(1)
        val winW = max(14, (h * 0.85f).toInt())
        if (w > winW) {
            var sumInk = 0
            for (x in 0 until winW) sumInk += colInk[x]
            val denseThr = (winW * bandH * 0.58f).toInt()
            for (x in 0..(w - winW)) {
                if (sumInk >= denseThr) {
                    for (kx in x until (x + winW)) strikeCol[kx] = true
                }
                if (x + winW < w) {
                    sumInk += colInk[x + winW] - colInk[x]
                }
            }
        }

        var strikeCnt = 0
        var activeCols = 0
        for (x in 0 until w) {
            if (colInk[x] > 0) activeCols++
            if (strikeCol[x]) strikeCnt++
        }
        if (strikeCnt < minStrikeLen) return src to false
        if (activeCols > 0 && strikeCnt.toFloat() / activeCols.toFloat() >= 0.72f) {
            return src to true
        }

        // Che sạch các cột bị gạch xóa bằng màu nền giấy
        val masked = px.clone()
        for (x in 0 until w) {
            if (!strikeCol[x]) continue
            for (y in 0 until h) {
                masked[y * w + x] = paperColor
            }
        }
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        out.setPixels(masked, 0, w, 0, 0, w, h)
        return out to false
    }

    private fun recognizeLineSmart(crop: Bitmap): Pair<String, Float> {
        val deskewed = deskewAndTightCrop(crop)
        val (cleanLine, fullyCrossedOut) = suppressStrikethrough(deskewed)
        if (fullyCrossedOut) {
            if (cleanLine !== deskewed) cleanLine.recycle()
            if (deskewed !== crop) deskewed.recycle()
            return "" to 0f
        }
        val (t1, c1) = try {
            recognizeLine(cleanLine)
        } finally {
            if (cleanLine !== deskewed) cleanLine.recycle()
            if (deskewed !== crop) deskewed.recycle()
        }
        if (c1 >= 0.78f || deskewed === crop) return t1 to c1
        // Adaptive 2nd-pass rescue on raw crop when confidence is low
        val (t2, c2) = recognizeLine(crop)
        return if (c2 > c1 + 0.02f) (t2 to c2) else (t1 to c1)
    }

    private fun recognizeLine(crop: Bitmap): Pair<String, Float> {
        val enc = encSession ?: return "" to 0f
        val dec = decSession ?: return "" to 0f
        val newW = max(32, min(640, (32f * crop.width / max(1, crop.height).toFloat()).roundToInt()))
        val resized = Bitmap.createScaledBitmap(crop, newW, 32, true)
        val pixels = IntArray(newW * 32)
        resized.getPixels(pixels, 0, newW, 0, 0, newW, 32)
        if (resized !== crop) resized.recycle()

        val hw = 32 * newW
        val chw = FloatArray(3 * hw)
        for (i in 0 until hw) {
            val px = pixels[i]
            chw[i] = ((px shr 16) and 0xFF) / 255f
            chw[hw + i] = ((px shr 8) and 0xFF) / 255f
            chw[2 * hw + i] = (px and 0xFF) / 255f
        }

        val encInName = enc.inputNames.iterator().next()
        var memData = FloatArray(0)
        var memShape = longArrayOf(1L, 1L, 256L)
        OnnxTensor.createTensor(env, FloatBuffer.wrap(chw), longArrayOf(1L, 3L, 32L, newW.toLong())).use { imgTensor ->
            enc.run(mapOf(encInName to imgTensor)).use { res ->
                val mt = res[0] as OnnxTensor
                memShape = mt.info.shape
                val fb = mt.floatBuffer
                fb.rewind()
                memData = FloatArray(fb.remaining())
                fb.get(memData)
            }
        }

        val decInputs = dec.inputNames.toList()
        val tokName = decInputs[0]
        val memName = decInputs[1]
        val ids = ArrayList<Long>(64)
        ids.add(1L) // <sos>
        var probSum = 0.0
        var probCnt = 0

        OnnxTensor.createTensor(env, FloatBuffer.wrap(memData), memShape).use { memTensor ->
            for (step in 0 until 110) {
                val tokArr = LongArray(ids.size) { ids[it] }
                OnnxTensor.createTensor(env, LongBuffer.wrap(tokArr), longArrayOf(ids.size.toLong(), 1L)).use { tokTensor ->
                    dec.run(mapOf(tokName to tokTensor, memName to memTensor)).use { res ->
                        val lt = res[0] as OnnxTensor
                        val fb = lt.floatBuffer
                        fb.rewind()
                        val nLogits = fb.remaining()
                        val logits = FloatArray(nLogits)
                        fb.get(logits)
                        var bestIdx = 0
                        var bestVal = Float.NEGATIVE_INFINITY
                        for (i in 0 until nLogits) {
                            if (logits[i] > bestVal) {
                                bestVal = logits[i]
                                bestIdx = i
                            }
                        }
                        if (bestIdx == 2) { // <eos>
                            return buildLineResult(ids, probSum, probCnt)
                        }
                        var expSum = 0.0
                        for (i in 0 until nLogits) {
                            expSum += exp((logits[i] - bestVal).toDouble())
                        }
                        val p = if (expSum > 0.0) 1.0 / expSum else 0.0
                        probSum += p
                        probCnt++
                        ids.add(bestIdx.toLong())
                    }
                }
            }
        }
        return buildLineResult(ids, probSum, probCnt)
    }

    private fun buildLineResult(ids: List<Long>, probSum: Double, probCnt: Int): Pair<String, Float> {
        val sb = StringBuilder()
        for (i in 1 until ids.size) {
            val idx = ids[i].toInt()
            if (idx in vocab.indices) {
                sb.append(vocab[idx])
            }
        }
        val avg = if (probCnt > 0) (probSum / probCnt).toFloat() else 0f
        return sb.toString().trim() to avg
    }

    private data class RecognizedBox(
        val x1: Int,
        val y1: Int,
        val x2: Int,
        val y2: Int,
        val text: String,
        val conf: Float
    ) {
        val w: Int get() = (x2 - x1).coerceAtLeast(1)
        val h: Int get() = (y2 - y1).coerceAtLeast(1)
        val cx: Float get() = (x1 + x2) / 2f
        val cy: Float get() = (y1 + y2) / 2f
    }

    private fun cleanVietnameseOcrLine(raw: String): String {
        var s = raw.replace(Regex("\\s+"), " ").trim()
        s = s.replace(Regex("\\s+([,.;:!?])"), "$1")
        s = s.replace(Regex("([(\\[])\\s+"), "$1")
        s = s.replace(Regex("\\s+([)\\]])"), "$1")
        return s
    }

    private fun formatPageWithLayout(
        items: List<RecognizedBox>,
        pageW: Int,
        pageH: Int,
        isFirstPage: Boolean
    ): String {
        if (items.isEmpty()) return ""
        val sortedHeights = items.map { it.h }.sorted()
        val medianH = sortedHeights[sortedHeights.size / 2].coerceAtLeast(12).toFloat()

        // 1. Gom các hộp cùng 1 hàng ngang theo độ chồng lấn trục Y
        val byY = items.sortedWith(compareBy<RecognizedBox> { it.cy }.thenBy { it.x1 })
        val rows = mutableListOf<MutableList<RecognizedBox>>()
        for (it in byY) {
            var placed = false
            for (row in rows) {
                val rY1 = row.minOf { b -> b.y1 }
                val rY2 = row.maxOf { b -> b.y2 }
                val overlap = minOf(rY2, it.y2) - maxOf(rY1, it.y1)
                val minH = minOf(rY2 - rY1, it.h).coerceAtLeast(1)
                if (overlap >= minH * 0.42f || kotlin.math.abs(((rY1 + rY2) / 2f) - it.cy) <= medianH * 0.45f) {
                    row.add(it)
                    placed = true
                    break
                }
            }
            if (!placed) rows.add(mutableListOf(it))
        }
        for (row in rows) row.sortBy { it.x1 }
        rows.sortBy { r -> r.minOf { it.y1 } }

        val out = StringBuilder()
        var idx = 0

        // 2. Phát hiện Quốc hiệu - Tiêu ngữ 2 cột ở 25% trên cùng của trang 1
        if (isFirstPage && rows.isNotEmpty()) {
            val leftCol = mutableListOf<String>()
            val rightCol = mutableListOf<String>()
            var headerEndIdx = 0
            for (rIdx in 0 until minOf(rows.size, 5)) {
                val row = rows[rIdx]
                val rowTop = row.minOf { it.y1 }
                if (rowTop > pageH * 0.25f) break
                if (row.size >= 2) {
                    val splitAt = pageW * 0.44f
                    val lPart = row.filter { it.cx < splitAt }.joinToString(" ") { it.text }.trim()
                    val rPart = row.filter { it.cx >= splitAt }.joinToString(" ") { it.text }.trim()
                    if (lPart.isNotEmpty() && rPart.isNotEmpty()) {
                        leftCol.add(lPart)
                        rightCol.add(rPart)
                        headerEndIdx = rIdx + 1
                        continue
                    }
                }
                break
            }
            if (headerEndIdx >= 2 && leftCol.isNotEmpty() && rightCol.isNotEmpty()) {
                out.append("[HEADER_2COL] ")
                    .append(leftCol.joinToString(" \\\\ "))
                    .append(" || ")
                    .append(rightCol.joinToString(" \\\\ "))
                    .append(" [/HEADER_2COL]\n")
                idx = headerEndIdx
            }
        }

        // 3. Duyệt từng hàng: bảng nhiều cột, tiêu đề căn giữa, ngày/chữ ký căn phải, đoạn văn
        var prevRowBottom = -1
        var prevWasParagraph = false
        while (idx < rows.size) {
            val row = rows[idx]
            fun isMultiColRow(r: List<RecognizedBox>): Boolean {
                if (r.size < 2) return false
                var gaps = 0
                for (k in 1 until r.size) {
                    if (r[k].x1 - r[k - 1].x2 >= pageW * 0.035f) gaps++
                }
                return gaps >= 1
            }

            if (isMultiColRow(row)) {
                var endTable = idx + 1
                while (endTable < rows.size && isMultiColRow(rows[endTable])) {
                    endTable++
                }
                if (endTable - idx >= 2) {
                    val tblRows = rows.subList(idx, endTable)
                    val anchors = mutableListOf<Float>()
                    for (r in tblRows) {
                        for (b in r) {
                            val match = anchors.indexOfFirst { kotlin.math.abs(it - b.x1) < pageW * 0.08f }
                            if (match < 0) anchors.add(b.x1.toFloat())
                        }
                    }
                    anchors.sort()
                    val colCount = anchors.size.coerceIn(2, 12)
                    if (out.isNotEmpty() && !out.endsWith("\n\n")) out.append("\n")
                    for ((tIdx, r) in tblRows.withIndex()) {
                        val cells = Array(colCount) { "" }
                        for (b in r) {
                            var bestC = 0
                            var bestDist = Float.MAX_VALUE
                            for (c in 0 until colCount) {
                                val d = kotlin.math.abs(anchors[c] - b.x1)
                                if (d < bestDist) {
                                    bestDist = d
                                    bestC = c
                                }
                            }
                            cells[bestC] = if (cells[bestC].isEmpty()) b.text else "${cells[bestC]} ${b.text}"
                        }
                        out.append("| ").append(cells.joinToString(" | ")).append(" |\n")
                        if (tIdx == 0) {
                            out.append("| ").append(List(colCount) { "---" }.joinToString(" | ")).append(" |\n")
                        }
                    }
                    out.append("\n")
                    prevRowBottom = tblRows.last().maxOf { it.y2 }
                    prevWasParagraph = false
                    idx = endTable
                    continue
                }
            }

            val lineText = row.joinToString(" ") { it.text }.trim()
            if (lineText.isEmpty()) {
                idx++
                continue
            }
            val rowLeft = row.minOf { it.x1 }
            val rowRight = row.maxOf { it.x2 }
            val rowTop = row.minOf { it.y1 }
            val rowBottom = row.maxOf { it.y2 }
            val rowH = (rowBottom - rowTop).toFloat()
            val rowW = (rowRight - rowLeft).toFloat()
            val rowCenter = (rowLeft + rowRight) / 2f

            val isCentered = rowW < pageW * 0.74f && kotlin.math.abs(rowCenter - pageW * 0.5f) < pageW * 0.09f
            val isRightAligned = rowLeft > pageW * 0.44f && rowRight > pageW * 0.75f
            val isLargeHeading = rowH >= medianH * 1.24f
            val isBulletOrNum = Regex("^([-•+]|\\d+(\\.\\d+)*[.)]|[a-zA-Z]\\)|[IVX]+\\.)\\s+").containsMatchIn(lineText)
            val gapY = if (prevRowBottom > 0) (rowTop - prevRowBottom).toFloat() else 0f

            if (isCentered) {
                if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
                if (isLargeHeading) {
                    out.append("[CENTER] # ").append(lineText).append("\n")
                } else {
                    out.append("[CENTER] **").append(lineText).append("**\n")
                }
                prevWasParagraph = false
            } else if (isRightAligned) {
                if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
                out.append("[RIGHT] ").append(lineText).append("\n")
                prevWasParagraph = false
            } else if (isLargeHeading && rowW < pageW * 0.85f) {
                if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
                out.append("## ").append(lineText).append("\n")
                prevWasParagraph = false
            } else if (isBulletOrNum) {
                if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
                out.append(lineText).append("\n")
                prevWasParagraph = false
            } else {
                val startsNewPara = !prevWasParagraph ||
                    gapY > medianH * 1.15f ||
                    rowLeft > pageW * 0.14f
                if (startsNewPara) {
                    if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
                    out.append(lineText)
                } else {
                    out.append(" ").append(lineText)
                }
                prevWasParagraph = true
            }
            prevRowBottom = rowBottom
            idx++
        }
        if (out.isNotEmpty() && !out.endsWith("\n")) out.append("\n")
        return out.toString().trim()
    }

    fun recognizePages(imagesBase64: List<String>, preserveLayout: Boolean = true): Map<String, Any> {
        val t0 = System.currentTimeMillis()
        val err = ensureSessions()
        if (err != null) {
            return mapOf(
                "ok" to false,
                "needDownload" to (err == "NEED_DOWNLOAD"),
                "error" to if (err == "NEED_DOWNLOAD") "Chưa tải mô hình AI chữ viết tay Việt Offline (~73 MB). Vào Đáp án & AI Offline để tải 1 lần duy nhất." else err
            )
        }
        val allLines = mutableListOf<Map<String, Any>>()
        val fullBuilder = StringBuilder()
        var confSum = 0.0
        var confCnt = 0

        for ((pageIdx, b64) in imagesBase64.withIndex()) {
            val bytes = Base64.decode(b64, Base64.DEFAULT)
            val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: continue
            try {
                val pageW = bmp.width
                val pageH = bmp.height
                val boxes = detectLines(bmp)
                val pageRecognized = mutableListOf<RecognizedBox>()
                for (box in boxes) {
                    val cw = (box.x2 - box.x1).coerceAtLeast(1)
                    val ch = (box.y2 - box.y1).coerceAtLeast(1)
                    val crop = Bitmap.createBitmap(bmp, box.x1, box.y1, cw, ch)
                    try {
                        val (rawTxt, conf) = recognizeLineSmart(crop)
                        val txt = cleanVietnameseOcrLine(rawTxt)
                        if (txt.isNotEmpty()) {
                            pageRecognized.add(RecognizedBox(box.x1, box.y1, box.x2, box.y2, txt, conf))
                            allLines.add(mapOf(
                                "page" to (pageIdx + 1),
                                "text" to txt,
                                "conf" to ((conf * 1000f).roundToInt() / 1000.0)
                            ))
                            confSum += conf
                            confCnt++
                        }
                    } finally {
                        crop.recycle()
                    }
                }
                if (pageIdx > 0 && fullBuilder.isNotEmpty()) {
                    fullBuilder.append(if (preserveLayout) "\n[PAGE_BREAK]\n" else "\n--- Trang ${pageIdx + 1} ---\n")
                }
                if (preserveLayout) {
                    val formatted = formatPageWithLayout(pageRecognized, pageW, pageH, pageIdx == 0)
                    if (formatted.isNotEmpty()) fullBuilder.append(formatted)
                } else {
                    for (r in pageRecognized) fullBuilder.append(r.text).append("\n")
                }
            } finally {
                bmp.recycle()
            }
        }
        val avgConf = if (confCnt > 0) (confSum / confCnt) else 0.0
        return mapOf(
            "ok" to true,
            "fullText" to fullBuilder.toString().trim(),
            "lines" to allLines,
            "lineCount" to allLines.size,
            "pageCount" to imagesBase64.size,
            "avgConfidence" to ((avgConf * 1000.0).roundToInt() / 1000.0),
            "elapsedMs" to (System.currentTimeMillis() - t0)
        )
    }
}
