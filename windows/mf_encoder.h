#ifndef FLUTTER_PLUGIN_FRAMEFORGE_MF_ENCODER_H_
#define FLUTTER_PLUGIN_FRAMEFORGE_MF_ENCODER_H_

#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <windows.h>
#include <wrl/client.h>

#include <cstdint>
#include <string>
#include <vector>

namespace frameforge {

struct EncoderConfig {
  int width = 0;
  int height = 0;
  int fps = 30;
  int video_bitrate = 8000000;
  int keyframe_interval = 60;
  bool hardware = true;
  bool has_audio = false;
  int sample_rate = 48000;
  int channels = 2;
  int audio_bitrate = 128000;
  std::wstring path;
};

// Writes an H.264/AAC MP4 file with the Media Foundation sink writer.
//
// All calls must come from one thread that has initialised COM and Media
// Foundation.
class MfEncoder {
 public:
  MfEncoder() = default;
  ~MfEncoder();

  MfEncoder(const MfEncoder&) = delete;
  MfEncoder& operator=(const MfEncoder&) = delete;

  // Opens the file and the encoders. On failure, returns false and sets
  // `error` and `code`.
  bool Start(const EncoderConfig& config, std::string* code,
             std::string* error);

  bool AddFrame(const uint8_t* rgba, size_t length, int64_t index,
                std::string* error);

  bool AddAudio(const int16_t* samples, size_t count, std::string* error);

  // Writes the index of the file and closes it.
  bool Finish(std::string* error);

  // Stops and deletes the partial file.
  void Cancel();

  const std::string& encoder_name() const { return encoder_name_; }
  bool used_hardware() const { return used_hardware_; }

 private:
  HRESULT Open(bool hardware);
  void ReadEncoderName();
  int64_t FrameTime(int64_t index) const;

  EncoderConfig config_;
  Microsoft::WRL::ComPtr<IMFSinkWriter> writer_;
  DWORD video_stream_ = 0;
  DWORD audio_stream_ = 0;
  int64_t audio_frames_ = 0;
  std::vector<uint8_t> nv12_;
  std::string encoder_name_;
  bool used_hardware_ = false;
  bool finished_ = false;
};

std::string HresultMessage(HRESULT hr);

}  // namespace frameforge

#endif  // FLUTTER_PLUGIN_FRAMEFORGE_MF_ENCODER_H_
