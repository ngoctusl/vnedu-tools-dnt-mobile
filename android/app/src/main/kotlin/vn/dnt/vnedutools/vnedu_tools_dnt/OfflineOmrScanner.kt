package vn.dnt.vnedutools.vnedu_tools_dnt

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Base64
import java.util.ArrayDeque
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

object OfflineOmrScanner {
    private data class Pt(val x: Double, val y: Double)

    fun scanBubbleSheet(imageBase64: String, numQuestions: Int = 20): Map<String, Any> {
        val t0 = System.currentTimeMillis()
        val qCount = if (numQuestions == 40) 40 else 20
        val bytes = Base64.decode(imageBase64, Base64.DEFAULT)
        val rawBmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            ?: return mapOf("ok" to false, "error" to "Không đọc được ảnh phiếu trắc nghiệm")

        // Downscale to manageable size (~1000px max side) for fast integral-image binarization
        val maxSide = 1000f
        val scale = min(1f, maxSide / max(rawBmp.width, rawBmp.height).toFloat())
        val w = max(120, (rawBmp.width * scale).roundToInt())
        val h = max(120, (rawBmp.height * scale).roundToInt())
        val bmp = if (w != rawBmp.width || h != rawBmp.height) {
            Bitmap.createScaledBitmap(rawBmp, w, h, true).also { rawBmp.recycle() }
        } else rawBmp

        try {
            val pixels = IntArray(w * h)
            bmp.getPixels(pixels, 0, w, 0, 0, w, h)
            val gray = IntArray(w * h)
            for (i in 0 until w * h) {
                val px = pixels[i]
                gray[i] = (((px shr 16) and 0xFF) * 77 + ((px shr 8) and 0xFF) * 150 + (px and 0xFF) * 29) shr 8
            }

            // Integral image for O(1) local-mean adaptive thresholding
            val integral = LongArray((w + 1) * (h + 1))
            val iw = w + 1
            for (y in 0 until h) {
                var rowSum = 0L
                val gOff = y * w
                val iOff = (y + 1) * iw
                val prevOff = y * iw
                for (x in 0 until w) {
                    rowSum += gray[gOff + x]
                    integral[iOff + x + 1] = integral[prevOff + x + 1] + rowSum
                }
            }

            val r = max(12, min(w, h) / 28)
            val dark = BooleanArray(w * h)
            for (y in 0 until h) {
                val y1 = max(0, y - r)
                val y2 = min(h - 1, y + r)
                for (x in 0 until w) {
                    val x1 = max(0, x - r)
                    val x2 = min(w - 1, x + r)
                    val area = (x2 - x1 + 1) * (y2 - y1 + 1)
                    val sum = integral[(y2 + 1) * iw + (x2 + 1)] -
                        integral[y1 * iw + (x2 + 1)] -
                        integral[(y2 + 1) * iw + x1] +
                        integral[y1 * iw + x1]
                    val localMean = (sum / area).toInt()
                    if (gray[y * w + x] < localMean - 18) {
                        dark[y * w + x] = true
                    }
                }
            }

            // Find 4 black corner fiducial squares via BFS connected components
            val visited = BooleanArray(w * h)
            val qx = ArrayDeque<Int>()
            val qy = ArrayDeque<Int>()
            val minArea = (w * h * 0.0004).toInt().coerceAtLeast(120)
            val maxArea = (w * h * 0.025).toInt()
            val candidates = mutableListOf<Pt>()

            for (y in 0 until h) {
                for (x in 0 until w) {
                    val idx0 = y * w + x
                    if (!dark[idx0] || visited[idx0]) continue
                    visited[idx0] = true
                    qx.clear(); qy.clear()
                    qx.add(x); qy.add(y)
                    var minX = x; var maxX = x; var minY = y; var maxY = y
                    var area = 0
                    while (qx.isNotEmpty()) {
                        val cx = qx.removeFirst()
                        val cy = qy.removeFirst()
                        area++
                        if (cx < minX) minX = cx
                        if (cx > maxX) maxX = cx
                        if (cy < minY) minY = cy
                        if (cy > maxY) maxY = cy
                        val dirs = intArrayOf(-1, 0, 1, 0, 0, -1, 0, 1)
                        var d = 0
                        while (d < 8) {
                            val nx = cx + dirs[d]
                            val ny = cy + dirs[d + 1]
                            d += 2
                            if (nx in 0 until w && ny in 0 until h) {
                                val ni = ny * w + nx
                                if (dark[ni] && !visited[ni]) {
                                    visited[ni] = true
                                    qx.add(nx); qy.add(ny)
                                }
                            }
                        }
                    }
                    if (area < minArea || area > maxArea) continue
                    val bw = maxX - minX + 1
                    val bh = maxY - minY + 1
                    val ar = bw.toDouble() / max(1, bh).toDouble()
                    val fill = area.toDouble() / max(1, bw * bh).toDouble()
                    if (ar in 0.65..1.45 && fill > 0.65) {
                        candidates.add(Pt((minX + maxX) / 2.0, (minY + maxY) / 2.0))
                    }
                }
            }

            if (candidates.size < 4) {
                return mapOf(
                    "ok" to false,
                    "error" to "Không tìm đủ 4 ô vuông đen ở 4 góc phiếu (tìm thấy ${candidates.size}/4). Hãy chụp rõ cả 4 góc phiếu trắc nghiệm mẫu."
                )
            }

            val tl = candidates.minByOrNull { it.x + it.y }!!
            val br = candidates.maxByOrNull { it.x + it.y }!!
            val tr = candidates.maxByOrNull { it.x - it.y }!!
            val bl = candidates.minByOrNull { it.x - it.y }!!

            // Canonical 800x1000 sheet coordinates matching our printable OMR sheet!
            // Corner fiducial centers are at (74, 74), (726, 74), (726, 926), (74, 926)
            val dstPts = arrayOf(Pt(74.0, 74.0), Pt(726.0, 74.0), Pt(726.0, 926.0), Pt(74.0, 926.0))
            val srcPts = arrayOf(tl, tr, br, bl)
            // Compute homography H mapping canonical (u,v) -> source image (x,y)
            val H = computeHomography(dstPts, srcPts)
                ?: return mapOf("ok" to false, "error" to "Phiếu bị nghiêng quá mức, không thể nắn phẳng.")

            val perCol = qCount / 2
            val startY = if (qCount == 40) 170.0 else 195.0
            val stepY = if (qCount == 40) 37.5 else 72.0
            val sampleR = if (qCount == 40) 10 else 13
            val opts = arrayOf("A", "B", "C", "D")
            val answers = mutableListOf<String>()
            val lowConf = mutableListOf<Int>()

            for (q in 0 until qCount) {
                val col = q / perCol
                val row = q % perCol
                val baseX = 145.0 + col * 345.0
                val by = startY + row * stepY
                val fills = DoubleArray(4)
                for (opt in 0 until 4) {
                    val bx = baseX + opt * 62.0
                    var darkCnt = 0
                    var totCnt = 0
                    var dy = -sampleR
                    while (dy <= sampleR) {
                        var dx = -sampleR
                        while (dx <= sampleR) {
                            if (dx * dx + dy * dy <= sampleR * sampleR) {
                                val u = bx + dx
                                val v = by + dy
                                val denom = H[6] * u + H[7] * v + 1.0
                                if (abs(denom) > 1e-6) {
                                    val sx = ((H[0] * u + H[1] * v + H[2]) / denom).roundToInt()
                                    val sy = ((H[3] * u + H[4] * v + H[5]) / denom).roundToInt()
                                    if (sx in 0 until w && sy in 0 until h) {
                                        totCnt++
                                        if (dark[sy * w + sx]) darkCnt++
                                    }
                                }
                            }
                            dx += 2
                        }
                        dy += 2
                    }
                    fills[opt] = if (totCnt > 0) darkCnt.toDouble() / totCnt.toDouble() else 0.0
                }
                var bestIdx = 0
                var bestFill = fills[0]
                var secondFill = 0.0
                for (k in 1 until 4) {
                    if (fills[k] > bestFill) {
                        secondFill = bestFill
                        bestFill = fills[k]
                        bestIdx = k
                    } else if (fills[k] > secondFill) {
                        secondFill = fills[k]
                    }
                }
                if (bestFill < 0.28) {
                    answers.add("") // Bỏ trống
                } else if (secondFill > 0.32 && bestFill - secondFill < 0.12) {
                    answers.add("?") // Tô 2 đáp án / gạch xóa
                    lowConf.add(q + 1)
                } else {
                    answers.add(opts[bestIdx])
                    if (bestFill - secondFill < 0.15) lowConf.add(q + 1)
                }
            }

            return mapOf(
                "ok" to true,
                "numQuestions" to qCount,
                "answers" to answers,
                "lowConfQuestions" to lowConf,
                "elapsedMs" to (System.currentTimeMillis() - t0)
            )
        } finally {
            bmp.recycle()
        }
    }

    private fun computeHomography(src: Array<Pt>, dst: Array<Pt>): DoubleArray? {
        val a = Array(8) { DoubleArray(9) }
        for (i in 0 until 4) {
            val u = src[i].x; val v = src[i].y
            val x = dst[i].x; val y = dst[i].y
            val r1 = 2 * i
            a[r1][0] = u; a[r1][1] = v; a[r1][2] = 1.0
            a[r1][6] = -u * x; a[r1][7] = -v * x; a[r1][8] = x
            val r2 = 2 * i + 1
            a[r2][3] = u; a[r2][4] = v; a[r2][5] = 1.0
            a[r2][6] = -u * y; a[r2][7] = -v * y; a[r2][8] = y
        }
        // Gaussian elimination with partial pivoting
        for (col in 0 until 8) {
            var pivot = col
            for (r in col + 1 until 8) {
                if (abs(a[r][col]) > abs(a[pivot][col])) pivot = r
            }
            if (abs(a[pivot][col]) < 1e-9) return null
            val tmp = a[col]; a[col] = a[pivot]; a[pivot] = tmp
            val div = a[col][col]
            for (j in col..8) a[col][j] /= div
            for (r in 0 until 8) {
                if (r == col) continue
                val f = a[r][col]
                for (j in col..8) a[r][j] -= f * a[col][j]
            }
        }
        return DoubleArray(8) { a[it][8] }
    }
}
