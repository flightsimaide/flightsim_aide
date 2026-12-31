#include "stream_hub.h"

#include <algorithm>
#include <cmath>
#include <optional>

#include "signal_name.h"

namespace flightsim_aide {

namespace {

// What tick() decided for one command, applied later under the lock together
// with the snapshot, so a new subscription's first value is always there.
struct Effect {
  enum class Kind { ack, done, error, limiterSet, limiterRemove };
  Kind kind;
  StreamHub::ClientId client;
  int64_t id;
  int hz = 0;
  std::string code;
  std::string message;
};

// Equal for the wire: the same number, or both not a number (`null`).
bool sameValues(const std::vector<double>& a, const std::vector<double>& b) {
  if (a.size() != b.size()) return false;
  for (size_t i = 0; i < a.size(); ++i) {
    if (std::isnan(a[i]) && std::isnan(b[i])) continue;
    if (a[i] != b[i]) return false;
  }
  return true;
}

}  // namespace

std::optional<StreamHub::ClientId> StreamHub::connect(Instant now, const std::string& token) {
  std::lock_guard<std::mutex> lock(mutex_);
  const std::optional<ClientId> id = table_.addClient();
  if (!id) return std::nullopt;
  Client& c = clients_[*id];
  c.token = token;
  c.lastReceived = now;
  c.lastFrame = now;
  c.lastPing = now;
  return id;
}

void StreamHub::disconnect(ClientId client) {
  std::lock_guard<std::mutex> lock(mutex_);
  table_.removeClient(client);
  clients_.erase(client);
  departed_.push_back(client);
}

size_t StreamHub::clientCount() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return clients_.size();
}

std::set<std::string> StreamHub::requestedNames() const { return table_.requestedNames(); }

void StreamHub::queueFrame(Client& c, std::string frame) {
  if (c.outbox.size() >= kMaxQueuedFrames) {
    c.overflowed = true;  // the reader is stalled: the sender will close it
    return;
  }
  c.outbox.push_back(std::move(frame));
}

void StreamHub::onClientActivity(ClientId client, Instant now) {
  std::lock_guard<std::mutex> lock(mutex_);
  const auto it = clients_.find(client);
  if (it != clients_.end()) it->second.lastReceived = now;
}

void StreamHub::onClientMessage(ClientId client, const std::string& text, Instant now) {
  std::lock_guard<std::mutex> lock(mutex_);
  const auto it = clients_.find(client);
  if (it == clients_.end()) return;
  Client& c = it->second;
  c.lastReceived = now;

  const ClientFrame f = parseClientFrame(text);
  switch (f.kind) {
    case FrameKind::ping:
      queueFrame(c, pongFrame());
      break;
    case FrameKind::set:
    case FrameKind::command: {
      const int64_t id = f.id.value_or(0);
      if (writes_ == nullptr) {
        queueFrame(c, errorFrame(id, "unsupported", "Writes are not supported."));
        break;
      }
      if (writeCheck_ ? !writeCheck_(c.token) : !writes_->load()) {
        queueFrame(c, errorFrame(id, "forbidden",
                                 "This device may only read. In X-Plane choose Plugins > FlightSim Aide > Devices to let it modify."));
        break;
      }
      if (isWriteDenied(f.name)) {
        queueFrame(c, errorFrame(id, "forbidden", "That name may not be written."));
        break;
      }
      while (!c.writeTimes.empty() && now - c.writeTimes.front() >= std::chrono::seconds(1)) {
        c.writeTimes.pop_front();
      }
      if (c.writeTimes.size() >= static_cast<size_t>(kMaxWritesPerSecond) ||
          commands_.size() >= kMaxQueuedCommands) {
        queueFrame(c, errorFrame(id, "limit", "Too many writes."));
        break;
      }
      c.writeTimes.push_back(now);
      Command cmd{client, f.kind, id, f.name, 0};
      cmd.token = c.token;
      cmd.value = f.value;
      cmd.phase = f.phase == "begin" ? CommandPhase::begin
                  : f.phase == "end" ? CommandPhase::end
                                     : CommandPhase::once;
      commands_.push_back(cmd);
      break;
    }
    case FrameKind::badRequest:
      queueFrame(c, errorFrame(f.id, "bad_request", f.message));
      break;
    case FrameKind::subscribe:
    case FrameKind::unsubscribe:
      if (commands_.size() >= kMaxQueuedCommands) {
        queueFrame(c, errorFrame(f.id, "limit", "Too many requests waiting."));
        break;
      }
      commands_.push_back(Command{client, f.kind, f.id.value_or(0), f.name, f.hz});
      break;
  }
}

void StreamHub::tick(ValueSource& source, int64_t generation, Instant now, int64_t epochMs) {
  std::vector<Command> commands;
  std::vector<ClientId> departed;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    commands.swap(commands_);
    departed.swap(departed_);
  }

  // 1. Decide, in order. Only this thread talks to the ValueSource.
  std::vector<Effect> effects;
  for (const Command& cmd : commands) {
    if (cmd.kind == FrameKind::set || cmd.kind == FrameKind::command) {
      if (writes_ == nullptr || (writeCheck_ ? !writeCheck_(cmd.token) : !writes_->load())) {  // taken away while it waited
        effects.push_back({Effect::Kind::error, cmd.client, cmd.id, 0, "forbidden", "This device may only read."});
        continue;
      }
      WriteStatus status = WriteStatus::unsupported;
      if (cmd.kind == FrameKind::set) {
        const std::optional<SignalName> parsed = parseSignalName(cmd.name);
        if (parsed && !parsed->isRange() && !parsed->isBit()) {
          status = source.write(parsed->base, parsed->index, cmd.value);
        }
      } else {
        status = source.command(cmd.name, cmd.phase);
        if (status == WriteStatus::ok && cmd.phase == CommandPhase::begin) {
          begun_.push_back({cmd.client, cmd.name, now});
        } else if (status == WriteStatus::ok && cmd.phase == CommandPhase::end) {
          for (auto it = begun_.begin(); it != begun_.end(); ++it) {
            if (it->client == cmd.client && it->name == cmd.name) {
              begun_.erase(it);
              break;
            }
          }
        }
      }
      if (status == WriteStatus::ok) {
        effects.push_back({Effect::Kind::done, cmd.client, cmd.id});
      } else if (status == WriteStatus::unknown) {
        effects.push_back({Effect::Kind::error, cmd.client, cmd.id, 0, "unknown_name", "No such name."});
      } else {
        effects.push_back({Effect::Kind::error, cmd.client, cmd.id, 0, "unsupported", "Cannot be written."});
      }
      continue;
    }
    if (cmd.kind == FrameKind::unsubscribe) {
      if (table_.remove(cmd.client, cmd.id)) {
        effects.push_back({Effect::Kind::limiterRemove, cmd.client, cmd.id});
      }
      continue;
    }

    Resolution::Status status = Resolution::Status::ok;
    if (cmd.name != kGenerationSignal && handles_.count(cmd.name) == 0) {
      const std::optional<SignalName> parsed = parseSignalName(cmd.name);
      Resolution r;
      if (parsed && parsed->isRange()) {
        r = source.resolveRange(parsed->base, parsed->index, parsed->last);
      } else if (parsed && parsed->isBit()) {
        r = source.resolveBit(parsed->base, parsed->index, parsed->bit);
      } else if (parsed) {
        r = source.resolve(parsed->base, parsed->index);
      }
      status = r.status;
      if (status == Resolution::Status::ok) handles_[cmd.name] = Handle{r.handle, parsed->isRange()};
    }
    if (status == Resolution::Status::unknown) {
      effects.push_back({Effect::Kind::error, cmd.client, cmd.id, 0, "unknown_name",
                         "No such signal."});
      continue;
    }
    if (status == Resolution::Status::unsupported) {
      effects.push_back({Effect::Kind::error, cmd.client, cmd.id, 0, "unsupported",
                         "Not a single number."});
      continue;
    }

    Subscription s;
    s.id = cmd.id;
    s.name = cmd.name;
    s.hz = cmd.hz;
    switch (table_.add(cmd.client, s)) {
      case SubscriptionTable::AddResult::limit:
        effects.push_back({Effect::Kind::error, cmd.client, cmd.id, 0, "limit",
                           "At most " + std::to_string(SubscriptionTable::kMaxSubscriptionsPerClient) +
                               " subscriptions."});
        break;
      case SubscriptionTable::AddResult::unknownClient:
        break;  // it left while the command waited
      case SubscriptionTable::AddResult::replaced:
        effects.push_back({Effect::Kind::limiterRemove, cmd.client, cmd.id});
        [[fallthrough]];
      case SubscriptionTable::AddResult::added:
        effects.push_back({Effect::Kind::ack, cmd.client, cmd.id});
        effects.push_back({Effect::Kind::limiterSet, cmd.client, cmd.id, cmd.hz});
        break;
    }
  }

  // 1b. End the commands a client left held: it went away or took too long.
  for (auto it = begun_.begin(); it != begun_.end();) {
    const bool gone = std::find(departed.begin(), departed.end(), it->client) != departed.end();
    const bool late = now - it->at >= std::chrono::seconds(kBeginTimeoutSeconds);
    if (gone || late) {
      source.command(it->name, CommandPhase::end);
      it = begun_.erase(it);
    } else {
      ++it;
    }
  }

  // 2. Read exactly the names somebody wants.
  const std::set<std::string> wanted = table_.requestedNames();
  for (auto it = handles_.begin(); it != handles_.end();) {
    it = wanted.count(it->first) == 0 ? handles_.erase(it) : std::next(it);
  }
  Snapshot snapshot;
  snapshot.generation = generation;
  snapshot.epochMs = epochMs;
  for (const std::string& name : wanted) {
    if (name == kGenerationSignal) continue;
    const auto h = handles_.find(name);
    if (h == handles_.end()) continue;
    if (h->second.range) {
      source.readRange(h->second.handle, snapshot.lists[name]);
    } else {
      snapshot.values[name] = source.read(h->second.handle);
    }
  }

  // 3. Apply and publish together.
  std::lock_guard<std::mutex> lock(mutex_);
  for (const Effect& e : effects) {
    const auto it = clients_.find(e.client);
    if (it == clients_.end()) continue;
    Client& c = it->second;
    switch (e.kind) {
      case Effect::Kind::ack:
        queueFrame(c, subscribedFrame(e.id));
        break;
      case Effect::Kind::done:
        queueFrame(c, doneFrame(e.id));
        break;
      case Effect::Kind::error:
        queueFrame(c, errorFrame(e.id, e.code, e.message));
        break;
      case Effect::Kind::limiterSet:
        c.limiter.set(e.id, e.hz, now);
        c.lastSent.erase(e.id);  // a new subscription sends its value at once
        break;
      case Effect::Kind::limiterRemove:
        c.limiter.remove(e.id);
        c.lastSent.erase(e.id);
        break;
    }
  }
  snapshot_ = std::move(snapshot);
  if (generation != lastGeneration_) {
    lastGeneration_ = generation;
    for (auto& entry : clients_) entry.second.generationDirty = true;
  }
}

StreamHub::Outgoing StreamHub::collectOutgoing(ClientId client, Instant now) {
  Outgoing out;
  std::lock_guard<std::mutex> lock(mutex_);
  const auto it = clients_.find(client);
  if (it == clients_.end()) {
    out.close = true;
    return out;
  }
  Client& c = it->second;
  if (accessCheck_ && !accessCheck_(c.token)) {
    out.close = true;  // forgotten: what was queued is not sent either
    return out;
  }

  while (!c.outbox.empty()) {
    out.frames.push_back(std::move(c.outbox.front()));
    c.outbox.pop_front();
  }

  std::vector<int64_t> due = c.limiter.due(now);
  const std::vector<Subscription> subs = table_.subscriptions(client);
  if (c.generationDirty) {
    c.generationDirty = false;
    for (const Subscription& s : subs) {
      if (s.name == kGenerationSignal) due.push_back(s.id);  // a change goes out at once
    }
  }

  std::map<int64_t, std::string> nameById;
  for (const Subscription& s : subs) nameById[s.id] = s.name;
  std::set<int64_t> seen;
  std::vector<SignalValue> values;
  for (const int64_t id : due) {
    if (!seen.insert(id).second) continue;
    const auto n = nameById.find(id);
    if (n == nameById.end()) continue;  // unsubscribed meanwhile
    std::vector<double> current;
    bool isList = false;
    if (n->second == kGenerationSignal) {
      current.push_back(static_cast<double>(snapshot_.generation));
    } else if (const auto l = snapshot_.lists.find(n->second); l != snapshot_.lists.end()) {
      current = l->second;
      isList = true;
    } else if (const auto v = snapshot_.values.find(n->second); v != snapshot_.values.end()) {
      current.push_back(v->second);
    } else {
      continue;
    }
    // Changed values only: a value equal to the one last sent stays back. The
    // generation is the exception: the app retries a failed aircraft fetch on
    // its next value, so it keeps coming at its period.
    const auto last = c.lastSent.find(id);
    if (n->second != kGenerationSignal && last != c.lastSent.end() &&
        sameValues(last->second, current)) {
      continue;
    }
    c.lastSent[id] = current;
    if (isList) {
      values.emplace_back(id, std::move(current));
    } else {
      values.emplace_back(id, current[0]);
    }
  }
  std::sort(values.begin(), values.end(),
            [](const SignalValue& a, const SignalValue& b) { return a.id < b.id; });

  if (!values.empty()) {
    for (std::string& frame : valuesFrames(snapshot_.epochMs, values)) {
      out.frames.push_back(std::move(frame));
    }
    c.lastFrame = now;
  } else if (now - c.lastFrame >= kHeartbeatAfter) {
    out.frames.push_back(heartbeatFrame());
    c.lastFrame = now;
  }

  const Instant quiet = now - c.lastReceived;
  if (quiet >= kDeadAfter || c.overflowed) out.close = true;
  if (quiet >= kPingAfter && now - c.lastPing >= kPingAfter) {
    out.sendPing = true;
    c.lastPing = now;
  }
  return out;
}

}  // namespace flightsim_aide
