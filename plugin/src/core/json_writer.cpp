#include "json_writer.h"

#include "version.h"

namespace flightsim_aide {

std::string jsonString(const std::string& s) {
  static const char* hex = "0123456789abcdef";
  std::string out = "\"";
  for (const char ch : s) {
    const unsigned char c = static_cast<unsigned char>(ch);
    switch (c) {
      case '"': out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\n': out += "\\n"; break;
      case '\r': out += "\\r"; break;
      case '\t': out += "\\t"; break;
      case '\b': out += "\\b"; break;
      case '\f': out += "\\f"; break;
      default:
        if (c < 0x20) {
          out += "\\u00";
          out += hex[c >> 4];
          out += hex[c & 0xf];
        } else {
          out += ch;
        }
    }
  }
  out += '"';
  return out;
}

std::string helloJson(const HelloInfo& h) {
  return "{\"protocolVersion\":" + std::to_string(kProtocolVersion) +
         ",\"product\":" + jsonString(h.product) +
         ",\"sim\":{\"kind\":" + jsonString(h.simKind) +
         ",\"version\":" + jsonString(h.simVersion) +
         "}" + (h.os.empty() ? std::string() : ",\"os\":" + jsonString(h.os)) +
         ",\"pluginVersion\":" + jsonString(h.pluginVersion) +
         ",\"runId\":" + jsonString(h.runId) +
         ",\"port\":" + std::to_string(h.port) + ",\"streamPath\":\"/v1/stream\"" +
         (h.maxSubscriptions > 0
              ? ",\"maxSubscriptions\":" + std::to_string(h.maxSubscriptions)
              : std::string()) +
         (h.writes >= 0 ? std::string(",\"writes\":") + (h.writes > 0 ? "true" : "false") : std::string()) +
         (h.paired >= 0
              ? std::string(",\"installId\":") + jsonString(h.installId) + ",\"pairing\":{\"paired\":" +
                    (h.paired > 0 ? "true" : "false") +
                    (h.paired > 0 ? ",\"access\":" + jsonString(h.access) : std::string()) + "}"
              : std::string()) +
         "}";
}

std::string aircraftJson(const AircraftInfo& a) {
  std::string out = "{\"protocolVersion\":" + std::to_string(kProtocolVersion) +
                    ",\"generation\":" + std::to_string(a.generation) +
                    ",\"icao\":" + jsonString(a.icao) +
                    ",\"description\":" + jsonString(a.description) +
                    ",\"aircraftPath\":" + jsonString(a.aircraftPath);
  if (a.hasChecklist) {
    out += ",\"checklistPath\":" + jsonString(a.checklistPath) +
           ",\"checklistModified\":" + std::to_string(a.checklistModified) +
           ",\"checklistSize\":" + std::to_string(a.checklistSize);
  }
  if (a.choiceNeeded) out += ",\"choiceNeeded\":true";
  if (!a.name.empty()) out += ",\"name\":" + jsonString(a.name);
  if (!a.manufacturer.empty()) out += ",\"manufacturer\":" + jsonString(a.manufacturer);
  if (!a.developer.empty()) out += ",\"developer\":" + jsonString(a.developer);
  if (!a.categories.empty()) {
    out += ",\"categories\":[";
    for (size_t i = 0; i < a.categories.size(); ++i) {
      if (i > 0) out += ",";
      out += jsonString(a.categories[i]);
    }
    out += "]";
  }
  return out + "}";
}

std::string checklistsJson(const std::vector<std::string>& checklists, const std::string& title,
                           const std::string& folder, const std::string& current,
                           const std::string& system) {
  std::string out = "{\"checklists\":[";
  for (size_t i = 0; i < checklists.size(); ++i) {
    if (i > 0) out += ",";
    out += jsonString(checklists[i]);
  }
  out += "],\"title\":" + jsonString(title);
  if (!current.empty()) out += ",\"current\":" + jsonString(current);
  if (!system.empty()) out += ",\"system\":" + jsonString(system);
  if (!folder.empty()) out += ",\"folder\":" + jsonString(folder);
  return out + "}";
}

std::string errorJson(const std::string& code, const std::string& message) {
  return "{\"error\":" + jsonString(code) + ",\"message\":" + jsonString(message) + "}";
}

std::string installedJson(const std::vector<CatalogAircraft>& aircraft) {
  std::string out = "{\"aircraft\":[";
  const auto optional = [&](const char* key, const std::string& value) {
    if (!value.empty()) out += std::string(",\"") + key + "\":" + jsonString(value);
  };
  for (size_t i = 0; i < aircraft.size(); ++i) {
    const CatalogAircraft& a = aircraft[i];
    if (i > 0) out += ',';
    out += "{\"aircraftPath\":" + jsonString(a.aircraftPath) +
           ",\"checklistModified\":" + std::to_string(a.checklistModified) +
           ",\"checklistSize\":" + std::to_string(a.checklistSize);
    optional("icao", a.icao);
    optional("description", a.description);
    optional("name", a.name);
    optional("manufacturer", a.manufacturer);
    optional("developer", a.developer);
    if (!a.categories.empty()) {
      out += ",\"categories\":[";
      for (size_t c = 0; c < a.categories.size(); ++c) {
        if (c > 0) out += ',';
        out += jsonString(a.categories[c]);
      }
      out += ']';
    }
    out += '}';
  }
  return out + "]}";
}

}  // namespace flightsim_aide
