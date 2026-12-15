package dev.frameforge.frameforge

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** An error with a code that the Dart side understands. */
class FrameforgeError(val code: String, message: String) : Exception(message)

/**
 * Encodes MP4 files with MediaCodec and MediaMuxer, and decodes sound with
 * MediaExtractor.
 *
 * All media work runs on one background thread, in the order the calls
 * arrive; results go back on the main thread.
 */
class FrameforgePlugin : FlutterPlugin, MethodCallHandler {
  private lateinit var channel: MethodChannel
  private val main = Handler(Looper.getMainLooper())
  private var worker: ExecutorService? = null
  private val sessions = HashMap<Long, Mp4Encoder>()
  private var nextSession = 1L

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    worker = Executors.newSingleThreadExecutor { runnable ->
      Thread(runnable, "frameforge-encoder")
    }
    channel = MethodChannel(binding.binaryMessenger, "dev.frameforge/encoder")
    channel.setMethodCallHandler(this)
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    channel.setMethodCallHandler(null)
    worker?.execute {
      sessions.values.forEach { it.cancel() }
      sessions.clear()
    }
    worker?.shutdown()
    worker = null
  }

  private fun runOnWorker(result: Result, block: () -> Any?) {
    val executor = worker
    if (executor == null) {
      result.error("detached", "The plugin is detached from the engine.", null)
      return
    }
    executor.execute {
      try {
        val value = block()
        main.post { result.success(value) }
      } catch (e: FrameforgeError) {
        main.post { result.error(e.code, e.message, null) }
      } catch (e: Throwable) {
        val message = e.message ?: e.toString()
        main.post { result.error("encoder_error", message, null) }
      }
    }
  }

  private fun session(call: MethodCall): Mp4Encoder {
    val id = call.argument<Number>("session")?.toLong() ?: -1L
    return sessions[id] ?: throw FrameforgeError(
      "no_session", "The encoder session has ended.")
  }

  override fun onMethodCall(call: MethodCall, result: Result) {
    when (call.method) {
      "unsupportedReason" -> runOnWorker(result) {
        if (Mp4Encoder.hasAvcEncoder()) null
        else "This device has no H.264 encoder."
      }

      "start" -> {
        val config = EncoderConfig.fromArguments(call)
        runOnWorker(result) {
          val encoder = Mp4Encoder(config)
          val id = nextSession++
          sessions[id] = encoder
          id
        }
      }

      "addFrame" -> {
        val data = call.argument<ByteArray>("data")
        val index = call.argument<Number>("index")?.toLong() ?: 0L
        if (data == null) {
          result.error("invalid_args", "addFrame needs data.", null)
          return
        }
        runOnWorker(result) {
          session(call).addFrame(data, index)
          null
        }
      }

      "addAudio" -> {
        val data = call.argument<ByteArray>("data")
        if (data == null) {
          result.error("invalid_args", "addAudio needs data.", null)
          return
        }
        runOnWorker(result) {
          session(call).addAudio(data)
          null
        }
      }

      "finish" -> runOnWorker(result) {
        val id = call.argument<Number>("session")?.toLong() ?: -1L
        val encoder = sessions.remove(id) ?: throw FrameforgeError(
          "no_session", "The encoder session has ended.")
        encoder.finish()
        mapOf(
          "path" to encoder.path,
          "encoder" to encoder.encoderName,
          "warnings" to emptyList<String>(),
        )
      }

      "cancel" -> runOnWorker(result) {
        val id = call.argument<Number>("session")?.toLong() ?: -1L
        sessions.remove(id)?.cancel()
        null
      }

      "decodeAudio" -> {
        val path = call.argument<String>("path")
        if (path == null) {
          result.error("invalid_args", "decodeAudio needs a path.", null)
          return
        }
        runOnWorker(result) {
          val audio = AudioDecoder.decode(path)
          mapOf(
            "sampleRate" to audio.sampleRate,
            "channels" to audio.channels,
            "data" to audio.data,
          )
        }
      }

      else -> result.notImplemented()
    }
  }
}
