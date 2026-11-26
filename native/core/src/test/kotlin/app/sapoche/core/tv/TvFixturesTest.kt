package app.sapoche.core.tv

import java.io.File
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlin.test.fail

class TvFixturesTest {
    private val forbidden = mapOf(
        "an ip address" to Regex("""ip=(?!0\.0\.0\.0)"""),
        "a stream address" to Regex("""googlevideo\.com"""),
        "an email address" to Regex("""[\w.+-]+@[\w-]+\.[\w.]+"""),
        "an access token" to Regex("""ya29\."""),
        "a refresh token" to Regex(""""1//"""),
    )

    @Test
    fun `no fixture holds an ip address, a stream address, an email or a token`() {
        val dir = File(checkNotNull(javaClass.getResource("/tv")).toURI())
        val files = dir.listFiles { f -> f.extension == "json" }.orEmpty()
        assertTrue(files.isNotEmpty(), "no fixtures found in $dir")
        for (file in files) {
            val text = file.readText()
            for ((what, re) in forbidden) {
                val hit = re.find(text) ?: continue
                fail("${file.name} holds $what: ${text.substring(hit.range.first, minOf(text.length, hit.range.last + 20))}")
            }
        }
    }
}
