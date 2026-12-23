package com.dutoo.dutoo.filetransfer

import android.content.Context

/**
 * SharedPreferences-backed receive preferences for incoming File Drop transfers.
 * Defaults to auto-saving files from paired trusted Macs into Downloads/Duetoo
 * without an intrusive confirmation popup.
 */
object PrefsFileTransferReceiveSettings {
    private const val PREFS_NAME = "settings"
    private const val KEY_ASK_BEFORE_SAVING = "ask_before_saving_files"

    fun askBeforeSaving(context: Context): Boolean =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_ASK_BEFORE_SAVING, false)

    fun setAskBeforeSaving(context: Context, ask: Boolean) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_ASK_BEFORE_SAVING, ask)
            .apply()
    }
}
