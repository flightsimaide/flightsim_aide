#pragma once

#include "aao_control.h"
#include "cache.h"
#include "checklist_choice.h"
#include "http_types.h"

namespace flightsim_aide {

/// `GET /v1/hello` and `HEAD /v1/hello` (plugin/PROTOCOL.md section 2).
Response handleHello(const Request& request, const ServerInfo& info);

/// `GET /v1/aircraft` and `HEAD`.
Response handleAircraft(const Request& request, const CacheData& cache);

/// `GET /v1/checklist` and `HEAD`: 200, 304, 404 or 413.
Response handleChecklist(const Request& request, const CacheData& cache);

/// `GET /v1/checklists` and `HEAD` (Microsoft Flight Simulator only, section 11).
Response handleChecklists(const Request& request, ChecklistChoice& choice);

/// `POST /v1/checklist-choice`: 200, 400, 404 (`unknown_checklist`), 409
/// (`no_aircraft`) or 413. The body is `{"checklist":"<name>"}`, or
/// `{"checklist":null}` to take an earlier pick back. Never selects a path:
/// the name must be one [ChecklistChoice::list] returned.
Response handleChecklistChoice(const Request& request, ChecklistChoice& choice);

/// `GET /v1/aao` and `HEAD` (Microsoft Flight Simulator only, section 12):
/// `{"running":true|false}`.
Response handleAao(const Request& request, AaoControl& aao);

/// `POST /v1/aao-start`: runs the start script. 200 `{"ok":true}`, or 500
/// `start_failed`. The request carries nothing the script uses.
Response handleAaoStart(const Request& request, AaoControl& aao);

/// Files larger than this are refused with 413 (2 MB).
constexpr int64_t kMaxChecklistBytes = 2097152;

/// An HTTP date such as "Thu, 23 Oct 2025 08:00:00 GMT" from epoch ms.
std::string httpDate(int64_t epochMs);

}  // namespace flightsim_aide
