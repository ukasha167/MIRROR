package dev.mirror.companion

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Both languages have every text, with the same places for values. */
class TextsTest {
    private fun texts(folder: String): Map<String, String> = File("src/main/res/$folder").listFiles().orEmpty()
        .filter { it.name.endsWith("strings.xml") }.flatMap { file ->
            Regex("<string name=\"(\\w+)\">(.*?)</string>", RegexOption.DOT_MATCHES_ALL).findAll(file.readText()).map { it.groupValues[1] to it.groupValues[2] }
        }.toMap()

    private fun places(text: String) = Regex("%\\d\\$[sd]").findAll(text).map { it.value }.sorted().toList()

    @Test fun urduIsWhole() {
        val (english, urdu) = texts("values") to texts("values-ur")
        assertTrue(english.size > 60)
        assertEquals(english.keys, urdu.keys)
        for ((key, text) in english) assertEquals(key, places(text), places(urdu.getValue(key)))
    }

    @Test fun noWordsForTechniciansOnTheScreens() {
        for ((key, text) in texts("values")) {
            assertTrue("$key: $text", listOf("adb", "wireless debugging", "shell").none { it in text.lowercase() })
        }
    }
}
