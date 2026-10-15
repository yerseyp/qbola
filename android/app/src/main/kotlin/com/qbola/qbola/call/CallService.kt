package com.qbola.qbola.call

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import android.widget.RemoteViews
import com.qbola.qbola.MainActivity
import com.qbola.qbola.R

/**
 * Servicio en primer plano de la **llamada** (Fase C7.3).
 *
 * Mantiene el proceso protegido mientras hay llamada y publica la notificación
 * persistente con acciones (volver / silenciar / colgar). Es **100 % local**: no
 * usa FCM ni servidor; FCM solo hace falta para despertar la app cerrada (7.2).
 *
 * La infraestructura de notificaciones es **compartida** (canales, acciones,
 * permiso); esta clase implementa **solo** la de llamada. La de mensajes es una
 * fase aparte. Ver §16.9 de `docs/p2-6-llamadas-voz.md`.
 */
class CallService : Service() {

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onDestroy() {
        instance = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_SHOW) {
            update(
                alias = intent.getStringExtra(EXTRA_ALIAS).orEmpty(),
                state = intent.getStringExtra(EXTRA_STATE).orEmpty(),
                muted = intent.getBooleanExtra(EXTRA_MUTED, false),
                held = intent.getBooleanExtra(EXTRA_HELD, false),
            )
        }
        return START_NOT_STICKY
    }

    /** Muestra o **actualiza** la notificación (idempotente). */
    fun update(alias: String, state: String, muted: Boolean, held: Boolean) {
        ensureChannel()
        val notification = build(alias, state, muted, held)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            // Android 12+ puede prohibir entrar en primer plano desde segundo
            // plano: la llamada sigue; solo falta el aviso.
            Log.w(TAG, "no se pudo entrar en primer plano: ${e.message}")
        }
    }

    private fun build(
        alias: String,
        state: String,
        muted: Boolean,
        held: Boolean,
    ): Notification {
        val openIntent = PendingIntent.getActivity(
            this,
            REQUEST_OPEN,
            Intent(this, MainActivity::class.java).addFlags(
                Intent.FLAG_ACTIVITY_SINGLE_TOP,
            ),
            pendingFlags(),
        )
        val muteIntent = PendingIntent.getBroadcast(
            this,
            REQUEST_MUTE,
            Intent(this, CallActionReceiver::class.java).setAction(ACTION_MUTE),
            pendingFlags(),
        )
        val holdIntent = PendingIntent.getBroadcast(
            this,
            REQUEST_HOLD,
            Intent(this, CallActionReceiver::class.java).setAction(ACTION_HOLD),
            pendingFlags(),
        )
        val endIntent = PendingIntent.getBroadcast(
            this,
            REQUEST_END,
            Intent(this, CallActionReceiver::class.java).setAction(ACTION_END),
            pendingFlags(),
        )

        val title = if (alias.isEmpty()) "Llamada" else "Llamada con $alias"

        // Contenido propio con **botones** (Silenciar / Pausar / Colgar). El
        // sistema pone la cabecera (app + hora) vía DecoratedCustomViewStyle.
        val content = RemoteViews(packageName, R.layout.notification_call).apply {
            setTextViewText(R.id.call_title, title)
            setTextViewText(R.id.call_state, state)
            setImageViewResource(
                R.id.call_mute,
                if (muted) {
                    R.drawable.ic_mic_off_notification
                } else {
                    R.drawable.ic_mic_notification
                },
            )
            setContentDescription(
                R.id.call_mute,
                getString(
                    if (muted) R.string.call_action_unmute else R.string.call_action_mute,
                ),
            )
            setOnClickPendingIntent(R.id.call_mute, muteIntent)

            setImageViewResource(
                R.id.call_hold,
                if (held) {
                    R.drawable.ic_play_notification
                } else {
                    R.drawable.ic_pause_notification
                },
            )
            setContentDescription(
                R.id.call_hold,
                getString(
                    if (held) R.string.call_action_resume else R.string.call_action_hold,
                ),
            )
            setOnClickPendingIntent(R.id.call_hold, holdIntent)

            setOnClickPendingIntent(R.id.call_end, endIntent)
        }

        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(R.drawable.ic_call_notification)
            .setContentTitle(title)
            .setContentText(state)
            .setContentIntent(openIntent)
            // Sin sonido ni vibración: el tono lo pone la app (CallTone).
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_CALL)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setStyle(Notification.DecoratedCustomViewStyle())
            .setCustomContentView(content)
            .setCustomBigContentView(content)
            // Se conservan las acciones: otras superficies (Android Auto, reloj)
            // no pueden dibujar el contenido propio y sí los botones de texto.
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_lock_silent_mode,
                    getString(
                        if (muted) R.string.call_action_unmute else R.string.call_action_mute,
                    ),
                    muteIntent,
                ).build(),
            )
            .addAction(
                Notification.Action.Builder(
                    if (held) android.R.drawable.ic_media_play else android.R.drawable.ic_media_pause,
                    getString(
                        if (held) R.string.call_action_resume else R.string.call_action_hold,
                    ),
                    holdIntent,
                ).build(),
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    getString(R.string.call_action_end),
                    endIntent,
                ).build(),
            )
            .build()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) {
            return
        }
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Llamadas",
                // LOW: prioridad baja y **sin sonido** (lo pone la app).
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Llamada en curso"
                setShowBadge(false)
            },
        )
    }

    private fun pendingFlags(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }

    companion object {
        private const val TAG = "QbolaCallService"

        /** Canal compartido de las notificaciones de llamada. */
        const val CHANNEL_ID = "qbola_call"

        const val NOTIFICATION_ID = 4021
        const val ACTION_SHOW = "com.qbola.call.SHOW"
        const val ACTION_MUTE = "com.qbola.call.MUTE"
        const val ACTION_HOLD = "com.qbola.call.HOLD"
        const val ACTION_END = "com.qbola.call.END"
        const val EXTRA_ALIAS = "alias"
        const val EXTRA_STATE = "state"
        const val EXTRA_MUTED = "muted"
        const val EXTRA_HELD = "held"

        private const val REQUEST_OPEN = 1
        private const val REQUEST_MUTE = 2
        private const val REQUEST_HOLD = 3
        private const val REQUEST_END = 4

        /** Servicio vivo, para actualizar sin volver a arrancarlo. */
        @Volatile
        var instance: CallService? = null
    }
}
