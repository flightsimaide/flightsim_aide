#include "aao_windows.h"

#define NOMINMAX
// winsock2.h before windows.h
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>

namespace flightsim_aide {

namespace {

// A connection to 127.0.0.1:[port] that is accepted within [timeoutMs].
bool portAnswers(unsigned short port, int timeoutMs) {
  WSADATA data;
  if (WSAStartup(MAKEWORD(2, 2), &data) != 0) return false;
  bool answered = false;
  SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (s != INVALID_SOCKET) {
    u_long nonBlocking = 1;
    ioctlsocket(s, FIONBIO, &nonBlocking);
    sockaddr_in address = {};
    address.sin_family = AF_INET;
    address.sin_port = htons(port);
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    const int rc = connect(s, reinterpret_cast<sockaddr*>(&address), sizeof address);
    if (rc == 0) {
      answered = true;
    } else if (WSAGetLastError() == WSAEWOULDBLOCK) {
      fd_set writable;
      fd_set failed;
      FD_ZERO(&writable);
      FD_ZERO(&failed);
      FD_SET(s, &writable);
      FD_SET(s, &failed);
      timeval wait = {timeoutMs / 1000, (timeoutMs % 1000) * 1000};
      // Connected: writable. Refused: reported in the exception set.
      answered = select(0, nullptr, &writable, &failed, &wait) > 0 && FD_ISSET(s, &writable) && !FD_ISSET(s, &failed);
    }
    closesocket(s);
  }
  WSACleanup();
  return answered;
}

}  // namespace

bool WindowsAao::running() { return portAnswers(kPort, 300); }

bool WindowsAao::start(std::string* error) {
  if (GetFileAttributesW(scriptPath_.c_str()) == INVALID_FILE_ATTRIBUTES) {
    if (error != nullptr) *error = "The start script start_aao.ps1 is missing next to the companion.";
    return false;
  }
  // No window; the script's own UAC question is the only thing the person sees.
  std::wstring line = L"powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" +
                      scriptPath_ + L"\"";
  STARTUPINFOW startup = {};
  startup.cb = sizeof startup;
  PROCESS_INFORMATION process = {};
  if (!CreateProcessW(nullptr, &line[0], nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr, nullptr, &startup, &process)) {
    if (error != nullptr) *error = "PowerShell could not be started.";
    return false;
  }
  CloseHandle(process.hThread);
  CloseHandle(process.hProcess);
  return true;
}

}  // namespace flightsim_aide
