package com.qbola.qbola

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import com.qbola.qbola.call.CallForegroundHandler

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
        // Servicio en primer plano de la llamada (C7.3): canal Dart↔nativo.
        CallForegroundHandler(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        ).setup()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // FASE 2 · la activity puede nacer por una acción de la notificación de
        // llamada (Aceptar/Rechazar).
        handleCallNotificationAction(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // FASE 2 · app ya viva: la action se trae al frente con un Intent nuevo.
        handleCallNotificationAction(intent)
    }

    /**
     * Reenvía a Dart la acción **Aceptar/Rechazar** de la notificación de llamada.
     *
     * El plugin de notificaciones pone la action en un `PendingIntent.getActivity`
     * y **no garantiza** entregarla a Dart: si Android crea una instancia nueva de
     * la activity, su `onAttachedToActivity` solo cancela la notificación. Por eso
     * aquí se lee el extra `actionId` del propio Intent y se enruta por el canal
     * `com.qbola/call`, que es determinista:
     *
     * - **App viva:** llega a Dart al instante por `onAction`.
     * - **Arranque en frío:** queda pendiente en el lado nativo y Dart la recoge
     *   con `takePendingAction` cuando el controlador de llamadas arranca.
     */
    private fun handleCallNotificationAction(intent: Intent?) {
        val actionId = intent?.getStringExtra(EXTRA_ACTION_ID) ?: return
        val action = when (actionId) {
            ACTION_ACCEPT -> "accept"
            ACTION_REJECT -> "reject"
            else -> return
        }
        CallForegroundHandler.setPendingCallAction(action)
        // Best-effort: en arranque en frío el canal Dart aún no existe.
        CallForegroundHandler.dispatch(action)
    }

    private companion object {
        /** Extra del plugin de notificaciones con el id de la acción pulsada. */
        const val EXTRA_ACTION_ID = "actionId"
        const val ACTION_ACCEPT = "qbola_call_accept"
        const val ACTION_REJECT = "qbola_call_reject"
    }
}
