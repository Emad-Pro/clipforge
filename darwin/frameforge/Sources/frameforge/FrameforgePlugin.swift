import Foundation

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

/// An error with a code that the Dart side understands.
struct FrameforgeError: Error {
  let code: String
  let message: String
}

/// Encodes MP4 files with AVAssetWriter and decodes sound with
/// AVAssetReader.
///
/// All media work runs on one serial queue, in the order the calls arrive;
/// results go back on the main queue.
public class FrameforgePlugin: NSObject, FlutterPlugin {
  private let queue = DispatchQueue(label: "dev.frameforge.encoder", qos: .userInitiated)
  private var sessions: [Int64: Mp4Writer] = [:]
  private var nextSession: Int64 = 1

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    let channel = FlutterMethodChannel(name: "dev.frameforge/encoder", binaryMessenger: messenger)
    let instance = FrameforgePlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    queue.async {
      for writer in self.sessions.values { writer.cancel() }
      self.sessions.removeAll()
    }
  }

  private func work(_ result: @escaping FlutterResult, _ block: @escaping () throws -> Any?) {
    queue.async {
      do {
        let value = try block()
        DispatchQueue.main.async { result(value) }
      } catch let error as FrameforgeError {
        DispatchQueue.main.async {
          result(FlutterError(code: error.code, message: error.message, details: nil))
        }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "encoder_error", message: "\(error)", details: nil))
        }
      }
    }
  }

  private func session(_ args: [String: Any]) throws -> Mp4Writer {
    let id = (args["session"] as? NSNumber)?.int64Value ?? -1
    guard let writer = sessions[id] else {
      throw FrameforgeError(code: "no_session", message: "The encoder session has ended.")
    }
    return writer
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "unsupportedReason":
      result(nil)

    case "start":
      work(result) {
        let writer = try Mp4Writer(config: try WriterConfig(args))
        let id = self.nextSession
        self.nextSession += 1
        self.sessions[id] = writer
        return NSNumber(value: id)
      }

    case "addFrame":
      guard let data = (args["data"] as? FlutterStandardTypedData)?.data else {
        result(FlutterError(code: "invalid_args", message: "addFrame needs data.", details: nil))
        return
      }
      let index = (args["index"] as? NSNumber)?.int64Value ?? 0
      work(result) {
        try self.session(args).addFrame(data, index: index)
        return nil
      }

    case "addAudio":
      guard let data = (args["data"] as? FlutterStandardTypedData)?.data else {
        result(FlutterError(code: "invalid_args", message: "addAudio needs data.", details: nil))
        return
      }
      work(result) {
        try self.session(args).addAudio(data)
        return nil
      }

    case "finish":
      work(result) {
        let writer = try self.session(args)
        let id = (args["session"] as? NSNumber)?.int64Value ?? -1
        self.sessions.removeValue(forKey: id)
        try writer.finish()
        return [
          "path": writer.path,
          "encoder": "AVAssetWriter H.264",
          "warnings": [String](),
        ] as [String: Any]
      }

    case "cancel":
      work(result) {
        let id = (args["session"] as? NSNumber)?.int64Value ?? -1
        self.sessions.removeValue(forKey: id)?.cancel()
        return nil
      }

    case "decodeAudio":
      guard let path = args["path"] as? String else {
        result(FlutterError(code: "invalid_args", message: "decodeAudio needs a path.", details: nil))
        return
      }
      work(result) {
        let audio = try AudioDecoder.decode(path: path)
        return [
          "sampleRate": audio.sampleRate,
          "channels": audio.channels,
          "data": FlutterStandardTypedData(bytes: audio.data),
        ] as [String: Any]
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
