package com.example.remote

import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
  // Android's Wi-Fi stack drops inbound multicast packets for apps that do not
  // hold a MulticastLock. Dart has no API for that, so the mDNS provider toggles
  // it through the channel below; without it discovery is unreliable.
  private var multicastLock: WifiManager.MulticastLock? = null

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)

    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.example.remote/multicast")
      .setMethodCallHandler { call, result ->
        when (call.method) {
          "acquire" -> {
            try {
              if (multicastLock == null) {
                val wifi = applicationContext.getSystemService(WIFI_SERVICE) as WifiManager
                multicastLock = wifi.createMulticastLock("remote-tv-mdns").apply {
                  setReferenceCounted(false)
                  acquire()
                }
              }
              result.success(true)
            } catch (e: Exception) {
              result.error("MULTICAST_ACQUIRE_FAILED", e.message ?: e.toString(), null)
            }
          }
          "release" -> {
            try {
              multicastLock?.release()
            } catch (_: Exception) {
              // Already released; nothing to do.
            }
            multicastLock = null
            result.success(true)
          }
          else -> result.notImplemented()
        }
      }
  }

  override fun onDestroy() {
    try {
      multicastLock?.release()
    } catch (_: Exception) {
      // Already released.
    }
    multicastLock = null
    super.onDestroy()
  }
}
