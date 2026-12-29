package com.pocketstudio.pocket_studio

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "pocket_studio/decoder"
    private val recorderChannelName = "pocket_studio/recorder"
    private val encoderChannelName = "pocket_studio/encoder"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val studioRecorder = StudioRecorder()
    private val mp3Encoder = Mp3Encoder()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "decodeToWav") {
                    val inputPath = call.argument<String>("input")
                    val outputPath = call.argument<String>("output")
                    if (inputPath.isNullOrBlank() || outputPath.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Rutas de entrada/salida vacías.", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val info = decodeAudioToWav(inputPath, outputPath)
                            mainHandler.post { result.success(info) }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.error(
                                    "DECODE_ERROR",
                                    e.message ?: "Error al decodificar el audio.",
                                    null
                                )
                            }
                        }
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, recorderChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val path = call.argument<String>("path")
                        val sampleRate = call.argument<Int>("sampleRate") ?: 44100
                        val monitor = call.argument<Boolean>("monitor") ?: false
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "Ruta de grabación vacía.", null)
                            return@setMethodCallHandler
                        }
                        executor.execute {
                            try {
                                studioRecorder.start(path, sampleRate, monitor)
                                mainHandler.post { result.success(null) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error(
                                        "RECORD_ERROR",
                                        e.message ?: "Error al iniciar la grabación.",
                                        null
                                    )
                                }
                            }
                        }
                    }
                    "stop" -> {
                        executor.execute {
                            try {
                                val path = studioRecorder.stop()
                                mainHandler.post { result.success(mapOf("path" to path)) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error(
                                        "RECORD_ERROR",
                                        e.message ?: "Error al detener la grabación.",
                                        null
                                    )
                                }
                            }
                        }
                    }
                    "setMonitor" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        studioRecorder.setMonitorEnabled(enabled)
                        result.success(null)
                    }
                    "getAmplitude" -> {
                        result.success(studioRecorder.currentLevel)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, encoderChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "encodeWavToMp3") {
                    val wavPath = call.argument<String>("wavPath")
                    val mp3Path = call.argument<String>("mp3Path")
                    val bitrateKbps = call.argument<Int>("bitrateKbps") ?: 192
                    if (wavPath.isNullOrBlank() || mp3Path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Rutas de codificación vacías.", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            mp3Encoder.encodeWavToMp3(wavPath, mp3Path, bitrateKbps)
                            mainHandler.post { result.success(mapOf("path" to mp3Path)) }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.error(
                                    "ENCODE_ERROR",
                                    e.message ?: "Error al codificar el audio a MP3.",
                                    null
                                )
                            }
                        }
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        studioRecorder.release()
        executor.shutdown()
        super.onDestroy()
    }

    private fun decodeAudioToWav(inputPath: String, outputPath: String): Map<String, Any> {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        var raf: RandomAccessFile? = null
        try {
            if (inputPath.startsWith("content://") || inputPath.startsWith("file://")) {
                extractor.setDataSource(this, Uri.parse(inputPath), null)
            } else {
                extractor.setDataSource(inputPath)
            }
            var audioTrackIndex = -1
            var inputFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    inputFormat = format
                    break
                }
            }
            if (audioTrackIndex < 0 || inputFormat == null) {
                throw IllegalArgumentException("El archivo no contiene una pista de audio.")
            }

            extractor.selectTrack(audioTrackIndex)
            val mime = inputFormat.getString(MediaFormat.KEY_MIME)
                ?: throw IllegalArgumentException("Formato MIME de audio desconocido.")

            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(inputFormat, null, null, 0)
            codec.start()

            var sampleRate = inputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = inputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var pcmEncoding = AudioFormat.ENCODING_PCM_16BIT

            val outFile = File(outputPath)
            outFile.parentFile?.mkdirs()
            raf = RandomAccessFile(outFile, "rw")
            raf.setLength(0L)
            // Reserve 44-byte RIFF/WAVE header
            raf.write(ByteArray(44))

            val bufferInfo = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var dataBytesWritten = 0L
            var scratch = ByteArray(0)
            val timeoutUs = 10_000L

            while (!outputDone) {
                if (!inputDone) {
                    val inIndex = codec.dequeueInputBuffer(timeoutUs)
                    if (inIndex >= 0) {
                        val inBuffer = codec.getInputBuffer(inIndex)
                        if (inBuffer != null) {
                            inBuffer.clear()
                            val sampleSize = extractor.readSampleData(inBuffer, 0)
                            if (sampleSize < 0) {
                                codec.queueInputBuffer(
                                    inIndex,
                                    0,
                                    0,
                                    0L,
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                )
                                inputDone = true
                            } else {
                                codec.queueInputBuffer(
                                    inIndex,
                                    0,
                                    sampleSize,
                                    extractor.sampleTime,
                                    0
                                )
                                extractor.advance()
                            }
                        }
                    }
                }

                val outIndex = codec.dequeueOutputBuffer(bufferInfo, timeoutUs)
                when {
                    outIndex >= 0 -> {
                        if (bufferInfo.size > 0) {
                            val outBuffer = codec.getOutputBuffer(outIndex)
                            if (outBuffer != null) {
                                outBuffer.position(bufferInfo.offset)
                                outBuffer.limit(bufferInfo.offset + bufferInfo.size)
                                if (pcmEncoding == AudioFormat.ENCODING_PCM_FLOAT) {
                                    val floatBuf = outBuffer.order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
                                    val sampleCount = floatBuf.remaining()
                                    val needed = sampleCount * 2
                                    if (scratch.size < needed) {
                                        scratch = ByteArray(needed)
                                    }
                                    val outShortBuf = ByteBuffer.wrap(scratch, 0, needed)
                                        .order(ByteOrder.LITTLE_ENDIAN)
                                    for (i in 0 until sampleCount) {
                                        var f = floatBuf.get()
                                        if (!f.isFinite()) f = 0f
                                        if (f > 1f) f = 1f
                                        if (f < -1f) f = -1f
                                        val s = Math.round(f * 32767f).coerceIn(-32768, 32767).toShort()
                                        outShortBuf.putShort(s)
                                    }
                                    raf.write(scratch, 0, needed)
                                    dataBytesWritten += needed
                                } else {
                                    val chunkSize = bufferInfo.size
                                    if (scratch.size < chunkSize) {
                                        scratch = ByteArray(chunkSize)
                                    }
                                    outBuffer.get(scratch, 0, chunkSize)
                                    raf.write(scratch, 0, chunkSize)
                                    dataBytesWritten += chunkSize
                                }
                            }
                        }
                        codec.releaseOutputBuffer(outIndex, false)
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            outputDone = true
                        }
                    }
                    outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val outFormat = codec.outputFormat
                        if (outFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            sampleRate = outFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (outFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            channels = outFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                            outFormat.containsKey(MediaFormat.KEY_PCM_ENCODING)
                        ) {
                            pcmEncoding = outFormat.getInteger(MediaFormat.KEY_PCM_ENCODING)
                        }
                    }
                    outIndex == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                        // Continue loop
                    }
                }
            }

            writeWavHeader(raf, dataBytesWritten, channels, sampleRate)
            return mapOf(
                "path" to outputPath,
                "sampleRate" to sampleRate,
                "channels" to channels
            )
        } finally {
            try {
                raf?.close()
            } catch (_: Exception) {
            }
            try {
                codec?.stop()
                codec?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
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
        header.putInt(16) // PCM chunk size
        header.putShort(1) // PCM format
        header.putShort(channels.toShort())
        header.putInt(sampleRate)
        header.putInt(byteRate)
        header.putShort(blockAlign)
        header.putShort(16) // bits per sample

        header.put('d'.code.toByte())
        header.put('a'.code.toByte())
        header.put('t'.code.toByte())
        header.put('a'.code.toByte())
        header.putInt(dataSize.toInt())

        raf.seek(0L)
        raf.write(header.array())
    }
}
