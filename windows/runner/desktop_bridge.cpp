#include "desktop_bridge.h"
#include <dwmapi.h>
#include <shobjidl.h>
#include <shlobj.h>
#include <wincred.h>
#include <aclapi.h>
#include <sddl.h>
#include <vector>
#include <wrl/client.h>
#include <flutter/standard_method_codec.h>
#include <algorithm>
#include <cwchar>
#include <string>
#include <variant>
#include "resource.h"

namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
constexpr wchar_t kId[] = L"io.github.t3ns4ki.SchoolHub";
constexpr wchar_t kCredential[] = L"io.github.t3ns4ki.SchoolHub/access-token";
constexpr UINT kTrayMessage = WM_APP + 17;
std::wstring Wide(const std::string& value) {
  if (value.empty()) return {};
  int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(), static_cast<int>(value.size()), nullptr, 0);
  if (!count) return {};
  std::wstring result(static_cast<size_t>(count), L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(), static_cast<int>(value.size()), result.data(), count);
  return result;
}
std::string Utf8(const wchar_t* value) {
  if (!value || !*value) return {};
  int count = WideCharToMultiByte(CP_UTF8, 0, value, -1, nullptr, 0, nullptr, nullptr);
  if (count <= 1) return {};
  std::string result(static_cast<size_t>(count), '\0');
  if (!WideCharToMultiByte(CP_UTF8, 0, value, -1, result.data(), count, nullptr, nullptr)) return {};
  result.pop_back();
  return result;
}
const Value* Argument(const flutter::MethodCall<Value>& call, const char* key) {
  if (!call.arguments()) return nullptr;
  const auto* map = std::get_if<Map>(call.arguments());
  if (!map) return nullptr;
  auto it = map->find(Value(key));
  return it == map->end() ? nullptr : &it->second;
}
std::string Text(const flutter::MethodCall<Value>& call, const char* key) {
  const auto* value = Argument(call, key);
  const auto* text = value ? std::get_if<std::string>(value) : nullptr;
  return text ? *text : "";
}
bool Flag(const flutter::MethodCall<Value>& call, const char* key) {
  const auto* value = Argument(call, key);
  const auto* flag = value ? std::get_if<bool>(value) : nullptr;
  return flag && *flag;
}
bool ProtectPrivatePath(const std::wstring& input) {
  PWSTR local = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local)) || !local) return false;
  const std::wstring root = std::wstring(local) + L"\\io.github.t3ns4ki.SchoolHub";
  CoTaskMemFree(local);
  std::vector<wchar_t> resolved(32768);
  DWORD length = GetFullPathNameW(input.c_str(), static_cast<DWORD>(resolved.size()), resolved.data(), nullptr);
  if (!length || length >= resolved.size()) return false;
  const std::wstring path(resolved.data(), length);
  if (path.size() < root.size() || CompareStringOrdinal(path.data(), static_cast<int>(root.size()), root.data(), static_cast<int>(root.size()), TRUE) != CSTR_EQUAL ||
      (path.size() > root.size() && path[root.size()] != L'\\')) return false;
  const DWORD attributes = GetFileAttributesW(path.c_str());
  if (attributes == INVALID_FILE_ATTRIBUTES || (attributes & FILE_ATTRIBUTE_REPARSE_POINT)) return false;
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return false;
  DWORD size = 0; GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  std::vector<BYTE> data(size);
  const BOOL read = GetTokenInformation(token, TokenUser, data.data(), size, &size);
  CloseHandle(token); if (!read) return false;
  LPWSTR sid = nullptr;
  if (!ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(data.data())->User.Sid, &sid)) return false;
  const std::wstring inheritance = (attributes & FILE_ATTRIBUTE_DIRECTORY) ? L"OICI" : L"";
  const std::wstring descriptor = L"D:P(A;" + inheritance + L";FA;;;SY)(A;" + inheritance + L";FA;;;" + sid + L")";
  LocalFree(sid);
  PSECURITY_DESCRIPTOR security = nullptr;
  if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(descriptor.c_str(), SDDL_REVISION_1, &security, nullptr)) return false;
  PACL acl = nullptr; BOOL present = FALSE, defaulted = FALSE;
  const BOOL valid = GetSecurityDescriptorDacl(security, &present, &acl, &defaulted);
  const DWORD result = valid && present ? SetNamedSecurityInfoW(const_cast<wchar_t*>(path.c_str()), SE_FILE_OBJECT,
      DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION, nullptr, nullptr, acl, nullptr) : ERROR_INVALID_SECURITY_DESCR;
  LocalFree(security); return result == ERROR_SUCCESS;
}
Map Appearance() {
  Map result;
  DWORD light = 1, bytes = static_cast<DWORD>(sizeof(light));
  if (RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", L"AppsUseLightTheme", RRF_RT_REG_DWORD, nullptr, &light, &bytes) == ERROR_SUCCESS) {
    result[Value("dark")] = Value(light == 0);
  }
  DWORD accent = 0; BOOL opaque = FALSE;
  if (SUCCEEDED(DwmGetColorizationColor(&accent, &opaque))) {
    result[Value("accent")] = Value(static_cast<int64_t>(accent | 0xff000000u));
  }
  return result;
}
}

DesktopBridge::DesktopBridge(flutter::BinaryMessenger* messenger, HWND window) : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<Value>>(messenger,
      "io.github.t3ns4ki.SchoolHub/desktop", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const flutter::MethodCall<Value>& call, std::unique_ptr<flutter::MethodResult<Value>> result) {
    const auto& name = call.method_name();
    if (name == "dataDirectory") {
      PWSTR local = nullptr;
      HRESULT hr = SHGetKnownFolderPath(FOLDERID_LocalAppData, KF_FLAG_CREATE, nullptr, &local);
      if (FAILED(hr) || !local) {
        result->Error("STORAGE", "Could not locate the current user's local application data");
        return;
      }
      std::wstring path = std::wstring(local) + L"\\io.github.t3ns4ki.SchoolHub";
      CoTaskMemFree(local);
      if (!CreateDirectoryW(path.c_str(), nullptr) && GetLastError() != ERROR_ALREADY_EXISTS) {
        result->Error("STORAGE", "Could not create SchoolHub data in the current user's profile");
        return;
      }
      DWORD attributes = GetFileAttributesW(path.c_str());
      if (attributes == INVALID_FILE_ATTRIBUTES || !(attributes & FILE_ATTRIBUTE_DIRECTORY)) {
        result->Error("STORAGE", "SchoolHub data path is not a directory");
        return;
      }
      result->Success(Value(Utf8(path.c_str())));
      return;
    }
    if (name == "protectPrivatePath") {
      if (ProtectPrivatePath(Wide(Text(call, "path")))) result->Success();
      else result->Error("PRIVATE_PATH", "Could not protect the application file");
      return;
    }
    if (name == "composeEmail") {
      const auto uri = Text(call, "uri");
      if (uri.rfind("mailto:", 0) != 0 || uri.size() > 24000 ||
          std::any_of(uri.begin(), uri.end(), [](unsigned char c) { return c < 32 || c == 127; })) {
        result->Error("MAIL_URI", "Invalid mail request"); return;
      }
      const auto wide = Wide(uri);
      const auto status = reinterpret_cast<INT_PTR>(ShellExecuteW(window_, L"open", wide.c_str(), nullptr, nullptr, SW_SHOWNORMAL));
      if (status <= 32) result->Error("MAIL_UNAVAILABLE", "No mail application is available"); else result->Success();
      return;
    }
    if (name == "appearance") { result->Success(Value(Appearance())); return; }
    if (name == "iconInfo") {
      flutter::EncodableList sizes;
      HICON icon = reinterpret_cast<HICON>(GetClassLongPtrW(window_, GCLP_HICON));
      ICONINFO info{};
      if (icon && GetIconInfo(icon, &info)) {
        BITMAP bitmap{};
        if (GetObjectW(info.hbmColor ? info.hbmColor : info.hbmMask, static_cast<int>(sizeof(bitmap)), &bitmap)) sizes.emplace_back(static_cast<int32_t>(bitmap.bmWidth));
        if (info.hbmColor) DeleteObject(info.hbmColor);
        if (info.hbmMask) DeleteObject(info.hbmMask);
      }
      PWSTR app_id = nullptr;
      std::string id;
      if (SUCCEEDED(GetCurrentProcessExplicitAppUserModelID(&app_id))) { id = Utf8(app_id); CoTaskMemFree(app_id); }
      result->Success(Value(Map{{Value("name"), Value(id)}, {Value("sizes"), Value(sizes)}})); return;
    }
    if (name == "choose") {
      const bool save = Flag(call, "save"), image = Flag(call, "image");
      Microsoft::WRL::ComPtr<IFileDialog> dialog;
      HRESULT hr = CoCreateInstance(save ? CLSID_FileSaveDialog : CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(dialog.GetAddressOf()));
      if (FAILED(hr)) { result->Error("FILE_PICKER", "Could not open the Windows file picker"); return; }
      FILEOPENDIALOGOPTIONS options = FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST;
      options |= save ? FOS_OVERWRITEPROMPT : FOS_FILEMUSTEXIST;
      dialog->SetOptions(options);
      const COMDLG_FILTERSPEC images[] = {{L"Images", L"*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.gif"}};
      const COMDLG_FILTERSPEC json[] = {{L"SchoolHub JSON", L"*.json"}};
      dialog->SetFileTypes(1, image ? images : json);
      if (save) { dialog->SetFileName(L"schoolhub-personal.json"); dialog->SetDefaultExtension(L"json"); }
      hr = dialog->Show(window_);
      if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) { result->Success(); return; }
      if (FAILED(hr)) { result->Error("FILE_PICKER", "Windows file selection failed"); return; }
      Microsoft::WRL::ComPtr<IShellItem> item;
      PWSTR path = nullptr;
      if (FAILED(dialog->GetResult(item.GetAddressOf())) || FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) { result->Error("FILE_PICKER", "No local file path was returned"); return; }
      std::string selected = Utf8(path); CoTaskMemFree(path); result->Success(Value(selected)); return;
    }
    if (name == "open") {
      const std::string uri = Text(call, "uri");
      if (uri.rfind("https://", 0) != 0) { result->Error("URI", "Only HTTPS links may be opened"); return; }
      const auto wide = Wide(uri);
      const auto status = reinterpret_cast<INT_PTR>(ShellExecuteW(window_, L"open", wide.c_str(), nullptr, nullptr, SW_SHOWNORMAL));
      if (status <= 32) result->Error("OPEN_URI", "Windows could not open the link"); else result->Success();
      return;
    }
    if (name == "clearNotifications") {
      if (tray_added_) Shell_NotifyIconW(NIM_DELETE, &notification_);
      tray_added_ = false;
      notification_ = {};
      result->Success(); return;
    }
    if (name == "notify") {
      if (!tray_added_) {
        notification_.cbSize = static_cast<DWORD>(sizeof(notification_)); notification_.hWnd = window_; notification_.uID = 1;
        notification_.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
        notification_.uCallbackMessage = kTrayMessage;
        notification_.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
        wcscpy_s(notification_.szTip, L"SchoolHub");
        tray_added_ = Shell_NotifyIconW(NIM_ADD, &notification_) != FALSE;
      }
      if (!tray_added_) { result->Error("NOTIFY", "Windows notification area is unavailable"); return; }
      const auto title = Wide(Text(call, "title")), body = Wide(Text(call, "body"));
      wcsncpy_s(notification_.szInfoTitle, title.c_str(), _TRUNCATE);
      wcsncpy_s(notification_.szInfo, body.c_str(), _TRUNCATE);
      notification_.uFlags = NIF_INFO; notification_.dwInfoFlags = NIIF_INFO;
      if (Shell_NotifyIconW(NIM_MODIFY, &notification_)) result->Success(); else result->Error("NOTIFY", "Windows rejected the notification request");
      return;
    }
    if (name == "secretWrite") {
      const wchar_t* item = Text(call, "slot") == "data-key" ? L"io.github.t3ns4ki.SchoolHub/data-key/v1" : kCredential;
      const auto token = Text(call, "token");
      if (token.empty() || token.size() > CRED_MAX_CREDENTIAL_BLOB_SIZE) { result->Error("TOKEN", "Token is empty or exceeds the Windows Credential Manager limit"); return; }
      CREDENTIALW credential{};
      credential.Type = CRED_TYPE_GENERIC; credential.TargetName = const_cast<wchar_t*>(item);
      credential.UserName = const_cast<wchar_t*>(kId); credential.Persist = CRED_PERSIST_LOCAL_MACHINE;
      credential.CredentialBlobSize = static_cast<DWORD>(token.size());
      credential.CredentialBlob = reinterpret_cast<LPBYTE>(const_cast<char*>(token.data()));
      if (CredWriteW(&credential, 0)) result->Success(); else result->Error("SECRET_STORE", "Windows Credential Manager could not save the token");
      return;
    }
    if (name == "secretRead") {
      const wchar_t* item = Text(call, "slot") == "data-key" ? L"io.github.t3ns4ki.SchoolHub/data-key/v1" : kCredential;
      PCREDENTIALW credential = nullptr;
      if (!CredReadW(item, CRED_TYPE_GENERIC, 0, &credential)) {
        if (GetLastError() == ERROR_NOT_FOUND) result->Success(); else result->Error("SECRET_READ", "Windows Credential Manager could not read the token");
        return;
      }
      if (!credential->CredentialBlob || credential->CredentialBlobSize == 0) { CredFree(credential); result->Success(); return; }
      std::string token(reinterpret_cast<char*>(credential->CredentialBlob), credential->CredentialBlobSize);
      CredFree(credential); result->Success(Value(token)); return;
    }
    if (name == "secretClear") {
      const wchar_t* item = Text(call, "slot") == "data-key" ? L"io.github.t3ns4ki.SchoolHub/data-key/v1" : kCredential;
      if (CredDeleteW(item, CRED_TYPE_GENERIC, 0) || GetLastError() == ERROR_NOT_FOUND) result->Success(); else result->Error("SECRET_CLEAR", "Windows Credential Manager could not delete the token");
      return;
    }
    result->NotImplemented();
  });
}
DesktopBridge::~DesktopBridge() { if (tray_added_) Shell_NotifyIconW(NIM_DELETE, &notification_); }
void DesktopBridge::HandleMessage(UINT message, LPARAM param) {
  if (message == WM_SETTINGCHANGE || message == WM_DWMCOLORIZATIONCOLORCHANGED) channel_->InvokeMethod("appearanceChanged", nullptr);
  if (message == kTrayMessage && (LOWORD(param) == WM_LBUTTONUP || LOWORD(param) == NIN_BALLOONUSERCLICK)) { ShowWindow(window_, SW_RESTORE); SetForegroundWindow(window_); }
}
