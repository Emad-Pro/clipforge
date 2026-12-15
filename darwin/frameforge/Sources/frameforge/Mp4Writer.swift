import AVFoundation
import Accelerate
import CoreMedia
import CoreVideo
import Foundation

/// What the Dart side asks for in `start`.
struct WriterConfig {
  let width: Int
  let height: Int
  let fps: Int32
  let videoBitrate: Int
  let keyframeInterval: Int
  let path: String
  let sampleRate: Int?
  let channels: Int
  let audioBitrate: Int

  init(_ args: [String: Any]) throws {
    func int(_ key: String, _ fallback: Int) -> Int {
      (args[key] as? NSNumber)?.intValue ?? fallback
    }
    width = int("width", 0)
    height = int("height", 0)
    fps = Int32(int("fps", 30))
    videoBitrate = int("videoBitrate", 8_000_000)
    keyframeInterval = int("keyframeInterval", 60)
    guard let path = args["outputPath"] as? String else {
      throw FrameforgeError(code: "invalid_args", message: "outputPath is required.")
    }
    self.path = path
    let audio = args["audio"] as? [String: Any]
    sampleRate = (audio?["sampleRate"] as? NSNumber)?.intValue
    channels = (audio?["channels"] as? NSNumber)?.intValue ?? 2
    audioBitrate = (audio?["bitrate"] as? NSNumber)?.intValue ?? 128_000
    if width <= 0 || height <= 0 || width % 2 != 0 || height % 2 != 0 {
      throw FrameforgeError(
        code: "invalid_args", message: "Width and height must be positive even numbers.")
    }
  }
}

/// Writes H.264 video and AAC sound into an MP4 file with AVAssetWriter.
///
/// The writer interleaves the two tracks and may refuse one of them until
/// the other catches up, so samples wait in small queues instead of
/// blocking the thread that delivers both.
final class Mp4Writer {
  let path: String
  private let config: WriterConfig
  private let writer: AVAssetWriter
  private let videoInput: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private var audioInput: AVAssetWriterInput?
  private var audioFormat: CMAudioFormatDescription?
  private var audioFrames: Int64 = 0
  private var pendingVideo: [(CVPixelBuffer, CMTime)] = []
  private var pendingAudio: [CMSampleBuffer] = []
  private var done = false

  init(config: WriterConfig) throws {
    self.config = config
    path = config.path
    let url = URL(fileURLWithPath: config.path)
    try? FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: url)
    do {
      writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    } catch {
      throw FrameforgeError(code: "io_error", message: "Could not create the file: \(error)")
    }

    let compression: [String: Any] = [
      AVVideoAverageBitRateKey: config.videoBitrate,
      AVVideoMaxKeyFrameIntervalKey: config.keyframeInterval,
      AVVideoExpectedSourceFrameRateKey: Int(config.fps),
      AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
      AVVideoAllowFrameReorderingKey: false,
    ]
    let videoSettings: [String: Any] = [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: config.width,
      AVVideoHeightKey: config.height,
      AVVideoCompressionPropertiesKey: compression,
      AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
      ],
    ]
    guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else {
      throw FrameforgeError(
        code: "unsupported_size",
        message: "This device cannot encode H.264 at \(config.width)x\(config.height).")
    }
    videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
    videoInput.expectsMediaDataInRealTime = false
    adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: videoInput,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: config.width,
        kCVPixelBufferHeightKey as String: config.height,
      ])
    writer.add(videoInput)

    if let rate = config.sampleRate {
      let audioSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: rate,
        AVNumberOfChannelsKey: config.channels,
        AVEncoderBitRateKey: config.audioBitrate,
      ]
      let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
      input.expectsMediaDataInRealTime = false
      writer.add(input)
      audioInput = input

      var description = AudioStreamBasicDescription(
        mSampleRate: Float64(rate),
        mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
        mBytesPerPacket: UInt32(config.channels * 2),
        mFramesPerPacket: 1,
        mBytesPerFrame: UInt32(config.channels * 2),
        mChannelsPerFrame: UInt32(config.channels),
        mBitsPerChannel: 16,
        mReserved: 0)
      var format: CMAudioFormatDescription?
      let status = CMAudioFormatDescriptionCreate(
        allocator: kCFAllocatorDefault, asbd: &description, layoutSize: 0, layout: nil,
        magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
      guard status == noErr, let format = format else {
        throw FrameforgeError(code: "encoder_error", message: "Could not describe the sound (\(status)).")
      }
      audioFormat = format
    }

    guard writer.startWriting() else {
      throw FrameforgeError(
        code: "encoder_error",
        message: "Could not start writing: \(writer.error?.localizedDescription ?? "unknown")")
    }
    writer.startSession(atSourceTime: .zero)
  }

  private func failure(_ what: String) -> FrameforgeError {
    FrameforgeError(
      code: "encoder_error",
      message: "\(what): \(writer.error?.localizedDescription ?? "status \(writer.status.rawValue)")")
  }

  /// Hands queued samples to the writer while it takes them.
  private func pump() throws {
    var progressed = true
    while progressed {
      progressed = false
      while let next = pendingVideo.first, videoInput.isReadyForMoreMediaData {
        if !adaptor.append(next.0, withPresentationTime: next.1) {
          throw failure("Could not encode a frame")
        }
        pendingVideo.removeFirst()
        progressed = true
      }
      if let input = audioInput {
        while let sample = pendingAudio.first, input.isReadyForMoreMediaData {
          if !input.append(sample) { throw failure("Could not encode sound") }
          pendingAudio.removeFirst()
          progressed = true
        }
      }
    }
    if writer.status == .failed { throw failure("The writer failed") }
  }

  /// Waits while `condition` holds, pumping samples, for at most 20 s.
  private func wait(while condition: () -> Bool) throws {
    let deadline = Date().addingTimeInterval(20)
    while condition() {
      try pump()
      if !condition() { return }
      if Date() > deadline {
        throw FrameforgeError(code: "encoder_error", message: "The encoder stopped taking data.")
      }
      Thread.sleep(forTimeInterval: 0.002)
    }
  }

  func addFrame(_ data: Data, index: Int64) throws {
    let expected = config.width * config.height * 4
    guard data.count == expected else {
      throw FrameforgeError(
        code: "invalid_args", message: "Frame \(index) has \(data.count) bytes; expected \(expected).")
    }
    guard let pool = adaptor.pixelBufferPool else { throw failure("No pixel buffer pool") }
    var maybeBuffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &maybeBuffer)
    guard let buffer = maybeBuffer else { throw failure("Could not allocate a frame") }

    CVPixelBufferLockBaseAddress(buffer, [])
    let status: vImage_Error = data.withUnsafeBytes { raw -> vImage_Error in
      var source = vImage_Buffer(
        data: UnsafeMutableRawPointer(mutating: raw.baseAddress!),
        height: vImagePixelCount(config.height),
        width: vImagePixelCount(config.width),
        rowBytes: config.width * 4)
      var destination = vImage_Buffer(
        data: CVPixelBufferGetBaseAddress(buffer),
        height: vImagePixelCount(config.height),
        width: vImagePixelCount(config.width),
        rowBytes: CVPixelBufferGetBytesPerRow(buffer))
      // RGBA to BGRA.
      let order: [UInt8] = [2, 1, 0, 3]
      return vImagePermuteChannels_ARGB8888(&source, &destination, order, vImage_Flags(kvImageNoFlags))
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    guard status == kvImageNoError else {
      throw FrameforgeError(code: "encoder_error", message: "Could not convert frame \(index) (\(status)).")
    }

    pendingVideo.append((buffer, CMTime(value: index, timescale: config.fps)))
    try pump()
    // Hold back only while sound is queued too; otherwise the writer may be
    // waiting for sound that is still on its way.
    try wait { pendingVideo.count > 8 && (audioInput == nil || !pendingAudio.isEmpty) }
  }

  func addAudio(_ data: Data) throws {
    guard let format = audioFormat, let rate = config.sampleRate else {
      throw FrameforgeError(code: "invalid_args", message: "The encoder has no sound track.")
    }
    let frameBytes = config.channels * 2
    let frames = data.count / frameBytes
    if frames == 0 { return }
    let length = frames * frameBytes

    var block: CMBlockBuffer?
    var status = CMBlockBufferCreateWithMemoryBlock(
      allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: length,
      blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
      dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
    guard status == noErr, let block = block else {
      throw FrameforgeError(code: "encoder_error", message: "Could not allocate sound (\(status)).")
    }
    status = data.withUnsafeBytes { raw in
      CMBlockBufferReplaceDataBytes(
        with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: length)
    }
    guard status == noErr else {
      throw FrameforgeError(code: "encoder_error", message: "Could not copy sound (\(status)).")
    }
    var sample: CMSampleBuffer?
    status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
      allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
      sampleCount: frames,
      presentationTimeStamp: CMTime(value: audioFrames, timescale: CMTimeScale(rate)),
      packetDescriptions: nil, sampleBufferOut: &sample)
    guard status == noErr, let sample = sample else {
      throw FrameforgeError(code: "encoder_error", message: "Could not wrap sound (\(status)).")
    }
    audioFrames += Int64(frames)
    pendingAudio.append(sample)
    try pump()
    try wait { pendingAudio.count > 50 && !pendingVideo.isEmpty }
  }

  func finish() throws {
    defer { done = true }
    do {
      try wait { !pendingVideo.isEmpty || !pendingAudio.isEmpty }
    } catch {
      cancel()
      throw error
    }
    videoInput.markAsFinished()
    audioInput?.markAsFinished()
    let finished = DispatchSemaphore(value: 0)
    writer.finishWriting { finished.signal() }
    finished.wait()
    if writer.status != .completed {
      try? FileManager.default.removeItem(atPath: path)
      throw failure("Could not finish the MP4 file")
    }
  }

  func cancel() {
    if done { return }
    done = true
    pendingVideo.removeAll()
    pendingAudio.removeAll()
    if writer.status == .writing { writer.cancelWriting() }
    try? FileManager.default.removeItem(atPath: path)
  }
}
