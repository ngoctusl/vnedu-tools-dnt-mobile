package vn.dnt.vnedutools.vnedu_tools_dnt

import android.content.Context
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap

object CoreAiModelManager {
    const val RELEASE_BASE_URL =
        "https://github.com/ngoctusl/plugin-Vnedu-Tools/releases/download/models"

    const val MODEL_ARCFACE_LITE = "w600k_mbf.onnx"
    const val MODEL_SCRFD_10G = "scrfd_10g_bnkps.onnx"
    const val MODEL_OCR_DET = "ocr_det_v5.onnx"
    const val MODEL_YOLO_HEAD = "yolov11_phd_s.onnx"
    const val MODEL_MODNET_PORTRAIT = "modnet_portrait.onnx"
    const val MODEL_FACE_PARSING = "face_parsing.onnx"

    private data class ModelSpec(
        val fileName: String,
        val assetPath: String,
        val minBytes: Long,
        val legacyCacheName: String? = null,
        val legacyOcrName: String? = null
    )

    private val specs: Map<String, ModelSpec> = listOf(
        ModelSpec(
            fileName = MODEL_ARCFACE_LITE,
            assetPath = "flutter_assets/assets/models/w600k_mbf.onnx",
            minBytes = 10_000_000L,
            legacyCacheName = "w600k_mbf.onnx"
        ),
        ModelSpec(
            fileName = MODEL_SCRFD_10G,
            assetPath = "flutter_assets/assets/models/scrfd_10g_bnkps.onnx",
            minBytes = 14_000_000L
        ),
        ModelSpec(
            fileName = MODEL_OCR_DET,
            assetPath = "flutter_assets/assets/models/ocr_det_v5.onnx",
            minBytes = 2_000_000L,
            legacyOcrName = "ocr_det_v5.onnx"
        ),
        ModelSpec(
            fileName = MODEL_YOLO_HEAD,
            assetPath = "flutter_assets/assets/models/yolov11_phd_s.onnx",
            minBytes = 20_000_000L,
            legacyCacheName = "yolov11_phd_s.onnx"
        ),
        ModelSpec(
            fileName = MODEL_MODNET_PORTRAIT,
            assetPath = "flutter_assets/assets/models/modnet_portrait.onnx",
            minBytes = 20_000_000L
        ),
        ModelSpec(
            fileName = MODEL_FACE_PARSING,
            assetPath = "flutter_assets/assets/models/face_parsing.onnx",
            minBytes = 10_000_000L
        )
    ).associateBy { it.fileName }

    private data class RemoteAssetMeta(val size: Long, val sha256: String)

    private const val RELEASE_API_URL =
        "https://api.github.com/repos/ngoctusl/plugin-Vnedu-Tools/releases/tags/models"

    @Volatile
    private var cachedManifest: Map<String, RemoteAssetMeta> = emptyMap()
    @Volatile
    private var cachedManifestAtMs: Long = 0L
    private val manifestLock = Any()

    private fun fetchRemoteAssetMeta(fileName: String): RemoteAssetMeta? {
        val now = System.currentTimeMillis()
        if (cachedManifest.isNotEmpty() && (now - cachedManifestAtMs) < 6L * 60L * 60L * 1000L) {
            return cachedManifest[fileName]
        }
        synchronized(manifestLock) {
            val now2 = System.currentTimeMillis()
            if (cachedManifest.isNotEmpty() && (now2 - cachedManifestAtMs) < 6L * 60L * 60L * 1000L) {
                return cachedManifest[fileName]
            }
            var conn: HttpURLConnection? = null
            try {
                conn = (URL(RELEASE_API_URL).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 8_000
                    readTimeout = 10_000
                    setRequestProperty("Accept", "application/vnd.github+json")
                    setRequestProperty("User-Agent", "VnEduToolsDNT-Android/1.5")
                }
                if (conn.responseCode == 200) {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    val obj = org.json.JSONObject(body)
                    val assets = obj.optJSONArray("assets")
                    val map = HashMap<String, RemoteAssetMeta>()
                    if (assets != null) {
                        for (i in 0 until assets.length()) {
                            val a = assets.optJSONObject(i) ?: continue
                            val name = a.optString("name", "").trim()
                            val size = a.optLong("size", 0L)
                            val rawDigest = a.optString("digest", "").trim().lowercase()
                            val sha = if (rawDigest.startsWith("sha256:")) rawDigest.substring(7).trim() else rawDigest
                            if (name.isNotEmpty() && size > 0L) {
                                map[name] = RemoteAssetMeta(size, if (sha.length == 64) sha else "")
                            }
                        }
                    }
                    if (map.isNotEmpty()) {
                        cachedManifest = map
                        cachedManifestAtMs = System.currentTimeMillis()
                    }
                }
            } catch (_: Throwable) {
                // Best-effort: fallback to Content-Length + minBytes when offline/rate-limited
            } finally {
                try { conn?.disconnect() } catch (_: Throwable) {}
            }
            return cachedManifest[fileName]
        }
    }

    private fun computeFileSha256(f: File): String {
        return try {
            val md = java.security.MessageDigest.getInstance("SHA-256")
            val buf = ByteArray(64 * 1024)
            java.io.FileInputStream(f).use { fis ->
                while (true) {
                    val n = fis.read(buf)
                    if (n <= 0) break
                    md.update(buf, 0, n)
                }
            }
            md.digest().joinToString("") { "%02x".format(it) }
        } catch (_: Throwable) { "" }
    }

    private fun isFileValidForMeta(f: File, minBytes: Long, meta: RemoteAssetMeta?): Boolean {
        if (!f.exists() || !f.isFile) return false
        val len = f.length()
        if (len < minBytes) return false
        if (meta != null) {
            if (meta.size > 0L && len != meta.size) return false
            if (meta.sha256.length == 64) {
                val actual = computeFileSha256(f)
                if (!actual.equals(meta.sha256, ignoreCase = true)) return false
            }
        }
        return true
    }

    fun invalidateCorruptModel(ctx: Context, fileName: String) {
        synchronized(lockFor(fileName)) {
            try { getModelFile(ctx.applicationContext, fileName).delete() } catch (_: Throwable) {}
        }
    }

    private val fileLocks = ConcurrentHashMap<String, Any>()

    private fun lockFor(fileName: String): Any =
        fileLocks.computeIfAbsent(fileName) { Any() }

    fun getModelsDir(ctx: Context): File =
        File(ctx.applicationContext.filesDir, "ai_models").apply { mkdirs() }

    fun getModelFile(ctx: Context, fileName: String): File =
        File(getModelsDir(ctx), fileName)

    fun isModelReady(ctx: Context, fileName: String): Boolean {
        val spec = specs[fileName] ?: return false
        val f = getModelFile(ctx, fileName)
        return f.exists() && f.length() >= spec.minBytes
    }

    fun ensureModel(ctx: Context, fileName: String, allowDownload: Boolean = true): File? {
        val spec = specs[fileName] ?: return null
        val appCtx = ctx.applicationContext
        synchronized(lockFor(fileName)) {
            val target = getModelFile(appCtx, fileName)
            val remoteMeta = if (allowDownload) fetchRemoteAssetMeta(fileName) else cachedManifest[fileName]
            if (target.exists() && target.length() >= spec.minBytes) {
                if (remoteMeta != null && !isFileValidForMeta(target, spec.minBytes, remoteMeta)) {
                    // Phát hiện file model cũ bị hỏng/thiếu byte -> xóa sạch để tải lại
                    try { target.delete() } catch (_: Throwable) {}
                } else {
                    // Clean up any leftover legacy duplicate in cacheDir / ocr_models
                    spec.legacyCacheName?.let { try { File(appCtx.cacheDir, it).delete() } catch (_: Throwable) {} }
                    spec.legacyOcrName?.let { try { File(File(appCtx.filesDir, "ocr_models"), it).delete() } catch (_: Throwable) {} }
                    try { File(appCtx.cacheDir, "w600k_mbf_fp16.onnx").delete() } catch (_: Throwable) {}
                    try { File(getModelsDir(appCtx), "w600k_mbf_fp16.onnx").delete() } catch (_: Throwable) {}
                    return target
                }
            }

            // 1. Migrate from legacy cacheDir or filesDir/ocr_models if already present
            val legacyCandidates = ArrayList<File>()
            spec.legacyCacheName?.let { legacyCandidates.add(File(appCtx.cacheDir, it)) }
            spec.legacyOcrName?.let { legacyCandidates.add(File(File(appCtx.filesDir, "ocr_models"), it)) }
            for (legacy in legacyCandidates) {
                if (legacy.exists() && legacy.length() >= spec.minBytes) {
                    try {
                        val tmp = File(target.parentFile, "$fileName.tmp")
                        legacy.inputStream().use { inp ->
                            FileOutputStream(tmp).use { out -> inp.copyTo(out) }
                        }
                        if (tmp.length() >= spec.minBytes) {
                            if (target.exists()) target.delete()
                            if (tmp.renameTo(target)) {
                                try { legacy.delete() } catch (_: Throwable) {}
                                return target
                            }
                        } else {
                            tmp.delete()
                        }
                    } catch (_: Throwable) {}
                }
            }

            // 2. Copy from bundled flutter_assets if still packaged in APK
            try {
                val tmp = File(target.parentFile, "$fileName.tmp")
                appCtx.assets.open(spec.assetPath).use { inp ->
                    FileOutputStream(tmp).use { out -> inp.copyTo(out) }
                }
                if (tmp.length() >= spec.minBytes) {
                    if (target.exists()) target.delete()
                    if (tmp.renameTo(target)) return target
                } else {
                    tmp.delete()
                }
            } catch (_: Throwable) {
                // Expected once APK switches to slim mode (models hosted on GitHub Release plugin-Vnedu-Tools)
            }

            // 3. Auto-download from GitHub Release plugin-Vnedu-Tools (Fail-Fast + Streaming SHA-256 + 3x retry)
            if (!allowDownload) return null
            val url = "$RELEASE_BASE_URL/$fileName"
            val ok = downloadFileWithRedirects(
                urlStr = url,
                dest = target,
                minBytes = spec.minBytes,
                expectedSize = remoteMeta?.size ?: 0L,
                expectedSha256 = remoteMeta?.sha256 ?: ""
            )
            return if (ok && target.exists() && target.length() >= spec.minBytes) target else null
        }
    }

    fun ensureAllCoreModels(ctx: Context): Map<String, Any> {
        val ready = ArrayList<String>()
        val missing = ArrayList<String>()
        for (name in listOf(MODEL_ARCFACE_LITE, MODEL_SCRFD_10G, MODEL_OCR_DET, MODEL_YOLO_HEAD)) {
            val f = ensureModel(ctx, name, allowDownload = true)
            if (f != null && f.exists()) {
                ready.add(name)
            } else {
                missing.add(name)
            }
        }
        return mapOf(
            "ok" to missing.isEmpty(),
            "ready" to ready,
            "missing" to missing
        )
    }

    private fun downloadFileWithRedirects(
        urlStr: String,
        dest: File,
        minBytes: Long,
        expectedSize: Long = 0L,
        expectedSha256: String = ""
    ): Boolean {
        val tmp = File(dest.parentFile, "${dest.name}.dl.tmp")
        for (attempt in 1..3) {
            var currentUrl = urlStr
            var conn: HttpURLConnection? = null
            try {
                try { if (tmp.exists()) tmp.delete() } catch (_: Throwable) {}
                var redirects = 0
                while (redirects < 6) {
                    conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                        requestMethod = "GET"
                        instanceFollowRedirects = false
                        connectTimeout = 25_000
                        readTimeout = 60_000
                        setRequestProperty("User-Agent", "VnEduToolsDNT-Android/1.5")
                        setRequestProperty("Accept", "application/octet-stream, */*")
                    }
                    val code = conn.responseCode
                    if (code == HttpURLConnection.HTTP_MOVED_PERM ||
                        code == HttpURLConnection.HTTP_MOVED_TEMP ||
                        code == HttpURLConnection.HTTP_SEE_OTHER ||
                        code == 307 || code == 308
                    ) {
                        val loc = conn.getHeaderField("Location")
                        conn.disconnect()
                        conn = null
                        if (loc.isNullOrBlank()) throw java.io.IOException("empty_redirect")
                        currentUrl = URL(URL(currentUrl), loc).toString()
                        redirects++
                        continue
                    }
                    if (code !in 200..299) {
                        throw java.io.IOException("http_$code")
                    }
                    break
                }
                val activeConn = conn ?: throw java.io.IOException("no_conn")
                // Fail-Fast Lớp 1 (0%): Chặn ngay nếu server trả trang lỗi HTML/JSON hoặc sai Content-Length
                val ct = (activeConn.contentType ?: "").lowercase()
                if (ct.startsWith("text/") || ct.contains("application/json")) {
                    throw java.io.IOException("bad_content_type:$ct")
                }
                val contentLen = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {
                    activeConn.contentLengthLong
                } else {
                    activeConn.contentLength.toLong()
                }
                if (contentLen > 0L) {
                    if (contentLen < minBytes) throw java.io.IOException("content_len_too_small:$contentLen")
                    if (expectedSize > 0L && contentLen != expectedSize) {
                        throw java.io.IOException("content_len_mismatch:$contentLen!=$expectedSize")
                    }
                }
                val targetSize = if (expectedSize > 0L) expectedSize else contentLen
                val md = if (expectedSha256.length == 64) java.security.MessageDigest.getInstance("SHA-256") else null
                var written = 0L
                var checkedHead = false

                activeConn.inputStream.use { inp ->
                    FileOutputStream(tmp).use { out ->
                        val buf = ByteArray(64 * 1024)
                        while (true) {
                            val n = inp.read(buf)
                            if (n <= 0) break
                            // Fail-Fast Lớp 2 (< 1 giây): kiểm tra gói đầu không phải trang HTML/JSON lỗi
                            if (!checkedHead) {
                                val head = String(buf, 0, minOf(n, 32), Charsets.UTF_8).trimStart().lowercase()
                                if (head.startsWith("<!doc") || head.startsWith("<html") ||
                                    head.startsWith("<?xml") || head.startsWith("{\"")) {
                                    throw java.io.IOException("html_or_json_payload")
                                }
                                checkedHead = true
                            }
                            out.write(buf, 0, n)
                            md?.update(buf, 0, n)
                            written += n
                            if (targetSize > 0L && written > targetSize) {
                                throw java.io.IOException("size_overflow:$written>$targetSize")
                            }
                        }
                        out.flush()
                    }
                }
                val actualLen = tmp.length()
                if (actualLen < minBytes || (targetSize > 0L && actualLen != targetSize)) {
                    throw java.io.IOException("incomplete_file:$actualLen/$targetSize")
                }
                if (md != null) {
                    val actualSha = md.digest().joinToString("") { "%02x".format(it) }
                    if (!actualSha.equals(expectedSha256, ignoreCase = true)) {
                        throw java.io.IOException("sha256_mismatch")
                    }
                }
                if (dest.exists()) dest.delete()
                if (tmp.renameTo(dest)) return true
                throw java.io.IOException("rename_failed")
            } catch (_: Throwable) {
                try { tmp.delete() } catch (_: Throwable) {}
                if (attempt < 3) {
                    try { Thread.sleep(1_500L * attempt) } catch (_: InterruptedException) {}
                }
            } finally {
                try { conn?.disconnect() } catch (_: Throwable) {}
            }
        }
        return false
    }
}
