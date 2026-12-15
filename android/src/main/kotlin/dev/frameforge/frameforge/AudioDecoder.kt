package dev.frameforge.frameforge

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import java.io.ByteArrayOutputStream
import java.nio.ByteOrder

/** Interleaved signed 16-bit samples, little-endian. */
class DecodedAudio(val sampleRate: Int, val channels: Int, val data: ByteArray)

/** Decodes the first sound track of a file with MediaExtractor and MediaCodec. */
object AudioDecoder {
  private const val TIMEOUT_US = 10_000L

  fun decode(path: String): DecodedAudio {
    val extractor = MediaExtractor()
    try {
      try {
        extractor.setDataSource(path)
      } catch (e: Exception) {
        throw FrameforgeError("decode_error",
          "Could not open the sound file: ${e.message ?: e}")
      }
      var track = -1
      var format: MediaFormat? = null
      for (i in 0 until extractor.trackCount) {
        val f = extractor.getTrackFormat(i)
        if (f.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true) {
          track = i
          format = f
          break
        }
      }
      if (track < 0 || format == null) {
        throw FrameforgeError("decode_error", "The file has no sound track.")
      }
      extractor.selectTrack(track)
      val mime = format.getString(MediaFormat.KEY_MIME)!!
      val codec = try {
        MediaCodec.createDecoderByType(mime)
      } catch (e: Exception) {
        throw FrameforgeError("decode_error", "This device cannot decode $mime.")
      }
      try {
        codec.configure(format, null, null, 0)
        codec.start()
        return run(extractor, codec, format)
      } finally {
        try { codec.stop() } catch (_: Exception) {}
        codec.release()
      }
    } finally {
      extractor.release()
    }
  }

  private fun run(extractor: MediaExtractor, codec: MediaCodec, input: MediaFormat): DecodedAudio {
    var sampleRate = input.getInteger(MediaFormat.KEY_SAMPLE_RATE)
    var channels = input.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
    var isFloat = false
    val out = ByteArrayOutputStream()
    val info = MediaCodec.BufferInfo()
    var inputDone = false
    while (true) {
      if (!inputDone) {
        val index = codec.dequeueInputBuffer(TIMEOUT_US)
        if (index >= 0) {
          val buffer = codec.getInputBuffer(index)!!
          val size = extractor.readSampleData(buffer, 0)
          if (size < 0) {
            codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            inputDone = true
          } else {
            codec.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
            extractor.advance()
          }
        }
      }
      val index = codec.dequeueOutputBuffer(info, TIMEOUT_US)
      if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
        val f = codec.outputFormat
        sampleRate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        isFloat = Build.VERSION.SDK_INT >= 24 &&
          f.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
          f.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
      } else if (index >= 0) {
        val buffer = codec.getOutputBuffer(index)!!
        buffer.position(info.offset)
        buffer.limit(info.offset + info.size)
        if (isFloat) {
          val floats = buffer.order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
          val bytes = ByteArray(floats.remaining() * 2)
          var i = 0
          while (floats.hasRemaining()) {
            val s = (floats.get().coerceIn(-1f, 1f) * 32767f).toInt()
            bytes[i++] = (s and 0xFF).toByte()
            bytes[i++] = ((s shr 8) and 0xFF).toByte()
          }
          out.write(bytes)
        } else {
          val bytes = ByteArray(info.size)
          buffer.get(bytes)
          out.write(bytes)
        }
        codec.releaseOutputBuffer(index, false)
        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
      }
    }
    val data = out.toByteArray()
    val frame = channels * 2
    return DecodedAudio(sampleRate, channels,
      if (data.size % frame == 0) data else data.copyOf(data.size - data.size % frame))
  }
}
