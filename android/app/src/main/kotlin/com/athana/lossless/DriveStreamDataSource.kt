package com.athana.lossless

import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSpec
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL

/**
 * Streams a Google Drive file straight from Google's servers, so a Drive
 * song starts after its first seconds instead of after a full download.
 *
 * The songs were picked through Android's file picker (content:// links),
 * and the Drive provider behind those links downloads the whole file before
 * letting anyone read it — that is why the app keeps offline copies and
 * warms the next song. This data source takes the official door instead:
 * `GET drive/v3/files/{id}?alt=media` with the user's OAuth access token.
 * The endpoint honours Range requests, so every [open] asks only for the
 * bytes from the position the player wants; seeking is a fresh request at
 * the new position, exactly like reading a local file.
 *
 * Redirects are followed by hand so the Authorization header is only sent
 * to googleapis.com — the redirect target is a signed download URL that
 * must not (and need not) carry it.
 */
@OptIn(UnstableApi::class)
class DriveStreamDataSource(private val token: String, private val fileId: String) : BaseDataSource(/* isNetwork = */ true) {

    private companion object {
        /** Media3's C.LENGTH_UNSET is an Int, while positions and lengths here are Long. */
        const val UNSET = -1L
    }

    private var connection: HttpURLConnection? = null
    private var stream: InputStream? = null
    private var opened = false
    private var uri: Uri? = null
    private var bytesRemaining = 0L // UNSET when the length is unknown
    private var bytesRead = 0L

    override fun open(dataSpec: DataSpec): Long {
        uri = dataSpec.uri
        transferInitializing(dataSpec)
        val start = dataSpec.position
        val wanted = dataSpec.length
        var conn = connect("https://www.googleapis.com/drive/v3/files/$fileId?alt=media", start, wanted, auth = true)
        var code = conn.responseCode
        var hops = 0
        while (code in intArrayOf(301, 302, 303, 307, 308) && hops < 5) {
            val loc = conn.getHeaderField("Location")
            if (loc.isNullOrEmpty()) break
            conn.disconnect()
            conn = connect(loc, start, wanted, auth = false)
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
        connection = conn
        var input = conn.inputStream
        var toSkip = 0L
        bytesRemaining = when {
            wanted != UNSET -> wanted
            code == 206 -> {
                val range = conn.getHeaderField("Content-Range") // "bytes 100-199/5000"
                val total = range?.substringAfterLast('/')?.toLongOrNull()
                val from = range?.substringAfter("bytes ")?.substringBefore('-')?.toLongOrNull()
                if (total != null && from != null) total - from else conn.contentLengthLong
            }
            else -> {
                // A plain 200: if a later position was asked for, the server
                // ignored the range — skip forward to it instead.
                if (start > 0) toSkip = start
                val len = conn.contentLengthLong
                if (len >= 0) len - start else UNSET
            }
        }
        stream = input
        if (toSkip > 0) skipFully(input, toSkip)
        bytesRead = 0
        opened = true
        transferStarted(dataSpec)
        return bytesRemaining
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        val remaining = bytesRemaining
        if (remaining == 0L) return C.RESULT_END_OF_INPUT
        val input = stream ?: throw IOException("Drive stream read while closed.")
        val toRead = if (remaining == UNSET) length else minOf(length.toLong(), remaining).toInt()
        if (toRead <= 0) return C.RESULT_END_OF_INPUT
        val n = input.read(buffer, offset, toRead)
        if (n == -1) {
            if (remaining != UNSET) throw IOException("Drive stream ended early ($bytesRead of $remaining bytes).")
            return C.RESULT_END_OF_INPUT
        }
        bytesRead += n
        if (bytesRemaining != UNSET) bytesRemaining -= n
        bytesTransferred(n)
        return n
    }

    override fun getUri(): Uri? = uri

    override fun close() {
        try {
            stream?.close()
        } catch (_: IOException) {
        }
        stream = null
        connection?.disconnect()
        connection = null
        if (opened) {
            opened = false
            transferEnded()
        }
    }

    private fun connect(url: String, start: Long, wanted: Long, auth: Boolean): HttpURLConnection {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.connectTimeout = 15_000
        conn.readTimeout = 30_000
        conn.instanceFollowRedirects = false
        conn.setRequestProperty("User-Agent", "AthanaMelody")
        if (auth) conn.setRequestProperty("Authorization", "Bearer $token")
        if (start > 0 || wanted != UNSET) {
            val end = if (wanted != UNSET) (start + wanted - 1).toString() else ""
            conn.setRequestProperty("Range", "bytes=$start-$end")
        }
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
}
