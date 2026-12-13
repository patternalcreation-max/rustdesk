#ifndef RUNNER_RUANG_DOCK_H_
#define RUNNER_RUANG_DOCK_H_

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <windowsx.h>

#include <algorithm>
#include <array>
#include <memory>

// A local popup, visible in the ordinary monitor capture even when Flutter's
// main window is minimized. No keyboard hooks or extra remote control channel.
class RuangDock {
 public:
  explicit RuangDock(flutter::BinaryMessenger* messenger)
      : channel_(messenger, "ruang/dock", &flutter::StandardMethodCodec::GetInstance()) {
    channel_.SetMethodCallHandler(
        [this](const flutter::MethodCall<>& call,
               std::unique_ptr<flutter::MethodResult<>> result) {
          if (call.method_name() == "hide") {
            Hide();
          } else if (call.method_name() == "show") {
            if (!Show(std::get_if<flutter::EncodableList>(call.arguments()))) {
              Hide();
              result->Error("dock", "Cannot display the Ruang dock.");
              return;
            }
          } else {
            result->NotImplemented();
            return;
          }
          result->Success();
        });
  }

  ~RuangDock() {
    channel_.SetMethodCallHandler(nullptr);
    Hide();
  }

 private:
  flutter::MethodChannel<> channel_;
  HWND window_ = nullptr;
  int x_ = 0, top_ = 0, bottom_ = 0, unit_ = 0;
  int focus_ = -1, pressed_ = -1;
  bool at_top_ = false;
  bool monitor_ = false, stacked_ = false;

  void Hide() {
    if (window_) DestroyWindow(window_);
    at_top_ = false;
    pressed_ = -1;
  }

  bool Show(const flutter::EncodableList* args) {
    std::array<int, 7> values{};
    if (!args || args->size() != values.size()) return false;
    for (size_t i = 0; i < values.size(); ++i) {
      const auto* v = std::get_if<int>(&(*args)[i]);
      if (!v || *v < -1000000 || *v > 1000000) return false;
      values[i] = *v;
    }
    const auto [x, y, width, height, focus, device, stacked] = values;
    if (width < 224 || height < 96 || focus < -1 || focus > 1) return false;
    focus_ = focus;
    monitor_ = device == 0;
    stacked_ = stacked != 0;
    // Scale touch targets to the streamed area, independent of the PC's DPI.
    unit_ = std::min({std::clamp(std::min(width, height) / 14, 46, 144),
                      width / 7, height / 2});
    x_ = x + (width - 6 * unit_) / 2;
    top_ = y + unit_ / 6;
    bottom_ = y + height - unit_ - unit_ / 6;
    if (!window_) {
      WNDCLASSW wc{};
      wc.hInstance = GetModuleHandleW(nullptr);
      wc.lpszClassName = L"RustDesk.RuangDock";
      wc.lpfnWndProc = Procedure;
      wc.hCursor = LoadCursorW(nullptr, IDC_HAND);
      if (!RegisterClassW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS)
        return false;
      // Owned windows would disappear with the minimized main window.
      window_ = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
                                wc.lpszClassName, L"Ruang", WS_POPUP, x_, bottom_,
                                6 * unit_, unit_, nullptr, nullptr, wc.hInstance, this);
      if (!window_) return false;
    }
    HRGN shape = CreateRoundRectRgn(0, 0, 6 * unit_ + 1, unit_ + 1, unit_, unit_);
    if (shape && !SetWindowRgn(window_, shape, FALSE)) DeleteObject(shape);
    return Position();
  }

  bool Position() {
    if (!SetWindowPos(window_, HWND_TOPMOST, x_, at_top_ ? top_ : bottom_,
                      6 * unit_, unit_, SWP_NOACTIVATE | SWP_SHOWWINDOW))
      return false;
    InvalidateRect(window_, nullptr, FALSE);
    return true;
  }

  void Paint(HWND hwnd) const {
    PAINTSTRUCT ps{};
    HDC dc = BeginPaint(hwnd, &ps);
    const int u = unit_, pad = u / 10;
    auto old_brush = SelectObject(dc, GetStockObject(DC_BRUSH));
    auto old_pen = SelectObject(dc, GetStockObject(NULL_PEN));
    SetDCBrushColor(dc, RGB(23, 28, 40));
    Rectangle(dc, 0, 0, 6 * u + 1, u + 1);
    const int left = (focus_ == -1 ? 1 : focus_ * 2) * u;
    SetDCBrushColor(dc, RGB(132, 231, 211));
    RoundRect(dc, left + pad, pad, left + u - pad, u - pad, u, u);
    SetBkMode(dc, TRANSPARENT);
    HFONT font = CreateFontW(-u / 3, 0, 0, 0, FW_SEMIBOLD, 0, 0, 0,
                             DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, L"Segoe UI Symbol");
    auto old_font = SelectObject(dc, font);
    const wchar_t* labels[] = {L"A", L"A+B", L"B",
        monitor_ ? (stacked_ ? L"\u2194" : L"\u2195") : L"\u21BB",
        at_top_ ? L"\u2193" : L"\u2191", L"\u00D7"};
    for (int i = 0; i < 6; ++i) {
      RECT r{i * u, 0, (i + 1) * u, u};
      SetTextColor(dc, left == r.left ? RGB(13, 42, 47) : RGB(240, 244, 252));
      DrawTextW(dc, labels[i], -1, &r, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
    }
    SelectObject(dc, old_font);
    DeleteObject(font);
    SelectObject(dc, old_pen);
    SelectObject(dc, old_brush);
    EndPaint(hwnd, &ps);
  }

  void Select(int index) {
    if (index == 4) {
      at_top_ = !at_top_;
      Position();
      return;
    }
    constexpr int actions[] = {0, -1, 1, 2, 0, 3};
    channel_.InvokeMethod("select", std::make_unique<flutter::EncodableValue>(actions[index]));
  }

  static LRESULT CALLBACK Procedure(HWND hwnd, UINT msg, WPARAM w, LPARAM l) {
    if (msg == WM_NCCREATE) {
      SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(
          reinterpret_cast<CREATESTRUCTW*>(l)->lpCreateParams));
    }
    auto* dock = reinterpret_cast<RuangDock*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (dock) {
      switch (msg) {
        case WM_MOUSEACTIVATE:
          return MA_NOACTIVATE;
        case WM_PAINT:
          dock->Paint(hwnd);
          return 0;
        case WM_LBUTTONDOWN:
          dock->pressed_ = GET_X_LPARAM(l) / dock->unit_;
          return 0;
        case WM_LBUTTONUP: {
          const int index = GET_X_LPARAM(l) / dock->unit_;
          const int pressed = dock->pressed_;
          dock->pressed_ = -1;
          if (index >= 0 && index < 6 && pressed == index) dock->Select(index);
          return 0;
        }
        case WM_NCDESTROY:
          dock->window_ = nullptr;
          SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
          break;
      }
    }
    return DefWindowProcW(hwnd, msg, w, l);
  }
};

#endif  // RUNNER_RUANG_DOCK_H_
