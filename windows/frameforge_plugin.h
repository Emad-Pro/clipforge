#ifndef FLUTTER_PLUGIN_FRAMEFORGE_PLUGIN_H_
#define FLUTTER_PLUGIN_FRAMEFORGE_PLUGIN_H_

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <windows.h>

#include <condition_variable>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <thread>

#include "mf_encoder.h"

namespace frameforge {

// Runs tasks one after another on a thread with COM and Media Foundation.
class MediaThread {
 public:
  MediaThread();
  ~MediaThread();

  MediaThread(const MediaThread&) = delete;
  MediaThread& operator=(const MediaThread&) = delete;

  void Post(std::function<void()> task);

  // Whether Media Foundation started; false on Windows N without the
  // Media Feature Pack.
  bool media_foundation_ready() const { return mf_ready_; }

 private:
  void Run();

  std::mutex mutex_;
  std::condition_variable wake_;
  std::deque<std::function<void()>> tasks_;
  bool stopping_ = false;
  bool mf_ready_ = false;
  bool started_ = false;
  std::condition_variable ready_;
  std::thread thread_;
};

class FrameforgePlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

  explicit FrameforgePlugin(flutter::PluginRegistrarWindows* registrar);
  ~FrameforgePlugin() override;

  FrameforgePlugin(const FrameforgePlugin&) = delete;
  FrameforgePlugin& operator=(const FrameforgePlugin&) = delete;

 private:
  using Result = flutter::MethodResult<flutter::EncodableValue>;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<Result> result);

  std::optional<LRESULT> HandleWindowProc(HWND hwnd, UINT message,
                                          WPARAM wparam, LPARAM lparam);

  // Runs `reply` on the platform thread, where method results belong.
  void Reply(std::function<void()> reply);
  void DrainReplies();

  flutter::PluginRegistrarWindows* registrar_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  int window_proc_id_ = -1;
  UINT reply_message_ = 0;
  std::mutex replies_mutex_;
  std::deque<std::function<void()>> replies_;

  // Touched only on the media thread.
  std::map<int64_t, std::unique_ptr<MfEncoder>> sessions_;
  int64_t next_session_ = 1;

  // Last member: its destructor joins the thread before the sessions go.
  MediaThread media_;
};

}  // namespace frameforge

#endif  // FLUTTER_PLUGIN_FRAMEFORGE_PLUGIN_H_
