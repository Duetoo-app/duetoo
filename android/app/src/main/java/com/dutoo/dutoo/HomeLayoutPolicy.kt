package com.dutoo.dutoo

/**
 * Resource qualifiers choose the XML layout; this pure helper documents which
 * form factors need the scrollable phone home (sw &lt; 600dp).
 */
object HomeLayoutPolicy {
    const val TABLET_SMALLEST_WIDTH_DP = 600

    fun needsScrollableHome(smallestWidthDp: Int, heightDp: Int): Boolean {
        if (smallestWidthDp >= TABLET_SMALLEST_WIDTH_DP) {
            return false
        }
        // Phones in portrait or compact landscape always use the scrollable home.
        return heightDp > 0
    }
}
