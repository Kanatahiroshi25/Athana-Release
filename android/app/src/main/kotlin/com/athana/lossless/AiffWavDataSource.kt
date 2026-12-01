package com.athana.lossless

import android.content.Context
import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSpec
import java.io.FileInputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel

/**
 * Lets ExoPlayer play AIFF / AIFF-C straight from storage.
 *
 * Android has no AIFF reader, so this presents the file to the player as a normal WAV stream: a 44-byte WAV header
 * followed by the same audio samples with their bytes swapped (AIFF is big-endian, WAV is little-endian).
 * Nothing is copied or decoded up front, so a song starts at once and seeking is instant. The samples are not
 * changed in any other way (bit-perfect).
 *
 * Supported: AIFF and AIFF-C with NONE / twos / sowt / in24 / in32 / raw / fl32 (8, 16, 24 and 32 bit, any channel count).
 *
 * Speed: the file is read with positional reads (no seek call before each block), in blocks of 128 KB, and the byte
 * swap has its own tight loop for 16, 24 and 32 bit instead of one loop that handles every size.
 */
@OptIn(UnstableApi::class)
class AiffWavDataSource(private val context: Context, private val driveToken: String = "", private val driveId: String = "") :
    BaseDataSource(/* isNetwork = */ driveId.isNotEmpty()) {

    /** Where the AIFF bytes come from: the file itself, or Google Drive over HTTP ranges. */
    private interface Source {
        fun size(): Long

        /** FileChannel-style positional read: fills [dst] from [position], returns the count or -1 at the end. */
        fun read(dst: ByteBuffer, position: Long): Int
        fun close()
    }

    private class LocalSource(pfd: ParcelFileDescriptor) : Source {
        private val pfd: ParcelFileDescriptor? = pfd
        private val channel: FileChannel? = FileInputStream(pfd.fileDescriptor).channel
        override fun size(): Long = channel?.size() ?: throw IOException("Closed")
        override fun read(dst: ByteBuffer, position: Long): Int = channel?.read(dst, position) ?: throw IOException("Closed")
        override fun close() {
            try {
                channel?.close()
            } catch (_: Exception) {
            }
            try {
                pfd?.close()
            } catch (_: Exception) {
            }
        }
    }

    /**
     * The same bytes, fetched from Drive with range requests. Reads are
     * served from a 512 KB window (the player consumes 128 KB blocks one
     * after another, so one fetch covers four blocks); a read outside the
     * window fetches a fresh one where it lands — that is also what makes
     * seeking work. The Authorization header goes only to googleapis.com,
     * never to the signed download URL behind the redirect.
     */
    private class DriveSource(private val token: String, private val fileId: String) : Source {
        private var totalSize = -1L
        private var winStart = -1L
        private var win = ByteArray(0)
        private var winLen = 0

        override fun size(): Long {
            if (totalSize < 0) fetch(0) // a one-byte range request reports the whole size
            return totalSize
        }

        override fun read(dst: ByteBuffer, position: Long): Int {
            val size = size()
            if (position >= size) return -1
            val want = minOf(dst.remaining().toLong(), size - position).toInt()
            if (want <= 0) return 0
            if (position < winStart || position + want > winStart + winLen) fetch(position)
            val from = (position - winStart).toInt()
            val n = minOf(want, winLen - from)
            if (n <= 0) return -1
            dst.put(win, from, n)
            return n
        }

        override fun close() {}

        /** Downloads up to [WINDOW] bytes starting at [start] into the window. */
        private fun fetch(start: Long) {
            var conn = connect("https://www.googleapis.com/drive/v3/files/$fileId?alt=media", start)
            var code = conn.responseCode
            var hops = 0
            while (code in intArrayOf(301, 302, 303, 307, 308) && hops < 5) {
                val loc = conn.getHeaderField("Location")
                if (loc.isNullOrEmpty()) break
                conn.disconnect()
                conn = connect(loc, start, auth = false)
                code = conn.responseCode
                hops++
            }
            if (code == 401 || code == 403) {
                conn.disconnect()
                throw IOException("Drive refused the stream (HTTP $code). The Google sign-in may have expired — reconnect it in Settings.")
            }
            if (code != 200 && code != 206) {
                conn.disconnect()
                throw IOException("Drive answered HTTP $code while opening the stream.")
            }
            val range = conn.getHeaderField("Content-Range") // "bytes 100-611839/7340032"
            val total = range?.substringAfterLast('/')?.toLongOrNull()
            if (total != null) totalSize = total
            val input = conn.inputStream
            try {
                if (code == 200 && start > 0) skipFully(input, start) // the range was ignored: walk to the position
                val buf = ByteArray(WINDOW)
                var got = 0
                while (got < WINDOW) {
                    val r = input.read(buf, got, WINDOW - got)
                    if (r < 0) break
                    got += r
                }
                if (totalSize < 0) totalSize = start + got // no Content-Range: at least this much exists
                win = buf
                winStart = start
                winLen = got
            } finally {
                try {
                    input.close()
                } catch (_: IOException) {
                }
                conn.disconnect()
            }
        }

        private fun connect(url: String, start: Long, auth: Boolean = true): HttpURLConnection {
            val conn = URL(url).openConnection() as HttpURLConnection
            conn.connectTimeout = 15_000
            conn.readTimeout = 30_000
            conn.instanceFollowRedirects = false
            conn.setRequestProperty("User-Agent", "AthanaMelody")
            if (auth) conn.setRequestProperty("Authorization", "Bearer $token")
            conn.setRequestProperty("Range", "bytes=$start-${start + WINDOW - 1}")
            return conn
        }

        private fun skipFully(input: InputStream, n: Long) {
            var left = n
            while (left > 0) {
                val s = input.skip(left)
                if (s <= 0) {
                    if (input.read() < 0) throw IOException("Drive stream ended while skipping to the play position.")
                    left--
                } else left -= s
            }
        }

        private companion object {
            const val WINDOW = 512 * 1024
        }
    }

    private var uri: Uri? = null
    private var source: Source? = null
    private var opened = false

    private val head = ByteArray(HEAD)
    private val tmp = ByteArray(64)
    private var inBytes = 2
    private var rateHz = 0L      // sample rate, for probe()
    private var bitDepth = 0     // bits per sample as the file says (for example 24), for probe()
    private var frameBytes = 0   // bytes in one frame (all channels), for probe()
    private var mode = COPY       // how a block of samples is turned into WAV samples
    private var ssndStart = 0L    // where the audio starts in the file
    private var dataSize = 0L     // audio bytes
    private var total = 0L        // header + audio
    private var pos = 0L
    private var remaining = 0L

    private var chunk = ByteArray(0)
    private var chunkBuf: ByteBuffer = ByteBuffer.allocate(0)
    private var chunkStart = -1L
    private var chunkLen = 0
    private var chunkMax = 0

    override fun open(dataSpec: DataSpec): Long {
        uri = dataSpec.uri
        transferInitializing(dataSpec)
        try {
            source = if (driveId.isNotEmpty() && driveToken.isNotEmpty()) {
                DriveSource(driveToken, driveId)
            } else {
                val p = context.contentResolver.openFileDescriptor(dataSpec.uri, "r") ?: throw IOException("Cannot open file")
                LocalSource(p)
            }
            parse()
        } catch (e: Exception) {
            close()
            throw if (e is IOException) e else IOException(e)
        }
        pos = dataSpec.position
        if (pos > total) { close(); throw IOException("Position out of range") }
        remaining = if (dataSpec.length != C.LENGTH_UNSET.toLong()) minOf(dataSpec.length, total - pos) else total - pos
        opened = true
        transferStarted(dataSpec)
        return remaining
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (remaining == 0L) return C.RESULT_END_OF_INPUT
        var want = minOf(length.toLong(), remaining).toInt()
        var done = 0
        while (want > 0) {
            val n: Int
            if (pos < HEAD) {
                n = minOf(want.toLong(), HEAD - pos).toInt()
                System.arraycopy(head, pos.toInt(), buffer, offset + done, n)
            } else {
                val dp = pos - HEAD
                if (dp < chunkStart || dp >= chunkStart + chunkLen) fill(dp)
                n = minOf(want.toLong(), chunkStart + chunkLen - dp).toInt()
                System.arraycopy(chunk, (dp - chunkStart).toInt(), buffer, offset + done, n)
            }
            pos += n; remaining -= n; done += n; want -= n
        }
        bytesTransferred(done)
        return done
    }

    override fun getUri(): Uri? = uri

    override fun close() {
        try { source?.close() } catch (_: Exception) { }
        source = null; uri = null
        if (opened) { opened = false; transferEnded() }
    }

    // ---- reading the AIFF header ----

    /** Reads [len] bytes at [position] into [dst]. A positional read, so the file position is never moved. */
    private fun readAt(position: Long, dst: ByteArray, len: Int): Int {
        val src = source ?: throw IOException("Closed")
        val bb = ByteBuffer.wrap(dst, 0, len)
        var got = 0
        while (got < len) {
            val r = src.read(bb, position + got)
            if (r < 0) break
            got += r
        }
        return got
    }

    private fun u16(b: ByteArray, o: Int) = ((b[o].toInt() and 255) shl 8) or (b[o + 1].toInt() and 255)
    private fun u32(b: ByteArray, o: Int) =
        ((b[o].toLong() and 255) shl 24) or ((b[o + 1].toLong() and 255) shl 16) or ((b[o + 2].toLong() and 255) shl 8) or (b[o + 3].toLong() and 255)

    private fun parse() {
        val src = source ?: throw IOException("Closed")
        val fileLen = src.size()

        var base = 0L                                   // skip an ID3 tag if the file starts with one
        if (readAt(0, tmp, 10) == 10 && tmp[0] == 'I'.code.toByte() && tmp[1] == 'D'.code.toByte() && tmp[2] == '3'.code.toByte()) {
            base = (((tmp[6].toInt() and 0x7f) shl 21) or ((tmp[7].toInt() and 0x7f) shl 14) or
                    ((tmp[8].toInt() and 0x7f) shl 7) or (tmp[9].toInt() and 0x7f)).toLong() + 10
        }
        if (readAt(base, tmp, 12) < 12 || String(tmp, 0, 4, Charsets.ISO_8859_1) != "FORM") throw IOException("Not an AIFF file")
        val form = String(tmp, 8, 4, Charsets.ISO_8859_1)
        if (form != "AIFF" && form != "AIFC") throw IOException("Not an AIFF file")

        var channels = 0; var bits = 0; var rate = 0L; var comp = "NONE"
        var ssnd = 0L; var ssndSize = 0L
        var off = base + 12
        while (off + 8 <= fileLen) {
            if (readAt(off, tmp, 8) < 8) break
            val id = String(tmp, 0, 4, Charsets.ISO_8859_1)
            val size = u32(tmp, 4)
            if (id == "COMM") {
                val n = minOf(size, 40L).toInt()
                if (n < 18 || readAt(off + 8, tmp, n) < n) throw IOException("Bad COMM chunk")
                channels = ((tmp[0].toInt() shl 8) or (tmp[1].toInt() and 255)).toShort().toInt()
                bits = ((tmp[6].toInt() shl 8) or (tmp[7].toInt() and 255)).toShort().toInt()
                val exp = u16(tmp, 8) and 0x7fff
                val mant = u32(tmp, 10)
                rate = Math.round(mant.toDouble() * Math.pow(2.0, (exp - 16383 - 31).toDouble()))
                if (form == "AIFC" && n >= 22) comp = String(tmp, 18, 4, Charsets.ISO_8859_1)
            } else if (id == "SSND") {
                if (readAt(off + 8, tmp, 8) < 8) throw IOException("Bad SSND chunk")
                val od = u32(tmp, 0)
                ssnd = off + 16 + od
                // some recorders leave the size empty (0 or all ones) while recording: the audio then runs to the end of the file
                ssndSize = if (size < 8L || size == 0xFFFFFFFFL) fileLen - ssnd else size - 8 - od
            }
            off += 8 + size + (size and 1L)
        }
        if (channels <= 0 || ssnd == 0L || rate <= 0) throw IOException("Invalid AIFF structure")

        var le = false; var float = false; var raw8 = false
        when (comp.lowercase()) {
            "none", "twos", "in24", "in32" -> { }
            "sowt" -> le = true
            "raw " -> raw8 = true
            "fl32" -> float = true
            else -> throw IOException("Unsupported AIFF-C compression: $comp")
        }
        inBytes = (bits + 7) / 8
        if (inBytes !in 1..4 || (float && inBytes != 4)) throw IOException("Unsupported sample size: $bits")

        val frame = channels * inBytes
        var size = minOf(ssndSize, fileLen - ssnd)
        size = minOf(size, MAX_DATA)                    // a WAV header cannot describe more than 4 GB
        size -= size % frame
        if (size <= 0) throw IOException("No audio data")

        mode = when {
            inBytes == 1 -> if (raw8) COPY else FLIP    // signed 8-bit becomes unsigned (WAV rule)
            le -> COPY                                  // already little-endian
            inBytes == 2 -> SWAP16
            inBytes == 3 -> SWAP24
            else -> SWAP32
        }
        rateHz = rate
        bitDepth = bits
        frameBytes = frame
        ssndStart = ssnd
        dataSize = size
        total = HEAD + size

        ByteBuffer.wrap(head).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray()); putInt((36 + size + (size and 1L)).toInt()); put("WAVE".toByteArray())
            put("fmt ".toByteArray()); putInt(16); putShort((if (float) 3 else 1).toShort()); putShort(channels.toShort())
            putInt(rate.toInt()); putInt((rate * frame).toInt()); putShort(frame.toShort()); putShort((inBytes * 8).toShort())
            put("data".toByteArray()); putInt(size.toInt())
        }
        chunkMax = BLOCK / inBytes * inBytes
        if (chunk.size != chunkMax) {
            chunk = ByteArray(chunkMax)
            chunkBuf = ByteBuffer.wrap(chunk)
        }
        chunkStart = -1; chunkLen = 0
    }

    /** Reads the next block of audio around dataPosition and converts it to little-endian. */
    private fun fill(dp: Long) {
        val start = dp - dp % inBytes
        val len = minOf(chunkMax.toLong(), dataSize - start).toInt()
        if (len <= 0) throw IOException("Read past the end")

        val src = source ?: throw IOException("Closed")
        chunkBuf.clear()
        chunkBuf.limit(len)
        var at = ssndStart + start
        while (chunkBuf.hasRemaining()) {
            val r = src.read(chunkBuf, at)
            if (r < 0) throw IOException("Unexpected end of file")
            at += r
        }

        val a = chunk
        when (mode) {
            SWAP16 -> {
                var i = 0
                while (i + 1 < len) { val t = a[i]; a[i] = a[i + 1]; a[i + 1] = t; i += 2 }
            }
            SWAP24 -> {
                var i = 0
                while (i + 2 < len) { val t = a[i]; a[i] = a[i + 2]; a[i + 2] = t; i += 3 }
            }
            SWAP32 -> {
                var i = 0
                while (i + 3 < len) {
                    val t0 = a[i]; a[i] = a[i + 3]; a[i + 3] = t0
                    val t1 = a[i + 1]; a[i + 1] = a[i + 2]; a[i + 2] = t1
                    i += 4
                }
            }
            FLIP -> {
                for (i in 0 until len) a[i] = (a[i].toInt() xor 0x80).toByte()
            }
            else -> { }
        }
        chunkStart = start
        chunkLen = len
    }

    companion object {
        private const val HEAD = 44
        private const val BLOCK = 1 shl 17          // 128 KB per read
        private const val MAX_DATA = 4294967000L    // largest audio size a WAV header can hold

        private const val COPY = 0
        private const val SWAP16 = 1
        private const val SWAP24 = 2
        private const val SWAP32 = 3
        private const val FLIP = 4

        /**
         * Reads only the header of an AIFF / AIFF-C file and answers [sample rate in Hz, bits per sample, length in ms].
         * It uses the same reader that plays the song, so the numbers are the ones the player sees.
         * Null when the file is not a readable AIFF.
         */
        fun probe(context: Context, uri: Uri): IntArray? {
            val src = AiffWavDataSource(context)
            return try {
                val p = context.contentResolver.openFileDescriptor(uri, "r") ?: return null
                src.source = LocalSource(p)
                src.parse()
                val ms = if (src.rateHz > 0 && src.frameBytes > 0) src.dataSize * 1000L / (src.rateHz * src.frameBytes) else 0L
                intArrayOf(src.rateHz.toInt(), src.bitDepth, ms.toInt())
            } catch (_: Exception) {
                null
            } finally {
                src.close()
            }
        }

        /** [probe] for a Drive file, its header read by ranges (see DriveSource). */
        fun probeDrive(context: Context, token: String, id: String): IntArray? {
            val src = AiffWavDataSource(context, token, id)
            return try {
                src.source = DriveSource(token, id)
                src.parse()
                val ms = if (src.rateHz > 0 && src.frameBytes > 0) src.dataSize * 1000L / (src.rateHz * src.frameBytes) else 0L
                intArrayOf(src.rateHz.toInt(), src.bitDepth, ms.toInt())
            } catch (_: Exception) {
                null
            } finally {
                src.close()
            }
        }
    }
}
