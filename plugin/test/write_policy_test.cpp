#include "doctest.h"
#include "write_policy.h"

using namespace flightsim_aide;

TEST_CASE("the simulator's own areas are denied") {
  CHECK(isWriteDenied("sim/operation/quit"));
  CHECK(isWriteDenied("sim/operation/anything/else"));
  CHECK(isWriteDenied("sim/system/reload"));
  CHECK(isWriteDenied("sim/replay/replay_play"));
  CHECK(isWriteDenied("sim/network/dataout/data_to_screen"));
  CHECK(isWriteDenied("CL650/overhead/ext_lts/wing_insp_value"));
  CHECK(isWriteDenied("CL650/CB/some_breaker_value"));
  CHECK(isWriteDenied("CL650/x/array_value[3]"));
}

TEST_CASE("aircraft names and the rest of sim are allowed") {
  CHECK_FALSE(isWriteDenied("CL650/overhead/ext_lts/wing_insp"));
  CHECK_FALSE(isWriteDenied("sim/cockpit/some_value"));
  CHECK_FALSE(isWriteDenied("sim/flight_controls/flaps_down"));
  CHECK_FALSE(isWriteDenied("sim/cockpit2/switches/beacon_on"));
  CHECK_FALSE(isWriteDenied("sim/operations/nope"));  // the slash is part of the prefix
  CHECK_FALSE(isWriteDenied("SIM/OPERATION/QUIT"));   // names are case sensitive, as in X-Plane
  CHECK_FALSE(isWriteDenied(""));
  CHECK_FALSE(isWriteDenied("x/sim/operation/quit"));
}
