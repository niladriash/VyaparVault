#ifndef RUNNER_DSC_CNG_BRIDGE_H_
#define RUNNER_DSC_CNG_BRIDGE_H_

#include <flutter/binary_messenger.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

class DscCngBridge {
 public:
  explicit DscCngBridge(flutter::BinaryMessenger* messenger);
  ~DscCngBridge() = default;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_DSC_CNG_BRIDGE_H_
