package dev.frameforge.frameforge

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecInfo.CodecCapabilities
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import io.flutter.plugin.common.MethodCall
import java.io.File
import java.nio.ByteBuffer

/** What the Dart side asks for in `start`. */
data class EncoderConfig(
  val width: Int,
  val height: Int,
  val fps: Int,
  val videoBitrate: Int,
  val keyframeInterval: Int,
  val hardware: Boolean,
  val path: String,
  val sampleRate: Int?,
  val channels: Int,
  val audioBitrate: Int,
) {
  companion object {
    fun fromArguments(call: MethodCall): EncoderConfig {
      val audio = call.argument<Map<String, Any?>>("audio")
      return EncoderConfig(
        width = call.argument<Number>("width")?.toInt() ?: 0,
        height = call.argument<Number>("height")?.toInt() ?: 0,
        fps = call.argument<Number>("fps")?.toInt() ?: 30,
        videoBitrate = call.argument<Number>("videoBitrate")?.toInt() ?: 8_000_000,
        keyframeInterval = call.argument<Number>("keyframeInterval")?.toInt() ?: 60,
        hardware = call.argument<Boolean>("hardwareAcceleration") ?: true,
        path = call.argument<String>("outputPath") ?: throw FrameforgeError(
          "invalid_args", "outputPath is required."),
        sampleRate = (audio?.get("sampleRate") as Number?)?.toInt(),
        channels = (audio?.get("channels") as Number?)?.toInt() ?: 2,
        audioBitrate = (audio?.get("bitrate") as Number?)?.toInt() ?: 128_000,
      )
    }
  }
}

/**
 * Writes H.264 video and AAC sound into an MP4 file.
 *
 * Frames arrive as RGBA and are converted to YUV 4:2:0 (BT.709, limited
 * range) into the encoder's own input images, so every encoder layout
 * works: planar, semi-planar, and any row or pixel stride.
 */
class Mp4Encoder(private val config: EncoderConfig) {
  val path: String = config.path
  var encoderName: String = "MediaCodec H.264"
    private set

  private val muxer: MediaMuxer
  private val video: MediaCodec
  private var audio: MediaCodec? = null
  private var videoTrack = -1
  private var audioTrack = -1
  private var muxerStarted = false
  private var videoDone = false
  private var audioDone = false
  private val pending = ArrayList<Pair<Boolean, Pair<ByteArray, MediaCodec.BufferInfo>>>()
  private val info = MediaCodec.BufferInfo()
  private var audioFrames = 0L
  private var lastVideoPts = 0L
  private var released = false

  // Reused rows for the colour conversion.
  private val yRow = ByteArray(config.width)

  init {
    if (config.width <= 0 || config.height <= 0 ||
      config.width % 2 != 0 || config.height % 2 != 0) {
      throw FrameforgeError("invalid_args",
        "Width and height must be positive even numbers.")
    }
    File(config.path).parentFile?.mkdirs()
    File(config.path).delete()
    muxer = MediaMuxer(config.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    try {
      video = openVideo()
      if (config.sampleRate != null) audio = openAudio(config.sampleRate)
    } catch (e: Throwable) {
      muxer.release()
      File(config.path).delete()
      throw e
    }
  }

  companion object {
    private const val MIME_AVC = MediaFormat.MIMETYPE_VIDEO_AVC
    private const val MIME_AAC = MediaFormat.MIMETYPE_AUDIO_AAC
    private const val TIMEOUT_US = 10_000L

    // BT.709, limited range, as 16.16 fixed point.
    private const val YR = 11966; private const val YG = 40254; private const val YB = 4064
    private const val UR = -6596; private const val UG = -22189; private const val UB = 28784
    private const val VR = 28784; private const val VG = -26145; private const val VB = -2639

    private fun avcEncoders(): List<MediaCodecInfo> =
      MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { codec ->
        codec.isEncoder && codec.supportedTypes.any { it.equals(MIME_AVC, true) }
      }

    fun hasAvcEncoder(): Boolean = avcEncoders().isNotEmpty()

    private fun isHardware(codec: MediaCodecInfo): Boolean =
      if (Build.VERSION.SDK_INT >= 29) codec.isHardwareAccelerated
      else !codec.name.startsWith("OMX.google.") && !codec.name.startsWith("c2.android.")
  }

  private fun openVideo(): MediaCodec {
    val candidates = avcEncoders().filter { codec ->
      val caps = codec.getCapabilitiesForType(MIME_AVC)
      caps.colorFormats.contains(CodecCapabilities.COLOR_FormatYUV420Flexible) &&
        caps.videoCapabilities.isSizeSupported(config.width, config.height)
    }.sortedBy { codec -> if (isHardware(codec) == config.hardware) 0 else 1 }
    if (candidates.isEmpty()) {
      throw FrameforgeError("unsupported_size",
        "No H.264 encoder on this device takes ${config.width}x${config.height}.")
    }
    var last: Throwable? = null
    for (codecInfo in candidates) {
      // Try High profile first, then whatever the encoder picks.
      for (high in listOf(true, false)) {
        val codec = MediaCodec.createByCodecName(codecInfo.name)
        try {
          codec.configure(videoFormat(codecInfo, high), null, null,
            MediaCodec.CONFIGURE_FLAG_ENCODE)
          codec.start()
          encoderName = codecInfo.name
          return codec
        } catch (e: Exception) {
          last = e
          codec.release()
        }
      }
    }
    throw FrameforgeError("encoder_error",
      "Could not start an H.264 encoder: ${last?.message ?: last}")
  }

  private fun videoFormat(codec: MediaCodecInfo, high: Boolean): MediaFormat {
    val format = MediaFormat.createVideoFormat(MIME_AVC, config.width, config.height)
    format.setInteger(MediaFormat.KEY_COLOR_FORMAT,
      CodecCapabilities.COLOR_FormatYUV420Flexible)
    format.setInteger(MediaFormat.KEY_BIT_RATE, config.videoBitrate)
    format.setInteger(MediaFormat.KEY_FRAME_RATE, config.fps)
    val seconds = config.keyframeInterval.toFloat() / config.fps
    if (Build.VERSION.SDK_INT >= 25) {
      format.setFloat(MediaFormat.KEY_I_FRAME_INTERVAL, seconds)
    } else {
      format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, maxOf(1, Math.round(seconds)))
    }
    if (Build.VERSION.SDK_INT >= 24) {
      format.setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
      format.setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
      format.setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
    }
    if (high) {
      val levels = codec.getCapabilitiesForType(MIME_AVC).profileLevels
      val best = levels
        .filter { it.profile == MediaCodecInfo.CodecProfileLevel.AVCProfileHigh }
        .maxByOrNull { it.level }
      if (best != null) {
        format.setInteger(MediaFormat.KEY_PROFILE, best.profile)
        format.setInteger(MediaFormat.KEY_LEVEL, best.level)
      }
    }
    return format
  }

  private fun openAudio(sampleRate: Int): MediaCodec {
    val format = MediaFormat.createAudioFormat(MIME_AAC, sampleRate, config.channels)
    format.setInteger(MediaFormat.KEY_AAC_PROFILE,
      MediaCodecInfo.CodecProfileLevel.AACObjectLC)
    format.setInteger(MediaFormat.KEY_BIT_RATE, config.audioBitrate)
    format.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 64 * 1024)
    val codec = MediaCodec.createEncoderByType(MIME_AAC)
    try {
      codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
      codec.start()
    } catch (e: Exception) {
      codec.release()
      throw FrameforgeError("encoder_error",
        "Could not start the AAC encoder: ${e.message ?: e}")
    }
    return codec
  }

  private fun frameTime(index: Long): Long =
    (index * 1_000_000L + config.fps / 2) / config.fps

  fun addFrame(rgba: ByteArray, index: Long) {
    val expected = config.width * config.height * 4
    if (rgba.size != expected) {
      throw FrameforgeError("invalid_args",
        "Frame $index has ${rgba.size} bytes; expected $expected.")
    }
    var input: Int
    while (true) {
      input = video.dequeueInputBuffer(TIMEOUT_US)
      if (input >= 0) break
      drain(video, isVideo = true, endOfStream = false)
    }
    val image = video.getInputImage(input)
      ?: throw FrameforgeError("encoder_error", "The encoder gave no input image.")
    writeYuv(rgba, image)
    lastVideoPts = frameTime(index)
    video.queueInputBuffer(input, 0, config.width * config.height * 3 / 2,
      lastVideoPts, 0)
    drain(video, isVideo = true, endOfStream = false)
  }

  private fun writeYuv(rgba: ByteArray, image: android.media.Image) {
    val w = config.width
    val h = config.height
    val planes = image.planes
    val yPlane = planes[0]
    val yBuffer = yPlane.buffer
    val yStride = yPlane.rowStride
    val yPixel = yPlane.pixelStride
    for (row in 0 until h) {
      var p = row * w * 4
      if (yPixel == 1) {
        for (col in 0 until w) {
          val r = rgba[p].toInt() and 0xFF
          val g = rgba[p + 1].toInt() and 0xFF
          val b = rgba[p + 2].toInt() and 0xFF
          yRow[col] = (((YR * r + YG * g + YB * b + 32768) shr 16) + 16).toByte()
          p += 4
        }
        yBuffer.position(row * yStride)
        yBuffer.put(yRow, 0, w)
      } else {
        for (col in 0 until w) {
          val r = rgba[p].toInt() and 0xFF
          val g = rgba[p + 1].toInt() and 0xFF
          val b = rgba[p + 2].toInt() and 0xFF
          yBuffer.put(row * yStride + col * yPixel,
            (((YR * r + YG * g + YB * b + 32768) shr 16) + 16).toByte())
          p += 4
        }
      }
    }
    val u = planes[1]
    val v = planes[2]
    val uBuffer: ByteBuffer = u.buffer
    val vBuffer: ByteBuffer = v.buffer
    for (row in 0 until h / 2) {
      val top = row * 2 * w * 4
      val bottom = top + w * 4
      for (col in 0 until w / 2) {
        val a = top + col * 8
        val c = bottom + col * 8
        val r = (rgba[a].toInt() and 0xFF) + (rgba[a + 4].toInt() and 0xFF) +
          (rgba[c].toInt() and 0xFF) + (rgba[c + 4].toInt() and 0xFF)
        val g = (rgba[a + 1].toInt() and 0xFF) + (rgba[a + 5].toInt() and 0xFF) +
          (rgba[c + 1].toInt() and 0xFF) + (rgba[c + 5].toInt() and 0xFF)
        val b = (rgba[a + 2].toInt() and 0xFF) + (rgba[a + 6].toInt() and 0xFF) +
          (rgba[c + 2].toInt() and 0xFF) + (rgba[c + 6].toInt() and 0xFF)
        val uValue = clamp(((UR * r + UG * g + UB * b + 131072) shr 18) + 128)
        val vValue = clamp(((VR * r + VG * g + VB * b + 131072) shr 18) + 128)
        uBuffer.put(row * u.rowStride + col * u.pixelStride, uValue.toByte())
        vBuffer.put(row * v.rowStride + col * v.pixelStride, vValue.toByte())
      }
    }
  }

  private fun clamp(v: Int): Int = if (v < 0) 0 else if (v > 255) 255 else v

  fun addAudio(pcm: ByteArray) {
    val codec = audio ?: throw FrameforgeError("invalid_args",
      "The encoder has no sound track.")
    val frameBytes = config.channels * 2
    var offset = 0
    while (offset < pcm.size) {
      val input = codec.dequeueInputBuffer(TIMEOUT_US)
      if (input < 0) {
        drain(codec, isVideo = false, endOfStream = false)
        continue
      }
      val buffer = codec.getInputBuffer(input)!!
      buffer.clear()
      var count = minOf(buffer.remaining(), pcm.size - offset)
      count -= count % frameBytes
      buffer.put(pcm, offset, count)
      val pts = audioFrames * 1_000_000L / (config.sampleRate ?: 48000)
      codec.queueInputBuffer(input, 0, count, pts, 0)
      audioFrames += count / frameBytes
      offset += count
      drain(codec, isVideo = false, endOfStream = false)
    }
  }

  private fun drain(codec: MediaCodec, isVideo: Boolean, endOfStream: Boolean) {
    while (true) {
      val index = codec.dequeueOutputBuffer(info, if (endOfStream) TIMEOUT_US else 0L)
      when {
        index == MediaCodec.INFO_TRY_AGAIN_LATER -> if (!endOfStream) return
        index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
          if (muxerStarted) {
            throw FrameforgeError("encoder_error", "The encoder changed format.")
          }
          if (isVideo) videoTrack = muxer.addTrack(codec.outputFormat)
          else audioTrack = muxer.addTrack(codec.outputFormat)
          startMuxerWhenReady()
        }
        index >= 0 -> {
          val buffer = codec.getOutputBuffer(index)!!
          if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) info.size = 0
          if (info.size > 0) {
            buffer.position(info.offset)
            buffer.limit(info.offset + info.size)
            write(isVideo, buffer, info)
          }
          val end = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
          codec.releaseOutputBuffer(index, false)
          if (end) {
            if (isVideo) videoDone = true else audioDone = true
            return
          }
        }
      }
    }
  }

  private fun startMuxerWhenReady() {
    if (videoTrack < 0 || (audio != null && audioTrack < 0)) return
    muxer.start()
    muxerStarted = true
    for ((isVideo, sample) in pending) {
      muxer.writeSampleData(if (isVideo) videoTrack else audioTrack,
        ByteBuffer.wrap(sample.first), sample.second)
    }
    pending.clear()
  }

  private fun write(isVideo: Boolean, buffer: ByteBuffer, info: MediaCodec.BufferInfo) {
    if (muxerStarted) {
      muxer.writeSampleData(if (isVideo) videoTrack else audioTrack, buffer, info)
      return
    }
    // The other track has no format yet: keep a copy until the muxer starts.
    val copy = ByteArray(info.size)
    buffer.get(copy)
    val copied = MediaCodec.BufferInfo()
    copied.set(0, info.size, info.presentationTimeUs, info.flags)
    pending.add(Pair(isVideo, Pair(copy, copied)))
  }

  private fun signalEnd(codec: MediaCodec, pts: Long, isVideo: Boolean) {
    while (true) {
      val input = codec.dequeueInputBuffer(TIMEOUT_US)
      if (input >= 0) {
        codec.queueInputBuffer(input, 0, 0, pts, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
        return
      }
      drain(codec, isVideo, endOfStream = false)
    }
  }

  fun finish() {
    try {
      signalEnd(video, lastVideoPts, isVideo = true)
      audio?.let { signalEnd(it, audioFrames * 1_000_000L / (config.sampleRate ?: 48000), false) }
      while (!videoDone) drain(video, isVideo = true, endOfStream = true)
      audio?.let { codec -> while (!audioDone) drain(codec, isVideo = false, endOfStream = true) }
      if (!muxerStarted) {
        throw FrameforgeError("encoder_error", "The encoder produced no output.")
      }
      muxer.stop()
    } catch (e: Throwable) {
      release()
      File(path).delete()
      throw e
    }
    release()
  }

  fun cancel() {
    release()
    File(path).delete()
  }

  private fun release() {
    if (released) return
    released = true
    try { video.stop() } catch (_: Exception) {}
    video.release()
    audio?.let {
      try { it.stop() } catch (_: Exception) {}
      it.release()
    }
    try { muxer.release() } catch (_: Exception) {}
  }
}
