import 'preferences_service.dart';

/// Keeps the pairing tokens (`plugin/PROTOCOL.md` section 14), one per plugin
/// install, so a new IP address or port of the same plugin keeps its pairing.
abstract class PairingTokenService {
  /// The token for the plugin install [installId], or null.
  Future<String?> tokenFor(String installId);

  /// Keeps [token] for [installId].
  Future<void> save(String installId, String token);

  /// Forgets the token for [installId] (the plugin no longer accepts it).
  Future<void> forget(String installId);
}

/// [PairingTokenService] over [PreferencesService].
class PreferencesPairingTokenService implements PairingTokenService {
  /// Creates the service.
  PreferencesPairingTokenService(this._preferences);

  final PreferencesService _preferences;

  static String _key(String installId) => 'pairing_token_$installId';

  @override
  Future<String?> tokenFor(String installId) =>
      _preferences.getString(_key(installId));

  @override
  Future<void> save(String installId, String token) =>
      _preferences.setString(_key(installId), token);

  @override
  Future<void> forget(String installId) => _preferences.remove(_key(installId));
}
