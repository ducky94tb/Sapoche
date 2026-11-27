package app.sapoche.core.tv

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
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

    @Test
    fun `signed-in fixtures hold only fake ids, when there are any`() {
        val url = javaClass.getResource("/tv/signed_in") ?: return
        val shaped = Regex("^[A-Za-z0-9_-]{11}$")
        val fake = Regex("^v\\d{10}$")
        fun idShaped(s: String) = shaped.matches(s) && !fake.matches(s) &&
            (s.any { it.isDigit() } || '-' in s || (s.any { it.isLowerCase() } && s.any { it.isUpperCase() }))
        val files = File(url.toURI()).listFiles { f -> f.extension == "json" }.orEmpty()
        for (file in files) {
            fun walk(e: JsonElement) {
                when (e) {
                    is JsonObject -> e.values.forEach(::walk)
                    is JsonArray -> e.forEach(::walk)
                    is JsonPrimitive -> if (e.isString && idShaped(e.content)) {
                        fail("${file.name} holds a real-looking video id: ${e.content}")
                    }
                }
            }
            walk(Json.parseToJsonElement(file.readText()))
            val text = file.readText()
            for ((what, re) in forbidden) {
                val hit = re.find(text) ?: continue
                fail("${file.name} holds $what: ${text.substring(hit.range.first, minOf(text.length, hit.range.last + 20))}")
            }
        }
    }

    @Test
    fun `every search card keeps its channel link`() {
        val root = Json.parseToJsonElement(
            checkNotNull(javaClass.getResource("/tv/search.json")).readText(),
        )
        val cards = mutableListOf<JsonObject>()
        fun walk(e: JsonElement) {
            when (e) {
                is JsonObject -> {
                    (e["lockupViewModel"] as? JsonObject)?.let { cards += it }
                    e.values.forEach(::walk)
                }
                is JsonArray -> e.forEach(::walk)
                else -> {}
            }
        }
        walk(root)
        val kinds = setOf("VIDEO", "SHORT", "MUSIC").map { "LOCKUP_CONTENT_TYPE_$it" }
        val checked = cards.filter { (it["contentType"] as? JsonPrimitive)?.content in kinds }
        assertTrue(checked.isNotEmpty(), "no video, short or music cards in search.json")
        for (card in checked) {
            val ids = mutableListOf<String>()
            fun find(e: JsonElement) {
                when (e) {
                    is JsonObject -> {
                        val item = e["menuNavigationItemRenderer"] as? JsonObject
                        val text = item?.toString().orEmpty()
                        if (item != null && "Go to channel" in text) {
                            Regex(""""browseId":"(UC[\w-]+)"""").find(text)?.let { ids += it.groupValues[1] }
                        }
                        e.values.forEach(::find)
                    }
                    is JsonArray -> e.forEach(::find)
                    else -> {}
                }
            }
            find(card)
            assertTrue(ids.isNotEmpty(), "${card["contentType"]} card has no 'Go to channel' item with a UC browseId")
        }
    }
}
