package app.sapoche.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit

/** Where the app learns of a newer version and fetches it. */
interface UpdateSource {
    /** The newest release for this phone, or null when there is none to offer. */
    suspend fun latest(): Release?

    /** Fetches [release] into [file]; a file that does not match the release is deleted and an [IOException] thrown. */
    suspend fun download(release: Release, file: File, onProgress: (Long) -> Unit = {})
}

/**
 * Updates from the GitHub Releases of [repo] (`owner/name`). A release is offered when its tag is `vX.Y.Z` and it carries
 * the apk for this kind of phone: `…-arm64.apk`, or `…-arm32.apk` on a phone with no 64-bit support ([arm32]). The checksum
 * is the one GitHub computed for the asset; a release whose apk has none is refused rather than installed unchecked.
 * GitHub allows 60 unauthenticated requests an hour per address, so this is asked at start and on demand only.
 */
class GithubUpdateClient(
    private val repo: String,
    private val arm32: Boolean,
    private val userAgent: String,
    private val apiBase: String = "https://api.github.com/",
    private val client: OkHttpClient = OkHttpClient.Builder().callTimeout(0, TimeUnit.SECONDS).readTimeout(30, TimeUnit.SECONDS).build(),
) : UpdateSource {

    private val files = UpdateClient(apiBase, headers = { mapOf("User-Agent" to userAgent) }, arm32 = arm32, client = client)

    override suspend fun latest(): Release? = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url("${apiBase.trimEnd('/')}/repos/$repo/releases/latest")
            .header("User-Agent", userAgent)
            .header("Accept", "application/vnd.github+json")
            .header("X-GitHub-Api-Version", "2022-11-28")
            .build()
        client.newCall(request).execute().use { response ->
            if (response.code == 404) return@use null
            if (!response.isSuccessful) throw IOException("releases: HTTP ${response.code}")
            parse(response.body.string(), arm32)
        }
    }

    override suspend fun download(release: Release, file: File, onProgress: (Long) -> Unit) =
        files.download(release, file, onProgress)

    companion object {
        private val TAG = Regex("""^v?(\d{1,4})\.(\d{1,2})\.(\d{1,2})$""")
        private const val VI_MARKER = "<!-- vi -->"

        /** `v1.59.0` → 15900: MAJOR·10000 + MINOR·100 + PATCH, the same formula the build uses; null for any other tag. */
        fun versionCode(tag: String): Long? {
            val (major, minor, patch) = TAG.matchEntire(tag.trim())?.destructured ?: return null
            return major.toLong() * 10_000 + minor.toLong() * 100 + patch.toLong()
        }

        /** The release for this kind of phone, or null when it is a draft, a prerelease, not a version, or has no apk for it. */
        fun parse(text: String, arm32: Boolean): Release? {
            val json = Json.parseToJsonElement(text).jsonObject
            fun flag(key: String) = json[key]?.jsonPrimitive?.booleanOrNull == true
            if (flag("draft") || flag("prerelease")) return null
            val tag = json["tag_name"]?.jsonPrimitive?.contentOrNull ?: return null
            val code = versionCode(tag) ?: return null
            val suffix = if (arm32) "-arm32.apk" else "-arm64.apk"
            val asset = (json["assets"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
                .firstOrNull { it["name"]?.jsonPrimitive?.contentOrNull?.endsWith(suffix) == true } ?: return null
            val url = asset["browser_download_url"]?.jsonPrimitive?.contentOrNull ?: throw IOException("the apk has no address")
            val size = asset["size"]?.jsonPrimitive?.longOrNull ?: throw IOException("the apk has no size")
            val digest = asset["digest"]?.jsonPrimitive?.contentOrNull
            if (digest == null || !digest.startsWith("sha256:")) throw IOException("the apk has no checksum")
            val body = json["body"]?.jsonPrimitive?.contentOrNull.orEmpty().replace("\r\n", "\n")
            val english = body.substringBefore(VI_MARKER).trim()
            val vietnamese = if (VI_MARKER in body) body.substringAfter(VI_MARKER).trim() else ""
            return Release(
                versionCode = code,
                versionName = tag.trim().removePrefix("v"),
                sha256 = digest.removePrefix("sha256:").lowercase(),
                size = size,
                notes = english,
                notesVi = vietnamese,
                file = url,
            )
        }
    }
}
