#include "device_window.h"

#include <algorithm>
#include <set>
#include <vector>

#include "XPLMDisplay.h"
#include "XPLMGraphics.h"
#include "device_panel.h"
#include "pairing.h"

namespace flightsim_aide {

namespace {

constexpr int kWidth = 600;
constexpr int kPad = 14;
constexpr int kButtonPad = 10;
constexpr int kButtonGap = 8;

struct HitRect {
  int left, top, right, bottom;  // global screen coordinates
  PanelAction action;
};

Pairing* gPairing = nullptr;
DeviceWindow::Log gLog;
XPLMWindowID gWindow = nullptr;
std::set<std::string> gShownRequests;  // requests the window already opened for
std::vector<HitRect> gHits;
int gMouseX = -1, gMouseY = -1;
int gDownHit = -1;
int gLineHeight = 12;

void log(const std::string& s) {
  if (gLog) gLog(s);
}

// [text] cut with "..." to fit [maxWidth] pixels.
std::string fit(const std::string& text, float maxWidth) {
  if (XPLMMeasureString(xplmFont_Proportional, text.c_str(), static_cast<int>(text.size())) <= maxWidth) return text;
  std::string cut = text;
  while (!cut.empty() &&
         XPLMMeasureString(xplmFont_Proportional, (cut + "...").c_str(), static_cast<int>(cut.size() + 3)) > maxWidth) {
    cut.pop_back();
  }
  return cut + "...";
}

int rowHeight(const PanelRow& row) {
  const int lh = gLineHeight + 4;
  switch (row.style) {
    case PanelRow::Style::title: return lh + 12;
    case PanelRow::Style::heading: return lh + 8;
    case PanelRow::Style::note: return lh + 4;
    case PanelRow::Style::device: return lh * 2 + 8 + (row.buttons.empty() ? 0 : lh + 10);
    case PanelRow::Style::footer: return lh + 14;
  }
  return lh;
}

int windowHeight(const std::vector<PanelRow>& rows) {
  int h = kPad * 2;
  for (const PanelRow& r : rows) h += rowHeight(r);
  return h;
}

int buttonWidth(const std::string& label) {
  return static_cast<int>(XPLMMeasureString(xplmFont_Proportional, label.c_str(), static_cast<int>(label.size()))) +
         kButtonPad * 2;
}

void drawText(const std::string& text, int x, int y, float r, float g, float b) {
  float color[3] = {r, g, b};
  XPLMDrawString(color, x, y, text.c_str(), nullptr, xplmFont_Proportional);
}

void drawButtons(const std::vector<PanelButton>& buttons, int left, int top, bool alignRight, int right) {
  const int h = gLineHeight + 10;
  int total = 0;
  for (const PanelButton& b : buttons) total += buttonWidth(b.label) + kButtonGap;
  total -= kButtonGap;
  int x = alignRight ? right - total : left;
  for (const PanelButton& b : buttons) {
    const int w = buttonWidth(b.label);
    const bool hover = gMouseX >= x && gMouseX <= x + w && gMouseY <= top && gMouseY >= top - h;
    XPLMDrawTranslucentDarkBox(x, top, x + w, top - h);
    drawText(b.label, x + kButtonPad, top - h + 6, hover ? 1.0f : 0.85f, hover ? 0.9f : 0.85f, hover ? 0.3f : 0.85f);
    gHits.push_back({x, top, x + w, top - h, b.action});
    x += w + kButtonGap;
  }
}

void draw(XPLMWindowID window, void*) {
  XPLMGetFontDimensions(xplmFont_Proportional, nullptr, &gLineHeight, nullptr);
  if (gLineHeight < 8) gLineHeight = 12;
  int l = 0, t = 0, r = 0, b = 0;
  XPLMGetWindowGeometry(window, &l, &t, &r, &b);
  XPLMDrawTranslucentDarkBox(l, t, r, b);
  gHits.clear();
  const std::vector<PanelRow> rows = buildPanel(*gPairing);
  const int lh = gLineHeight + 4;
  const int textRight = r - kPad;
  int y = t - kPad;  // the top of the next row
  for (const PanelRow& row : rows) {
    const int h = rowHeight(row);
    switch (row.style) {
      case PanelRow::Style::title:
        drawText(row.text, l + kPad, y - lh - 4, 1.0f, 1.0f, 1.0f);
        break;
      case PanelRow::Style::heading:
        drawText(row.text, l + kPad, y - lh - 2, 0.6f, 0.85f, 1.0f);
        break;
      case PanelRow::Style::note:
        drawText(fit(row.text, static_cast<float>(textRight - l - kPad)), l + kPad, y - lh, 0.75f, 0.75f, 0.75f);
        break;
      case PanelRow::Style::device:
        drawText(fit(row.text, static_cast<float>(textRight - l - kPad)), l + kPad, y - lh - 2, 1.0f, 1.0f, 1.0f);
        drawText(fit(row.detail, static_cast<float>(textRight - l - kPad)), l + kPad, y - lh * 2 - 4, 0.7f, 0.7f, 0.7f);
        if (!row.buttons.empty()) drawButtons(row.buttons, l + kPad, y - lh * 2 - 10, false, 0);
        break;
      case PanelRow::Style::footer:
        drawButtons(row.buttons, 0, y - 6, true, textRight);
        break;
    }
    y -= h;
  }
}

int hitAt(int x, int y) {
  for (size_t i = 0; i < gHits.size(); ++i) {
    const HitRect& h = gHits[i];
    if (x >= h.left && x <= h.right && y <= h.top && y >= h.bottom) return static_cast<int>(i);
  }
  return -1;
}

int onMouse(XPLMWindowID window, int x, int y, XPLMMouseStatus status, void*) {
  gMouseX = x;
  gMouseY = y;
  if (status == xplm_MouseDown) {
    gDownHit = hitAt(x, y);
  } else if (status == xplm_MouseUp) {
    const int hit = hitAt(x, y);
    if (hit >= 0 && hit == gDownHit) {
      const PanelAction action = gHits[static_cast<size_t>(hit)].action;
      if (action.kind == PanelAction::Kind::close) {
        XPLMSetWindowIsVisible(window, 0);
      } else if (applyPanelAction(*gPairing, action)) {
        switch (action.kind) {
          case PanelAction::Kind::approveRead: log("device approved: read only"); break;
          case PanelAction::Kind::approveWrite: log("device approved: read and modify"); break;
          case PanelAction::Kind::deny: log("device denied"); break;
          case PanelAction::Kind::makeRead: log("device changed to read only"); break;
          case PanelAction::Kind::makeWrite: log("device changed to read and modify"); break;
          case PanelAction::Kind::forget: log("device forgotten"); break;
          case PanelAction::Kind::forgetAll: log("every device forgotten"); break;
          default: break;
        }
      }
    }
    gDownHit = -1;
  }
  return 1;
}

XPLMCursorStatus onCursor(XPLMWindowID, int x, int y, void*) {
  gMouseX = x;
  gMouseY = y;
  return xplm_CursorDefault;
}

void onKey(XPLMWindowID, char, XPLMKeyFlags, char, void*, int) {}
int onWheel(XPLMWindowID, int, int, int, int, void*) { return 0; }
int onRightClick(XPLMWindowID, int, int, XPLMMouseStatus, void*) { return 1; }

}  // namespace

void DeviceWindow::create(Pairing* pairing, Log logFn) {
  gPairing = pairing;
  gLog = std::move(logFn);
  int sl = 0, st = 0, sr = 0, sb = 0;
  XPLMGetScreenBoundsGlobal(&sl, &st, &sr, &sb);
  const int left = sl + (sr - sl - kWidth) / 2;
  const int top = st - (st - sb) / 5;
  XPLMCreateWindow_t p = {};
  p.structSize = sizeof(p);
  p.left = left;
  p.top = top;
  p.right = left + kWidth;
  p.bottom = top - 200;
  p.visible = 0;
  p.drawWindowFunc = draw;
  p.handleMouseClickFunc = onMouse;
  p.handleKeyFunc = onKey;
  p.handleCursorFunc = onCursor;
  p.handleMouseWheelFunc = onWheel;
  p.handleRightClickFunc = onRightClick;
  p.refcon = nullptr;
  p.decorateAsFloatingWindow = xplm_WindowDecorationRoundRectangle;
  p.layer = xplm_WindowLayerFloatingWindows;
  gWindow = XPLMCreateWindowEx(&p);
}

void DeviceWindow::destroy() {
  if (gWindow != nullptr) {
    XPLMDestroyWindow(gWindow);
    gWindow = nullptr;
  }
}

void DeviceWindow::show() {
  if (gWindow == nullptr) return;
  XPLMSetWindowIsVisible(gWindow, 1);
  XPLMBringWindowToFront(gWindow);
}

void DeviceWindow::tick() {
  if (gWindow == nullptr || gPairing == nullptr) return;
  bool fresh = false;
  for (const PairRequest& r : gPairing->pending()) {
    if (gShownRequests.insert(r.id).second) {
      fresh = true;
      log("a device asks to connect: " + describeDevice(r.name, r.details) + ", " + describeAddress(r.address) +
          ". Answer in the FlightSim Aide window.");
    }
  }
  if (fresh) show();
  if (!XPLMGetWindowIsVisible(gWindow)) return;
  XPLMGetFontDimensions(xplmFont_Proportional, nullptr, &gLineHeight, nullptr);
  if (gLineHeight < 8) gLineHeight = 12;
  const int height = windowHeight(buildPanel(*gPairing));
  int l = 0, t = 0, r = 0, b = 0;
  XPLMGetWindowGeometry(gWindow, &l, &t, &r, &b);
  if (t - b != height || r - l != kWidth) XPLMSetWindowGeometry(gWindow, l, t, l + kWidth, t - height);
}

}  // namespace flightsim_aide
