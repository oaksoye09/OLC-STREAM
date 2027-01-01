package com.olcayaksoy01.olcstream.core

import org.junit.Assert.assertEquals
import org.junit.Test

class HomeDesignTest {
    @Test fun everyShelfGetsABoxAndRowsAreFull() {
        for (count in 0..16) {
            val lines = BoardLayout.lines(count)
            assertEquals(count, lines.sumOf { it.styles.size })
            for (line in lines) { assertEquals(3, line.spans.sum()); assertEquals(line.styles.size, line.spans.size) }
        }
    }
}
