#include "mf_audio_decoder.h"

#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <windows.h>
#include <wrl/client.h>

#include "mf_encoder.h"

using Microsoft::WRL::ComPtr;

namespace frameforge {

bool DecodeAudioFile(const std::wstring& path, DecodedAudio* out,
                     std::string* error) {
  const DWORD stream = static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
  ComPtr<IMFSourceReader> reader;
  HRESULT hr = MFCreateSourceReaderFromURL(path.c_str(), nullptr, &reader);
  if (FAILED(hr)) {
    *error = "Could not open the sound file: " + HresultMessage(hr);
    return false;
  }
  reader->SetStreamSelection(
      static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS), FALSE);
  hr = reader->SetStreamSelection(stream, TRUE);
  if (FAILED(hr)) {
    *error = "The file has no sound track.";
    return false;
  }

  ComPtr<IMFMediaType> wanted;
  hr = MFCreateMediaType(&wanted);
  if (SUCCEEDED(hr)) hr = wanted->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  if (SUCCEEDED(hr)) hr = wanted->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
  if (SUCCEEDED(hr)) hr = wanted->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
  if (SUCCEEDED(hr)) hr = reader->SetCurrentMediaType(stream, nullptr, wanted.Get());
  if (FAILED(hr)) {
    *error = "Windows has no decoder for this sound: " + HresultMessage(hr);
    return false;
  }

  ComPtr<IMFMediaType> actual;
  hr = reader->GetCurrentMediaType(stream, &actual);
  UINT32 rate = 0;
  UINT32 channels = 0;
  UINT32 bits = 0;
  if (SUCCEEDED(hr)) {
    actual->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &rate);
    actual->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &channels);
    actual->GetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, &bits);
  }
  if (FAILED(hr) || rate == 0 || channels == 0 || bits != 16) {
    *error = "The decoder gave an unexpected sound format.";
    return false;
  }
  out->sample_rate = static_cast<int>(rate);
  out->channels = static_cast<int>(channels);
  out->data.clear();

  for (;;) {
    DWORD flags = 0;
    ComPtr<IMFSample> sample;
    hr = reader->ReadSample(stream, 0, nullptr, &flags, nullptr, &sample);
    if (FAILED(hr)) {
      *error = "Could not decode the sound: " + HresultMessage(hr);
      return false;
    }
    if (sample) {
      ComPtr<IMFMediaBuffer> buffer;
      hr = sample->ConvertToContiguousBuffer(&buffer);
      BYTE* data = nullptr;
      DWORD length = 0;
      if (SUCCEEDED(hr)) hr = buffer->Lock(&data, nullptr, &length);
      if (SUCCEEDED(hr)) {
        out->data.insert(out->data.end(), data, data + length);
        buffer->Unlock();
      }
    }
    if (flags & MF_SOURCE_READERF_ENDOFSTREAM) break;
  }
  // Drop a trailing partial sample frame.
  out->data.resize(out->data.size() - out->data.size() % (channels * 2));
  return true;
}

}  // namespace frameforge
