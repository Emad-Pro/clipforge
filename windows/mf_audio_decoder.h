#ifndef FLUTTER_PLUGIN_FRAMEFORGE_MF_AUDIO_DECODER_H_
#define FLUTTER_PLUGIN_FRAMEFORGE_MF_AUDIO_DECODER_H_

#include <cstdint>
#include <string>
#include <vector>

namespace frameforge {

struct DecodedAudio {
  int sample_rate = 0;
  int channels = 0;
  // Interleaved signed 16-bit samples, stored as bytes for the channel.
  std::vector<uint8_t> data;
};

// Decodes the first sound track of a file (MP3, AAC, M4A, MP4, WAV, FLAC,
// WMA) with the Media Foundation source reader. Must run on a thread that
// has initialised COM and Media Foundation.
bool DecodeAudioFile(const std::wstring& path, DecodedAudio* out,
                     std::string* error);

}  // namespace frameforge

#endif  // FLUTTER_PLUGIN_FRAMEFORGE_MF_AUDIO_DECODER_H_
