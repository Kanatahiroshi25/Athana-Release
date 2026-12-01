package com.athana.lossless

import android.media.MediaDataSource
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer

/**
 * Positional reads over one Google Drive file, fetched with HTTP range
 * requests — the tag reader's counterpart to the playback data sources.
 *
 * Reading a Drive song's tags through its content link makes the Drive
 * provider download the whole file (tens of MB for a lossless song) before
 * a single tag can be seen. Tags live in a few KB at known places, so this
 * reader fetches only the window around each read: a 512 KB window serves
 * the small scattered reads of a tag walk, and a read outside the window
 * fetches a fresh one where it lands.
 *
 * The Authorization header goes only to googleapis.com, never to the
 * signed download URL behind the redirect.
 */
internal class DriveRangeReader(private val token: String, private val fileId: String) {

    private var totalSize = -1L
    private var winStart = -1L
    private var win = ByteArray(0)
    private var winLen = 0

    fun size(): Long {
        if (totalSize < 0) fetch(0) // a range request reports the whole size in Content-Range
        return totalSize
    }

    /** FileChannel-style positional read: fills [dst] from [position], returns the count or -1 at the end. */
    fun read(dst: ByteBuffer, position: Long): Int {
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

    /** Reads up to [length] bytes at [position] into [dst] at [offset]; returns how many were read. */
    fun readAt(position: Long, dst: ByteArray, offset: Int, length: Int): Int {
        val bb = ByteBuffer.wrap(dst, offset, length)
        var got = 0
        while (got < length) {
            val r = read(bb, position + got)
            if (r < 0) break
            got += r
        }
        return got
    }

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
            throw IOException("Drive refused the read (HTTP $code). The Google sign-in may have expired — reconnect it in Settings.")
        }
        if (code != 200 && code != 206) {
            conn.disconnect()
            throw IOException("Drive answered HTTP $code while reading tags.")
        }
        val range = conn.getHeaderField("Content-Range") // "bytes 100-524387/7340032"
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
                if (input.read() < 0) throw IOException("Drive stream ended while skipping.")
                left--
            } else left -= s
        }
    }

    private companion object {
        const val WINDOW = 512 * 1024
    }
}

/**
 * Lets Android's own tag readers (MediaMetadataRetriever, MediaExtractor)
 * read a Drive file by ranges instead of through its content link.
 */
internal class DriveMediaDataSource(private val reader: DriveRangeReader) : MediaDataSource() {
    override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
        if (size == 0) return 0
        val n = reader.readAt(position, buffer, offset, size)
        return if (n == 0) -1 else n // MediaDataSource wants -1 at the end, not 0
    }

    override fun getSize(): Long = reader.size()

    override fun close() {}
}
