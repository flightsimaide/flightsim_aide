#include <string>

#include "device_panel.h"
#include "doctest.h"

using namespace flightsim_aide;

namespace {

struct Fixture {
  int64_t now = 1000;
  int counter = 0;
  Pairing pairing{[this] { return now; },
                  [this](int n) {
                    std::string s = std::to_string(++counter);
                    while (static_cast<int>(s.size()) < n) s = "a" + s;
                    return s.substr(s.size() - static_cast<size_t>(n));
                  }};
};

const PanelRow* findRow(const std::vector<PanelRow>& rows, const std::string& text) {
  for (const PanelRow& r : rows) {
    if (r.text.find(text) != std::string::npos) return &r;
  }
  return nullptr;
}

}  // namespace

TEST_CASE("a device is described the way a person knows it") {
  CHECK(describeDevice("Samsung SM-T380", "Android 11") == "Samsung SM-T380 (Android 11)");
  CHECK(describeDevice("iPhone 16", "") == "iPhone 16");
  CHECK(describeAddress("192.168.1.23") == "192.168.1.23, on your local network");
  CHECK(describeAddress("203.0.113.5") == "203.0.113.5, not on your local network");
}

TEST_CASE("an empty panel says no device is allowed yet and only offers Close") {
  Fixture f;
  const auto rows = buildPanel(f.pairing);
  CHECK(findRow(rows, "No device is allowed yet") != nullptr);
  REQUIRE(rows.back().style == PanelRow::Style::footer);
  REQUIRE(rows.back().buttons.size() == 1);
  CHECK(rows.back().buttons[0].label == "Close");
}

TEST_CASE("a request shows its name, system and address with three answers") {
  Fixture f;
  f.pairing.request("Samsung SM-T380", "Android 11", "192.168.1.23");
  const auto rows = buildPanel(f.pairing);
  const PanelRow* row = findRow(rows, "Samsung SM-T380 (Android 11)");
  REQUIRE(row != nullptr);
  CHECK(row->detail == "192.168.1.23, on your local network");
  REQUIRE(row->buttons.size() == 3);
  CHECK(row->buttons[0].label == "Read only");
  CHECK(row->buttons[1].label == "Read and modify");
  CHECK(row->buttons[2].label == "Deny");
}

TEST_CASE("the buttons answer the request and manage the device") {
  Fixture f;
  f.pairing.request("Tab", "Android 11", "192.168.1.23");
  auto rows = buildPanel(f.pairing);
  const PanelRow* row = findRow(rows, "Tab (Android 11)");
  REQUIRE(row != nullptr);
  CHECK(applyPanelAction(f.pairing, row->buttons[0].action));  // Read only
  REQUIRE(f.pairing.deviceCount() == 1);
  CHECK(f.pairing.devices()[0].access == Access::read);
  CHECK(f.pairing.pending().empty());

  rows = buildPanel(f.pairing);
  row = findRow(rows, "Tab (Android 11)");
  REQUIRE(row != nullptr);
  CHECK(row->detail.find("Can read only.") != std::string::npos);
  CHECK(row->buttons[0].label == "Allow modify");
  CHECK(applyPanelAction(f.pairing, row->buttons[0].action));
  CHECK(f.pairing.devices()[0].access == Access::write);

  rows = buildPanel(f.pairing);
  row = findRow(rows, "Tab (Android 11)");
  CHECK(row->detail.find("Can read and modify.") != std::string::npos);
  CHECK(row->buttons[0].label == "Make read only");
  CHECK(applyPanelAction(f.pairing, row->buttons[0].action));
  CHECK(f.pairing.devices()[0].access == Access::read);

  rows = buildPanel(f.pairing);
  row = findRow(rows, "Tab (Android 11)");
  CHECK(applyPanelAction(f.pairing, row->buttons[1].action));  // Forget
  CHECK(f.pairing.deviceCount() == 0);
}

TEST_CASE("deny, forget all and a stale click") {
  Fixture f;
  const PairOutcome a = f.pairing.request("Tab", "", "10.0.0.5");
  CHECK(applyPanelAction(f.pairing, {PanelAction::Kind::deny, a.requestId}));
  CHECK(f.pairing.poll(a.requestId).state == PairOutcome::State::denied);
  // The request is no longer waiting: a second click does nothing.
  CHECK_FALSE(applyPanelAction(f.pairing, {PanelAction::Kind::approveRead, a.requestId}));
  CHECK_FALSE(applyPanelAction(f.pairing, {PanelAction::Kind::close, ""}));
  CHECK_FALSE(applyPanelAction(f.pairing, {PanelAction::Kind::none, ""}));
  const PairOutcome b = f.pairing.request("Phone", "", "10.0.0.6");
  f.pairing.approve(b.requestId, Access::write);
  CHECK(applyPanelAction(f.pairing, {PanelAction::Kind::forgetAll, ""}));
  CHECK(f.pairing.deviceCount() == 0);
}
