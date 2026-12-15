#include "frameforge_plugin.h"

#include <flutter/standard_method_codec.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mftransform.h>
#include <objbase.h>

#include <string>
#include <utility>
#include <vector>

#include "mf_audio_decoder.h"

namespace frameforge {

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

const EncodableValue* Find(const EncodableMap& map, const char* key) {
  const auto it = map.find(EncodableValue(key));
  if (it == map.end() || it->second.IsNull()) return nullptr;
  return &it->second;
}

int64_t GetInt(const EncodableMap& map, const char* key, int64_t fallback = 0) {
  const EncodableValue* v = Find(map, key);
  if (!v) return fallback;
  if (const auto* i = std::get_if<int32_t>(v)) return *i;
  if (const auto* l = std::get_if<int64_t>(v)) return *l;
  return fallback;
}

bool GetBool(const EncodableMap& map, const char* key, bool fallback) {
  const EncodableValue* v = Find(map, key);
  if (!v) return fallback;
  if (const auto* b = std::get_if<bool>(v)) return *b;
  return fallback;
}

std::wstring Widen(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int size = MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                                       static_cast<int>(utf8.size()), nullptr,
                                       0);
  std::wstring out(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      out.data(), size);
  return out;
}

std::string GetString(const EncodableMap& map, const char* key) {
  const EncodableValue* v = Find(map, key);
  if (!v) return std::string();
  if (const auto* s = std::get_if<std::string>(v)) return *s;
  return std::string();
}

bool HasH264Encoder() {
  MFT_REGISTER_TYPE_INFO output = {MFMediaType_Video, MFVideoFormat_H264};
  IMFActivate** activates = nullptr;
  UINT32 count = 0;
  const HRESULT hr =
      MFTEnumEx(MFT_CATEGORY_VIDEO_ENCODER, MFT_ENUM_FLAG_ALL, nullptr,
                &output, &activates, &count);
  if (FAILED(hr)) return false;
  for (UINT32 i = 0; i < count; ++i) activates[i]->Release();
  CoTaskMemFree(activates);
  return count > 0;
}

}  // namespace

// MediaThread ---------------------------------------------------------------

MediaThread::MediaThread() {
  thread_ = std::thread([this] { Run(); });
  std::unique_lock<std::mutex> lock(mutex_);
  ready_.wait(lock, [this] { return started_; });
}

MediaThread::~MediaThread() {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    stopping_ = true;
  }
  wake_.notify_one();
  if (thread_.joinable()) thread_.join();
}

void MediaThread::Post(std::function<void()> task) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    tasks_.push_back(std::move(task));
  }
  wake_.notify_one();
}

void MediaThread::Run() {
  const HRESULT com = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const HRESULT mf = MFStartup(MF_VERSION, MFSTARTUP_NOSOCKET);
  {
    std::lock_guard<std::mutex> lock(mutex_);
    mf_ready_ = SUCCEEDED(mf);
    started_ = true;
  }
  ready_.notify_all();

  for (;;) {
    std::function<void()> task;
    {
      std::unique_lock<std::mutex> lock(mutex_);
      wake_.wait(lock, [this] { return stopping_ || !tasks_.empty(); });
      // Finish queued work, such as releasing encoders, before stopping.
      if (tasks_.empty()) break;
      task = std::move(tasks_.front());
      tasks_.pop_front();
    }
    task();
  }

  if (SUCCEEDED(mf)) MFShutdown();
  if (SUCCEEDED(com)) CoUninitialize();
}

// FrameforgePlugin ------------------------------------------------------------

void FrameforgePlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows* registrar) {
  registrar->AddPlugin(std::make_unique<FrameforgePlugin>(registrar));
}

FrameforgePlugin::FrameforgePlugin(flutter::PluginRegistrarWindows* registrar)
    : registrar_(registrar),
      reply_message_(RegisterWindowMessageW(L"dev.frameforge.reply")) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      registrar->messenger(), "dev.frameforge/encoder",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleMethodCall(call, std::move(result));
  });
  window_proc_id_ = registrar_->RegisterTopLevelWindowProcDelegate(
      [this](HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
        return HandleWindowProc(hwnd, message, wparam, lparam);
      });
}

FrameforgePlugin::~FrameforgePlugin() {
  channel_->SetMethodCallHandler(nullptr);
  registrar_->UnregisterTopLevelWindowProcDelegate(window_proc_id_);
  // Release the encoders on the thread that created them; the media
  // thread's destructor runs this before it stops.
  media_.Post([this] { sessions_.clear(); });
}

std::optional<LRESULT> FrameforgePlugin::HandleWindowProc(HWND, UINT message,
                                                          WPARAM, LPARAM) {
  if (message != reply_message_) return std::nullopt;
  DrainReplies();
  return 0;
}

void FrameforgePlugin::Reply(std::function<void()> reply) {
  {
    std::lock_guard<std::mutex> lock(replies_mutex_);
    replies_.push_back(std::move(reply));
  }
  HWND window = nullptr;
  if (flutter::FlutterView* view = registrar_->GetView()) {
    window = GetAncestor(view->GetNativeWindow(), GA_ROOT);
  }
  if (window == nullptr || !PostMessageW(window, reply_message_, 0, 0)) {
    // No window to wake (a headless engine): answer from here.
    DrainReplies();
  }
}

void FrameforgePlugin::DrainReplies() {
  std::deque<std::function<void()>> ready;
  {
    std::lock_guard<std::mutex> lock(replies_mutex_);
    ready.swap(replies_);
  }
  for (auto& reply : ready) reply();
}

void FrameforgePlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<Result> unique_result) {
  std::shared_ptr<Result> result = std::move(unique_result);
  const std::string& method = call.method_name();
  static const EncodableMap kNoArgs;
  const auto* args_ptr = std::get_if<EncodableMap>(call.arguments());
  const EncodableMap& args = args_ptr ? *args_ptr : kNoArgs;

  auto fail = [this, result](std::string code, std::string message) {
    Reply([result, code, message] { result->Error(code, message); });
  };
  auto ok = [this, result](EncodableValue value) {
    Reply([result, value = std::move(value)] { result->Success(value); });
  };

  if (method == "unsupportedReason") {
    media_.Post([this, ok] {
      if (!media_.media_foundation_ready()) {
        ok(EncodableValue(std::string(
            "Media Foundation is not available. On Windows N and KN, "
            "install the Media Feature Pack.")));
      } else if (!HasH264Encoder()) {
        ok(EncodableValue(std::string(
            "Windows has no H.264 encoder. On Windows N and KN, install "
            "the Media Feature Pack.")));
      } else {
        ok(EncodableValue());
      }
    });
    return;
  }

  if (method == "start") {
    EncoderConfig config;
    config.width = static_cast<int>(GetInt(args, "width"));
    config.height = static_cast<int>(GetInt(args, "height"));
    config.fps = static_cast<int>(GetInt(args, "fps", 30));
    config.video_bitrate = static_cast<int>(GetInt(args, "videoBitrate"));
    config.keyframe_interval =
        static_cast<int>(GetInt(args, "keyframeInterval", 60));
    config.hardware = GetBool(args, "hardwareAcceleration", true);
    config.path = Widen(GetString(args, "outputPath"));
    if (const EncodableValue* audio = Find(args, "audio")) {
      if (const auto* a = std::get_if<EncodableMap>(audio)) {
        config.has_audio = true;
        config.sample_rate = static_cast<int>(GetInt(*a, "sampleRate", 48000));
        config.channels = static_cast<int>(GetInt(*a, "channels", 2));
        config.audio_bitrate = static_cast<int>(GetInt(*a, "bitrate", 128000));
      }
    }
    if (config.path.empty()) {
      fail("invalid_args", "outputPath is required.");
      return;
    }
    media_.Post([this, config, ok, fail] {
      if (!media_.media_foundation_ready()) {
        fail("unsupported", "Media Foundation is not available.");
        return;
      }
      auto encoder = std::make_unique<MfEncoder>();
      std::string code;
      std::string error;
      if (!encoder->Start(config, &code, &error)) {
        fail(code, error);
        return;
      }
      const int64_t id = next_session_++;
      sessions_[id] = std::move(encoder);
      ok(EncodableValue(id));
    });
    return;
  }

  const int64_t id = GetInt(args, "session", -1);

  if (method == "addFrame") {
    const EncodableValue* data = Find(args, "data");
    const auto* bytes = data ? std::get_if<std::vector<uint8_t>>(data) : nullptr;
    if (!bytes) {
      fail("invalid_args", "addFrame needs data.");
      return;
    }
    auto frame = std::make_shared<std::vector<uint8_t>>(*bytes);
    const int64_t index = GetInt(args, "index");
    media_.Post([this, id, frame, index, ok, fail] {
      auto it = sessions_.find(id);
      if (it == sessions_.end()) {
        fail("no_session", "The encoder session has ended.");
        return;
      }
      std::string error;
      if (!it->second->AddFrame(frame->data(), frame->size(), index, &error)) {
        fail("encoder_error", error);
        return;
      }
      ok(EncodableValue());
    });
    return;
  }

  if (method == "addAudio") {
    const EncodableValue* data = Find(args, "data");
    const auto* bytes = data ? std::get_if<std::vector<uint8_t>>(data) : nullptr;
    if (!bytes) {
      fail("invalid_args", "addAudio needs data.");
      return;
    }
    auto pcm = std::make_shared<std::vector<uint8_t>>(*bytes);
    media_.Post([this, id, pcm, ok, fail] {
      auto it = sessions_.find(id);
      if (it == sessions_.end()) {
        fail("no_session", "The encoder session has ended.");
        return;
      }
      std::string error;
      if (!it->second->AddAudio(reinterpret_cast<const int16_t*>(pcm->data()),
                                pcm->size() / 2, &error)) {
        fail("encoder_error", error);
        return;
      }
      ok(EncodableValue());
    });
    return;
  }

  if (method == "finish") {
    media_.Post([this, id, ok, fail] {
      auto it = sessions_.find(id);
      if (it == sessions_.end()) {
        fail("no_session", "The encoder session has ended.");
        return;
      }
      std::unique_ptr<MfEncoder> encoder = std::move(it->second);
      sessions_.erase(it);
      std::string error;
      if (!encoder->Finish(&error)) {
        fail("encoder_error", error);
        return;
      }
      EncodableMap out;
      out[EncodableValue("encoder")] = EncodableValue(encoder->encoder_name());
      out[EncodableValue("warnings")] = EncodableValue(EncodableList());
      ok(EncodableValue(out));
    });
    return;
  }

  if (method == "cancel") {
    media_.Post([this, id, ok] {
      auto it = sessions_.find(id);
      if (it != sessions_.end()) {
        it->second->Cancel();
        sessions_.erase(it);
      }
      ok(EncodableValue());
    });
    return;
  }

  if (method == "decodeAudio") {
    const std::wstring path = Widen(GetString(args, "path"));
    media_.Post([this, path, ok, fail] {
      if (!media_.media_foundation_ready()) {
        fail("unsupported", "Media Foundation is not available.");
        return;
      }
      DecodedAudio audio;
      std::string error;
      if (!DecodeAudioFile(path, &audio, &error)) {
        fail("decode_error", error);
        return;
      }
      EncodableMap out;
      out[EncodableValue("sampleRate")] = EncodableValue(audio.sample_rate);
      out[EncodableValue("channels")] = EncodableValue(audio.channels);
      out[EncodableValue("data")] = EncodableValue(std::move(audio.data));
      ok(EncodableValue(std::move(out)));
    });
    return;
  }

  result->NotImplemented();
}

}  // namespace frameforge
