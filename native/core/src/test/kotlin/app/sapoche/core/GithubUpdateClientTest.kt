package app.sapoche.core

import kotlinx.coroutines.test.runTest
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import okio.Buffer
import java.io.File
import java.io.IOException
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

class GithubUpdateClientTest {

    private fun fixture() = checkNotNull(javaClass.getResource("/github/latest_release.json")) { "missing fixture" }.readText()

    @Test
    fun theVersionCodeOfATagIsMajorTimesTenThousandPlusMinorTimesHundredPlusPatch() {
        assertEquals(15900L, GithubUpdateClient.versionCode("v1.59.0"))
        assertEquals(20103L, GithubUpdateClient.versionCode("2.1.3"))
        assertNull(GithubUpdateClient.versionCode("v1.59"))
        assertNull(GithubUpdateClient.versionCode("nightly"))
        assertNull(GithubUpdateClient.versionCode("v1.100.0"))
    }

    @Test
    fun a64BitPhoneIsOfferedThe64BitApkWithGithubsChecksum() {
        val release = GithubUpdateClient.parse(fixture(), arm32 = false)!!
        assertEquals(15900L, release.versionCode)
        assertEquals("1.59.0", release.versionName)
        assertEquals("https://github.com/OWNER/REPO/releases/download/v1.59.0/Sapoche-v1.59.0-arm64.apk", release.file)
        assertEquals(31_000_000L, release.size)
        assertEquals("aaaa000000000000000000000000000000000000000000000000000000000064", release.sha256)
    }

    @Test
    fun a32BitPhoneIsOfferedThe32BitApk() {
        val release = GithubUpdateClient.parse(fixture(), arm32 = true)!!
        assertTrue(release.file.endsWith("Sapoche-v1.59.0-arm32.apk"))
        assertEquals(29_000_000L, release.size)
        assertEquals("bbbb000000000000000000000000000000000000000000000000000000000032", release.sha256)
    }

    @Test
    fun theNotesAreSplitIntoEnglishAndVietnameseAtTheMarker() {
        val release = GithubUpdateClient.parse(fixture(), arm32 = false)!!
        assertEquals("- The TV interface\n- Sign in with a code", release.notes)
        assertEquals("- Giao diện TV\n- Đăng nhập bằng mã", release.notesVi)
    }

    @Test
    fun notesWithoutTheMarkerAreAllEnglish() {
        val body = fixture().replace("\\n\\n<!-- vi -->\\n- Giao diện TV\\n- Đăng nhập bằng mã", "")
        val release = GithubUpdateClient.parse(body, arm32 = false)!!
        assertEquals("- The TV interface\n- Sign in with a code", release.notes)
        assertEquals("", release.notesVi)
    }

    @Test
    fun aDraftOrAPrereleaseIsNotOffered() {
        assertNull(GithubUpdateClient.parse(fixture().replace("\"draft\": false", "\"draft\": true"), arm32 = false))
        assertNull(GithubUpdateClient.parse(fixture().replace("\"prerelease\": false", "\"prerelease\": true"), arm32 = false))
    }

    @Test
    fun aTagThatIsNotAVersionIsNotOffered() {
        assertNull(GithubUpdateClient.parse(fixture().replace("\"tag_name\": \"v1.59.0\"", "\"tag_name\": \"nightly\""), arm32 = false))
    }

    @Test
    fun aReleaseWithoutAnApkForThisKindOfPhoneIsNotOffered() {
        val no32 = fixture().replace("Sapoche-v1.59.0-arm32.apk", "Sapoche-v1.59.0-other.apk")
        assertNull(GithubUpdateClient.parse(no32, arm32 = true))
    }

    @Test
    fun anApkWithoutAChecksumIsRefusedRatherThanOfferedUnchecked() {
        val noDigest = fixture().replace("\"digest\": \"sha256:AAAA000000000000000000000000000000000000000000000000000000000064\",", "")
        assertFailsWith<IOException> { GithubUpdateClient.parse(noDigest, arm32 = false) }
    }

    private lateinit var server: MockWebServer
    private lateinit var dir: File

    @BeforeTest
    fun start() {
        server = MockWebServer().also { it.start() }
        dir = Files.createTempDirectory("github-update").toFile()
    }

    @AfterTest
    fun stop() {
        server.close()
        dir.deleteRecursively()
    }

    @Test
    fun latestAsksTheRepositorysLatestReleaseWithAnHonestUserAgent() = runTest {
        server.enqueue(MockResponse.Builder().body(fixture()).build())
        val client = GithubUpdateClient("OWNER/REPO", arm32 = false, userAgent = "Sapoche/1.58.1", apiBase = server.url("/").toString())
        val release = client.latest()!!
        val request = server.takeRequest()
        assertEquals("/repos/OWNER/REPO/releases/latest", request.url.encodedPath)
        assertEquals("Sapoche/1.58.1", request.headers["User-Agent"])
        assertEquals("application/vnd.github+json", request.headers["Accept"])
        assertEquals(15900L, release.versionCode)
    }

    @Test
    fun aRepositoryWithNoReleaseYetHasNothingToOffer() = runTest {
        server.enqueue(MockResponse.Builder().code(404).build())
        val client = GithubUpdateClient("OWNER/REPO", arm32 = false, userAgent = "Sapoche/1.58.1", apiBase = server.url("/").toString())
        assertNull(client.latest())
    }

    @Test
    fun aRateLimitIsAFailureNotAnUpToDateAnswer() = runTest {
        server.enqueue(MockResponse.Builder().code(403).build())
        val client = GithubUpdateClient("OWNER/REPO", arm32 = false, userAgent = "Sapoche/1.58.1", apiBase = server.url("/").toString())
        assertFailsWith<IOException> { client.latest() }
    }

    @Test
    fun theApkIsFetchedFromItsAddressAndCheckedAgainstGithubsChecksum() = runTest {
        val apk = ByteArray(50_000) { (it * 7 % 251).toByte() }
        val sha = UpdateClient.sha256(File(dir, "src").also { it.writeBytes(apk) })
        server.enqueue(MockResponse.Builder().body(Buffer().write(apk)).build())
        val client = GithubUpdateClient("OWNER/REPO", arm32 = false, userAgent = "Sapoche/1.58.1", apiBase = server.url("/").toString())
        val release = Release(versionCode = 15900, versionName = "1.59.0", sha256 = sha, size = apk.size.toLong(), notes = "",
            file = server.url("/download/Sapoche-v1.59.0-arm64.apk").toString())
        val target = File(dir, "app-15900.apk.part")
        client.download(release, target)
        assertEquals("/download/Sapoche-v1.59.0-arm64.apk", server.takeRequest().url.encodedPath)
        assertTrue(target.readBytes().contentEquals(apk))
    }
}
