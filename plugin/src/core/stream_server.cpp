#include <chrono>
#include <cstring>
#include "stream_server.h"

#include <map>
#include <vector>

#include "address_filter.h"
#include "civetweb.h"
#include "json_writer.h"
#include "pairing.h"
#include "router.h"

namespace flightsim_aide {

namespace {

// How long an aircraft request waits for the sim thread to re-check the file.
constexpr std::chrono::milliseconds kRefreshWait{500};

Instant monotonicNow() {
  return std::chrono::duration_cast<Instant>(std::chrono::steady_clock::now().time_since_epoch());
}

int64_t epochMillisNow() {
  return std::chrono::duration_cast<std::chrono::milliseconds>(
             std::chrono::system_clock::now().time_since_epoch())
      .count();
}

const char* statusText(int status) {
  switch (status) {
    case 200: return "OK";
    case 202: return "Accepted";
    case 304: return "Not Modified";
    case 400: return "Bad Request";
    case 401: return "Unauthorized";
    case 403: return "Forbidden";
    case 404: return "Not Found";
    case 405: return "Method Not Allowed";
    case 409: return "Conflict";
    case 410: return "Gone";
    case 413: return "Payload Too Large";
    case 429: return "Too Many Requests";
    case 503: return "Service Unavailable";
    default: return "Error";
  }
}

}  // namespace

// One connected stream client: the CivetWeb connection and the thread that
// writes to it.
struct StreamClient {
  StreamHub::ClientId id = 0;
  mg_connection* conn = nullptr;
  std::thread writer;
  std::mutex mutex;
  std::condition_variable wake;
  bool stopping = false;
};

struct Server::Impl {
  Server* owner = nullptr;
  mg_context* ctx = nullptr;
  std::atomic<int> boundPort{0};
  std::atomic<bool> stopped{false};

  // ---- HTTP

  static int httpHandler(mg_connection* conn, void* userData) {
    Impl* self = static_cast<Impl*>(userData);
    const mg_request_info* info = mg_get_request_info(conn);

    Diagnostics* diag = self->owner->config_.diagnostics;
    const std::string peer = info->remote_addr;

    Request request;
    request.method = info->request_method ? info->request_method : "";
    request.peer = peer;
    // The raw request target: never decoded, never normalised.
    request.path = info->request_uri ? info->request_uri : "";
    for (int i = 0; i < info->num_headers; ++i) {
      request.headers.emplace_back(info->http_headers[i].name, info->http_headers[i].value);
    }

    const std::string bodyPath = request.path.substr(0, request.path.find('?'));
    const bool choiceBody = bodyPath == "/v1/checklist-choice" && self->owner->config_.choice != nullptr;
    const bool pairBody = bodyPath == "/v1/pair" && self->owner->config_.pairing != nullptr;
    const bool installedBody = bodyPath == "/v1/installed-checklist" && self->owner->config_.catalog != nullptr;
    if (request.method == "POST" && (choiceBody || pairBody || installedBody)) {
      // The one request with a body: read it, but never more than the limit.
      if (info->content_length > static_cast<long long>(kMaxRequestBody)) {
        Response r;
        r.status = 413;
        const std::string body = errorJson("too_large", "The request body is larger than 1 KB.");
        r.headers = {{"Content-Type", "application/json; charset=utf-8"},
                     {"Cache-Control", "no-store"},
                     {"Content-Length", std::to_string(body.size())}};
        r.body = body;
        self->send(conn, r);
        if (diag != nullptr) diag->onRequest(peer, request.method, request.path, r.status);
        return r.status;
      }
      // A body of known length, or a chunked one (content_length is -1): read until
      // it ends, never more than the limit. mg_read may return less than asked for.
      if (info->content_length != 0) {
        char buf[kMaxRequestBody + 1];
        size_t got = 0;
        const size_t want = info->content_length > 0 ? static_cast<size_t>(info->content_length) : kMaxRequestBody + 1;
        while (got < want) {
          const int n = mg_read(conn, buf + got, want - got);
          if (n <= 0) break;
          got += static_cast<size_t>(n);
        }
        if (got > kMaxRequestBody) {
          Response r;
          r.status = 413;
          const std::string body = errorJson("too_large", "The request body is larger than 1 KB.");
          r.headers = {{"Content-Type", "application/json; charset=utf-8"},
                       {"Cache-Control", "no-store"},
                       {"Content-Length", std::to_string(body.size())}};
          r.body = body;
          self->send(conn, r);
          if (diag != nullptr) diag->onRequest(peer, request.method, request.path, r.status);
          return r.status;
        }
        request.body.assign(buf, got);
      }
    }

    ServerInfo serverInfo;
    serverInfo.port = self->boundPort;
    serverInfo.simKind = self->owner->config_.simKind;
    serverInfo.simVersion = self->owner->config_.simVersion;
    serverInfo.os = self->owner->config_.os;
    serverInfo.pluginVersion = self->owner->config_.pluginVersion;
    serverInfo.runId = self->owner->config_.runId;
    serverInfo.writes = self->owner->config_.writesAllowed;
    serverInfo.diagnostics = diag;
    serverInfo.pairing = self->owner->config_.pairing;

    // The checklist file's size and time must be current: ask the sim thread to
    // re-check the file now instead of waiting for its next scheduled look.
    if (request.path == "/v1/aircraft") self->owner->cache_.requestRefresh(kRefreshWait);

    const Response response = route(request, self->owner->cache_.snapshot(), serverInfo, self->owner->config_.choice,
                                    self->owner->config_.catalog);
    self->send(conn, response);
    if (diag != nullptr) diag->onRequest(peer, request.method, request.path, response.status);
    return response.status;
  }

  // CivetWeb's own messages: a refused address, a socket error. Called with a context-only
  // connection, so nothing but the user data is read from it.
  static int logMessage(const mg_connection* conn, const char* message) {
    mg_context* ctx = conn != nullptr ? mg_get_context(conn) : nullptr;
    Impl* self = ctx != nullptr ? static_cast<Impl*>(mg_get_user_data(ctx)) : nullptr;
    if (self == nullptr || self->owner == nullptr || self->owner->config_.diagnostics == nullptr) return 0;
    const std::string text = message != nullptr ? message : "";
    if (text.find("is not allowed to connect") != std::string::npos) {
      self->owner->config_.diagnostics->onRefused(text);
    } else {
      self->owner->config_.diagnostics->onServerMessage(text);
    }
    return 1;  // handled: nothing more is printed
  }

  static void send(mg_connection* conn, const Response& r) {
    mg_response_header_start(conn, r.status);
    for (const auto& h : r.headers) {
      mg_response_header_add(conn, h.first.c_str(), h.second.c_str(), -1);
    }
    mg_response_header_send(conn);
    if (!r.body.empty()) mg_write(conn, r.body.data(), r.body.size());
  }

  // ---- WebSocket

  std::mutex clientsMutex;
  std::map<StreamHub::ClientId, std::unique_ptr<StreamClient>> clients;

  static int wsConnect(const mg_connection* connConst, void* userData) {
    Impl* self = static_cast<Impl*>(userData);
    mg_connection* conn = const_cast<mg_connection*>(connConst);
    const std::string peer = mg_get_request_info(conn)->remote_addr;
    std::string token;
    if (Pairing* pairing = self->owner->config_.pairing; pairing != nullptr) {
      const mg_request_info* request = mg_get_request_info(conn);
      std::string authorization;
      for (int i = 0; i < request->num_headers; ++i) {
        if (Request::iequals(request->http_headers[i].name, "Authorization")) authorization = request->http_headers[i].value;
      }
      token = bearerToken(authorization);
      if (!pairing->valid(token)) {
        const std::string body = errorJson("unauthorized", "This device is not paired with the plugin.");
        mg_printf(conn,
                  "HTTP/1.1 401 Unauthorized\r\n"
                  "Content-Type: application/json; charset=utf-8\r\n"
                  "Cache-Control: no-store\r\n"
                  "Content-Length: %d\r\n"
                  "Connection: close\r\n\r\n%s",
                  static_cast<int>(body.size()), body.c_str());
        return 1;  // no handshake
      }
    }
    const std::optional<StreamHub::ClientId> id = self->owner->hub_.connect(monotonicNow(), token);
    if (!id) {
      if (self->owner->config_.diagnostics != nullptr) self->owner->config_.diagnostics->onStreamRefused(peer);
      const std::string body = errorJson("limit", "At most 4 stream clients at once.");
      mg_printf(conn,
                "HTTP/1.1 503 Service Unavailable\r\n"
                "Content-Type: application/json; charset=utf-8\r\n"
                "Cache-Control: no-store\r\n"
                "Content-Length: %d\r\n"
                "Connection: close\r\n\r\n%s",
                static_cast<int>(body.size()), body.c_str());
      return 1;  // no handshake
    }
    auto client = std::make_unique<StreamClient>();
    client->id = *id;
    client->conn = conn;
    StreamClient* raw = client.get();
    {
      std::lock_guard<std::mutex> lock(self->clientsMutex);
      self->clients[*id] = std::move(client);
    }
    mg_set_user_connection_data(conn, raw);
    if (self->owner->config_.diagnostics != nullptr) self->owner->config_.diagnostics->onStreamOpen(*id, peer);
    return 0;
  }

  static void wsReady(mg_connection* conn, void* userData) {
    Impl* self = static_cast<Impl*>(userData);
    StreamClient* client = static_cast<StreamClient*>(mg_get_user_connection_data(conn));
    if (client == nullptr) return;
    client->writer = std::thread([self, client] { self->writeLoop(client); });
  }

  static int wsData(mg_connection* conn, int bits, char* data, size_t len, void* userData) {
    Impl* self = static_cast<Impl*>(userData);
    StreamClient* client = static_cast<StreamClient*>(mg_get_user_connection_data(conn));
    if (client == nullptr) return 0;
    const int opcode = bits & 0xF;
    switch (opcode) {
      case MG_WEBSOCKET_OPCODE_TEXT:
        self->owner->hub_.onClientMessage(client->id, std::string(data, len), monotonicNow());
        return 1;
      case MG_WEBSOCKET_OPCODE_PING:
        self->owner->hub_.onClientActivity(client->id, monotonicNow());
        mg_websocket_write(conn, MG_WEBSOCKET_OPCODE_PONG, data, len);
        return 1;
      case MG_WEBSOCKET_OPCODE_PONG:
        self->owner->hub_.onClientActivity(client->id, monotonicNow());
        return 1;
      case MG_WEBSOCKET_OPCODE_CONNECTION_CLOSE:
        return 0;
      default:
        // Binary and continuation frames are not part of the protocol.
        self->owner->hub_.onClientMessage(client->id, "", monotonicNow());
        return 1;
    }
  }

  static void wsClose(const mg_connection* connConst, void* userData) {
    Impl* self = static_cast<Impl*>(userData);
    mg_connection* conn = const_cast<mg_connection*>(connConst);
    StreamClient* client = static_cast<StreamClient*>(mg_get_user_connection_data(conn));
    if (client == nullptr) return;
    {
      std::lock_guard<std::mutex> lock(client->mutex);
      client->stopping = true;
    }
    client->wake.notify_all();
    // The connection stays valid until this handler returns, so the writer
    // must be gone first.
    if (client->writer.joinable()) client->writer.join();
    self->owner->hub_.disconnect(client->id);
    if (self->owner->config_.diagnostics != nullptr) self->owner->config_.diagnostics->onStreamClose(client->id);
    mg_set_user_connection_data(conn, nullptr);
    std::lock_guard<std::mutex> lock(self->clientsMutex);
    self->clients.erase(client->id);  // destroys *client
  }

  void writeLoop(StreamClient* client) {
    while (true) {
      {
        std::unique_lock<std::mutex> lock(client->mutex);
        if (client->wake.wait_for(lock, owner->config_.senderInterval,
                                  [&] { return client->stopping; })) {
          return;
        }
      }
      const StreamHub::Outgoing out = owner->hub_.collectOutgoing(client->id, monotonicNow());
      for (const std::string& frame : out.frames) {
        if (mg_websocket_write(client->conn, MG_WEBSOCKET_OPCODE_TEXT, frame.data(), frame.size()) <= 0) {
          mg_close_connection(client->conn);  // asks the read loop to end
          return;
        }
      }
      if (out.sendPing) {
        mg_websocket_write(client->conn, MG_WEBSOCKET_OPCODE_PING, nullptr, 0);
      }
      if (out.close) {
        mg_websocket_write(client->conn, MG_WEBSOCKET_OPCODE_CONNECTION_CLOSE, nullptr, 0);
        mg_close_connection(client->conn);
        return;
      }
    }
  }
};

Server::Server(const ServerConfig& config, Cache& cache)
    : impl_(new Impl), config_(config), cache_(cache) {
  impl_->owner = this;
  hub_.setWritesGate(config.writesAllowed);
  if (config.pairing != nullptr) {
    Pairing* pairing = config.pairing;
    hub_.setWriteCheck([pairing](const std::string& token) { return pairing->mayWrite(token); });
    hub_.setAccessCheck([pairing](const std::string& token) { return pairing->valid(token); });
  }
}

std::unique_ptr<Server> Server::start(const ServerConfig& config, Cache& cache, std::string* error) {
  std::unique_ptr<Server> server(new Server(config, cache));
  Impl* impl = server->impl_.get();

  mg_init_library(0);
  const std::string listen = config.bindAddress + ":" + std::to_string(config.port);
  const std::string threads = std::to_string(config.workerThreads);
  const std::string acl =
      config.accessControlList.empty() ? flightsim_aide::accessControlList() : config.accessControlList;
  std::vector<const char*> options = {
      "listening_ports", listen.c_str(),
      "num_threads", threads.c_str(),
      "enable_keep_alive", "yes",
      "keep_alive_timeout_ms", "2000",
      "request_timeout_ms", "5000",
      // The read loop wakes this often, which bounds how long a forced close
      // (mg_close_connection from the writer) and a shutdown take.
      "websocket_timeout_ms", "1000",
      "enable_websocket_ping_pong", "no",
  };
  if (config.lanOnly) {
    options.push_back("access_control_list");
    options.push_back(acl.c_str());
  }
  options.push_back(nullptr);

  mg_callbacks callbacks;
  std::memset(&callbacks, 0, sizeof callbacks);
  callbacks.log_message = &Impl::logMessage;
  impl->ctx = mg_start(&callbacks, impl, options.data());
  if (impl->ctx == nullptr) {
    if (error != nullptr) *error = "Could not listen on " + listen + ".";
    return nullptr;
  }

  mg_server_port ports[4];
  const int n = mg_get_server_ports(impl->ctx, 4, ports);
  if (n < 1) {
    if (error != nullptr) *error = "Could not read the bound port.";
    server->stop();
    return nullptr;
  }
  server->port_ = ports[0].port;
  impl->boundPort = ports[0].port;

  mg_set_request_handler(impl->ctx, "**", &Impl::httpHandler, impl);
  mg_set_websocket_handler(impl->ctx, "/v1/stream", &Impl::wsConnect, &Impl::wsReady, &Impl::wsData,
                           &Impl::wsClose, impl);
  return server;
}

void Server::tick(ValueSource& source) {
  hub_.tick(source, cache_.generation(), monotonicNow(), epochMillisNow());
}

void Server::stop() {
  if (impl_ == nullptr || impl_->stopped.exchange(true)) return;
  if (impl_->ctx != nullptr) {
    mg_stop(impl_->ctx);  // runs the close handlers, which join the writers
    impl_->ctx = nullptr;
  }
}

Server::~Server() { stop(); }

TickThread::TickThread(Server& server, ValueSource& source, std::chrono::milliseconds interval)
    : thread_([this, &server, &source, interval] {
        while (!stop_) {
          server.tick(source);
          std::unique_lock<std::mutex> lock(mutex_);
          wake_.wait_for(lock, interval, [this] { return stop_.load(); });
        }
      }) {}

TickThread::~TickThread() { stop(); }

void TickThread::stop() {
  stop_ = true;
  wake_.notify_all();
  if (thread_.joinable()) thread_.join();
}

}  // namespace flightsim_aide
