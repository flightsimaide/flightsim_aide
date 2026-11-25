#pragma once

#include <string>

#include "aao_control.h"

namespace flightsim_aide {

/// AAO on the sim's own PC: running means its web API (127.0.0.1, port 43380)
/// accepts a connection; start runs the start script next to the companion.
class WindowsAao : public AaoControl {
 public:
  /// [scriptPath] is the full path of `start_aao.ps1` (UTF-16, as Windows has it).
  explicit WindowsAao(std::wstring scriptPath) : scriptPath_(std::move(scriptPath)) {}

  bool running() override;
  bool start(std::string* error) override;

  /// AAO's web API port.
  static constexpr unsigned short kPort = 43380;

 private:
  std::wstring scriptPath_;
};

}  // namespace flightsim_aide
