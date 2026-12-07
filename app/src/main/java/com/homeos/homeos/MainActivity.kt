package com.homeos.homeos

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import com.homeos.homeos.domain.AppearanceSettings
import com.homeos.homeos.presentation.HomeOSRoot
import com.homeos.homeos.presentation.HomeOSTheme
import com.homeos.homeos.presentation.HomeViewModel
import com.homeos.homeos.presentation.Route

class MainActivity : ComponentActivity() {
    private val vm: HomeViewModel by viewModels { HomeViewModel.Factory((application as HomeApp).container) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        handleTarget(intent)
        val appearance = (application as HomeApp).container.appearance
        setContent {
            val settings by appearance.settings.collectAsState(initial = AppearanceSettings())
            HomeOSTheme(settings) { HomeOSRoot(vm) }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleTarget(intent)
    }

    override fun onResume() {
        super.onResume()
        val c = (application as HomeApp).container
        if (c.sessions.current?.cloud == true && c.cloudConfigured) com.homeos.homeos.data.sync.SyncWorker.requestSoon(this)
    }

    private fun handleTarget(intent: Intent?) {
        Route.fromTarget(intent?.getStringExtra(EXTRA_TARGET))?.let { r -> if (r is Route.Top) vm.tab(r) else vm.go(r) }
    }

    companion object { const val EXTRA_TARGET = "target" }
}
