package com.finance.flutter_finance

import org.junit.Assert.*
import org.junit.Test

class BackupCipherTest {
    @Test fun authenticateBeforeRestoring() {
        val data="匿名样本".toByteArray()
        val secret="test-passphrase"
        val encrypted=BackupCipher.process(data, secret, true)
        assertArrayEquals(data,BackupCipher.process(encrypted,secret,false))
        assertTrue(runCatching { BackupCipher.process(encrypted,"wrong-passphrase",false) }.isFailure)
        encrypted[encrypted.lastIndex]=0x10.toByte().let{(encrypted.last().toInt() xor it.toInt()).toByte()}
        assertTrue(runCatching { BackupCipher.process(encrypted,secret,false) }.isFailure)
    }
}
