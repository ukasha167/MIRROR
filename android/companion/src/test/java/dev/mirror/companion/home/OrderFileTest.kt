package dev.mirror.companion.home

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import kotlin.random.Random

class OrderFileTest {
    @get:Rule val temp = TemporaryFolder()

    private val order = HomeOrder(
        dock = listOf(app("a"), app("w", 10)),
        grid = apps("bc") + folder(3, "def", "Kaam & khel + 50%") + folder(4, "gh", "کھیل") + folder(5, "ij", ""),
    )

    @Test fun readsWhatItWrote() = assertEquals(order, OrderFormat.read(OrderFormat.write(order)))

    @Test fun readsWindowsLineEnds() =
        assertEquals(order, OrderFormat.read(OrderFormat.write(order).replace("\n", "\r\n")))

    @Test fun otherVersionsAreNotRead() {
        assertNull(OrderFormat.read(OrderFormat.write(order).replace("home 2", "home 3")))
        assertNull(OrderFormat.read(""))
        assertNull(OrderFormat.read("\u0000\u0000"))
    }

    @Test fun aHomeWithEveryAppKeepsItsDockAndItsFolders() {
        val old = requireNotNull(OrderFormat.read(OrderFormat.write(order).replace("home 2", "home 1")))
        assertEquals(order.dock, old.dock)
        assertEquals("[def][gh][ij]", old.grid.text())
    }

    @Test fun badLinesAreSkipped() {
        val text = """
            mirror-home 2
            dock
            app 0 com.a/.Main
            app x com.b/.Main
            grid
            app 0 no-slash
            app 0 com.c/.Main extra
            app -1 com.c/.Main
            in 0 com.d/.Main
            folder 1 %zz
            in 0 com.e/.Main
            in 0 ???
            in 0 com.f/.Main
            folder x name
            in 0 com.g/.Main
            something else
            app 0 com.a/.Main
        """.trimIndent()
        val read = requireNotNull(OrderFormat.read(text))
        assertEquals("a", read.dock.text())
        assertEquals("d[ef]g", read.grid.text())
    }

    @Test fun damageNeverThrows() {
        val good = OrderFormat.write(order)
        val random = Random(4)
        repeat(3000) {
            val bytes = good.toByteArray()
            repeat(random.nextInt(1, 12)) { bytes[random.nextInt(bytes.size)] = random.nextInt().toByte() }
            val read = OrderFormat.read(String(bytes, 0, random.nextInt(bytes.size)))
            if (read != null) assertEquals(read, read.normalized())
        }
    }

    @Test fun savesAndLoads() {
        val file = File(temp.root, "home")
        val store = OrderStore(file)
        assertNull(store.load())
        store.save(HomeOrder(grid = apps("z")))
        store.save(order)
        assertEquals(order, store.load())
        assertFalse(File(temp.root, "home.new").exists())
    }

    @Test fun aHalfWrittenFileIsNotUsed() {
        val file = File(temp.root, "home")
        OrderStore(file).save(order)
        File(temp.root, "home.new").writeText("mirror-home 1\ngr")
        assertEquals(order, OrderStore(file).load())
    }
}
