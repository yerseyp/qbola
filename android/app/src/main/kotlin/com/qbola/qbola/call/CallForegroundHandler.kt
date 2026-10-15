package com.qbola.qbola.call

import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Canal `com.qbola/call` (Fase C7.3).
 *
 * - **Dart → nativo:** `show` (muestra/actualiza la notificación de llamada) y
 *   `stop` (la retira y para el servicio).
 * - **Nativo → Dart:** `onAction` con `"mute"` o `"end"`, disparado por las
 *   acciones de la notificación.
 *
 * Todo es *best-effort*: si el sistema bloquea el servicio, la llamada continúa.
 */
class CallForegroundHandler(
    private val context: Context,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, CHANNEL)

    /** `true` cuando arrancar en primer plano falló: no se reintenta. */
    private var startBlocked = false

    fun setup() {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> {
                    show(
                        alias = call.argument<String>("alias").orEmpty(),
                        state = call.argument<String>("state").orEmpty(),
                        muted = call.argument<Boolean>("muted") ?: false,
                        held = call.argument<Boolean>("held") ?: false,
                    )
                    result.success(null)
                }
                "stop" -> {
                    stop()
                    result.success(null)
                }
                // FASE 2 · arranque en frío: la acción Aceptar/Rechazar que llegó
                // con el Intent de la activity antes de que existiera el canal.
                "takePendingAction" -> {
                    result.success(takePendingCallAction())
                }
                else -> result.notImplemented()
            }
        }
        instance = this
    }

    private fun show(alias: String, state: String, muted: Boolean, held: Boolean) {
        // Ya está corriendo: se actualiza sin volver a arrancarlo (evita la
        // restricción de "servicio en primer plano desde segundo plano").
        CallService.instance?.let {
            startBlocked = false
            it.update(alias, state, muted, held)
            return
        }
        if (startBlocked) {
            return
        }
        val intent = Intent(context, CallService::class.java).apply {
            action = CallService.ACTION_SHOW
            putExtra(CallService.EXTRA_ALIAS, alias)
            putExtra(CallService.EXTRA_STATE, state)
            putExtra(CallService.EXTRA_MUTED, muted)
            putExtra(CallService.EXTRA_HELD, held)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        } catch (e: Exception) {
            // Android 12+: no se puede arrancar en primer plano desde segundo
            // plano. La llamada sigue; solo falta el aviso.
            startBlocked = true
            Log.w(TAG, "no se pudo arrancar el servicio de llamada: ${e.message}")
        }
    }

    private fun stop() {
        startBlocked = false
        context.stopService(Intent(context, CallService::class.java))
    }

    companion object {
        private const val TAG = "QbolaCallForeground"
        private const val CHANNEL = "com.qbola/call"

        @Volatile
        private var instance: CallForegroundHandler? = null

        /**
         * Acción de llamada (Aceptar/Rechazar) que llegó con el Intent de la
         * activity antes de que el motor Dart estuviera listo. Dart la recoge al
         * arrancar con `takePendingAction`.
         */
        @Volatile
        private var pendingCallAction: String? = null

        /** Guarda una acción para que Dart la recoja en el arranque en frío. */
        fun setPendingCallAction(action: String) {
            pendingCallAction = action
        }

        /** Devuelve y limpia la acción pendiente (se consume una sola vez). */
        fun takePendingCallAction(): String? {
            val action = pendingCallAction
            pendingCallAction = null
            return action
        }

        /**
         * Reenvía una acción de la notificación a Dart.
         *
         * @return `false` si no hay canal activo (proceso sin Dart).
         */
        fun dispatch(action: String): Boolean {
            val handler = instance ?: return false
            return try {
                handler.channel.invokeMethod("onAction", action)
                true
            } catch (e: Exception) {
                Log.w(TAG, "no se pudo reenviar la acción '$action': ${e.message}")
                false
            }
        }
    }
}
