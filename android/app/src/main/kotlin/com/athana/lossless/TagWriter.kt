package com.athana.lossless

import android.content.Context
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream

/**
 * Writes tags INTO the audio file itself, so the change is permanent and
 * visible in every other app — the way Musicolet's tag editor works.
 * Until now the app only kept edits in its own storage ("Saved on this
 * phone only"); this is the real thing.
 *
 * Formats, matching what the library actually holds:
 *  - FLAC: the Vorbis comment block is rebuilt (TITLE / ARTIST / …) and
 *    the PICTURE block replaced; a fresh 8 KB PADDING block is left
 *    behind so small future edits stay cheap. Audio frames are copied
 *    through untouched.
 *  - MP3: a new ID3v2.4 tag at the start of the file. Frames this app
 *    does not know about are preserved byte for byte.
 *  - AIFF / WAV: the same ID3v2.4 tag inside the file's "ID3 " / "id3 "
 *    chunk; the FORM / RIFF size is adjusted by the difference.
 *  - M4A / MP4: the ilst atom is rebuilt inside moov > udta > meta; when
 *    the movie data sits behind moov, every stco / co64 chunk offset is
 *    shifted by the size difference.
 *  - OGG (Vorbis / Opus): the comment packet is rebuilt and the header
 *    pages re-paginated; later pages keep their bytes, only their page
 *    sequence numbers (and CRCs) are shifted when the header grows or
 *    shrinks. A cover travels as a base64 METADATA_BLOCK_PICTURE entry.
 * Only WMA and WebM (proprietary / Matroska containers) and cloud files
 * still report "unsupported" and keep the old on-device-only edit.
 *
 * Safety: the new file is first built completely in a temp file, the
 * original is backed up to a second temp file, and only then is the
 * original overwritten. If the overwrite fails halfway, the backup is
 * written back. The audio data is never re-encoded — this is a pure
 * metadata rewrite, bit-exact for the sound itself.
 *
 * Returns null on success, otherwise a short code:
 * "noperm" (Android has not granted write access to the file/folder),
 * "unsupported" (format), "io" (anything else went wrong).
 */
object TagWriter {

    private val ID3_FRAMES = mapOf(
        "title" to "TIT2", "artist" to "TPE1", "album" to "TALB",
        "albumArtist" to "TPE2", "genre" to "TCON", "year" to "TDRC",
        "composer" to "TCOM", "track" to "TRCK"
    )
    private val VORBIS_KEYS = mapOf(
        "title" to "TITLE", "artist" to "ARTIST", "album" to "ALBUM",
        "albumArtist" to "ALBUMARTIST", "genre" to "GENRE", "year" to "DATE",
        "composer" to "COMPOSER", "track" to "TRACKNUMBER"
    )

    fun write(ctx: Context, uri: Uri, name: String, fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): String? {
        val ext = name.substringAfterLast('.', "").lowercase()
        return try {
            when (ext) {
                "flac" -> writeFlac(ctx, uri, fields, cover, clearCover)
                "mp3" -> writeMp3(ctx, uri, fields, cover, clearCover)
                "aif", "aiff" -> writeContainer(ctx, uri, le = false, fields, cover, clearCover)
                "wav", "wave" -> writeContainer(ctx, uri, le = true, fields, cover, clearCover)
                "m4a" -> writeMp4(ctx, uri, fields, cover, clearCover)
                "ogg", "oga", "opus" -> writeOgg(ctx, uri, fields, cover, clearCover)
                "aac" -> when (sniff(ctx, uri)) {
                    "id3" -> writeMp3(ctx, uri, fields, cover, clearCover)
                    "mp4" -> writeMp4(ctx, uri, fields, cover, clearCover)
                    else -> "unsupported" // a raw ADTS stream without tags has nowhere to keep them
                }
                else -> "unsupported" // wma / weba: proprietary containers, the edit stays on-device
            }
        } catch (e: SecurityException) {
            "noperm"
        } catch (e: Exception) {
            "io"
        }
    }

    /** What an .aac file really is: an ID3-tagged stream, an MP4 container, or raw ADTS. */
    private fun sniff(ctx: Context, uri: Uri): String? {
        ctx.contentResolver.openInputStream(uri)?.use { ins ->
            val h = ByteArray(12)
            if (readUpTo(ins, h) < 12) return null
            if (h[0].toInt() == 73 && h[1].toInt() == 68 && h[2].toInt() == 51) return "id3"
            if (String(h, 4, 4, Charsets.ISO_8859_1) == "ftyp") return "mp4"
            return null
        }
        return null
    }

    // ------------------------------------------------------------ the safe swap

    /**
     * Builds the file's new contents with [build] (reading the original
     * from the given stream), then swaps it in with a backup on standby.
     */
    private fun replaceContents(ctx: Context, uri: Uri, build: (InputStream, OutputStream) -> Unit): String? {
        val tmp = File.createTempFile("tagw_", ".tmp", ctx.cacheDir)
        val bak = File.createTempFile("tagb_", ".tmp", ctx.cacheDir)
        try {
            ctx.contentResolver.openInputStream(uri)?.use { ins ->
                FileOutputStream(tmp).use { out -> build(ins, out) }
            } ?: return "io"
            if (tmp.length() == 0L) return "io"
            ctx.contentResolver.openInputStream(uri)?.use { ins ->
                FileOutputStream(bak).use { out -> ins.copyTo(out) }
            } ?: return "io"
            try {
                ctx.contentResolver.openOutputStream(uri, "wt")?.use { out ->
                    FileInputStream(tmp).use { it.copyTo(out) }
                } ?: return "io"
            } catch (e: Exception) {
                try {
                    ctx.contentResolver.openOutputStream(uri, "wt")?.use { out ->
                        FileInputStream(bak).use { it.copyTo(out) }
                    }
                } catch (_: Exception) {
                }
                return if (e is SecurityException) "noperm" else "io"
            }
            return null
        } finally {
            try { tmp.delete() } catch (_: Exception) { }
            try { bak.delete() } catch (_: Exception) { }
        }
    }

    // ------------------------------------------------------------ FLAC

    private class Block(val type: Int, val data: ByteArray)

    private fun writeFlac(ctx: Context, uri: Uri, fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): String? {
        return replaceContents(ctx, uri) { ins, out ->
            val magic = ByteArray(4)
            readFully(ins, magic)
            if (String(magic, Charsets.ISO_8859_1) != "fLaC") throw IOException("not a FLAC file")
            val blocks = ArrayList<Block>()
            var last = false
            while (!last) {
                val h = ByteArray(4)
                readFully(ins, h)
                last = (h[0].toInt() and 0x80) != 0
                val type = h[0].toInt() and 0x7F
                val len = ((h[1].toInt() and 0xFF) shl 16) or ((h[2].toInt() and 0xFF) shl 8) or (h[3].toInt() and 0xFF)
                if (len > 96_000_000) throw IOException("metadata block too large")
                val data = ByteArray(len)
                readFully(ins, data)
                blocks.add(Block(type, data))
            }
            // The existing Vorbis comment, so untouched fields survive.
            var vendor = "Athana".toByteArray(Charsets.UTF_8)
            val entries = ArrayList<Pair<String, String>>()
            val old = blocks.firstOrNull { it.type == 4 }
            if (old != null) parseVorbisComment(old.data)?.let { (v, e) -> vendor = v; entries.addAll(e) }
            for ((field, value) in fields) {
                val key = VORBIS_KEYS[field] ?: continue
                entries.removeAll { it.first.equals(key, ignoreCase = true) }
                if (value.isNotEmpty()) entries.add(key to value)
            }
            val comment = buildVorbisComment(vendor, entries)
            val pictures: List<ByteArray> = when {
                clearCover -> emptyList()
                cover != null -> listOf(buildFlacPicture(cover))
                else -> blocks.filter { it.type == 6 }.map { it.data }
            }
            val emit = ArrayList<Block>()
            blocks.firstOrNull { it.type == 0 }?.let { emit.add(it) } // STREAMINFO stays first
            for (b in blocks) if (b.type != 0 && b.type != 4 && b.type != 6 && b.type != 7) emit.add(b)
            emit.add(Block(4, comment))
            for (p in pictures) emit.add(Block(6, p))
            emit.add(Block(7, ByteArray(8192))) // fresh padding for future edits
            out.write(magic)
            emit.forEachIndexed { i, b ->
                out.write((if (i == emit.lastIndex) 0x80 else 0) or b.type)
                out.write((b.data.size shr 16) and 0xFF)
                out.write((b.data.size shr 8) and 0xFF)
                out.write(b.data.size and 0xFF)
                out.write(b.data)
            }
            ins.copyTo(out) // the audio frames, untouched
        }
    }

    private fun parseVorbisComment(d: ByteArray): Pair<ByteArray, List<Pair<String, String>>>? {
        var p = 0
        fun u32le(): Int {
            if (p + 4 > d.size) throw IOException("bad comment")
            val v = (d[p].toInt() and 0xFF) or ((d[p + 1].toInt() and 0xFF) shl 8) or
                    ((d[p + 2].toInt() and 0xFF) shl 16) or ((d[p + 3].toInt() and 0xFF) shl 24)
            p += 4
            return v
        }
        try {
            val vlen = u32le()
            if (vlen < 0 || p + vlen > d.size) return null
            val vendor = d.copyOfRange(p, p + vlen)
            p += vlen
            val count = u32le()
            if (count < 0 || count > 10000) return null
            val out = ArrayList<Pair<String, String>>()
            for (i in 0 until count) {
                val len = u32le()
                if (len < 0 || p + len > d.size) return null
                val s = String(d, p, len, Charsets.UTF_8)
                p += len
                val eq = s.indexOf('=')
                if (eq > 0) out.add(s.substring(0, eq) to s.substring(eq + 1))
            }
            return vendor to out
        } catch (_: Exception) {
            return null
        }
    }

    private fun buildVorbisComment(vendor: ByteArray, entries: List<Pair<String, String>>): ByteArray {
        val o = ByteArrayOutputStream()
        fun u32le(v: Int) {
            o.write(v and 0xFF); o.write((v shr 8) and 0xFF); o.write((v shr 16) and 0xFF); o.write((v shr 24) and 0xFF)
        }
        u32le(vendor.size); o.write(vendor)
        u32le(entries.size)
        for ((k, v) in entries) {
            val b = "$k=$v".toByteArray(Charsets.UTF_8)
            u32le(b.size); o.write(b)
        }
        return o.toByteArray()
    }

    private fun buildFlacPicture(cover: ByteArray): ByteArray {
        val mime = mimeOf(cover).toByteArray(Charsets.ISO_8859_1)
        val o = ByteArrayOutputStream()
        fun u32be(v: Int) {
            o.write((v shr 24) and 0xFF); o.write((v shr 16) and 0xFF); o.write((v shr 8) and 0xFF); o.write(v and 0xFF)
        }
        u32be(3) // picture type: front cover
        u32be(mime.size); o.write(mime)
        u32be(0) // no description
        u32be(0); u32be(0); u32be(0); u32be(0) // width, height, depth, colours
        u32be(cover.size); o.write(cover)
        return o.toByteArray()
    }

    // ------------------------------------------------------------ ID3v2.4

    /** The frames of an existing tag we keep verbatim, plus its old APIC body. */
    private class OldTag(val keptFrames: List<Pair<String, ByteArray>>, val apic: ByteArray?)

    private fun parseOldTag(tag: ByteArray, replaced: Set<String>): OldTag {
        val kept = ArrayList<Pair<String, ByteArray>>()
        var apic: ByteArray? = null
        if (tag.size < 10 || tag[0].toInt() != 73 || tag[1].toInt() != 68 || tag[2].toInt() != 51) return OldTag(kept, null)
        val ver = tag[3].toInt()
        if (ver != 3 && ver != 4) return OldTag(kept, null) // v2.2 and older: rebuilt from scratch
        val flags = tag[5].toInt() and 0xFF
        if ((flags and 0x80) != 0) return OldTag(kept, null) // unsynchronised tag: rebuilt from scratch
        val end = minOf(tag.size, 10 + syncsafe(tag, 6))
        var p = 10
        if ((flags and 0x40) != 0 && tag.size >= 14) {
            p = if (ver == 4) 10 + syncsafe(tag, 10) else 10 + 4 + u32be(tag, 10)
        }
        while (p + 10 <= end) {
            val id = String(tag, p, 4, Charsets.ISO_8859_1)
            if (!id.all { it in 'A'..'Z' || it in '0'..'9' }) break
            val sz = if (ver == 4) syncsafe(tag, p + 4) else u32be(tag, p + 4)
            if (sz < 0 || p + 10 + sz > end) break
            val body = tag.copyOfRange(p + 10, p + 10 + sz)
            when {
                id == "APIC" -> if (apic == null) apic = body
                id in replaced || id == "TYER" && "TDRC" in replaced -> Unit // superseded by the new value
                else -> kept.add(id to body)
            }
            p += 10 + sz
        }
        return OldTag(kept, apic)
    }

    private fun buildId3(fields: Map<String, String>, old: OldTag, cover: ByteArray?, clearCover: Boolean): ByteArray {
        val frames = ByteArrayOutputStream()
        fun frame(id: String, body: ByteArray) {
            frames.write(id.toByteArray(Charsets.ISO_8859_1))
            frames.write(syncsafeBytes(body.size))
            frames.write(0); frames.write(0) // no flags
            frames.write(body)
        }
        for ((id, body) in old.keptFrames) frame(id, body)
        for ((field, value) in fields) {
            val id = ID3_FRAMES[field] ?: continue
            if (value.isEmpty()) continue // an empty value deletes the frame (it is not re-added)
            val body = ByteArrayOutputStream()
            body.write(3) // UTF-8
            body.write(value.toByteArray(Charsets.UTF_8))
            frame(id, body.toByteArray())
        }
        val apicBody: ByteArray? = when {
            clearCover -> null
            cover != null -> {
                val o = ByteArrayOutputStream()
                o.write(0) // ISO-8859-1 mime and description
                o.write(mimeOf(cover).toByteArray(Charsets.ISO_8859_1))
                o.write(0)
                o.write(3) // front cover
                o.write(0) // empty description
                o.write(cover)
                o.toByteArray()
            }
            else -> old.apic
        }
        if (apicBody != null) frame("APIC", apicBody)
        val body = frames.toByteArray()
        val o = ByteArrayOutputStream()
        o.write(byteArrayOf(73, 68, 51, 4, 0, 0)) // "ID3", v2.4, no flags
        o.write(syncsafeBytes(body.size))
        o.write(body)
        return o.toByteArray()
    }

    private fun replacedIds(fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): Set<String> {
        val s = HashSet<String>()
        for (f in fields.keys) ID3_FRAMES[f]?.let { s.add(it) }
        if (cover != null || clearCover) s.add("APIC")
        return s
    }

    private fun writeMp3(ctx: Context, uri: Uri, fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): String? {
        return replaceContents(ctx, uri) { ins, out ->
            val head = ByteArray(10)
            val n = readUpTo(ins, head)
            var oldTag: ByteArray? = null
            var audioPrefix: ByteArray? = null
            if (n == 10 && head[0].toInt() == 73 && head[1].toInt() == 68 && head[2].toInt() == 51) {
                val size = syncsafe(head, 6)
                val footer = if ((head[5].toInt() and 0x10) != 0) 10 else 0
                if (size in 0..24_000_000) {
                    val body = ByteArray(size)
                    readFully(ins, body)
                    oldTag = head + body
                    if (footer > 0) skipFully(ins, footer.toLong())
                } else {
                    // An absurd tag size: keep the bytes as audio, lose frame preservation.
                    audioPrefix = head
                    oldTag = null
                    // (the tag body stays in the stream and is copied as-is — the new tag goes in front)
                }
            } else {
                audioPrefix = if (n > 0) head.copyOf(n) else null
            }
            val old = if (oldTag != null) parseOldTag(oldTag, replacedIds(fields, cover, clearCover)) else OldTag(emptyList(), null)
            out.write(buildId3(fields, old, cover, clearCover))
            if (audioPrefix != null) out.write(audioPrefix)
            ins.copyTo(out)
        }
    }

    // ------------------------------------------------------------ AIFF / WAV containers

    private class ChunkInfo(val id: String, val size: Long, val bodyAt: Long)

    private fun writeContainer(ctx: Context, uri: Uri, le: Boolean, fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): String? {
        // Pass 1: walk the chunk directory, keep the old tag in memory.
        var formType = ""
        var oldTag: ByteArray? = null
        var oldTagSize = 0L
        var hasTagChunk = false
        ctx.contentResolver.openInputStream(uri)?.use { ins ->
            val head = ByteArray(12)
            if (readUpTo(ins, head) < 12) return "io"
            val magic = String(head, 0, 4, Charsets.ISO_8859_1)
            if (magic != (if (le) "RIFF" else "FORM")) return "unsupported"
            formType = String(head, 8, 4, Charsets.ISO_8859_1)
            var rest = u32(head, 4, le) - 4 // bytes after the form type
            val buf = ByteArray(8192)
            while (rest >= 8) {
                val h = ByteArray(8)
                if (readUpTo(ins, h) < 8) break
                val id = String(h, 0, 4, Charsets.ISO_8859_1)
                val size = u32(h, 4, le)
                rest -= 8
                if (id.equals("id3 ", ignoreCase = true) || id == "ID32") {
                    hasTagChunk = true
                    oldTagSize = size
                    if (size in 0..24_000_000) {
                        val b = ByteArray(size.toInt())
                        readFully(ins, b)
                        oldTag = b
                    } else {
                        skipFully(ins, size)
                    }
                } else {
                    skipFully(ins, size)
                }
                val pad = size and 1L
                if (pad == 1L) skipFully(ins, 1)
                rest -= size + pad
                if (rest < 0) break
            }
        } ?: return "io"
        val old = if (oldTag != null) parseOldTag(oldTag, replacedIds(fields, cover, clearCover)) else OldTag(emptyList(), null)
        val newTag = buildId3(fields, old, cover, clearCover)
        val tagChunkId = if (le) "id3 " else "ID3 "
        val newChunkTotal = 8L + newTag.size + (newTag.size and 1)
        val oldChunkTotal = if (hasTagChunk) 8L + oldTagSize + (oldTagSize and 1L) else 0L
        val delta = newChunkTotal - oldChunkTotal
        // Pass 2: stream the file again, substituting the tag chunk.
        return replaceContents(ctx, uri) { ins, out ->
            val head = ByteArray(12)
            readFully(ins, head)
            val total = u32(head, 4, le)
            val newTotal = total + delta
            out.write(head, 0, 4)
            writeU32(out, newTotal, le)
            out.write(formType.toByteArray(Charsets.ISO_8859_1))
            var rest = total - 4
            var wroteTag = false
            val buf = ByteArray(8192)
            while (rest >= 8) {
                val h = ByteArray(8)
                if (readUpTo(ins, h) < 8) break
                val id = String(h, 0, 4, Charsets.ISO_8859_1)
                val size = u32(h, 4, le)
                rest -= 8 + size + (size and 1L)
                if (id.equals("id3 ", ignoreCase = true) || id == "ID32") {
                    skipFully(ins, size + (size and 1L))
                    if (!wroteTag) {
                        out.write(tagChunkId.toByteArray(Charsets.ISO_8859_1))
                        writeU32(out, newTag.size.toLong(), le)
                        out.write(newTag)
                        if ((newTag.size and 1) == 1) out.write(0)
                        wroteTag = true
                    }
                } else {
                    out.write(h)
                    copyExactly(ins, out, size, buf)
                    if ((size and 1L) == 1L) {
                        val p = ins.read()
                        out.write(if (p >= 0) p else 0)
                    }
                }
            }
            if (!wroteTag) {
                out.write(tagChunkId.toByteArray(Charsets.ISO_8859_1))
                writeU32(out, newTag.size.toLong(), le)
                out.write(newTag)
                if ((newTag.size and 1) == 1) out.write(0)
            }
            ins.copyTo(out) // any trailing bytes, just in case
        }
    }

    // ------------------------------------------------------------ MP4 / M4A (ilst atoms)

    private class AtomDir(val type: String, val start: Long, val size: Long, val header: Int)

    private fun readAtomDir(ch: FileChannel, from: Long, to: Long): List<AtomDir> {
        val out = ArrayList<AtomDir>()
        var p = from
        while (p + 8 <= to) {
            val h = readAt(ch, p, 16)
            if (h.size < 8) break
            var size = u32(h, 0, false)
            var header = 8
            if (size == 1L) {
                if (h.size < 16) break
                size = u64(h, 8)
                header = 16
            } else if (size == 0L) {
                size = to - p
            }
            if (size < header) break
            out.add(AtomDir(String(h, 4, 4, Charsets.ISO_8859_1), p, size, header))
            p += size
        }
        return out
    }

    private fun readAt(ch: FileChannel, pos: Long, n: Int): ByteArray {
        val bb = ByteBuffer.allocate(n)
        var p = pos
        while (bb.hasRemaining()) {
            val r = ch.read(bb, p)
            if (r <= 0) break
            p += r
        }
        return bb.array().copyOf(bb.position())
    }

    private fun u64(b: ByteArray, o: Int): Long {
        var v = 0L
        for (i in 0 until 8) v = (v shl 8) or (b[o + i].toLong() and 0xFF)
        return v
    }

    /** A byte-range atom inside an in-memory parent atom. */
    private class AtomSpan(val type: String, val start: Int, val size: Int, val header: Int)

    private fun atomSpans(b: ByteArray, from: Int, to: Int): List<AtomSpan> {
        val out = ArrayList<AtomSpan>()
        var p = from
        while (p + 8 <= to) {
            var size = u32(b, p, false)
            var header = 8
            if (size == 1L) {
                if (p + 16 > to) break
                size = u64(b, p + 8)
                header = 16
            } else if (size == 0L) {
                size = (to - p).toLong()
            }
            if (size < header || p + size > to) break
            out.add(AtomSpan(String(b, p + 4, 4, Charsets.ISO_8859_1), p, size.toInt(), header))
            p += size.toInt()
        }
        return out
    }

    private fun atomBytes(type: String, body: ByteArray): ByteArray {
        val o = ByteArrayOutputStream()
        val size = body.size + 8
        o.write((size shr 24) and 0xFF); o.write((size shr 16) and 0xFF); o.write((size shr 8) and 0xFF); o.write(size and 0xFF)
        o.write(type.toByteArray(Charsets.ISO_8859_1))
        o.write(body)
        return o.toByteArray()
    }

    private fun writeMp4(ctx: Context, uri: Uri, fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): String? {
        var moovStart = 0L
        var moovSize = 0L
        var newMoov: ByteArray? = null
        val pfd = ctx.contentResolver.openFileDescriptor(uri, "r") ?: return "io"
        ParcelFileDescriptor.AutoCloseInputStream(pfd).use { fis ->
            val ch = fis.channel
            val top = readAtomDir(ch, 0, ch.size())
            val moov = top.firstOrNull { it.type == "moov" } ?: return "unsupported"
            if (moov.size > 96_000_000) return "io"
            moovStart = moov.start
            moovSize = moov.size
            val moovBytes = readAt(ch, moov.start, moov.size.toInt())
            if (moovBytes.size.toLong() < moov.size) return "io"
            val rebuilt = rebuildMoov(moovBytes, moov.header, fields, cover, clearCover)
            val delta = rebuilt.size.toLong() - moov.size
            val mdat = top.firstOrNull { it.type == "mdat" }
            if (delta != 0L && mdat != null && mdat.start > moov.start) {
                // The movie data sits behind the moov atom: every absolute
                // chunk offset inside moov moves by the same difference.
                // (The rebuilt moov always has an 8-byte header.)
                patchChunkOffsets(rebuilt, 8, rebuilt.size, delta)
            }
            newMoov = rebuilt
        }
        val nm = newMoov ?: return "io"
        return replaceContents(ctx, uri) { ins, out ->
            copyExactly(ins, out, moovStart, ByteArray(8192))
            out.write(nm)
            skipFully(ins, moovSize)
            ins.copyTo(out)
        }
    }

    private fun rebuildMoov(moov: ByteArray, moovHeader: Int, fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): ByteArray {
        val children = atomSpans(moov, moovHeader, moov.size)
        val udta = children.firstOrNull { it.type == "udta" }
        val newUdta = rebuildUdta(if (udta != null) moov.copyOfRange(udta.start, udta.start + udta.size) else null, fields, cover, clearCover)
        val body = ByteArrayOutputStream()
        var placed = false
        for (c in children) {
            if (c.type == "udta") {
                body.write(newUdta)
                placed = true
            } else {
                body.write(moov, c.start, c.size)
            }
        }
        if (!placed) body.write(newUdta)
        return atomBytes("moov", body.toByteArray())
    }

    private fun rebuildUdta(udta: ByteArray?, fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): ByteArray {
        val body = ByteArrayOutputStream()
        var placed = false
        if (udta != null) {
            val spans = atomSpans(udta, 8, udta.size)
            for (c in spans) {
                if (c.type == "meta") {
                    body.write(rebuildMeta(udta.copyOfRange(c.start, c.start + c.size), fields, cover, clearCover))
                    placed = true
                } else {
                    body.write(udta, c.start, c.size)
                }
            }
        }
        if (!placed) body.write(rebuildMeta(null, fields, cover, clearCover))
        return atomBytes("udta", body.toByteArray())
    }

    private fun rebuildMeta(meta: ByteArray?, fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): ByteArray {
        val body = ByteArrayOutputStream()
        body.write(byteArrayOf(0, 0, 0, 0)) // version / flags
        var placed = false
        var hasHdlr = false
        if (meta != null) {
            val spans = atomSpans(meta, 12, meta.size) // children start after header + version/flags
            for (c in spans) {
                when (c.type) {
                    "ilst" -> {
                        body.write(rebuildIlst(meta.copyOfRange(c.start, c.start + c.size), fields, cover, clearCover))
                        placed = true
                    }
                    "hdlr" -> {
                        hasHdlr = true
                        body.write(meta, c.start, c.size)
                    }
                    else -> body.write(meta, c.start, c.size)
                }
            }
        }
        if (!hasHdlr) {
            // A minimal handler atom; several strict parsers expect one in meta.
            val hdlr = ByteArrayOutputStream()
            hdlr.write(byteArrayOf(0, 0, 0, 0, 0, 0, 0, 0))
            hdlr.write("mhlr".toByteArray(Charsets.ISO_8859_1))
            hdlr.write(ByteArray(12))
            hdlr.write(0)
            body.write(atomBytes("hdlr", hdlr.toByteArray()))
        }
        if (!placed) body.write(rebuildIlst(null, fields, cover, clearCover))
        return atomBytes("meta", body.toByteArray())
    }

    private fun ilstDataAtom(payload: ByteArray, dataType: Int): ByteArray {
        val body = ByteArrayOutputStream()
        body.write((dataType shr 24) and 0xFF); body.write((dataType shr 16) and 0xFF); body.write((dataType shr 8) and 0xFF); body.write(dataType and 0xFF)
        body.write(byteArrayOf(0, 0, 0, 0)) // locale
        body.write(payload)
        return atomBytes("data", body.toByteArray())
    }

    private fun rebuildIlst(ilst: ByteArray?, fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): ByteArray {
        val itemTypes = mapOf(
            "title" to "\u00A9nam", "artist" to "\u00A9ART", "album" to "\u00A9alb",
            "albumArtist" to "aART", "genre" to "\u00A9gen", "year" to "\u00A9day",
            "composer" to "\u00A9wrt", "track" to "trkn"
        )
        val replaced = HashSet<String>()
        for (f in fields.keys) itemTypes[f]?.let { replaced.add(it) }
        if ("genre" in fields.keys) replaced.add("gnre") // a numeric genre would shadow the text one
        if (cover != null || clearCover) replaced.add("covr")
        val body = ByteArrayOutputStream()
        if (ilst != null) {
            for (c in atomSpans(ilst, 8, ilst.size)) {
                if (c.type !in replaced) body.write(ilst, c.start, c.size)
            }
        }
        for ((field, value) in fields) {
            val type = itemTypes[field] ?: continue
            if (value.isEmpty()) continue
            if (field == "track") {
                val parts = value.split("/")
                val idx = parts.getOrNull(0)?.trim()?.toIntOrNull() ?: continue
                val tot = parts.getOrNull(1)?.trim()?.toIntOrNull() ?: 0
                val payload = byteArrayOf(0, 0, ((idx shr 8) and 0xFF).toByte(), (idx and 0xFF).toByte(), ((tot shr 8) and 0xFF).toByte(), (tot and 0xFF).toByte(), 0, 0)
                body.write(atomBytes("trkn", ilstDataAtom(payload, 0)))
            } else {
                body.write(atomBytes(type, ilstDataAtom(value.toByteArray(Charsets.UTF_8), 1)))
            }
        }
        if (cover != null) {
            body.write(atomBytes("covr", ilstDataAtom(cover, if (mimeOf(cover) == "image/png") 14 else 13)))
        }
        return atomBytes("ilst", body.toByteArray())
    }

    /** Adds [delta] to every absolute chunk offset (stco / co64) in a rebuilt moov. */
    private fun patchChunkOffsets(b: ByteArray, from: Int, to: Int, delta: Long) {
        var p = from
        while (p + 8 <= to) {
            val size = u32(b, p, false)
            if (size < 8 || p + size > to) break
            when (String(b, p + 4, 4, Charsets.ISO_8859_1)) {
                "trak", "mdia", "minf", "stbl" -> patchChunkOffsets(b, p + 8, p + size.toInt(), delta)
                "stco" -> {
                    val count = u32(b, p + 12, false).toInt()
                    for (i in 0 until count) {
                        val at = p + 16 + i * 4
                        if (at + 4 > to) break
                        writeU32be(b, at, u32(b, at, false) + delta)
                    }
                }
                "co64" -> {
                    val count = u32(b, p + 12, false).toInt()
                    for (i in 0 until count) {
                        val at = p + 16 + i * 8
                        if (at + 8 > to) break
                        writeU64be(b, at, u64(b, at) + delta)
                    }
                }
            }
            p += size.toInt()
        }
    }

    private fun writeU32be(b: ByteArray, o: Int, v: Long) {
        b[o] = ((v shr 24) and 0xFF).toByte(); b[o + 1] = ((v shr 16) and 0xFF).toByte()
        b[o + 2] = ((v shr 8) and 0xFF).toByte(); b[o + 3] = (v and 0xFF).toByte()
    }

    private fun writeU64be(b: ByteArray, o: Int, v: Long) {
        for (i in 0 until 8) b[o + i] = ((v shr (56 - i * 8)) and 0xFF).toByte()
    }

    // ------------------------------------------------------------ OGG (Vorbis / Opus comments)

    private class OggPage(val raw: ByteArray, val seq: Int, val serial: Int, val type: Int, val segLens: List<Int>, val dataAt: Int)

    private fun readOggPage(ins: InputStream): OggPage? {
        val head = ByteArray(27)
        if (readUpTo(ins, head) < 27) return null
        if (head[0].toInt() != 79 || head[1].toInt() != 103 || head[2].toInt() != 103 || head[3].toInt() != 83) return null // "OggS"
        val nseg = head[26].toInt() and 0xFF
        val seg = ByteArray(nseg)
        readFully(ins, seg)
        var dataLen = 0
        val lens = ArrayList<Int>(nseg)
        for (s in seg) {
            val v = s.toInt() and 0xFF
            lens.add(v)
            dataLen += v
        }
        val data = ByteArray(dataLen)
        readFully(ins, data)
        fun le32(o: Int) = (head[o].toInt() and 0xFF) or ((head[o + 1].toInt() and 0xFF) shl 8) or
                ((head[o + 2].toInt() and 0xFF) shl 16) or ((head[o + 3].toInt() and 0xFF) shl 24)
        return OggPage(head + seg + data, le32(18), le32(14), head[5].toInt() and 0xFF, lens, 27 + nseg)
    }

    private fun writeOgg(ctx: Context, uri: Uri, fields: Map<String, String>, cover: ByteArray?, clearCover: Boolean): String? {
        // Pass 1: collect the header packets. They must end exactly on a page
        // boundary with no audio packet sharing their pages (the layout every
        // common encoder produces); anything else keeps the on-device edit.
        var serial = -1
        var codec = 0 // 1 = Vorbis, 2 = Opus
        var headerCount = 0
        var headerBytes = 0L
        var headerPages = 0
        val packets = ArrayList<ByteArray>()
        ctx.contentResolver.openInputStream(uri)?.use { ins ->
            val cur = ByteArrayOutputStream()
            var guard = 0
            var done = false
            while (!done && guard++ < 512) {
                val page = readOggPage(ins) ?: return "unsupported"
                if (serial == -1) serial = page.serial
                if (page.serial != serial) return "unsupported" // a muxed stream: not safe to rewrite here
                headerBytes += page.raw.size
                headerPages++
                var at = page.dataAt
                for (len in page.segLens) {
                    cur.write(page.raw, at, len)
                    at += len
                    if (len < 255) {
                        packets.add(cur.toByteArray())
                        cur.reset()
                    }
                }
                if (packets.isNotEmpty() && codec == 0) {
                    val p0 = packets[0]
                    codec = when {
                        p0.size >= 7 && p0[0].toInt() == 1 && String(p0, 1, 6, Charsets.ISO_8859_1) == "vorbis" -> 1
                        p0.size >= 8 && String(p0, 0, 8, Charsets.ISO_8859_1) == "OpusHead" -> 2
                        else -> return "unsupported"
                    }
                    headerCount = if (codec == 1) 3 else 2
                }
                if (codec != 0) {
                    if (packets.size > headerCount) return "unsupported" // audio already starts inside the header pages
                    if (packets.size == headerCount && cur.size() == 0) done = true
                }
            }
            if (!done) return "unsupported"
        } ?: return "io"
        // Rebuild the comment packet (packet 2 in both codecs).
        val prefix = if (codec == 1) 7 else 8
        val oldComment = packets[1]
        if (oldComment.size < prefix) return "unsupported"
        val parsed = parseVorbisComment(oldComment.copyOfRange(prefix, oldComment.size)) ?: return "unsupported"
        val entries = ArrayList(parsed.second)
        for ((field, value) in fields) {
            val key = VORBIS_KEYS[field] ?: continue
            entries.removeAll { it.first.equals(key, ignoreCase = true) }
            if (value.isNotEmpty()) entries.add(key to value)
        }
        if (cover != null || clearCover) {
            entries.removeAll { it.first.equals("METADATA_BLOCK_PICTURE", ignoreCase = true) }
            if (cover != null) {
                entries.add("METADATA_BLOCK_PICTURE" to Base64.encodeToString(buildFlacPicture(cover), Base64.NO_WRAP))
            }
        }
        val commentBody = buildVorbisComment(parsed.first, entries)
        val newComment = ByteArrayOutputStream()
        newComment.write(oldComment, 0, prefix)
        newComment.write(commentBody)
        if (codec == 1) newComment.write(1) // the Vorbis comment framing bit
        val newPackets = ArrayList<ByteArray>(packets)
        newPackets[1] = newComment.toByteArray()
        val newHeader = paginateOgg(newPackets, serial)
        val shift = newHeader.size - headerPages
        return replaceContents(ctx, uri) { ins, out ->
            skipFully(ins, headerBytes)
            for (p in newHeader) out.write(p)
            while (true) {
                val page = readOggPage(ins) ?: break
                if (shift != 0 && page.serial == serial) {
                    val raw = page.raw.copyOf()
                    writeLe32(raw, 18, page.seq + shift)
                    writeLe32(raw, 22, 0)
                    writeLe32(raw, 22, oggCrc(raw))
                    out.write(raw)
                } else {
                    out.write(page.raw)
                }
            }
        }
    }

    /** Paginates header packets: the first packet alone on a BOS page, the rest on granule-0 pages. */
    private fun paginateOgg(packets: List<ByteArray>, serial: Int): List<ByteArray> {
        val pages = ArrayList<ByteArray>()
        var seq = 0
        fun emit(type: Int, segs: List<Int>, data: ByteArray) {
            pages.add(buildOggPage(serial, seq++, type, segs, data))
        }
        // Packet 1 on its own page.
        run {
            val segs = segmentTable(packets[0].size)
            emit(0x02, segs, packets[0])
        }
        // The remaining packets, packed into pages of at most 255 segments.
        var segs = ArrayList<Int>()
        val data = ByteArrayOutputStream()
        var continued = false
        fun flush() {
            if (segs.isEmpty()) return
            emit(if (continued) 0x01 else 0x00, segs, data.toByteArray())
            segs = ArrayList()
            data.reset()
            continued = false
        }
        for (pi in 1 until packets.size) {
            val pkt = packets[pi]
            var at = 0
            var left = pkt.size
            while (true) {
                val take = minOf(255, left)
                segs.add(take)
                data.write(pkt, at, take)
                at += take
                left -= take
                if (segs.size == 255) {
                    flush()
                    continued = left > 0 || take == 255
                }
                if (left <= 0) {
                    if (take == 255) { // packet ends exactly on a segment edge: a 0 segment closes it
                        segs.add(0)
                        if (segs.size == 255) flush()
                    }
                    break
                }
            }
        }
        flush()
        return pages
    }

    private fun segmentTable(size: Int): List<Int> {
        val out = ArrayList<Int>()
        var left = size
        while (left >= 255) {
            out.add(255)
            left -= 255
        }
        out.add(left)
        return out
    }

    private fun buildOggPage(serial: Int, seq: Int, type: Int, segs: List<Int>, data: ByteArray): ByteArray {
        val o = ByteArrayOutputStream()
        o.write(byteArrayOf(79, 103, 103, 83, 0, type.toByte())) // "OggS", version, type
        o.write(ByteArray(8)) // granule position: 0 for header pages
        writeLe32(o, serial)
        writeLe32(o, seq)
        writeLe32(o, 0) // CRC placeholder
        o.write(segs.size)
        for (s in segs) o.write(s)
        o.write(data)
        val page = o.toByteArray()
        writeLe32(page, 22, oggCrc(page))
        return page
    }

    private fun writeLe32(out: ByteArrayOutputStream, v: Int) {
        out.write(v and 0xFF); out.write((v shr 8) and 0xFF); out.write((v shr 16) and 0xFF); out.write((v shr 24) and 0xFF)
    }

    private fun writeLe32(b: ByteArray, o: Int, v: Int) {
        b[o] = (v and 0xFF).toByte(); b[o + 1] = ((v shr 8) and 0xFF).toByte()
        b[o + 2] = ((v shr 16) and 0xFF).toByte(); b[o + 3] = ((v shr 24) and 0xFF).toByte()
    }

    private val CRC_TABLE = IntArray(256) { i ->
        var r = i shl 24
        repeat(8) { r = if (r and Int.MIN_VALUE != 0) (r shl 1) xor 0x04C11DB7 else r shl 1 }
        r
    }

    private fun oggCrc(b: ByteArray): Int {
        var crc = 0
        for (x in b) crc = (crc shl 8) xor CRC_TABLE[((crc ushr 24) xor (x.toInt() and 0xFF)) and 0xFF]
        return crc
    }

    // ------------------------------------------------------------ small helpers

    private fun mimeOf(bytes: ByteArray): String =
        if (bytes.size >= 4 && bytes[0] == 0x89.toByte() && bytes[1] == 0x50.toByte()) "image/png" else "image/jpeg"

    private fun syncsafe(b: ByteArray, o: Int): Int =
        ((b[o].toInt() and 0x7F) shl 21) or ((b[o + 1].toInt() and 0x7F) shl 14) or
                ((b[o + 2].toInt() and 0x7F) shl 7) or (b[o + 3].toInt() and 0x7F)

    private fun syncsafeBytes(v: Int): ByteArray = byteArrayOf(
        ((v shr 21) and 0x7F).toByte(), ((v shr 14) and 0x7F).toByte(),
        ((v shr 7) and 0x7F).toByte(), (v and 0x7F).toByte()
    )

    private fun u32be(b: ByteArray, o: Int): Int =
        ((b[o].toInt() and 0xFF) shl 24) or ((b[o + 1].toInt() and 0xFF) shl 16) or
                ((b[o + 2].toInt() and 0xFF) shl 8) or (b[o + 3].toInt() and 0xFF)

    private fun u32(b: ByteArray, o: Int, le: Boolean): Long {
        var v = 0L
        for (i in 0 until 4) v = (v shl 8) or (b[o + (if (le) 3 - i else i)].toLong() and 0xFF)
        return v
    }

    private fun writeU32(out: OutputStream, v: Long, le: Boolean) {
        if (le) {
            out.write((v and 0xFF).toInt()); out.write(((v shr 8) and 0xFF).toInt())
            out.write(((v shr 16) and 0xFF).toInt()); out.write(((v shr 24) and 0xFF).toInt())
        } else {
            out.write(((v shr 24) and 0xFF).toInt()); out.write(((v shr 16) and 0xFF).toInt())
            out.write(((v shr 8) and 0xFF).toInt()); out.write((v and 0xFF).toInt())
        }
    }

    private fun readUpTo(ins: InputStream, b: ByteArray): Int {
        var n = 0
        while (n < b.size) {
            val r = ins.read(b, n, b.size - n)
            if (r < 0) break
            n += r
        }
        return n
    }

    private fun readFully(ins: InputStream, b: ByteArray) {
        if (readUpTo(ins, b) < b.size) throw IOException("unexpected end of file")
    }

    private fun skipFully(ins: InputStream, n: Long) {
        var left = n
        while (left > 0) {
            val s = ins.skip(left)
            if (s <= 0) {
                if (ins.read() < 0) throw IOException("unexpected end of file")
                left--
            } else left -= s
        }
    }

    private fun copyExactly(ins: InputStream, out: OutputStream, n: Long, buf: ByteArray) {
        var left = n
        while (left > 0) {
            val r = ins.read(buf, 0, minOf(left, buf.size.toLong()).toInt())
            if (r < 0) throw IOException("unexpected end of file")
            out.write(buf, 0, r)
            left -= r
        }
    }
}
