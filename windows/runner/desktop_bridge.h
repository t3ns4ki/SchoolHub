#ifndef SCHOOLHUB_DESKTOP_BRIDGE_H_
#define SCHOOLHUB_DESKTOP_BRIDGE_H_
#include <windows.h>
#include <shellapi.h>
#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <memory>
class DesktopBridge {
 public:
  DesktopBridge(flutter::BinaryMessenger* messenger, HWND window);
  ~DesktopBridge();
  void HandleMessage(UINT message, LPARAM param);
 private:
  HWND window_;
  NOTIFYICONDATAW notification_{};
  bool tray_added_ = false;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};
#endif
