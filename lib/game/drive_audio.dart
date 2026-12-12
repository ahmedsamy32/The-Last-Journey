import 'dart:async';
import 'dart:developer' as developer;

import 'package:audioplayers/audioplayers.dart';

import 'drive_world.dart' show DriveSound;

class DriveAudio {
  static const _stepAssets = [
    'audio/footstep_concrete_000.ogg',
    'audio/footstep_concrete_001.ogg',
    'audio/footstep_concrete_002.ogg',
    'audio/footstep_concrete_003.ogg',
  ];
  static const _stepVolumes = [.23, .25, .22, .24];

  final _effect = AudioPlayer();
  final _ambient = AudioPlayer();
  final _steps = AudioPlayer();
  Future<void>? _stepPlayback;
  int _nextStep = 0;
  bool _enabled = true;
  double _volume = 1;
  bool _playing = false;
  String? _ambientTrack;
  bool _closed = false;
  Future<void> _ambientQueue = Future.value();
  Future<void> _effectQueue = Future.value();

  void sync({
    required bool enabled,
    required bool active,
    required bool nearCanal,
    required double volume,
  }) {
    if (_closed) return;
    final volumeChanged = _volume != volume;
    final wasEnabled = _enabled;
    _volume = volume;
    _enabled = enabled && volume > 0;
    if (wasEnabled && !_enabled) {
      _effectQueue = _effectQueue.then((_) => _safely(_effect.stop));
    }
    final playing = _enabled && active;
    final track = !playing ? null : (nearCanal ? 'canal' : 'traffic');
    if (_ambientTrack == track) {
      if (playing && volumeChanged) {
        _ambientQueue = _ambientQueue.then((_) {
          if (_closed || _ambientTrack != track) return Future<void>.value();
          return _safely(
            () => _ambient.setVolume((nearCanal ? .20 : .25) * _volume),
          );
        });
      }
      return;
    }
    _playing = playing;
    _ambientTrack = track;
    if (!playing) unawaited(_stopSteps());

    _ambientQueue = _ambientQueue.then(
      (_) => _safely(() async {
        if (_closed || _ambientTrack != track) return;
        await _ambient.stop();
        if (track != null && _ambientTrack == track && !_closed) {
          await _ambient.setReleaseMode(ReleaseMode.loop);
          if (_ambientTrack == track && !_closed) {
            await _ambient.play(
              AssetSource('audio/$track.wav'),
              volume: (nearCanal ? .20 : .25) * _volume,
            );
          }
        }
      }),
    );
  }

  void play(DriveSound event) {
    if (_closed || !_playing) return;
    if (event == DriveSound.footstep) {
      _playStep();
      return;
    }
    _effectQueue = _effectQueue.then(
      (_) => _safely(() async {
        if (_closed || !_enabled) return;
        await _effect.stop();
        await _effect.play(
          AssetSource('audio/${event.name}.wav'),
          volume:
              _volume *
              (switch (event) {
                DriveSound.dog => .16,
                DriveSound.horn => .22,
                DriveSound.railWarning => .23,
                DriveSound.railJoint => .20,
                _ => .36,
              }),
        );
      }),
    );
  }

  void _playStep() {
    if (_stepPlayback != null) return;
    final index = _nextStep++ % _stepAssets.length;
    final playback = _safely(() async {
      await _steps.stop();
      if (!_closed && _playing) {
        await _steps.play(
          AssetSource(_stepAssets[index]),
          volume: _stepVolumes[index] * _volume,
        );
      }
    });
    _stepPlayback = playback;
    unawaited(playback.whenComplete(() => _stepPlayback = null));
  }

  Future<void> _stopSteps() async {
    await _stepPlayback;
    if (!_closed && !_playing) await _safely(_steps.stop);
  }

  Future<void> _safely(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      developer.log('Audio playback unavailable', error: error);
    }
  }

  void dispose() {
    _closed = true;
    unawaited(_ambientQueue.then((_) => _safely(_ambient.dispose)));
    unawaited(_effectQueue.then((_) => _safely(_effect.dispose)));
    unawaited(
      (_stepPlayback ?? Future<void>.value()).then(
        (_) => _safely(_steps.dispose),
      ),
    );
  }
}
