package com.finance.flutter_finance

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.*

object BackupCipher {
    private val header = "MIKO01".toByteArray()
    fun process(input:ByteArray, pass:String, encrypt:Boolean):ByteArray {
        require(pass.length >= 8)
        if (!encrypt) require(input.size>=50 && input.take(6).toByteArray().contentEquals(header))
        val salt = if(encrypt) ByteArray(16).also{SecureRandom().nextBytes(it)} else input.copyOfRange(6,22)
        val key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
            .generateSecret(PBEKeySpec(pass.toCharArray(),salt,600000,256))
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        val secret = SecretKeySpec(key.encoded,"AES")
        if(encrypt) {
            cipher.init(Cipher.ENCRYPT_MODE,secret)
            return header + salt + cipher.iv + cipher.doFinal(input)
        }
        cipher.init(Cipher.DECRYPT_MODE,secret,GCMParameterSpec(128,input.copyOfRange(22,34)))
        return cipher.doFinal(input,34,input.size-34)
    }
}

class Documents(private val activity: Activity) {
    private var callback: MethodChannel.Result? = null
    private var output:ByteArray? = null
    private val maxSize = 16*1024*1024
    private fun background(result:MethodChannel.Result,block:()->Any) {
        Thread {
            try {
                val value=block()
                activity.runOnUiThread { result.success(value) }
            } catch (_:Exception) {
                activity.runOnUiThread { result.error("DOCUMENT","文件读写失败、超过 16 MB 或密码不正确",null) }
            }
        }.start()
    }
    @Suppress("DEPRECATION")
    fun shared():Uri? = activity.intent.takeIf { it.action==Intent.ACTION_SEND }
        ?.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)?.takeIf { it.scheme=="content" }

    fun handle(call:MethodCall,result:MethodChannel.Result) {
        when(call.method){
            "shared" -> result.success(shared()!=null)
            "discard" -> {activity.intent.removeExtra(Intent.EXTRA_STREAM); result.success(null)}
            "gb" -> background(result){ String(call.arguments as ByteArray,charset("GB18030")) }
            "encrypt","decrypt" -> background(result){
                val bytes = BackupCipher.process(call.argument<ByteArray>("data")!!,call.argument<String>("password")!!,call.method=="encrypt")
                require(bytes.size<=maxSize)
                bytes
            }
            "pick","save","receive" -> {
                if(callback!=null){result.error("BUSY","请先完成当前操作",null);return}
                callback=result
                output=call.arguments as? ByteArray
                if(call.method=="receive"){
                    val uri=shared()
                    activity.intent.removeExtra(Intent.EXTRA_STREAM)
                    finish(uri)
                    return
                }
                val write=output!=null
                val intent=Intent(if(write) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE).setType(if(write)"application/octet-stream" else "*/*")
                if(write)intent.putExtra(Intent.EXTRA_TITLE,"Miko-${System.currentTimeMillis()}.miko")
                try { activity.startActivityForResult(intent,4173) } catch(_:Exception){finish(null)}
            }
            else -> result.notImplemented()
        }
    }
    fun finish(uri:Uri?){
        val result=callback?:return
        val bytes=output
        callback=null
        output=null
        if(uri==null||uri.scheme!="content"){result.success(null);return}
        background(result) {
            if(bytes!=null){
                activity.contentResolver.openOutputStream(uri,"wt")!!.use { it.write(bytes) }
                true
            }else activity.contentResolver.openInputStream(uri)!!.use { stream ->
                val buffer=java.io.ByteArrayOutputStream()
                val block=ByteArray(8192)
                while(true){
                    val count=stream.read(block)
                    if(count<0)break
                    require(buffer.size()+count<=maxSize)
                    buffer.write(block,0,count)
                }
                buffer.toByteArray()
            }
        }
    }
}
