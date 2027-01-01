// The X-Plane shell: the only code that includes XPLM headers. It wires the
// XPLM-free core (server, cache, stream hub) to the simulator. Server threads
// never call XPLM; the flight loop (sim thread) is the only place that does.
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <memory>
#include <string>

#include "XPLMMenus.h"
#include "XPLMPlugin.h"
#include "XPLMProcessing.h"
#include "XPLMUtilities.h"
#include "aircraft_checklists.h"
#include "folder_catalog.h"
#include "aircraft_info.h"
#include "device_window.h"
#include "cache.h"
#include "checklist_watcher.h"
#include "diagnostics.h"
#include "loop_timer.h"
#include "network_info.h"
#include "pairing.h"
#include "pairing_file.h"
#include "server_lifecycle.h"
#include "status_file.h"
#include "value_source_xplm.h"
#include "version.h"

#if IBM
#define XCL_API extern "C" __declspec(dllexport)
#else
#define XCL_API extern "C" __attribute__((visibility("default")))
#endif

namespace {

using flightsim_aide::Cache;
using flightsim_aide::CacheData;

// How often the aircraft/file housekeeping runs; the stream tick runs every frame.
constexpr int64_t kHousekeepingMs = 1000;
// The status file is written only when something happened, and at most this often; the
// adapter list is read again this often.
constexpr int64_t kStatusFileMs = 2000;
constexpr int64_t kAdaptersMs = 30000;

Cache gCache;
std::unique_ptr<flightsim_aide::ServerLifecycle> gServer;
std::unique_ptr<flightsim_aide::ChecklistWatcher> gWatcher;
std::unique_ptr<flightsim_aide::AircraftChecklists> gChecklists;
std::unique_ptr<flightsim_aide::FolderCatalog> gCatalog;
flightsim_aide::ValueSourceXplm gSource;
flightsim_aide::LoopTimer gLoopTimer;  // one log line a minute: the cost of the flight loop
XPLMFlightLoopID gLoop = nullptr;
bool gDirty = true;
// A new aircraft was loaded: bump the generation once the cache holds its data.
bool gBumpPending = false;
int64_t gLastHousekeepingMs = 0;
// This plugin can write; which device may is decided per device (D-118). Not owned by the server.
std::atomic<bool> gCanWrite{true};
XPLMMenuID gMenu = nullptr;
// Which devices may use the plugin, and what each may do (D-118): saved next to X-Plane's preferences.
std::string gPairFile;
uint64_t gPairSavedAt = 0;
// Picked once when X-Plane loads the plugin, so it changes with each X-Plane run.
std::string gRunId;

int64_t nowMs() {
  using namespace std::chrono;
  return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}

void logLine(const std::string& s) { XPLMDebugString(("flightsim_aide: " + s + "\n").c_str()); }

flightsim_aide::Pairing gPairing(nowMs);

// What the server sees on the network (D-110). Its lines go to Log.txt.
flightsim_aide::Diagnostics gDiag(logLine);
std::string gStatusFile;
std::string gDiagSettingFile;
std::string gAdaptersText;
int64_t gLastStatusFileMs = 0;
int64_t gLastAdaptersMs = 0;
uint64_t gStatusWrittenAt = 0;  // the Diagnostics change count the file shows
bool gStatusStale = true;       // something other than a diagnostics event changed

// Several lines to Log.txt, one logLine each.
void logLines(const std::string& text) {
  size_t from = 0;
  while (from < text.size()) {
    size_t to = text.find('\n', from);
    if (to == std::string::npos) to = text.size();
    if (to > from) logLine(text.substr(from, to - from));
    from = to + 1;
  }
}

void refreshAdapters() {
  std::string text = flightsim_aide::describeNetAdapters(flightsim_aide::listNetAdapters());
  if (text != gAdaptersText) {
    gAdaptersText = std::move(text);
    gStatusStale = true;
  }
}

// "2026-12-28 07:41:05", the computer's local time, so a person reading the file later knows how old it is.
std::string localTimeText() {
  const std::time_t t = std::time(nullptr);
  std::tm tmv{};
#if IBM
  localtime_s(&tmv, &t);
#else
  localtime_r(&t, &tmv);
#endif
  char buf[32];
  std::strftime(buf, sizeof buf, "%Y-%m-%d %H:%M:%S", &tmv);
  return buf;
}

std::string statusText() {
  const std::string header = std::string("FlightSim Aide ") + flightsim_aide::pluginVersion() + ", run " + gRunId +
                             ", " + std::to_string(gPairing.deviceCount()) + " allowed device(s)";
  return gDiag.statusText(header + "\nas of " + localTimeText() + " (the \"ago\" times below are as of then)", gAdaptersText);
}

void writeStatus() {
  gStatusWrittenAt = gDiag.changes();
  gStatusStale = false;
  if (!gStatusFile.empty()) flightsim_aide::writeStatusFile(gStatusFile, statusText());
}

// Builds the server with the saved choices and starts it on the first free port.
void startServer() {
  int major = 0;
  int xplm = 0;
  XPLMHostApplicationID host = 0;
  XPLMGetVersions(&major, &xplm, &host);

  flightsim_aide::ServerConfig config;
  config.simVersion = std::to_string(major);
  config.os = flightsim_aide::hostOsName();
  config.pluginVersion = flightsim_aide::pluginVersion();
  config.runId = gRunId;
  config.choice = gChecklists.get();
  config.catalog = gCatalog.get();
  config.writesAllowed = &gCanWrite;
  config.diagnostics = &gDiag;
  config.pairing = &gPairing;
  gServer = std::make_unique<flightsim_aide::ServerLifecycle>(gCache, config);
  if (gServer->start()) {
    logLine("listening on port " + std::to_string(gServer->port()));
  } else {
    logLine(gServer->failureReason());
  }
  refreshAdapters();
  logLines(gAdaptersText);
  writeStatus();
}

// Rebuilds the aircraft part of the cache and rereads its checklist, then bumps
// the generation if an aircraft was loaded. The bump comes last so that a client
// that sees the new generation never gets the previous aircraft's data (the
// flight loop does not run while the sim loads, so the message arrives first).
void rebuildCache() {
  const flightsim_aide::AircraftInfo info = flightsim_aide::readAircraftInfo();
  CacheData data;
  data.icao = info.icao;
  data.description = info.description;
  data.aircraftPath = info.acfPath;
  data.name = info.metadata.name;
  data.manufacturer = info.metadata.manufacturer;
  data.developer = info.metadata.developer;
  data.categories = info.metadata.categories;
  data.checklistPath =
      gChecklists ? gChecklists->resolve(info.acfPath) : flightsim_aide::findChecklistFile(info.acfPath);
  gCache.update(data);
  if (gWatcher) gWatcher->refresh();
  if (gBumpPending) {
    gBumpPending = false;
    gCache.bumpGeneration();
  }
  const CacheData now = gCache.snapshot();
  logLine("aircraft " + (now.icao.empty() ? std::string("(no ICAO)") : now.icao) + " \"" + now.description +
          "\" path " + now.aircraftPath + ", generation " + std::to_string(now.generation) + ", checklist " +
          (now.checklistPath.empty() ? std::string("none") : now.checklistPath) +
          (now.hasChecklist ? "" : " (not loaded)"));
}

// Menu items, in order: the value is the item's number plus one.
constexpr intptr_t kMenuDevices = 1;
constexpr intptr_t kMenuShowStatus = 2;
constexpr intptr_t kMenuVerbose = 3;
constexpr intptr_t kMenuRestart = 4;
constexpr intptr_t kMenuReset = 5;

// Saves the paired devices when something changed.
void savePairingIfChanged() {
  const uint64_t changes = gPairing.changeCount();
  if (changes == gPairSavedAt || gPairFile.empty()) return;
  gPairSavedAt = changes;
  if (!flightsim_aide::savePairingText(gPairFile, gPairing.serialize())) {
    logLine("could not save the paired devices to " + gPairFile);
  }
}

// Opens the device window for a new request and saves the devices after a change.
void syncPairing() {
  flightsim_aide::DeviceWindow::tick();
  savePairingIfChanged();
}

void menuHandler(void*, void* item) {
  const intptr_t which = reinterpret_cast<intptr_t>(item);
  if (which == kMenuShowStatus) {
    refreshAdapters();
    logLine("---- status ----");
    logLines(statusText());
    logLine("---- end of status ----");
    writeStatus();
    return;
  }
  if (which == kMenuVerbose) {
    const bool verbose = !gDiag.verbose();
    gDiag.setVerbose(verbose);
    XPLMCheckMenuItem(gMenu, 2, verbose ? xplm_Menu_Checked : xplm_Menu_Unchecked);
    if (!gDiagSettingFile.empty() && !flightsim_aide::saveVerboseSetting(gDiagSettingFile, verbose)) {
      logLine("could not save the Verbose connection log choice to " + gDiagSettingFile);
    }
    logLine(verbose ? "verbose connection log: every request is logged" : "verbose connection log: off");
    return;
  }
  if (which == kMenuRestart) {
    logLine("restarting the server (menu)");
    if (gServer) {
      gServer->stop();
      gServer.reset();
    }
    gCache.enableRefreshRequests();
    startServer();
    return;
  }
  if (which == kMenuReset) {
    gDiag.reset();
    logLine("counters reset");
    writeStatus();
    return;
  }
  if (which == kMenuDevices) {
    flightsim_aide::DeviceWindow::show();
    return;
  }
}

float flightLoopBody(int64_t now) {
  // A client asked for the aircraft: look at the checklist file now.
  if (const int64_t ticket = gCache.pendingRefresh()) {
    if (gWatcher && gWatcher->refresh()) {
      logLine("checklist file changed on disk, reread on request (generation unchanged)");
    }
    gCache.refreshServed(ticket);
  }
  if (gDirty || now - gLastHousekeepingMs >= kHousekeepingMs) {
    gLastHousekeepingMs = now;
    if (gDirty) {
      gDirty = false;
      rebuildCache();
    } else if (gWatcher && gWatcher->poll()) {
      logLine("checklist file changed on disk, reread (generation unchanged)");
    }
  }
  if (now - gLastAdaptersMs >= kAdaptersMs) {
    gLastAdaptersMs = now;
    refreshAdapters();
  }
  // Only when something happened since the last write (a request, a refusal, a stream client, an
  // adapter change), so an idle plugin writes nothing.
  if ((gStatusStale || gDiag.changes() != gStatusWrittenAt) && now - gLastStatusFileMs >= kStatusFileMs) {
    gLastStatusFileMs = now;
    writeStatus();
  }
  syncPairing();
  if (gServer) gServer->tick(gSource);
  return -1.0f;  // every frame; the hub paces each subscription itself
}

float flightLoop(float, float, int, void*) {
  const auto start = std::chrono::steady_clock::now();
  const int64_t now = nowMs();
  const float next = flightLoopBody(now);
  const auto ns = std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now() - start).count();
  if (const auto stats = gLoopTimer.record(ns, now)) {
    char line[160];
    std::snprintf(line, sizeof line, "flight loop: %lld calls, average %.1f us, worst %.1f us",
                  static_cast<long long>(stats->calls), stats->avgUs, stats->worstUs);
    logLine(line);
  }
  return next;
}

}  // namespace

XCL_API int XPluginStart(char* name, char* sig, char* desc) {
  // The version is in the name so Plugin Admin shows which build is installed.
  std::snprintf(name, 256, "FlightSim Aide %s", flightsim_aide::pluginVersion());
  std::strcpy(sig, "com.flightsimaide.companion");
  std::strcpy(desc, "Serves the aircraft's checklist and live values to the FlightSim Aide app on the local network.");
  XPLMEnableFeature("XPLM_USE_NATIVE_PATHS", 1);
  gRunId = flightsim_aide::makeRunId();

  gWatcher = std::make_unique<flightsim_aide::ChecklistWatcher>(gCache, nowMs);
  {
    // The pick of a checklist file is kept next to X-Plane's own preferences.
    char prefs[1024] = {0};
    XPLMGetPrefsPath(prefs);
    std::string book(prefs);
    const size_t cut = book.find_last_of("/\\");
    if (cut != std::string::npos) {
      book.resize(cut + 1);
      book += flightsim_aide::AircraftChecklists::bookFileName();
      gChecklists = std::make_unique<flightsim_aide::AircraftChecklists>(gCache, book, logLine);
      {
        // Where every aircraft is; ends in a separator.
        char system[1024] = {0};
        XPLMGetSystemPath(system);
        gCatalog = std::make_unique<flightsim_aide::FolderCatalog>(
            std::string(system) + "Aircraft",
            [](const std::string& acf) { return gChecklists->peek(acf); });
      }
      gStatusFile = book.substr(0, cut + 1) + flightsim_aide::statusFileName();
      gDiagSettingFile = book.substr(0, cut + 1) + flightsim_aide::diagSettingFileName();
      gDiag.setVerbose(flightsim_aide::loadVerboseSetting(gDiagSettingFile));
      gPairFile = book.substr(0, cut + 1) + flightsim_aide::pairingFileName();
      gPairing.load(flightsim_aide::loadPairingText(gPairFile));
      gPairSavedAt = gPairing.changeCount();
      // A first run has no file yet: keep the install id so the app's token stays filed under it.
      if (flightsim_aide::loadPairingText(gPairFile).empty()) {
        flightsim_aide::savePairingText(gPairFile, gPairing.serialize());
      }
    }
  }
  {
    const int slot = XPLMAppendMenuItem(XPLMFindPluginsMenu(), "FlightSim Aide", nullptr, 1);
    gMenu = XPLMCreateMenu("FlightSim Aide", XPLMFindPluginsMenu(), slot, menuHandler, nullptr);
    XPLMAppendMenuItem(gMenu, "Devices...", reinterpret_cast<void*>(kMenuDevices), 1);
    XPLMAppendMenuItem(gMenu, "Show status in Log.txt", reinterpret_cast<void*>(kMenuShowStatus), 1);
    XPLMAppendMenuItem(gMenu, "Verbose connection log", reinterpret_cast<void*>(kMenuVerbose), 1);
    XPLMCheckMenuItem(gMenu, 2, gDiag.verbose() ? xplm_Menu_Checked : xplm_Menu_Unchecked);
    XPLMAppendMenuItem(gMenu, "Restart the server", reinterpret_cast<void*>(kMenuRestart), 1);
    XPLMAppendMenuItem(gMenu, "Reset counters", reinterpret_cast<void*>(kMenuReset), 1);
    flightsim_aide::DeviceWindow::create(&gPairing, logLine);
  }
  XPLMCreateFlightLoop_t fl = {};
  fl.structSize = sizeof(fl);
  fl.phase = xplm_FlightLoop_Phase_AfterFlightModel;
  fl.callbackFunc = flightLoop;
  gLoop = XPLMCreateFlightLoop(&fl);
  logLine(std::string("started, version ") + flightsim_aide::pluginVersion());
  return 1;
}

XCL_API void XPluginStop(void) {
  flightsim_aide::DeviceWindow::destroy();
  if (gMenu != nullptr) {
    XPLMDestroyMenu(gMenu);
    gMenu = nullptr;
  }
  if (gLoop != nullptr) {
    XPLMDestroyFlightLoop(gLoop);
    gLoop = nullptr;
  }
  gServer.reset();
  gCatalog.reset();
  gChecklists.reset();
  gWatcher.reset();
  logLine("stopped");
}

XCL_API int XPluginEnable(void) {
  gCache.enableRefreshRequests();  // the flight loop serves them every frame
  startServer();
  gDirty = true;
  if (gLoop != nullptr) XPLMScheduleFlightLoop(gLoop, -1.0f, 1);
  return 1;
}

XCL_API void XPluginDisable(void) {
  if (gLoop != nullptr) XPLMScheduleFlightLoop(gLoop, 0.0f, 0);  // stop calling
  if (gServer) {
    gServer->stop();
    gServer.reset();
    logLine("server stopped");
    refreshAdapters();
    writeStatus();
  }
}

XCL_API void XPluginReceiveMessage(XPLMPluginID, int msg, void* param) {
  const intptr_t plane = reinterpret_cast<intptr_t>(param);  // 0 is the user's aircraft
  if (plane != 0) return;
  if (msg == XPLM_MSG_PLANE_LOADED) {
    gBumpPending = true;
    gDirty = true;
    logLine("user aircraft loaded, rebuilding the cache");
  } else if (msg == XPLM_MSG_LIVERY_LOADED) {
    // Not a new aircraft: rebuild, keep the generation (to confirm in the sim).
    gDirty = true;
    logLine("user livery loaded, generation unchanged");
  }
}
