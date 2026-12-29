package dev.uttachathu.uttachathu

import android.os.Build
import android.service.quicksettings.TileService

class ScanTileService : TileService() {
    override fun onClick() {
        super.onClick()
        if (isLocked) {
            unlockAndRun { launchScanner() }
        } else {
            launchScanner()
        }
    }

    @Suppress("DEPRECATION")
    private fun launchScanner() {
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(QuickActivity.pending(this))
        } else {
            startActivityAndCollapse(QuickActivity.intent(this))
        }
    }
}
