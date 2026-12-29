package com.pocketstudio.pocket_studio

import android.annotation.SuppressLint
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.os.Build
import android.os.Process
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.log10
import kotlin.math.sqrt

class StudioRecorder {
    @Volatile
    private var recording = false

    @Volatile
    var monitorEnabled: Boolean = false
        private set

    @Volatile
    var currentLevel: Double = 0.0
        private set

    private var recordThread: Thread? = null
    private var outputPath: String? = null
    private var activeSampleRate: Int = 44100
    private val trackLock = Any()
    private var audioTrack: AudioTrack? = null

    fun setMonitorEnabled(enabled: Boolean) {
        monitorEnabled = enabled
        if (!enabled) {
            synchronized(trackLock) {
                try {
                    audioTrack?.pause()
                    audioTrack?.flush()
                } catch (_: Exception) {
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    fun start(path: String, sampleRate: Int, monitor: Boolean) {
        if (recording) {
            stop()
        }
        outputPath = path
        activeSampleRate = sampleRate
        monitorEnabled = monitor
        currentLevel = 0.0

        val minInBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        )
        if (minInBuf <= 0) {
            throw IllegalStateException("El micrófono no soporta $sampleRate Hz mono PCM 16-bit.")
        }

        // Low-latency chunk (~5-10 ms when supported)
        val chunkShorts = 256
        val readBufferBytes = maxOf(minInBuf, chunkShorts * 2 * 2)

        val audioRecord = AudioRecord(
            MediaRecorder.AudioSource.MIC,
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            readBufferBytes
        )
        if (audioRecord.state != AudioRecord.STATE_INITIALIZED) {
            audioRecord.release()
            throw IllegalStateException("No se pudo inicializar el micrófono.")
        }

        val outFile = File(path)
        outFile.parentFile?.mkdirs()
        val raf = RandomAccessFile(outFile, "rw")
        raf.setLength(0L)
        raf.write(ByteArray(44))

        recording = true
        val thread = Thread {
            Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
            val shortBuf = ShortArray(chunkShorts)
            val byteBuf = ByteArray(chunkShorts * 2)
            val bb = ByteBuffer.wrap(byteBuf).order(ByteOrder.LITTLE_ENDIAN)
            var dataBytesWritten = 0L

            try {
                audioRecord.startRecording()
                if (monitorEnabled) {
                    ensureAndPlayMonitorTrack(sampleRate)
                }

                while (recording) {
                    val read = audioRecord.read(shortBuf, 0, chunkShorts)
                    if (read > 0) {
                        // Compute RMS and convert to normalized 0..1 from -60..0 dBFS
                        var sumSq = 0.0
                        bb.clear()
                        for (i in 0 until read) {
                            val s = shortBuf[i]
                            bb.putShort(s)
                            val d = s.toDouble()
                            sumSq += d * d
                        }
                        val rms = sqrt(sumSq / read.toDouble())
                        val level = if (rms <= 1e-6) {
                            0.0
                        } else {
                            val db = 20.0 * log10(rms / 32768.0)
                            ((db + 60.0) / 60.0).coerceIn(0.0, 1.0)
                        }
                        currentLevel = level

                        val byteCount = read * 2
                        raf.write(byteBuf, 0, byteCount)
                        dataBytesWritten += byteCount

                        if (monitorEnabled) {
                            val track = ensureAndPlayMonitorTrack(sampleRate)
                            if (track != null) {
                                track.write(byteBuf, 0, byteCount, AudioTrack.WRITE_NON_BLOCKING)
                            }
                        }
                    } else if (read < 0) {
                        break
                    }
                }
            } catch (_: Exception) {
                // Recording loop interrupted or hardware error; finalize whatever was captured.
            } finally {
                currentLevel = 0.0
                try {
                    audioRecord.stop()
                } catch (_: Exception) {
                }
                try {
                    audioRecord.release()
                } catch (_: Exception) {
                }
                releaseMonitorTrack()
                try {
                    writeWavHeader(raf, dataBytesWritten, 1, sampleRate)
                } catch (_: Exception) {
                }
                try {
                    raf.close()
                } catch (_: Exception) {
                }
            }
        }
        thread.name = "PocketStudioRecorder"
        recordThread = thread
        thread.start()
    }

    fun stop(): String? {
        recording = false
        val t = recordThread
        recordThread = null
        if (t != null) {
            try {
                t.join(2000L)
            } catch (_: InterruptedException) {
            }
        }
        val path = outputPath
        outputPath = null
        return path
    }

    fun release() {
        stop()
        releaseMonitorTrack()
    }

    private fun ensureAndPlayMonitorTrack(sampleRate: Int): AudioTrack? {
        synchronized(trackLock) {
            var track = audioTrack
            if (track == null || track.state != AudioTrack.STATE_INITIALIZED) {
                val minOutBuf = AudioTrack.getMinBufferSize(
                    sampleRate,
                    AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT
                )
                if (minOutBuf <= 0) return null

                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
                val format = AudioFormat.Builder()
                    .setSampleRate(sampleRate)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()

                val builder = AudioTrack.Builder()
                    .setAudioAttributes(attrs)
                    .setAudioFormat(format)
                    .setBufferSizeInBytes(minOutBuf)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    builder.setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                }
                track = builder.build()
                audioTrack = track
            }
            if (track.playState != AudioTrack.PLAYSTATE_PLAYING) {
                try {
                    track.play()
                } catch (_: Exception) {
                    return null
                }
            }
            return track
        }
    }

    private fun releaseMonitorTrack() {
        synchronized(trackLock) {
            val track = audioTrack
            audioTrack = null
            if (track != null) {
                try {
                    track.pause()
                    track.flush()
                    track.release()
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun writeWavHeader(
        raf: RandomAccessFile,
        dataSize: Long,
        channels: Int,
        sampleRate: Int
    ) {
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        val totalDataLen = dataSize + 36L
        val byteRate = sampleRate * channels * 2
        val blockAlign = (channels * 2).toShort()

        header.put('R'.code.toByte())
        header.put('I'.code.toByte())
        header.put('F'.code.toByte())
        header.put('F'.code.toByte())
        header.putInt(totalDataLen.toInt())
        header.put('W'.code.toByte())
        header.put('A'.code.toByte())
        header.put('V'.code.toByte())
        header.put('E'.code.toByte())

        header.put('f'.code.toByte())
        header.put('m'.code.toByte())
        header.put('t'.code.toByte())
        header.put(' '.code.toByte())
        header.putInt(16)
        header.putShort(1)
        header.putShort(channels.toShort())
        header.putInt(sampleRate)
        header.putInt(byteRate)
        header.putShort(blockAlign)
        header.putShort(16)

        header.put('d'.code.toByte())
        header.put('a'.code.toByte())
        header.put('t'.code.toByte())
        header.put('a'.code.toByte())
        header.putInt(dataSize.toInt())

        raf.seek(0L)
        raf.write(header.array())
    }
}
