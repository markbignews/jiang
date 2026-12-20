// API Key 和匿名令牌用系统密钥库加密后再存。不进日记文件，也不写日志。
package app.jiang

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.content.edit
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class Vault(context: Context) {
  private val prefs = context.getSharedPreferences("vault", Context.MODE_PRIVATE)

  private fun secret(): SecretKey {
    val store = KeyStore.getInstance(STORE).apply { load(null) }
    (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
    return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).run {
      init(
        KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
          .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
          .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
      generateKey()
    }
  }
  /** 读不出来（比如换了手机）就当没存过 */
  fun read(name: String): String? = runCatching {
    val data = Base64.decode(prefs.getString(name, null) ?: return null, Base64.NO_WRAP)
    val cipher = Cipher.getInstance(MODE)
    cipher.init(Cipher.DECRYPT_MODE, secret(), GCMParameterSpec(128, data, 0, IV))
    String(cipher.doFinal(data, IV, data.size - IV))
  }.getOrNull()

  fun write(name: String, value: String) {
    val cipher = Cipher.getInstance(MODE)
    cipher.init(Cipher.ENCRYPT_MODE, secret())
    val data = cipher.iv + cipher.doFinal(value.toByteArray())
    prefs.edit(commit = true) { putString(name, Base64.encodeToString(data, Base64.NO_WRAP)) }
  }

  private companion object {
    const val STORE = "AndroidKeyStore"
    const val ALIAS = "jiang"
    const val MODE = "AES/GCM/NoPadding"
    const val IV = 12
  }
}
