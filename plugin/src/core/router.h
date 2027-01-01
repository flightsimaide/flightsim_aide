#pragma once

#include "aircraft_catalog.h"
#include "cache.h"
#include "checklist_choice.h"
#include "handlers.h"

namespace flightsim_aide {

/// Dispatches a plain HTTP request to the handlers (plugin/PROTOCOL.md
/// section 3). Four paths always exist: `/v1/hello`, `/v1/aircraft`,
/// `/v1/checklist` and the WebSocket `/v1/stream`. When [choice] is given (the
/// Microsoft Flight Simulator companion) `/v1/checklists` and
/// `/v1/checklist-choice` exist too; without it they are 404. With [catalog],
/// so do `/v1/installed` and `/v1/installed-checklist`. WebSocket
/// upgrades on the stream path never come here (the server hands them to the
/// stream hub), so a request for it that does arrive is a plain one and gets 400.
///
/// The path is compared as is: it is never decoded or normalised, and nothing
/// in the request selects a file. The only input beyond the request is the
/// cache snapshot (and, for the two extra paths, the listed checklist names).
Response route(const Request& request, const CacheData& cache, const ServerInfo& info,
               ChecklistChoice* choice = nullptr, AircraftCatalog* catalog = nullptr);

}  // namespace flightsim_aide
