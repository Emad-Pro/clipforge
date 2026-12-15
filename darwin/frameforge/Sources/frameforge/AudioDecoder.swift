import AVFoundation
import CoreMedia
import Foundation

/// Interleaved signed 16-bit samples, little-endian.
struct DecodedAudio {
  let sampleRate: Int
  let channels: Int
  let data: Data
}

/// Decodes the first sound track of a file with AVAssetReader.
enum AudioDecoder {
  static func decode(path: String) throws -> DecodedAudio {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let track = asset.tracks(withMediaType: .audio).first else {
      throw FrameforgeError(code: "decode_error", message: "The file has no sound track.")
    }
    let reader: AVAssetReader
    do {
      reader = try AVAssetReader(asset: asset)
    } catch {
      throw FrameforgeError(code: "decode_error", message: "Could not open the sound file: \(error)")
    }
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ])
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else {
      throw FrameforgeError(code: "decode_error", message: "This sound cannot be decoded.")
    }
    reader.add(output)
    guard reader.startReading() else {
      throw FrameforgeError(
        code: "decode_error",
        message: "Could not decode the sound: \(reader.error?.localizedDescription ?? "unknown")")
    }

    var data = Data()
    var sampleRate = 0
    var channels = 0
    while let sample = output.copyNextSampleBuffer() {
      if sampleRate == 0, let format = CMSampleBufferGetFormatDescription(sample),
        let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee
      {
        sampleRate = Int(asbd.mSampleRate)
        channels = Int(asbd.mChannelsPerFrame)
      }
      guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
      let length = CMBlockBufferGetDataLength(block)
      var chunk = Data(count: length)
      let status = chunk.withUnsafeMutableBytes { raw in
        CMBlockBufferCopyDataBytes(
          block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
      }
      if status == noErr { data.append(chunk) }
    }
    if reader.status == .failed {
      throw FrameforgeError(
        code: "decode_error",
        message: "Could not decode the sound: \(reader.error?.localizedDescription ?? "unknown")")
    }
    guard sampleRate > 0, channels > 0 else {
      throw FrameforgeError(code: "decode_error", message: "The sound track is empty.")
    }
    let frameBytes = channels * 2
    if data.count % frameBytes != 0 {
      data = data.prefix(data.count - data.count % frameBytes)
    }
    return DecodedAudio(sampleRate: sampleRate, channels: channels, data: data)
  }
}
