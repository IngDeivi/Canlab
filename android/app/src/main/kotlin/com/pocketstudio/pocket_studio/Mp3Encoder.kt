package com.pocketstudio.pocket_studio

import java.io.File
import java.io.RandomAccessFile

class Mp3Encoder {
    companion object {
        init {
            System.loadLibrary("mp3enc")
        }
    }

    private external fun nativeEncodePcm16ToMp3(
        wavPath: String,
        mp3Path: String,
        dataOffset: Long,
        dataSize: Long,
        sampleRate: Int,
        channels: Int,
        bitrateKbps: Int
    ): Int

    fun encodeWavToMp3(wavPath: String, mp3Path: String, bitrateKbps: Int) {
        val wavFile = File(wavPath)
        if (!wavFile.exists()) {
            throw IllegalArgumentException("No se encontró el archivo WAV temporal.")
        }

        var audioFormat = 0
        var channels = 0
        var sampleRate = 0
        var bitsPerSample = 0
        var dataOffset = -1L
        var dataSize = 0L

        RandomAccessFile(wavFile, "r").use { raf ->
            val fileLen = raf.length()
            if (fileLen < 12L) {
                throw IllegalArgumentException("Archivo WAV demasiado corto.")
            }
            val riff = readTag(raf)
            raf.skipBytes(4) // file size
            val wave = readTag(raf)
            if (riff != "RIFF" || wave != "WAVE") {
                throw IllegalArgumentException("Cabecera RIFF/WAVE inválida.")
            }

            var pos = 12L
            while (pos + 8L <= fileLen) {
                raf.seek(pos)
                val tag = readTag(raf)
                val chunkSize = readUint32Le(raf)
                val payload = pos + 8L

                if (tag == "fmt ") {
                    if (payload + 16L > fileLen) {
                        throw IllegalArgumentException("Chunk fmt truncado.")
                    }
                    audioFormat = readUint16Le(raf)
                    channels = readUint16Le(raf)
                    sampleRate = readUint32Le(raf).toInt()
                    raf.skipBytes(6) // byteRate + blockAlign
                    bitsPerSample = readUint16Le(raf)
                } else if (tag == "data") {
                    dataOffset = payload
                    val available = fileLen - payload
                    dataSize = if (chunkSize <= 0L || chunkSize > available) available else chunkSize
                    break
                }

                val padded = if (chunkSize % 2L == 1L) chunkSize + 1L else chunkSize
                if (padded < 0L || payload + padded > fileLen) break
                pos = payload + padded
            }
        }

        if (audioFormat != 1 || bitsPerSample != 16) {
            throw IllegalArgumentException("Solo se admite WAV PCM de 16 bits para codificar MP3.")
        }
        if (channels != 1 && channels != 2) {
            throw IllegalArgumentException("Número de canales no soportado: $channels.")
        }
        if (dataOffset < 0L || dataSize <= 0L) {
            throw IllegalArgumentException("El archivo WAV no contiene datos de audio.")
        }

        val outFile = File(mp3Path)
        outFile.parentFile?.mkdirs()

        val rc = nativeEncodePcm16ToMp3(
            wavPath = wavPath,
            mp3Path = mp3Path,
            dataOffset = dataOffset,
            dataSize = dataSize,
            sampleRate = sampleRate,
            channels = channels,
            bitrateKbps = bitrateKbps
        )
        if (rc != 0) {
            throw IllegalStateException("Error al codificar MP3 (código $rc).")
        }
        if (!outFile.exists() || outFile.length() == 0L) {
            throw IllegalStateException("El codificador MP3 no generó salida.")
        }
    }

    private fun readTag(raf: RandomAccessFile): String {
        val b = ByteArray(4)
        raf.readFully(b)
        return String(b, Charsets.US_ASCII)
    }

    private fun readUint16Le(raf: RandomAccessFile): Int {
        val b0 = raf.readUnsignedByte()
        val b1 = raf.readUnsignedByte()
        return b0 or (b1 shl 8)
    }

    private fun readUint32Le(raf: RandomAccessFile): Long {
        val b0 = raf.readUnsignedByte().toLong()
        val b1 = raf.readUnsignedByte().toLong()
        val b2 = raf.readUnsignedByte().toLong()
        val b3 = raf.readUnsignedByte().toLong()
        return b0 or (b1 shl 8) or (b2 shl 16) or (b3 shl 24)
    }
}
