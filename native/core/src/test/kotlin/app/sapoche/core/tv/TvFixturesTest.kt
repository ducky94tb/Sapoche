package app.sapoche.core.tv

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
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
    fun `signed-in fixtures hold only placeholders, when there are any`() {
        val url = javaClass.getResource("/tv/signed_in") ?: return
        val files = File(url.toURI()).listFiles { f -> f.extension == "json" }.orEmpty()
        for (file in files) {
            val leaks = signedInLeaks(file.readText())
            if (leaks.isNotEmpty()) fail("${file.name} holds ${leaks.first()}")
        }
    }

    @Test
    fun `the signed-in check flags every kind of leak and passes a clean fixture`() {
        val leaks = mapOf(
            "channel id" to "UCabcdefghijklmnopqrstuv",
            "playlist id" to "PLabcdefghijklmnopqrstuvwxyz012345",
            "album id" to "OLAK5uy_secretalbumlist",
            "mix id" to "RDdQw4w9WgXcQ",
            "video id" to "dQw4w9WgXcQ",
            "id with underscore" to "abc_def_ghi",
            "id after v=" to "/watch?v=dQw4w9WgXcQ&x=1",
            "id after /vi/" to "x/vi/dQw4w9WgXcQ/hq.jpg",
            "id after a dash" to "watch-later-dQw4w9WgXcQ",
            "image host" to "yt3.ggpht.com/ytc/abc",
            "other image host" to "i.ytimg.com/vi/x",
            "user content host" to "lh3.googleusercontent.com/a",
            "foreign address" to "https://www.youtube.com/watch",
            "handle" to "@ownerhandle",
            "email" to "a.b@example.com",
            "access token" to "ya29.secret",
            "21-digit account id" to "104857392015648392015",
            "16-digit timestamp" to "1764412345678901",
        )
        for ((what, value) in leaks) {
            val file = File.createTempFile("leak", ".json")
            try {
                file.writeText("""{"x": ["$value"]}""")
                assertTrue(signedInLeaks(file.readText()).isNotEmpty(), "$what was not flagged")
            } finally {
                file.delete()
            }
        }
        val clean = File.createTempFile("clean", ".json")
        try {
            clean.writeText(
                """{"contentType":"LOCKUP_CONTENT_TYPE_VIDEO","style":"DEFAULT","a":"Text 12","b":"v0000000001",""" +
                    """"c":"PL0000000001","d":"VLPL0000000002","e":"UC0000000000000000000001",""" +
                    """"f":"https://example.invalid/3","g":"12:34","h":"opaque-4","i":"FEsubscriptions","j":"ALIGN_START",""" +
                    """"k":"PLAYLIST_ADD","l":"PLAYLIST_LOOP_STATE_NONE","m":"PLAYER_PLAY_NEXT","n":"PLAYER_STYLE",""" +
                    """"o":"WL","p":"LL","q":"VLWL","r":"VLLL","s":"Go to channel","t":"1,234,567"}""",
            )
            assertEquals(emptyList(), signedInLeaks(clean.readText()))
        } finally {
            clean.delete()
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

/** What in a signed-in fixture could still belong to the owner: [] when it is all placeholders. */
internal fun signedInLeaks(text: String): List<String> {
    val found = mutableListOf<String>()
    val enumName = Regex("^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+$")  // PLAYLIST_ADD is an enum, not an id
    val boundary = """(?<![\w-])"""
    val rules = mapOf(
        "a channel id" to (Regex("""${boundary}UC[\w-]{22}(?![\w-])""") to Regex("""UC\d{22}""")),
        "a playlist id" to (Regex("""$boundary(?:VL)?((?:PL|OLAK5uy_|RD)[\w-]{10,})""") to Regex("""PL\d{10}""")),
        "a video id in an address" to (Regex("""(?:v=|/vi/|-)([\w-]{11})(?![\w-])""") to Regex("""v\d{10}""")),
    )
    for ((what, pair) in rules) {
        val (find, ok) = pair
        for (m in find.findAll(text)) {
            val value = if (m.groupValues.size > 1 && m.groupValues[1].isNotEmpty()) m.groupValues[1] else m.value
            if (!ok.matches(value) && !enumName.matches(value)) found += "$what: $value"
        }
    }
    val simple = mapOf(
        "an image host" to Regex("""ggpht|ytimg|googleusercontent"""),
        "a foreign address" to Regex("""https?://(?!example\.invalid/)"""),
        "a handle or email" to Regex("""@\w"""),
        "an access token" to Regex("""ya29\."""),
        "a refresh token" to Regex(""""1//"""),
        "a stream address" to Regex("""googlevideo"""),
        "an ip address" to Regex("""ip=(?!0\.0\.0\.0)"""),
    )
    for ((what, re) in simple) re.find(text)?.let { found += "$what: ${it.value}" }
    val shaped = Regex("^[A-Za-z0-9_-]{11}$")
    val enum = Regex("^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+$")
    val fake = Regex("^v\\d{10}$")
    val longDigits = Regex("""\d{13,}""")  // account ids, microsecond stamps (strings only; JSON numbers are counts)
    val placeholder = Regex("""^(UC\d{22}|(VL)?PL\d{10}|v\d{10})$""")
    Regex(""""((?:[^"\\]|\\.)*)"(\s*:)?""").findAll(text).forEach { m ->
        if (m.groupValues[2].isNotEmpty()) return@forEach  // a key, not a value
        val s = m.groupValues[1]
        val idLike = shaped.matches(s) && !fake.matches(s) && !enum.matches(s) &&
            (s.any { it.isDigit() } || '-' in s || '_' in s || (s.any { it.isLowerCase() } && s.any { it.isUpperCase() }))
        if (idLike) found += "an id-shaped value: $s"
        if (longDigits.containsMatchIn(s) && !placeholder.matches(s)) found += "a long number: $s"
    }
    return found
}
