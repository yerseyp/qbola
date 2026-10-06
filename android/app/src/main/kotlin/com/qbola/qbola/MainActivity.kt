package com.qbola.qbola

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * Actividad principal de Qbola.
 *
 * Extiende `FlutterFragmentActivity` (no `FlutterActivity`) porque
 * `local_auth` necesita un `FragmentActivity` para mostrar el `BiometricPrompt`
 * del sistema en el desbloqueo con biometría.
 */
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PlatformBridgeHandler(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        ).setup()
    }
}
