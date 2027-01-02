#ifndef RUNNER_DSC_CNG_BRIDGE_H_
#define RUNNER_DSC_CNG_BRIDGE_H_

#include <windows.h>

#include <flutter/binary_messenger.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <atomic>
#include <functional>
#include <memory>
#include <mutex>
#include <queue>

class DscCngBridge {
 public:
  static constexpr UINT kWmDscResult = WM_APP + 101;

  DscCngBridge(flutter::BinaryMessenger* messenger, HWND hwnd);
  ~DscCngBridge();

  // Executes queued background completions on the Flutter platform thread.
  void DrainPendingResults();

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  struct SharedState {
    std::atomic<bool> alive{true};
    std::mutex mutex;
    std::queue<std::function<void()>> pending;
    HWND hwnd = nullptr;
  };

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::shared_ptr<SharedState> state_;
};

#endif  // RUNNER_DSC_CNG_BRIDGE_H_
