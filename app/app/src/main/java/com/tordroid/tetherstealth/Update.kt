package com.tordroid.tetherstealth

import android.content.Context
import android.content.pm.PackageManager
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.net.URL
import java.security.MessageDigest
import java.security.PublicKey
import java.security.Signature
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.util.Base64
import javax.net.ssl.HttpsURLConnection

/** The newest public release, from the same file the root manager reads. */
class Release(val version: String, val code: Int, val url: String, val signature: String)

object Update {
    const val PAGE = "https://github.com/1tordroid/tether-stealth/releases/latest"
    private const val FILES = "https://github.com/1tordroid/tether-stealth/releases/download/"
    private const val MAX_BYTES = 100_000_000L
    fun file(c: Context) = File(c.cacheDir, "update.zip")

    private fun open(url: String) = (URL(url).openConnection() as HttpsURLConnection).apply { connectTimeout = 10_000; readTimeout = 20_000 }

    /** The answers are well under a kilobyte or two; anything huge is not read into memory. */
    fun small(h: HttpsURLConnection): String = h.inputStream.use { from ->
        val b = java.io.ByteArrayOutputStream()
        val part = ByteArray(8192)
        while (true) {
            val n = from.read(part)
            if (n < 0) break
            b.write(part, 0, n)
            if (b.size() > 300_000) throw IOException("too large")
        }
        b.toString("UTF-8")
    }

    /** Null when GitHub gives no usable answer. */
    fun newest(): Release? = try {
        val j = org.json.JSONObject(small(open(BuildConfig.UPDATE_URL)))
        Release(j.getString("version"), j.getInt("versionCode"), j.getString("zipUrl"), j.getString("signature")).takeIf { it.url.startsWith(FILES) }
    } catch (_: Exception) { null }

    /** Version and file are signed together, so an old release cannot be passed off as a new one. */
    fun genuine(key: PublicKey, code: Int, sha256: String, signature: String) = try {
        Signature.getInstance("SHA256withRSA").run { initVerify(key); update("tether-stealth $code $sha256".toByteArray()); verify(Base64.getDecoder().decode(signature)) }
    } catch (_: Exception) { false }

    /** Downloads the module. Returns its SHA-256 only when it was signed with the key this app is signed with. */
    fun download(c: Context, r: Release, progress: (Int) -> Unit): String? {
        val hash = MessageDigest.getInstance("SHA-256")
        try {
            val h = open(r.url)
            val size = h.contentLengthLong
            var done = 0L
            var shown = -1
            h.inputStream.use { from -> file(c).outputStream().use { to ->
                val b = ByteArray(65_536)
                while (true) {
                    val n = from.read(b)
                    if (n < 0) break
                    done += n
                    if (done > MAX_BYTES) throw IOException("too large")
                    hash.update(b, 0, n)
                    to.write(b, 0, n)
                    val percent = if (size > 0) (done * 100 / size).toInt() else 0
                    if (percent != shown) { shown = percent; progress(percent) }
                }
            } }
        } catch (_: IOException) { file(c).delete(); return null }
        val sha = hash.digest().joinToString("") { "%02x".format(it) }
        val own = c.packageManager.getPackageInfo(c.packageName, PackageManager.GET_SIGNING_CERTIFICATES).signingInfo?.apkContentsSigners.orEmpty()
        val ok = own.any { s ->
            val cert = CertificateFactory.getInstance("X.509").generateCertificate(ByteArrayInputStream(s.toByteArray())) as X509Certificate
            genuine(cert.publicKey, r.code, sha, r.signature)
        }
        if (!ok) file(c).delete()
        return sha.takeIf { ok }
    }
}
