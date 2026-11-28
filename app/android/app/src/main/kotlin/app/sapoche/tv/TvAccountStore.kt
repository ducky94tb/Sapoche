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
import android.security.keystore.KeyPermanentlyInvalidatedException
import java.security.InvalidAlgorithmParameterException
import java.security.KeyStore
import java.util.UUID
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Keeps the TV's sign-in between runs. The tokens are sealed with AES/GCM under a key made in the Android Keystore, which
 * never leaves it; the preferences file [PREFS] holds only the sealed tokens and their IV, this install's device id, the
 * last good client pair and the pair that issued the tokens (YouTube's TV app's own, public identity). Never in plain
 * text. When the key is gone (a restore, a reset Keystore) the sealed tokens cannot be read: that is "signed out", and
 * they are forgotten; a passing Keystore failure keeps them (see [load]). Nothing here logs a token or what is stored; failures by kind only.
 * The file is left out of system backups and device transfers (res/xml/backup_rules.xml, data_extraction_rules.xml).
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

    /** The client pair that issued the kept tokens: their refreshes must use it, whatever the TV page shows later. */
    fun tokenClient(): TvClientCredentials? {
        val id = prefs.getString(TOKEN_CLIENT_ID, null) ?: return null
        val secret = prefs.getString(TOKEN_CLIENT_SECRET, null) ?: return null
        return TvClientCredentials(id, secret)
    }

    @Synchronized
    fun saveTokenClient(client: TvClientCredentials?) {
        val edit = prefs.edit()
        if (client == null) edit.remove(TOKEN_CLIENT_ID).remove(TOKEN_CLIENT_SECRET)
        else edit.putString(TOKEN_CLIENT_ID, client.id).putString(TOKEN_CLIENT_SECRET, client.secret)
        edit.commit()
    }

    /**
     * The kept tokens, or null. Only a failure that means they can never be read (no key, a key made invalid, a tag that
     * does not match, a missing or bad IV, unreadable data) forgets them; any other Keystore failure (busy, still starting)
     * answers null for now and keeps them for the next run.
     */
    @Synchronized
    override fun load(): TvTokens? {
        val sealedText = prefs.getString(TOKENS, null) ?: return null
        val sealed = decode(sealedText) ?: return lost("unreadable data")
        val iv = prefs.getString(IV, null)?.let(::decode)?.takeIf { it.size == IV_BYTES } ?: return lost("no IV")
        val key = try {
            existingKey()
        } catch (e: Exception) {
            return passing(e)
        } ?: return lost("no key")
        val plain = try {
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, iv))
            cipher.doFinal(sealed)
        } catch (e: AEADBadTagException) {
            return lost(e.javaClass.simpleName)
        } catch (e: KeyPermanentlyInvalidatedException) {
            return lost(e.javaClass.simpleName)
        } catch (e: InvalidAlgorithmParameterException) {
            return lost("bad IV")
        } catch (e: Exception) {
            return passing(e)
        }
        return try {
            val json = JSONObject(String(plain, Charsets.UTF_8))
            TvTokens(json.getString(ACCESS), json.getString(REFRESH), json.getLong(EXPIRES_AT))
        } catch (e: Exception) {
            lost("unreadable data")
        }
    }

    /**
     * Seals and keeps [tokens], or forgets the kept ones for null. When sealing fails nothing is kept in plain text and the
     * tokens kept before stay: a refresh keeps the same refresh token, and a new sign-in clears the old one first.
     */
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
            EventLog.w("tv", "The TV sign-in could not be kept (${e.javaClass.simpleName}); it lasts this run")
        }
    }

    /** The kept tokens can never be read: signed out, and they are forgotten. */
    private fun lost(why: String): TvTokens? {
        EventLog.w("tv", "The TV sign-in could not be read ($why): signed out")
        forget()
        return null
    }

    /** The Keystore failed for now: signed out for this run, the kept tokens stay. */
    private fun passing(e: Exception): TvTokens? {
        EventLog.w("tv", "The TV sign-in could not be read now (${e.javaClass.simpleName}); kept for the next run")
        return null
    }

    private fun decode(text: String): ByteArray? = try {
        Base64.decode(text, FLAGS)
    } catch (_: IllegalArgumentException) {
        null
    }

    private fun forget() {
        prefs.edit().remove(TOKENS).remove(IV).remove(TOKEN_CLIENT_ID).remove(TOKEN_CLIENT_SECRET).commit()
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
        private const val TOKEN_CLIENT_ID = "token_client_id"
        private const val TOKEN_CLIENT_SECRET = "token_client_secret"
        private const val IV_BYTES = 12

        private const val ACCESS = "a"
        private const val REFRESH = "r"
        private const val EXPIRES_AT = "e"
    }
}
