package com.qbola.qbola.call

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Recibe las **acciones** de la notificación de llamada (C7.3) y las reenvía a
 * Dart por el canal `com.qbola/call`.
 *
 * Las acciones son "Silenciar", "Pausar" y "Colgar": la decisión vive en Dart
 * (`CallController`), que es el dueño del estado de la llamada.
 */
class CallActionReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val action = when (intent.action) {
            CallService.ACTION_MUTE -> "mute"
            CallService.ACTION_HOLD -> "hold"
            CallService.ACTION_END -> "end"
            else -> return
        }
        if (!CallForegroundHandler.dispatch(action)) {
            Log.w(TAG, "acción '$action' sin canal Dart activo")
        }
    }

    private companion object {
        const val TAG = "QbolaCallAction"
    }
}
