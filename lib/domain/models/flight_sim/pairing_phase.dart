/// How asking the plugin's user for access is going (`PROTOCOL.md` section
/// 14).
enum PairingPhase {
  /// The request was sent; the user of the sim has not answered yet.
  waiting,

  /// The user said no to this device.
  denied,

  /// Nobody answered in time, so the request lapsed.
  expired,
}
