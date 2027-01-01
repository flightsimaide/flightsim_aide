import 'package:flightsim_aide/data/services/local/pairing_token_service.dart';

/// Tokens in memory.
class FakePairingTokenService implements PairingTokenService {
  /// The tokens by install id.
  final Map<String, String> tokens = {};

  @override
  Future<String?> tokenFor(String installId) async => tokens[installId];

  @override
  Future<void> save(String installId, String token) async =>
      tokens[installId] = token;

  @override
  Future<void> forget(String installId) async => tokens.remove(installId);
}
