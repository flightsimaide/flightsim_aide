#include "device_panel.h"

namespace flightsim_aide {

std::string describeDevice(const std::string& name, const std::string& details) {
  return details.empty() ? name : name + " (" + details + ")";
}

std::string describeAddress(const std::string& address) {
  return address + (isLocalAddress(address) ? ", on your local network" : ", not on your local network");
}

std::vector<PanelRow> buildPanel(Pairing& pairing) {
  using Kind = PanelAction::Kind;
  std::vector<PanelRow> rows;
  rows.push_back({PanelRow::Style::title, "FlightSim Aide: devices", "", {}});

  const std::vector<PairRequest> pending = pairing.pending();
  if (!pending.empty()) {
    rows.push_back({PanelRow::Style::heading, "Asking to connect", "", {}});
    for (const PairRequest& r : pending) {
      PanelRow row;
      row.style = PanelRow::Style::device;
      row.text = describeDevice(r.name, r.details);
      row.detail = describeAddress(r.address);
      row.buttons = {{"Read only", {Kind::approveRead, r.id}},
                     {"Read and modify", {Kind::approveWrite, r.id}},
                     {"Deny", {Kind::deny, r.id}}};
      rows.push_back(row);
    }
  }

  const std::vector<PairedDevice> devices = pairing.devices();
  if (devices.empty()) {
    rows.push_back({PanelRow::Style::heading, "No device is allowed yet", "", {}});
    rows.push_back({PanelRow::Style::note,
                    "A device that asks to connect shows here and waits for your answer.", "", {}});
  } else {
    rows.push_back({PanelRow::Style::heading, "Allowed devices", "", {}});
    for (const PairedDevice& d : devices) {
      PanelRow row;
      row.style = PanelRow::Style::device;
      row.text = describeDevice(d.name, d.details);
      row.detail = (d.address.empty() ? std::string("address not known") : describeAddress(d.address)) +
                   (d.access == Access::write ? ". Can read and modify." : ". Can read only.");
      if (d.access == Access::write) {
        row.buttons.push_back({"Make read only", {Kind::makeRead, d.id}});
      } else {
        row.buttons.push_back({"Allow modify", {Kind::makeWrite, d.id}});
      }
      row.buttons.push_back({"Forget", {Kind::forget, d.id}});
      rows.push_back(row);
    }
  }

  PanelRow footer;
  footer.style = PanelRow::Style::footer;
  if (!devices.empty()) footer.buttons.push_back({"Forget all", {Kind::forgetAll, ""}});
  footer.buttons.push_back({"Close", {Kind::close, ""}});
  rows.push_back(footer);
  return rows;
}

bool applyPanelAction(Pairing& pairing, const PanelAction& action) {
  using Kind = PanelAction::Kind;
  switch (action.kind) {
    case Kind::approveRead:
      return pairing.approve(action.id, Access::read);
    case Kind::approveWrite:
      return pairing.approve(action.id, Access::write);
    case Kind::deny:
      return pairing.deny(action.id);
    case Kind::makeRead:
      return pairing.setAccess(action.id, Access::read);
    case Kind::makeWrite:
      return pairing.setAccess(action.id, Access::write);
    case Kind::forget:
      return pairing.forget(action.id);
    case Kind::forgetAll:
      pairing.forgetAll();
      return true;
    case Kind::none:
    case Kind::close:
      break;
  }
  return false;
}

}  // namespace flightsim_aide
