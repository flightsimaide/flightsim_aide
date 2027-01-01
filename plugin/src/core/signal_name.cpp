#include "signal_name.h"

namespace flightsim_aide {

std::optional<SignalName> parseSignalName(const std::string& name) {
  const size_t open = name.find('[');
  const size_t close = name.find(']');
  if (open == std::string::npos && close == std::string::npos) return SignalName{name, -1};
  // Exactly one pair, a non-empty base before the `[`, and nothing after the
  // `]` but an optional `.` and one digit 0 to 7 (a bit).
  if (open == std::string::npos || close == std::string::npos || open == 0 || close < open ||
      name.find('[', open + 1) != std::string::npos) {
    return std::nullopt;
  }
  int bit = -1;
  if (close != name.size() - 1) {
    if (close + 3 != name.size() || name[close + 1] != '.' || name[close + 2] < '0' || name[close + 2] > '7') {
      return std::nullopt;
    }
    bit = name[close + 2] - '0';
  }
  const std::string inside = name.substr(open + 1, close - open - 1);
  if (bit >= 0 && inside.find("..") != std::string::npos) return std::nullopt;  // no bit of a range
  const size_t dots = inside.find("..");
  const auto number = [](const std::string& text) -> int {
    if (text.size() < 1 || text.size() > 6) return -1;
    int value = 0;
    for (const char ch : text) {
      if (ch < '0' || ch > '9') return -1;
      value = value * 10 + (ch - '0');
    }
    return value;
  };
  if (dots == std::string::npos) {
    const int index = number(inside);
    if (index < 0) return std::nullopt;
    return SignalName{name.substr(0, open), index, -1, bit};
  }
  const int first = number(inside.substr(0, dots));
  const int last = number(inside.substr(dots + 2));
  if (first < 0 || last < first || last - first + 1 > kMaxRangeElements) return std::nullopt;
  return SignalName{name.substr(0, open), first, last};
}

}  // namespace flightsim_aide
