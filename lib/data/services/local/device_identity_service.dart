import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:equatable/equatable.dart';

/// How this device introduces itself to the plugin: words the person at the
/// sim knows it by (`PROTOCOL.md` section 14).
class DeviceIdentity extends Equatable {
  /// Creates an identity.
  const DeviceIdentity({required this.name, required this.details});

  /// The model, such as `Samsung SM-T380` or `iPhone 16`.
  final String name;

  /// The system, such as `Android 11`.
  final String details;

  @override
  List<Object?> get props => [name, details];
}

/// Reads the device's model and system.
abstract class DeviceIdentityService {
  /// Never throws: a device that cannot say gets a plain name.
  Future<DeviceIdentity> read();
}

/// [DeviceIdentityService] over `package:device_info_plus`.
class PlatformDeviceIdentityService implements DeviceIdentityService {
  /// Creates the service. [plugin] is injected so a test can stub it.
  PlatformDeviceIdentityService({DeviceInfoPlugin? plugin})
    : _plugin = plugin ?? DeviceInfoPlugin();

  final DeviceInfoPlugin _plugin;

  @override
  Future<DeviceIdentity> read() async {
    try {
      if (Platform.isAndroid) {
        final info = await _plugin.androidInfo;
        return DeviceIdentity(
          name: androidName(info.manufacturer, info.model),
          details: 'Android ${info.version.release}',
        );
      }
      if (Platform.isIOS) {
        final info = await _plugin.iosInfo;
        return DeviceIdentity(
          name: iosName(info.modelName, info.model),
          details: '${info.systemName} ${info.systemVersion}',
        );
      }
      if (Platform.isWindows) {
        final info = await _plugin.windowsInfo;
        return DeviceIdentity(name: info.computerName, details: 'Windows');
      }
      if (Platform.isMacOS) {
        final info = await _plugin.macOsInfo;
        return DeviceIdentity(
          name: info.computerName,
          details: 'macOS ${info.osRelease}',
        );
      }
      if (Platform.isLinux) {
        final info = await _plugin.linuxInfo;
        return DeviceIdentity(name: info.prettyName, details: 'Linux');
      }
    } on Object {
      // Fall through to the plain name.
    }
    return DeviceIdentity(
      name: 'FlightSim Aide on ${Platform.operatingSystem}',
      details: '',
    );
  }

  /// The marketing name, such as `iPhone 16`. A device newer than the package's
  /// list gets the text `Unknown device` there; its type (`iPad`, `iPhone`) says
  /// more than that.
  static String iosName(String modelName, String model) {
    final name = modelName.trim();
    return name.isEmpty || name == 'Unknown device' ? model : name;
  }

  /// `samsung` and `SM-T380` become `Samsung SM-T380`; a model that already
  /// starts with the maker is left alone.
  static String androidName(String manufacturer, String model) {
    final maker = manufacturer.trim();
    final type = model.trim();
    if (maker.isEmpty) return type;
    if (type.toLowerCase().startsWith(maker.toLowerCase())) {
      return type[0].toUpperCase() + type.substring(1);
    }
    final shown = maker[0].toUpperCase() + maker.substring(1);
    return '$shown $type';
  }
}
