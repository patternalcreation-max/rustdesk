#ifndef RUNNER_RUANG_DOCK_H_
#define RUNNER_RUANG_DOCK_H_

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <windowsx.h>

#include <algorithm>
#include <array>
#include <memory>
#include <string>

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
  int center_ = 0, top_ = 0, bottom_ = 0, unit_ = 0;
  int focus_ = -1, pressed_ = -1;
  bool at_top_ = false, compact_ = false;
  bool monitor_ = false, stacked_ = false;
  std::wstring app_a_, app_b_, ratio_;
  // App, split, app, ratio, rotate, move, settings, fold, hide.
  static constexpr std::array<int, 10> edges_{0, 2, 3, 5, 7, 8, 9, 10, 11, 12};

  int Width() const { return (compact_ ? 2 : edges_.back()) * unit_; }

  int Hit(int x, int y) const {
    if (x < 0 || x >= Width() || y < 0 || y >= unit_) return -1;
    if (compact_) return 7;
    for (int i = 0; i < 9; ++i) {
      if (x < edges_[i + 1] * unit_) return i;
    }
    return -1;
  }

  void Hide() {
    if (window_) DestroyWindow(window_);
    at_top_ = false;
    compact_ = false;
    pressed_ = -1;
  }

  bool Show(const flutter::EncodableList* args) {
    std::array<int, 8> values{};
    if (!args || args->size() != values.size() + 2) return false;
    for (size_t i = 0; i < values.size(); ++i) {
      const auto* v = std::get_if<int>(&(*args)[i]);
      if (!v || *v < -1000000 || *v > 1000000) return false;
      values[i] = *v;
    }
    const auto [x, y, width, height, focus, device, stacked, share] = values;
    if (width < 224 || height < 96 || focus < -1 || focus > 1 ||
        share < 20 || share > 80) return false;
    const auto* a = std::get_if<std::string>(&(*args)[8]);
    const auto* b = std::get_if<std::string>(&(*args)[9]);
    if (!a || !b || a->empty() || b->empty() || a->size() > 16 || b->size() > 16)
      return false;
    // Only fixed ASCII app labels are sent, never document titles.
    app_a_.assign(a->begin(), a->end());
    app_b_.assign(b->begin(), b->end());
    ratio_ = std::to_wstring(share) + L":" + std::to_wstring(100 - share);
    focus_ = focus;
    monitor_ = device == 0;
    stacked_ = stacked != 0;
    // Scale touch targets to the streamed area, independent of the PC's DPI.
    unit_ = std::min({std::clamp(std::min(width, height) / 14, 46, 144),
                      width / 13, height / 2});
    center_ = x + width / 2;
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
                                wc.lpszClassName, L"Ruang", WS_POPUP, center_ - Width() / 2,
                                bottom_, Width(), unit_, nullptr, nullptr, wc.hInstance, this);
      if (!window_) return false;
    }
    return Position();
  }

  bool Position() {
    HRGN shape = CreateRoundRectRgn(0, 0, Width() + 1, unit_ + 1, unit_, unit_);
    if (shape && !SetWindowRgn(window_, shape, FALSE)) DeleteObject(shape);
    if (!SetWindowPos(window_, HWND_TOPMOST, center_ - Width() / 2, at_top_ ? top_ : bottom_,
                      Width(), unit_, SWP_NOACTIVATE | SWP_SHOWWINDOW))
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
    SetDCBrushColor(dc, RGB(20, 23, 31));
    Rectangle(dc, 0, 0, Width() + 1, u + 1);
    const int active = focus_ == -1 ? 1 : focus_ * 2;
    if (!compact_) {
      SetDCBrushColor(dc, RGB(99, 91, 235));
      RoundRect(dc, edges_[active] * u + pad, pad, edges_[active + 1] * u - pad,
                u - pad, u, u);
      SetDCBrushColor(dc, RGB(47, 46, 81));
      RoundRect(dc, 5 * u + pad, pad, 7 * u - pad, u - pad, u, u);
    }
    SetBkMode(dc, TRANSPARENT);
    HFONT font = CreateFontW(-u / 3, 0, 0, 0, FW_SEMIBOLD, 0, 0, 0,
                             DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, L"Segoe UI Symbol");
    auto old_font = SelectObject(dc, font);
    const wchar_t* labels[] = {app_a_.c_str(), L"A+B", app_b_.c_str(), ratio_.c_str(),
        monitor_ ? (stacked_ ? L"\u2194" : L"\u2195") : L"\u21BB",
        at_top_ ? L"\u2193" : L"\u2191", L"\u2699", L"\u2212", L"\u00D7"};
    for (int i = 0; i < (compact_ ? 1 : 9); ++i) {
      RECT r{edges_[i] * u + pad, 0, edges_[i + 1] * u - pad, u};
      SetTextColor(dc, i == 3 || compact_ ? RGB(197, 192, 255) : RGB(245, 245, 255));
      DrawTextW(dc, compact_ ? L"Ruang" : labels[i], -1, &r,
                DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
    }
    SelectObject(dc, old_font);
    DeleteObject(font);
    SelectObject(dc, old_pen);
    SelectObject(dc, old_brush);
    EndPaint(hwnd, &ps);
  }

  void Select(int index) {
    if (index == 5 || index == 7) {
      if (index == 5) at_top_ = !at_top_;
      if (index == 7) compact_ = !compact_;
      Position();
      return;
    }
    constexpr int actions[] = {0, -1, 1, 4, 2, 0, 5, 0, 3};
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
          dock->pressed_ = dock->Hit(GET_X_LPARAM(l), GET_Y_LPARAM(l));
          return 0;
        case WM_LBUTTONUP: {
          const int index = dock->Hit(GET_X_LPARAM(l), GET_Y_LPARAM(l));
          const int pressed = dock->pressed_;
          dock->pressed_ = -1;
          if (index >= 0 && pressed == index) dock->Select(index);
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
