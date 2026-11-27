package app.sapoche.tv

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import app.sapoche.EventLog
import app.sapoche.core.tv.TvClientCredentials
import app.sapoche.core.tv.TvTokenStorage
import app.sapoche.core.tv.TvTokens
import org.json.JSONObject
import java.security.GeneralSecurityException
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Keeps the TV's sign-in between runs. The tokens are sealed with AES/GCM under a key made in the Android Keystore, which
 * never leaves it; the preferences file [PREFS] holds only the sealed tokens and their IV, this install's device id and
 * the last good client pair (YouTube's TV app's own, public identity). Never in plain text: when the Keystore cannot seal,
 * the sign-in is not kept past this run. When the key is gone (a restore, a reset Keystore) the sealed tokens cannot be
 * read: that is "signed out", and they are forgotten. Nothing here logs a token or what is stored; failures by kind only.
 * The file must never be in a backup (see [app.sapoche.LibraryBackup.NEVER_BACKED_UP]).
 */
class TvAccountStore(context: Context) : TvTokenStorage {
    private val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** YouTube's device_id for this install: made the first time and kept. */
    @Synchronized
    fun deviceId(): String =
        prefs.getString(DEVICE_ID, null) ?: UUID.randomUUID().toString().also { prefs.edit().putString(DEVICE_ID, it).apply() }

    /** The client pair that last worked, for when the TV page cannot be read. */
    fun lastClient(): TvClientCredentials? {
        val id = prefs.getString(CLIENT_ID, null) ?: return null
        val secret = prefs.getString(CLIENT_SECRET, null) ?: return null
        return TvClientCredentials(id, secret)
    }

    @Synchronized
    fun saveClient(client: TvClientCredentials) {
        if (lastClient() == client) return
        prefs.edit().putString(CLIENT_ID, client.id).putString(CLIENT_SECRET, client.secret).apply()
    }

    @Synchronized
    override fun load(): TvTokens? {
        val sealed = prefs.getString(TOKENS, null) ?: return null
        return try {
            val iv = Base64.decode(prefs.getString(IV, null) ?: throw GeneralSecurityException("No IV"), FLAGS)
            val key = existingKey() ?: throw GeneralSecurityException("No key")
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, iv))
            val json = JSONObject(String(cipher.doFinal(Base64.decode(sealed, FLAGS)), Charsets.UTF_8))
            TvTokens(json.getString(ACCESS), json.getString(REFRESH), json.getLong(EXPIRES_AT))
        } catch (e: Exception) {
            EventLog.w("tv", "The TV sign-in could not be read (${e.javaClass.simpleName}): signed out")
            forget()
            null
        }
    }

    @Synchronized
    override fun save(tokens: TvTokens?) {
        if (tokens == null) {
            forget()
            return
        }
        try {
            val plain = JSONObject()
                .put(ACCESS, tokens.accessToken)
                .put(REFRESH, tokens.refreshToken)
                .put(EXPIRES_AT, tokens.expiresAtMs)
                .toString()
            val cipher = Cipher.getInstance(TRANSFORMATION)
            // The Keystore picks the IV: a key made there refuses one from the caller
            cipher.init(Cipher.ENCRYPT_MODE, key())
            val sealed = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
            prefs.edit()
                .putString(TOKENS, Base64.encodeToString(sealed, FLAGS))
                .putString(IV, Base64.encodeToString(cipher.iv, FLAGS))
                .commit()
        } catch (e: Exception) {
            // Never kept in plain text: the sign-in lasts this run only, and an older sealed one must not come back instead
            EventLog.w("tv", "The TV sign-in could not be kept (${e.javaClass.simpleName})")
            forget()
        }
    }

    private fun forget() {
        prefs.edit().remove(TOKENS).remove(IV).commit()
    }

    private fun keyStore(): KeyStore = KeyStore.getInstance(KEYSTORE).apply { load(null) }

    private fun existingKey(): SecretKey? = keyStore().getKey(ALIAS, null) as? SecretKey

    private fun key(): SecretKey = existingKey() ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE).apply {
        init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setUserAuthenticationRequired(false)
                .build(),
        )
    }.generateKey()

    companion object {
        /** The preferences file of the TV sign-in; never backed up. */
        const val PREFS = "tv_account"
        private const val ALIAS = "sapoche_tv_account"
        private const val KEYSTORE = "AndroidKeyStore"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val TAG_BITS = 128
        private const val FLAGS = Base64.NO_WRAP

        private const val TOKENS = "sealed"
        private const val IV = "iv"
        private const val DEVICE_ID = "device_id"
        private const val CLIENT_ID = "client_id"
        private const val CLIENT_SECRET = "client_secret"

        private const val ACCESS = "a"
        private const val REFRESH = "r"
        private const val EXPIRES_AT = "e"
    }
}
