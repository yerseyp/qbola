package com.qbola.qbola

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.spec.ECGenParameterSpec
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Canal de plataforma `com.qbola/platform` (P1.6).
 *
 * Implementa el puerto `PlatformBridge` sobre Android Keystore:
 *  - clave AES-256-GCM **no exportable** en el Keystore (alias `qbola.dmk`) que
 *    envuelve el secreto (la DMK);
 *  - el ciphertext `iv‖ct` se guarda en SharedPreferences privadas de la app.
 *
 * La custodia hardware la aporta el TEE (K8/K10). La detección de TEE se hace
 * sondeando con una clave **EC efímera** (DTO-K10), porque el proveedor
 * `AndroidKeyStore` no expone `KeyFactory` para AES en todas las plataformas.
 * Ver `docs/p1-6-keystore-hardware.md`.
 */
class PlatformBridgeHandler(
    private val context: Context,
    private val messenger: BinaryMessenger,
) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun setup() {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "isHardwareBackedStorageAvailable" -> result.success(isHardwareBacked())
                    "wrapKey" -> {
                        val key = call.argument<ByteArray>("key")
                        val alias = call.argument<String>("alias")
                        if (key == null || alias == null) {
                            result.error("KEYSTORE_ERROR", "wrapKey requiere key y alias", null)
                        } else {
                            result.success(wrapKey(key, alias))
                        }
                    }
                    "unwrapKey" -> {
                        val handle = call.argument<String>("handle")
                        if (handle == null) {
                            result.error("KEYSTORE_ERROR", "unwrapKey requiere handle", null)
                        } else {
                            result.success(unwrapKey(handle))
                        }
                    }
                    "deleteKey" -> {
                        val handle = call.argument<String>("handle")
                        if (handle == null) {
                            result.error("KEYSTORE_ERROR", "deleteKey requiere handle", null)
                        } else {
                            deleteKey(handle)
                            result.success(null)
                        }
                    }
                    // Acceso al almacenamiento público para "Qbola Descargas".
                    "hasAllFilesAccess" -> result.success(hasAllFilesAccess())
                    "requestAllFilesAccess" -> {
                        requestAllFilesAccess()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("KEYSTORE_ERROR", e.message, null)
            }
        }
    }

    /** @return handle estable (== alias) bajo el que queda envuelto el secreto. */
    private fun wrapKey(key: ByteArray, alias: String): String {
        val secretKey = loadOrCreateSecretKey(alias)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, secretKey)
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(key)
        val payload = iv + ciphertext
        prefs.edit()
            .putString(prefsKey(alias), Base64.encodeToString(payload, Base64.NO_WRAP))
            .apply()
        return alias
    }

    /** @return el secreto, o `null` si no hay nada guardado para [handle]. */
    private fun unwrapKey(handle: String): ByteArray? {
        val encoded = prefs.getString(prefsKey(handle), null) ?: return null
        val secretKey = loadExistingSecretKey(handle)
            ?: throw IllegalStateException("hay secreto guardado pero falta la clave del Keystore")
        val payload = Base64.decode(encoded, Base64.NO_WRAP)
        val iv = payload.copyOfRange(0, IV_BYTES)
        val ciphertext = payload.copyOfRange(IV_BYTES, payload.size)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, secretKey, GCMParameterSpec(TAG_BITS, iv))
        return cipher.doFinal(ciphertext)
    }

    private fun deleteKey(handle: String) {
        prefs.edit().remove(prefsKey(handle)).apply()
        keyStore()?.deleteEntry(handle)
    }

    /**
     * `true` si el Keystore de este dispositivo produce claves en hardware (TEE).
     *
     * DTO-K10: se sondea con una clave **EC efímera** (el proveedor no expone
     * `KeyFactory` para AES en todas las plataformas) y se lee
     * `KeyInfo.isInsideSecureHardware`. Si no se puede determinar → `false`
     * (conservador). StrongBox se registra aparte, no se exige.
     */
    private fun isHardwareBacked(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return false
        }
        val hasStrongBox = context.packageManager.hasSystemFeature(
            PackageManager.FEATURE_STRONGBOX_KEYSTORE,
        )
        Log.i(TAG, "isHardwareBacked: strongBox=$hasStrongBox")

        val store = keyStore() ?: return false
        return try {
            store.deleteEntry(PROBE_ALIAS)
            val generator = KeyPairGenerator.getInstance(
                KeyProperties.KEY_ALGORITHM_EC,
                "AndroidKeyStore",
            )
            generator.initialize(
                KeyGenParameterSpec.Builder(
                    PROBE_ALIAS,
                    KeyProperties.PURPOSE_SIGN,
                )
                    .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                    .setUserAuthenticationRequired(false)
                    .build(),
            )
            val key: PrivateKey = generator.generateKeyPair().private
            val factory = KeyFactory.getInstance(key.algorithm, "AndroidKeyStore")
            @Suppress("DEPRECATION")
            val info = factory.getKeySpec(key, KeyInfo::class.java) as KeyInfo
            @Suppress("DEPRECATION")
            info.isInsideSecureHardware
        } catch (e: Exception) {
            Log.w(TAG, "sonda TEE no concluyente: ${e.message}")
            false
        } finally {
            try {
                store.deleteEntry(PROBE_ALIAS)
            } catch (_: Exception) {
                // limpieza best-effort
            }
        }
    }

    /**
     * `true` si la app puede escribir en el almacenamiento público (carpeta
     * "Qbola Descargas" en la raíz).
     *
     * Android 11+ (API 30): requiere "Acceso a todos los archivos"
     * (`Environment.isExternalStorageManager`). Android 10 y anteriores: basta
     * el permiso `WRITE_EXTERNAL_STORAGE` (declarado hasta API 29).
     */
    private fun hasAllFilesAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            context.packageManager.checkPermission(
                android.Manifest.permission.WRITE_EXTERNAL_STORAGE,
                context.packageName,
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    /**
     * Abre los ajustes del sistema para conceder "Acceso a todos los archivos".
     * Si el fabricante no expone la pantalla por app, cae a la lista general.
     */
    private fun requestAllFilesAccess() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            return
        }
        val perApp = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION)
            .setData(Uri.parse("package:${context.packageName}"))
        val generic = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
        // Desde un contexto de aplicación hace falta NEW_TASK.
        perApp.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        generic.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(perApp)
        } catch (e: Exception) {
            Log.w(TAG, "sin pantalla por app para all-files-access: ${e.message}")
            try {
                context.startActivity(generic)
            } catch (e2: Exception) {
                Log.w(TAG, "no se pudo abrir los ajustes de almacenamiento: ${e2.message}")
            }
        }
    }

    private fun loadOrCreateSecretKey(alias: String): SecretKey {
        loadExistingSecretKey(alias)?.let { return it }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            throw IllegalStateException("AndroidKeyStore requiere API 23 o superior")
        }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(KEY_BITS)
                .setUserAuthenticationRequired(false)
                .setRandomizedEncryptionRequired(true)
                .build(),
        )
        return generator.generateKey()
    }

    private fun loadExistingSecretKey(alias: String): SecretKey? {
        val store = keyStore() ?: return null
        return store.getKey(alias, null) as? SecretKey
    }

    private fun keyStore(): KeyStore? =
        KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun prefsKey(handle: String) = "$PREFS_KEY_PREFIX$handle"

    private companion object {
        const val TAG = "QbolaPlatformBridge"
        const val CHANNEL = "com.qbola/platform"
        const val PREFS_NAME = "qbola_platform_bridge"
        const val PREFS_KEY_PREFIX = "wrapped:"
        const val PROBE_ALIAS = "qbola.probe"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val KEY_BITS = 256
        const val IV_BYTES = 12
        const val TAG_BITS = 128
    }
}
