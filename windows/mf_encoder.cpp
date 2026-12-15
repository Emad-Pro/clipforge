#include "mf_encoder.h"

#include <codecapi.h>
#include <mferror.h>
#include <strmif.h>

#include <algorithm>
#include <cstring>
#include <sstream>

#include "color_convert.h"

using Microsoft::WRL::ComPtr;

namespace frameforge {

namespace {

constexpr int64_t kTicksPerSecond = 10000000;  // 100 ns units

std::string Narrow(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  const int size = WideCharToMultiByte(CP_UTF8, 0, wide.data(),
                                       static_cast<int>(wide.size()), nullptr,
                                       0, nullptr, nullptr);
  std::string out(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                      out.data(), size, nullptr, nullptr);
  return out;
}

void SetBt709(IMFMediaType* type) {
  type->SetUINT32(MF_MT_VIDEO_PRIMARIES, MFVideoPrimaries_BT709);
  type->SetUINT32(MF_MT_TRANSFER_FUNCTION, MFVideoTransFunc_709);
  type->SetUINT32(MF_MT_YUV_MATRIX, MFVideoTransferMatrix_BT709);
  type->SetUINT32(MF_MT_VIDEO_NOMINAL_RANGE, MFNominalRange_16_235);
}

// The AAC encoder accepts four bitrates; pick the nearest.
UINT32 AacBytesPerSecond(int bitrate) {
  const UINT32 allowed[] = {12000, 16000, 20000, 24000};
  const UINT32 wanted = static_cast<UINT32>((std::max)(bitrate, 0) / 8);
  UINT32 best = allowed[0];
  for (UINT32 a : allowed) {
    if ((a > wanted ? a - wanted : wanted - a) <
        (best > wanted ? best - wanted : wanted - best)) {
      best = a;
    }
  }
  return best;
}

#define RETURN_IF_FAILED(expr)  \
  do {                          \
    const HRESULT hr_ = (expr); \
    if (FAILED(hr_)) return hr_; \
  } while (0)

}  // namespace

std::string HresultMessage(HRESULT hr) {
  wchar_t* text = nullptr;
  FormatMessageW(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
                     FORMAT_MESSAGE_IGNORE_INSERTS,
                 nullptr, hr, 0, reinterpret_cast<LPWSTR>(&text), 0, nullptr);
  std::wstring message = text ? text : L"";
  if (text) LocalFree(text);
  while (!message.empty() &&
         (message.back() == L'\n' || message.back() == L'\r' ||
          message.back() == L' ' || message.back() == L'.')) {
    message.pop_back();
  }
  std::ostringstream out;
  out << "0x" << std::hex << std::uppercase << static_cast<uint32_t>(hr);
  if (!message.empty()) out << " (" << Narrow(message) << ")";
  return out.str();
}

MfEncoder::~MfEncoder() {
  if (!finished_) Cancel();
}

int64_t MfEncoder::FrameTime(int64_t index) const {
  // Rounded, so that 30 fps frames land on 333333, 666667, ... and never
  // drift from the sound.
  return (index * kTicksPerSecond + config_.fps / 2) / config_.fps;
}

HRESULT MfEncoder::Open(bool hardware) {
  writer_.Reset();
  const EncoderConfig& c = config_;

  ComPtr<IMFAttributes> attributes;
  RETURN_IF_FAILED(MFCreateAttributes(&attributes, 3));
  RETURN_IF_FAILED(attributes->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS,
                                         hardware ? TRUE : FALSE));
  RETURN_IF_FAILED(attributes->SetUINT32(MF_SINK_WRITER_DISABLE_THROTTLING, TRUE));
  RETURN_IF_FAILED(attributes->SetGUID(MF_TRANSCODE_CONTAINERTYPE,
                                       MFTranscodeContainerType_MPEG4));

  DeleteFileW(c.path.c_str());
  ComPtr<IMFSinkWriter> writer;
  RETURN_IF_FAILED(MFCreateSinkWriterFromURL(c.path.c_str(), nullptr,
                                             attributes.Get(), &writer));

  // H.264 out.
  ComPtr<IMFMediaType> video_out;
  RETURN_IF_FAILED(MFCreateMediaType(&video_out));
  video_out->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  video_out->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264);
  video_out->SetUINT32(MF_MT_AVG_BITRATE, static_cast<UINT32>(c.video_bitrate));
  video_out->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
  video_out->SetUINT32(MF_MT_MPEG2_PROFILE, eAVEncH264VProfile_High);
  MFSetAttributeSize(video_out.Get(), MF_MT_FRAME_SIZE, c.width, c.height);
  MFSetAttributeRatio(video_out.Get(), MF_MT_FRAME_RATE, c.fps, 1);
  MFSetAttributeRatio(video_out.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
  SetBt709(video_out.Get());
  RETURN_IF_FAILED(writer->AddStream(video_out.Get(), &video_stream_));

  // NV12 in.
  ComPtr<IMFMediaType> video_in;
  RETURN_IF_FAILED(MFCreateMediaType(&video_in));
  video_in->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  video_in->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_NV12);
  video_in->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
  video_in->SetUINT32(MF_MT_DEFAULT_STRIDE, static_cast<UINT32>(c.width));
  video_in->SetUINT32(MF_MT_ALL_SAMPLES_INDEPENDENT, TRUE);
  MFSetAttributeSize(video_in.Get(), MF_MT_FRAME_SIZE, c.width, c.height);
  MFSetAttributeRatio(video_in.Get(), MF_MT_FRAME_RATE, c.fps, 1);
  MFSetAttributeRatio(video_in.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
  SetBt709(video_in.Get());

  ComPtr<IMFAttributes> params;
  RETURN_IF_FAILED(MFCreateAttributes(&params, 1));
  params->SetUINT32(CODECAPI_AVEncMPVGOPSize,
                    static_cast<UINT32>((std::max)(1, c.keyframe_interval)));
  RETURN_IF_FAILED(
      writer->SetInputMediaType(video_stream_, video_in.Get(), params.Get()));

  if (c.has_audio) {
    ComPtr<IMFMediaType> audio_out;
    RETURN_IF_FAILED(MFCreateMediaType(&audio_out));
    audio_out->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    audio_out->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
    audio_out->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    audio_out->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, c.sample_rate);
    audio_out->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, c.channels);
    audio_out->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND,
                         AacBytesPerSecond(c.audio_bitrate));
    audio_out->SetUINT32(MF_MT_AAC_PAYLOAD_TYPE, 0);
    audio_out->SetUINT32(MF_MT_AAC_AUDIO_PROFILE_LEVEL_INDICATION, 0x29);
    RETURN_IF_FAILED(writer->AddStream(audio_out.Get(), &audio_stream_));

    ComPtr<IMFMediaType> audio_in;
    RETURN_IF_FAILED(MFCreateMediaType(&audio_in));
    audio_in->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    audio_in->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
    audio_in->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    audio_in->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, c.sample_rate);
    audio_in->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, c.channels);
    audio_in->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, c.channels * 2);
    audio_in->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND,
                        c.sample_rate * c.channels * 2);
    RETURN_IF_FAILED(
        writer->SetInputMediaType(audio_stream_, audio_in.Get(), nullptr));
  }

  RETURN_IF_FAILED(writer->BeginWriting());
  writer_ = writer;
  used_hardware_ = hardware;
  return S_OK;
}

void MfEncoder::ReadEncoderName() {
  encoder_name_ = "Media Foundation H.264";
  ComPtr<IMFSinkWriterEx> ex;
  if (FAILED(writer_.As(&ex))) return;
  for (DWORD i = 0;; ++i) {
    GUID category;
    ComPtr<IMFTransform> transform;
    if (FAILED(ex->GetTransformForStream(video_stream_, i, &category,
                                         &transform))) {
      return;
    }
    if (category != MFT_CATEGORY_VIDEO_ENCODER) continue;
    ComPtr<IMFAttributes> attributes;
    if (SUCCEEDED(transform->GetAttributes(&attributes))) {
      wchar_t* name = nullptr;
      UINT32 length = 0;
      if (SUCCEEDED(attributes->GetAllocatedString(MFT_FRIENDLY_NAME_Attribute,
                                                   &name, &length))) {
        encoder_name_ = Narrow(name);
        CoTaskMemFree(name);
        return;
      }
    }
    encoder_name_ = used_hardware_ ? "Media Foundation H.264 (hardware)"
                                   : "Microsoft H.264 encoder (software)";
    return;
  }
}

bool MfEncoder::Start(const EncoderConfig& config, std::string* code,
                      std::string* error) {
  config_ = config;
  if (config.width <= 0 || config.height <= 0 || config.width % 2 != 0 ||
      config.height % 2 != 0) {
    *code = "invalid_args";
    *error = "Width and height must be positive even numbers.";
    return false;
  }
  // A GPU encoder may refuse a size or format: fall back to software.
  HRESULT hr = config.hardware ? Open(true) : E_FAIL;
  if (FAILED(hr)) hr = Open(false);
  if (FAILED(hr)) {
    writer_.Reset();
    DeleteFileW(config.path.c_str());
    *code = hr == MF_E_INVALIDMEDIATYPE || hr == MF_E_TOPO_CODEC_NOT_FOUND
                ? "unsupported_size"
                : "encoder_error";
    *error = "Could not start the H.264 encoder for " +
             std::to_string(config.width) + "x" +
             std::to_string(config.height) + ": " + HresultMessage(hr);
    return false;
  }
  ReadEncoderName();
  nv12_.resize(static_cast<size_t>(config.width) * config.height * 3 / 2);
  return true;
}

bool MfEncoder::AddFrame(const uint8_t* rgba, size_t length, int64_t index,
                         std::string* error) {
  const EncoderConfig& c = config_;
  const size_t expected = static_cast<size_t>(c.width) * c.height * 4;
  if (!writer_) {
    *error = "The encoder is not running.";
    return false;
  }
  if (length != expected) {
    *error = "Frame " + std::to_string(index) + " has " +
             std::to_string(length) + " bytes; expected " +
             std::to_string(expected) + ".";
    return false;
  }
  const DWORD size = static_cast<DWORD>(nv12_.size());
  ComPtr<IMFMediaBuffer> buffer;
  HRESULT hr = MFCreateMemoryBuffer(size, &buffer);
  BYTE* data = nullptr;
  if (SUCCEEDED(hr)) hr = buffer->Lock(&data, nullptr, nullptr);
  if (SUCCEEDED(hr)) {
    RgbaToNv12(rgba, c.width, c.height, data,
               data + static_cast<size_t>(c.width) * c.height);
    buffer->Unlock();
    hr = buffer->SetCurrentLength(size);
  }
  ComPtr<IMFSample> sample;
  if (SUCCEEDED(hr)) hr = MFCreateSample(&sample);
  if (SUCCEEDED(hr)) hr = sample->AddBuffer(buffer.Get());
  if (SUCCEEDED(hr)) {
    const int64_t start = FrameTime(index);
    sample->SetSampleTime(start);
    sample->SetSampleDuration(FrameTime(index + 1) - start);
    hr = writer_->WriteSample(video_stream_, sample.Get());
  }
  if (FAILED(hr)) {
    *error = "Could not encode frame " + std::to_string(index) + ": " +
             HresultMessage(hr);
    return false;
  }
  return true;
}

bool MfEncoder::AddAudio(const int16_t* samples, size_t count,
                         std::string* error) {
  const EncoderConfig& c = config_;
  if (!writer_ || !c.has_audio) {
    *error = "The encoder has no sound track.";
    return false;
  }
  if (count == 0) return true;
  const DWORD bytes = static_cast<DWORD>(count * sizeof(int16_t));
  ComPtr<IMFMediaBuffer> buffer;
  HRESULT hr = MFCreateMemoryBuffer(bytes, &buffer);
  BYTE* data = nullptr;
  if (SUCCEEDED(hr)) hr = buffer->Lock(&data, nullptr, nullptr);
  if (SUCCEEDED(hr)) {
    std::memcpy(data, samples, bytes);
    buffer->Unlock();
    hr = buffer->SetCurrentLength(bytes);
  }
  ComPtr<IMFSample> sample;
  if (SUCCEEDED(hr)) hr = MFCreateSample(&sample);
  if (SUCCEEDED(hr)) hr = sample->AddBuffer(buffer.Get());
  if (SUCCEEDED(hr)) {
    const int64_t frames = static_cast<int64_t>(count) / c.channels;
    const int64_t start = audio_frames_ * kTicksPerSecond / c.sample_rate;
    const int64_t end =
        (audio_frames_ + frames) * kTicksPerSecond / c.sample_rate;
    sample->SetSampleTime(start);
    sample->SetSampleDuration(end - start);
    hr = writer_->WriteSample(audio_stream_, sample.Get());
    audio_frames_ += frames;
  }
  if (FAILED(hr)) {
    *error = "Could not encode sound: " + HresultMessage(hr);
    return false;
  }
  return true;
}

bool MfEncoder::Finish(std::string* error) {
  if (!writer_) {
    *error = "The encoder is not running.";
    return false;
  }
  const HRESULT hr = writer_->Finalize();
  writer_.Reset();
  finished_ = true;
  if (FAILED(hr)) {
    DeleteFileW(config_.path.c_str());
    *error = "Could not finish the MP4 file: " + HresultMessage(hr);
    return false;
  }
  return true;
}

void MfEncoder::Cancel() {
  finished_ = true;
  if (writer_) {
    writer_.Reset();
    DeleteFileW(config_.path.c_str());
  }
}

}  // namespace frameforge
