package com.dutoo.dutoo.protocol

/** Spec 058 — Android SemVer update & forced-update policy matching macOS `AppVersionPolicy`. */
data class AppReleaseMetadata(
    val latestVersion: String,
    val minSupportedVersion: String,
    val downloadUrl: String,
    val releaseNotesEn: String = "",
    val releaseNotesAr: String = ""
)

sealed class AppUpdateDecision {
    object UpToDate : AppUpdateDecision()
    data class OptionalUpdate(val release: AppReleaseMetadata) : AppUpdateDecision()
    data class ForcedUpdate(val release: AppReleaseMetadata) : AppUpdateDecision()
}

object AppUpdatePolicy {
    fun compareSemver(lhs: String, rhs: String): Int {
        val left = parse(lhs)
        val right = parse(rhs)
        val size = maxOf(left.size, right.size, 3)
        for (i in 0 until size) {
            val a = left.getOrElse(i) { 0 }
            val b = right.getOrElse(i) { 0 }
            if (a != b) return if (a < b) -1 else 1
        }
        return 0
    }

    fun evaluate(currentVersion: String, release: AppReleaseMetadata): AppUpdateDecision {
        return when {
            compareSemver(currentVersion, release.minSupportedVersion) < 0 ->
                AppUpdateDecision.ForcedUpdate(release)
            compareSemver(currentVersion, release.latestVersion) < 0 ->
                AppUpdateDecision.OptionalUpdate(release)
            else -> AppUpdateDecision.UpToDate
        }
    }

    private fun parse(version: String): List<Int> =
        version.trim().substringBefore('-').split('.').map { it.toIntOrNull() ?: 0 }
}
