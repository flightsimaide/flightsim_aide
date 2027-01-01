#pragma once

#include "aircraft_catalog.h"
#include "cache.h"
#include "checklist_choice.h"
#include "http_types.h"

namespace flightsim_aide {

/// `GET /v1/hello` and `HEAD /v1/hello` (plugin/PROTOCOL.md section 2).
Response handleHello(const Request& request, const ServerInfo& info);

/// `POST /v1/pair` (plugin/PROTOCOL.md section 14, D-118). A body with `name` asks to
/// pair: 202 `pending` with a `requestId`, 403 `denied` or 429 `too_many`. A body with
/// `requestId` asks how that went: 202 `pending`, 200 `approved` with the token (once),
/// 403 `denied` or 410 `expired`. 400 for a bad body.
Response handlePair(const Request& request, const ServerInfo& info);

/// `GET /v1/diag` and `HEAD` (plugin/PROTOCOL.md section 13): what the server saw on the
/// network. 404 when the server records nothing.
Response handleDiag(const Request& request, const ServerInfo& info);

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

/// `GET /v1/installed` and `HEAD` (section 15).
Response handleInstalled(const Request& request, AircraftCatalog& catalog);

/// `POST /v1/installed-checklist` with `{"aircraftPath":"..."}`: 200 with the
/// file's bytes, 400, 404 (`unknown_aircraft`) or 413. Never opens the path it is
/// given: it must be one the catalog lists.
Response handleInstalledChecklist(const Request& request, AircraftCatalog& catalog);

/// Files larger than this are refused with 413 (2 MB).
constexpr int64_t kMaxChecklistBytes = 2097152;

/// An HTTP date such as "Thu, 23 Oct 2025 08:00:00 GMT" from epoch ms.
std::string httpDate(int64_t epochMs);

}  // namespace flightsim_aide
