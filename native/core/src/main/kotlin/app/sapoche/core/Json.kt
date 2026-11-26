package app.sapoche.core

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** The element under [path], where each step is a key of an object or a position in an array. */
internal fun JsonElement?.at(vararg path: String): JsonElement? {
    var node = this
    for (step in path) {
        node = when (node) {
            is JsonObject -> node[step]
            is JsonArray -> step.toIntOrNull()?.let { node.getOrNull(it) }
            else -> null
        } ?: return null
    }
    return node
}

internal fun JsonElement?.string(): String? = (this as? JsonPrimitive)?.contentOrNull

internal fun JsonElement?.elements(): List<JsonElement> = (this as? JsonArray)?.toList() ?: emptyList()
