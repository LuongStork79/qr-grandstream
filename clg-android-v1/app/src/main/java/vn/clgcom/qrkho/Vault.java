package vn.clgcom.qrkho;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

final class Vault {
    private static final String KEY_NAME="clg-inventory-aes-v1";
    private static synchronized SecretKey key() throws Exception {
        KeyStore s=KeyStore.getInstance("AndroidKeyStore"); s.load(null);
        java.security.Key existing=s.getKey(KEY_NAME,null);
        if(existing instanceof SecretKey)return (SecretKey)existing;
        KeyGenerator gen=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore");
        gen.init(new KeyGenParameterSpec.Builder(KEY_NAME,
            KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256).build());
        return gen.generateKey();
    }
    static String protect(String value,String context)throws Exception {
        Cipher c=Cipher.getInstance("AES/GCM/NoPadding"); c.init(Cipher.ENCRYPT_MODE,key());
        c.updateAAD(context.getBytes(StandardCharsets.UTF_8));
        byte[] output=c.doFinal(value.getBytes(StandardCharsets.UTF_8)), iv=c.getIV();
        if(iv.length!=12)throw new IllegalStateException("bad IV");
        byte[] box=Arrays.copyOf(iv,iv.length+output.length);
        System.arraycopy(output,0,box,iv.length,output.length);
        return Base64.encodeToString(box,Base64.NO_WRAP);
    }
    static String reveal(String encoded,String context)throws Exception {
        byte[] box=Base64.decode(encoded,Base64.NO_WRAP);
        if(box.length<28)throw new IllegalArgumentException("bad box");
        Cipher c=Cipher.getInstance("AES/GCM/NoPadding");
        c.init(Cipher.DECRYPT_MODE,key(),new GCMParameterSpec(128,Arrays.copyOf(box,12)));
        c.updateAAD(context.getBytes(StandardCharsets.UTF_8));
        return new String(c.doFinal(box,12,box.length-12),StandardCharsets.UTF_8);
    }
}
