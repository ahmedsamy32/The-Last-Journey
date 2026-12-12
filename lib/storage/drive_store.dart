import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../game/control_settings.dart';
import '../game/drive_world.dart';
import '../world/city_map_loader.dart';

class NewerDriveSave implements Exception {
  const NewerDriveSave();
}

class DriveStore {
  DriveStore._(this._preferences, ControlLayoutConfig config)
    : _settings = ValueNotifier(config);

  static const driveKey = 'last_delivery.driving_chapter';
  static const cityKey = 'last_delivery.real_city';
  static const settingsKey = 'last_delivery.campaign';
  static const controlsKey = 'last_delivery.controls';
  static const legacyKey = 'last_delivery.save';
  static const archiveKey = 'last_delivery.archive.pre_tell_el_kebir';

  final SharedPreferencesAsync _preferences;
  final ValueNotifier<ControlLayoutConfig> _settings;
  Future<void> _pending = Future.value();

  ValueListenable<ControlLayoutConfig> get settings => _settings;

  static Future<DriveStore> open({SharedPreferencesAsync? preferences}) async {
    final prefs = preferences ?? SharedPreferencesAsync();
    var settings = <String, dynamic>{};
    try {
      final saved = await prefs.getString(settingsKey);
      if (saved != null) {
        final decoded = jsonDecode(saved);
        if (decoded is Map<String, dynamic>) settings = decoded;
      }
    } catch (error, stack) {
      _logFailure(error, stack);
    }

    final legacySound = settings['sound'] != false;
    var config = ControlLayoutConfig.defaults(soundEnabled: legacySound);
    try {
      final encoded = await prefs.getString(controlsKey);
      if (encoded != null) {
        config = ControlLayoutConfig.decode(
          jsonDecode(encoded),
          legacySound: legacySound,
        );
      }
    } catch (error, stack) {
      _logFailure(error, stack);
    }

    final store = DriveStore._(prefs, config);
    store._enqueue(() async {
      if (await prefs.getString(archiveKey) != null) return;
      final legacy = await prefs.getString(legacyKey);
      if (legacy != null) await prefs.setString(archiveKey, legacy);
    });
    return store;
  }

  Future<DriveProgress> readDriveProgress({
    bool city = false,
    DriveProgress initial = const DriveProgress(),
    Rect bounds = DriveMap.bounds,
  }) async {
    await _pending;
    try {
      final saved = await _preferences.getString(city ? cityKey : driveKey);
      if (saved == null) return initial;
      final data = jsonDecode(saved);
      if (data is Map &&
          data['version'] is int &&
          (data['version'] as int) > DriveProgress.version) {
        throw const NewerDriveSave();
      }
      if (city && data is Map<String, dynamic> && data['cityScale'] == null) {
        void compress(Map<String, dynamic> record) {
          if (record['at'] case [final num x, final num z]) {
            record['at'] = [
              x * CityMapLoader.urbanScale,
              z * CityMapLoader.urbanScale,
            ];
          }
        }

        compress(data);
        if (data['vehicle'] case final Map<String, dynamic> vehicle) {
          compress(vehicle);
        }
      }
      return DriveProgress.decode(data, bounds: bounds, initial: initial);
    } on NewerDriveSave {
      rethrow;
    } catch (error, stack) {
      _logFailure(error, stack);
      return initial;
    }
  }

  void saveDriveProgress(DriveProgress progress, {bool city = false}) {
    final encoded = jsonEncode({
      ...progress.encode(),
      if (city) 'cityScale': CityMapLoader.urbanScale,
    });
    _enqueue(() => _preferences.setString(city ? cityKey : driveKey, encoded));
  }

  void setSound(bool enabled) {
    if (_settings.value.soundEnabled != enabled) {
      saveSettings(_settings.value.copyWith(soundEnabled: enabled));
    }
  }

  void saveSettings(ControlLayoutConfig config) {
    final encoded = jsonEncode(config.encode());
    _enqueue(() => _preferences.setString(controlsKey, encoded));
    _settings.value = config;
  }

  void _enqueue(Future<void> Function() write) {
    _pending = _pending.then((_) async {
      try {
        await write();
      } catch (error, stack) {
        _logFailure(error, stack);
      }
    });
  }

  static void _logFailure(Object error, StackTrace stack) => developer.log(
    'Could not access the driving save',
    error: error,
    stackTrace: stack,
  );

  Future<void> flush() => _pending;
  void dispose() => _settings.dispose();
}
