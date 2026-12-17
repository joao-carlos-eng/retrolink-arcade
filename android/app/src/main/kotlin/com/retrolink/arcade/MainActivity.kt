package com.retrolink.arcade

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var bluetoothPlugin: BluetoothTransportPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bluetoothPlugin = BluetoothTransportPlugin(
            this,
            flutterEngine.dartExecutor.binaryMessenger
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        val handled = bluetoothPlugin?.onRequestPermissionsResult(
            requestCode,
            permissions,
            grantResults
        ) ?: false
        if (!handled) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?
    ) {
        val handled = bluetoothPlugin?.onActivityResult(
            requestCode,
            resultCode,
            data
        ) ?: false
        if (!handled) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onDestroy() {
        bluetoothPlugin?.dispose()
        bluetoothPlugin = null
        super.onDestroy()
    }
}
