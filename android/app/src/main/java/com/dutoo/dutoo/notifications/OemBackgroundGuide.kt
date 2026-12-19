@file:Suppress("ReturnCount")

package com.dutoo.dutoo.notifications

/**
 * Maps manufacturer/brand strings to in-app guide card keys (Spec 023 §3.2).
 * Unknown OEMs get [GENERIC]. No hard-coded Settings paths.
 */
object OemBackgroundGuide {
    const val GENERIC = "generic"
    const val HUAWEI = "huawei"
    const val COLOR_OS = "coloros"
    const val MIUI = "miui"
    const val SAMSUNG = "samsung"
    const val VIVO = "vivo"

    fun guideKey(manufacturer: String?, brand: String?): String {
        val tokens = listOfNotNull(manufacturer, brand)
            .map { it.trim().lowercase() }
            .filter { it.isNotEmpty() }
        if (tokens.isEmpty()) return GENERIC

        for (token in tokens) {
            when {
                token.contains("huawei") || token.contains("honor") ||
                    token.contains("harmony") -> return HUAWEI
                token.contains("oppo") || token.contains("realme") ||
                    token.contains("oneplus") || token.contains("coloros") -> return COLOR_OS
                token.contains("xiaomi") || token.contains("redmi") ||
                    token.contains("poco") || token.contains("miui") ||
                    token.contains("hyperos") -> return MIUI
                token.contains("samsung") -> return SAMSUNG
                token.contains("vivo") || token.contains("iqoo") -> return VIVO
            }
        }
        return GENERIC
    }
}
