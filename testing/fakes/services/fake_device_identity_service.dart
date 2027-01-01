import 'package:flightsim_aide/data/services/local/device_identity_service.dart';

/// A [DeviceIdentityService] that answers a fixed identity.
class FakeDeviceIdentityService implements DeviceIdentityService {
  /// The answer.
  DeviceIdentity identity = const DeviceIdentity(
    name: 'Test tablet',
    details: 'Test OS 1',
  );

  @override
  Future<DeviceIdentity> read() async => identity;
}
