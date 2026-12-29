#include "stream_codec.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <memory>

#include "json_parser.h"
#include "signal_name.h"
#include "json_writer.h"

namespace flightsim_aide {

namespace {

ClientFrame bad(std::optional<int64_t> id, const char* message) {
  ClientFrame f;
  f.kind = FrameKind::badRequest;
  f.id = id;
  f.message = message;
  return f;
}

}  // namespace

ClientFrame parseClientFrame(const std::string& text) {
  if (text.size() > kMaxFrameBytes) return bad(std::nullopt, "Frame is larger than 4 KB.");

  JsonValue root;
  std::string error;
  if (!parseJson(text, root, error)) return bad(std::nullopt, "Frame is not valid JSON.");
  if (root.kind != JsonValue::Kind::object) return bad(std::nullopt, "Frame must be a JSON object.");

  std::optional<int64_t> id;
  const JsonValue* idValue = root.find("id");
  if (idValue != nullptr && idValue->kind == JsonValue::Kind::number && idValue->isInteger &&
      idValue->integer >= 0) {
    id = idValue->integer;
  }

  const JsonValue* op = root.find("op");
  if (op == nullptr || op->kind != JsonValue::Kind::string) return bad(id, "Frame needs an op.");

  ClientFrame f;
  f.id = id;
  if (op->text == "ping") {
    f.kind = FrameKind::ping;
    return f;
  }
  if (op->text == "set" || op->text == "command") {
    const bool isSet = op->text == "set";
    if (!id) return bad(id, isSet ? "set needs an id of 0 or more." : "command needs an id of 0 or more.");
    const JsonValue* target = root.find("name");
    if (target == nullptr || target->kind != JsonValue::Kind::string || target->text.empty() ||
        target->text.size() > kMaxNameBytes) {
      return bad(id, "The name must be 1 to 200 characters.");
    }
    for (const char ch : target->text) {
      const unsigned char c = static_cast<unsigned char>(ch);
      if (c < 0x20 || c == 0x7f) return bad(id, "The name has a control character.");
    }
    f.name = target->text;
    if (isSet) {
      const std::optional<SignalName> parsed = parseSignalName(f.name);
      if (!parsed || parsed->isRange() || parsed->isBit()) {
        return bad(id, "set takes one dataref or one array element.");
      }
      const JsonValue* value = root.find("value");
      if (value == nullptr || value->kind != JsonValue::Kind::number || !std::isfinite(value->number)) {
        return bad(id, "set needs a finite number as value.");
      }
      f.kind = FrameKind::set;
      f.value = value->number;
      return f;
    }
    const JsonValue* phase = root.find("phase");
    if (phase != nullptr) {
      if (phase->kind != JsonValue::Kind::string ||
          (phase->text != "once" && phase->text != "begin" && phase->text != "end")) {
        return bad(id, "phase must be once, begin or end.");
      }
      f.phase = phase->text;
    }
    f.kind = FrameKind::command;
    return f;
  }
  if (op->text == "unsubscribe") {
    if (!id) return bad(id, "unsubscribe needs an id.");
    f.kind = FrameKind::unsubscribe;
    return f;
  }
  if (op->text != "subscribe") return bad(id, "Unknown op.");

  if (!id) return bad(id, "subscribe needs an id of 0 or more.");
  const JsonValue* name = root.find("name");
  if (name == nullptr || name->kind != JsonValue::Kind::string || name->text.empty() ||
      name->text.size() > kMaxNameBytes) {
    return bad(id, "subscribe needs a name of 1 to 200 characters.");
  }
  for (const char ch : name->text) {
    const unsigned char c = static_cast<unsigned char>(ch);
    if (c < 0x20 || c == 0x7f) return bad(id, "The name has a control character.");
  }
  if (!parseSignalName(name->text)) return bad(id, "The name has a malformed index.");
  const JsonValue* hz = root.find("hz");
  if (hz == nullptr || hz->kind != JsonValue::Kind::number || !hz->isInteger || hz->integer < kMinHz ||
      hz->integer > kMaxHz) {
    return bad(id, "hz must be an integer from 1 to 60.");
  }
  f.kind = FrameKind::subscribe;
  f.name = name->text;
  f.hz = static_cast<int>(hz->integer);
  return f;
}

std::string jsonNumber(double value) {
  if (!std::isfinite(value)) return "null";
  if (value == std::trunc(value) && std::fabs(value) < 9007199254740992.0) {
    return std::to_string(static_cast<long long>(value));
  }
  char buf[40];
  for (int precision = 1; precision <= 17; ++precision) {
    std::snprintf(buf, sizeof buf, "%.*g", precision, value);
    if (std::strtod(buf, nullptr) == value) break;
  }
  std::string out = buf;
  for (char& c : out) {
    if (c == ',') c = '.';  // a locale with a decimal comma
  }
  return out;
}

std::string subscribedFrame(int64_t id) {
  return "{\"op\":\"subscribed\",\"id\":" + std::to_string(id) + "}";
}

std::string doneFrame(int64_t id) { return "{\"op\":\"done\",\"id\":" + std::to_string(id) + "}"; }

std::string errorFrame(const std::optional<int64_t>& id, const std::string& code,
                       const std::string& message) {
  std::string out = "{\"op\":\"error\"";
  if (id) out += ",\"id\":" + std::to_string(*id);
  out += ",\"code\":" + jsonString(code);
  if (!message.empty()) out += ",\"message\":" + jsonString(message);
  return out + "}";
}

std::string valuesFrame(int64_t epochMs, const std::vector<SignalValue>& values) {
  std::string out = "{\"op\":\"values\",\"t\":" + std::to_string(epochMs) + ",\"v\":{";
  bool first = true;
  for (const SignalValue& v : values) {
    if (!first) out += ',';
    first = false;
    out += "\"" + std::to_string(v.id) + "\":";
    if (!v.isList) {
      out += jsonNumber(v.value);
      continue;
    }
    out += '[';
    for (size_t i = 0; i < v.list.size(); ++i) {
      if (i > 0) out += ',';
      out += jsonNumber(v.list[i]);
    }
    out += ']';
  }
  return out + "}}";
}

std::vector<std::string> valuesFrames(int64_t epochMs, const std::vector<SignalValue>& values,
                                      size_t maxBytes) {
  std::vector<std::string> frames;
  std::vector<SignalValue> group;
  size_t size = 0;
  const size_t overhead = valuesFrame(epochMs, {}).size();
  for (const SignalValue& v : values) {
    // The entry as valuesFrame writes it, plus its comma.
    const size_t entry = valuesFrame(epochMs, {v}).size() - overhead + 1;
    if (!group.empty() && overhead + size + entry > maxBytes + 1) {
      frames.push_back(valuesFrame(epochMs, group));
      group.clear();
      size = 0;
    }
    group.push_back(v);
    size += entry;
  }
  if (!group.empty() || frames.empty()) frames.push_back(valuesFrame(epochMs, group));
  return frames;
}

std::string heartbeatFrame() { return "{\"op\":\"hb\"}"; }

std::string pongFrame() { return "{\"op\":\"pong\"}"; }

}  // namespace flightsim_aide
