part of 'drive_game.dart';

typedef _NativeActorClip = ({int index, double duration});

class _ActorSlot {
  _ActorSlot(this.model, this.clips, this.grip, this._restPose);

  final _DriveModelInstance model;
  final Map<String, _NativeActorClip> clips;
  final _ParcelGrip? grip;
  final Map<th.ThermionEntity, vm.Matrix4> _restPose;
  final _unposed = <th.ThermionEntity, vm.Matrix4>{};
  Object? key;
  (int, int, bool, int?)? _lastFrame;

  _ParcelPose? parcelPose(
    th.TransformManager transforms, {
    required bool backpack,
  }) {
    final grip = this.grip;
    if (grip == null) return null;
    final body = transforms.getWorldTransform(grip.torso);
    final foot = _ParcelGrip.boxBase(body, backpack: backpack);
    final front = _ParcelGrip.forward(body);
    return (
      point: _Vec3(foot.x, foot.y, -foot.z),
      yaw: math.atan2(front.x, -front.z),
      pitch: backpack
          ? _ParcelGrip.pitch(_Vec3(front.x, front.y, -front.z))
          : 0,
    );
  }

  Future<void> show(
    th.FilamentApp app,
    _ActorFrame? frame, {
    _ParcelPose? socket,
  }) async {
    final transforms = app.transformManager;
    key = frame?.key;
    if (frame == null) {
      await model.place(transforms, null);
      return;
    }
    model._applyTransform(transforms, (
      point: socket?.point ?? frame.point,
      yaw: socket?.yaw ?? frame.yaw,
      roll: 0,
      steer: 0,
    ), pitch: socket?.pitch ?? 0);
    final spec = _packedActors[frame.kind]!;
    final clip = clips[_actorClip(spec, frame.motion)];
    var newPose = false;
    if (clip != null) {
      const samplesPerSecond = 24;
      final seconds = _actorSample(frame.motion, frame.time, clip.duration);
      final sample = (seconds * samplesPerSecond).floor();
      final next = (clip.index, sample, frame.carrying, frame.riderStyle);
      if (_lastFrame != next) {
        // Idle leaves several seated foot and body channels untouched.
        // Start a different clip from the authored local joint transforms.
        final previous = _lastFrame;
        if (previous != null && previous.$1 != clip.index) {
          _restPose.forEach(transforms.setTransform);
        } else {
          _unposed.forEach(transforms.setTransform);
        }
        _unposed.clear();
        await model.asset.setGltfAnimationTime(
          clip.index,
          sample / samplesPerSecond,
        );
        _lastFrame = next;
        newPose = true;
      }
    }
    if (newPose &&
        (frame.carrying || frame.riderStyle != null) &&
        grip != null) {
      grip!.apply(
        riderStyle: frame.riderStyle,
        riderPoint: frame.riderStyle == null
            ? null
            : (p) => _filamentPoint(_worldPoint(frame.point, frame.yaw, p)),
        world: transforms.getWorldTransform,
        local: transforms.getLocalTransform,
        parent: (bone) => transforms.getParent(bone)!,
        write: (bone, matrix) {
          _unposed[bone] = transforms.getLocalTransform(bone);
          transforms.setTransform(bone, matrix);
        },
      );
      await app.animationManager.updateBoneMatrices(model.asset);
    }
    await model._applyVisibility(true);
  }
}

class _ThermionPackActors {
  final _slots = <_PackActor, List<_ActorSlot>>{};
  final _visible = <Object>{};

  bool contains(Object key) => _visible.contains(key);

  Future<void> load(_ThermionDriveScene scene) async {
    for (final MapEntry(key: kind, value: spec) in _packedActors.entries) {
      try {
        final models = await scene._load(
          spec.model,
          count: spec.instances,
          animated: spec.clips.isNotEmpty,
        );
        if (models.isEmpty) continue;
        final clips = <String, _NativeActorClip>{};
        if (spec.clips.isNotEmpty) {
          final asset = models.first.asset;
          final names = await asset.getGltfAnimationNames();
          for (final name in spec.clips.values) {
            final index = names.indexOf(name);
            if (index < 0) continue;
            clips[name] = (
              index: index,
              duration: await asset.getGltfAnimationDuration(index),
            );
          }
          if (!clips.containsKey(spec.clips[_ActorMotion.idle])) continue;
        }
        final app = scene.viewer.app;
        final transforms = app.transformManager;
        final slots = <_ActorSlot>[];
        for (final model in models) {
          final bones = clips.isEmpty
              ? const <th.ThermionEntity>[]
              : await model.asset.getBones();
          _ParcelGrip? grip;
          if (identical(spec.clips, _manClips)) {
            grip = _ParcelGrip.fromNames({
              for (final bone in bones)
                if (app.getNameForEntity(bone) case final String name)
                  name: bone,
            });
          }
          slots.add(
            _ActorSlot(model, clips, grip, {
              for (final bone in bones)
                bone: transforms.getLocalTransform(bone),
            }),
          );
        }
        _slots[kind] = slots;
      } catch (error) {
        debugPrint(
          'Could not set up packaged character ${spec.model.file}: $error',
        );
      }
    }
  }

  Future<void> draw(th.FilamentApp app, List<_ActorFrame> actors) async {
    final pending = <Future<void>>[];
    final visible = <Object>{};
    final carrier = actors.where((actor) => actor.carrying).firstOrNull;
    _ActorSlot? carrierSlot;
    (_ActorSlot, _ActorFrame)? socket;

    void show(_ActorSlot slot, _ActorFrame? frame) {
      if (frame != null) {
        visible.add(frame.key);
        if (carrier != null && frame.key == ('parcel', 0)) {
          socket = (slot, frame);
          return;
        }
        if (frame.key == carrier?.key) carrierSlot = slot;
      }
      pending.add(slot.show(app, frame));
    }

    for (final MapEntry(key: kind, value: models) in _slots.entries) {
      // The player is first in the pose list. Keep existing visible instances
      // in their slots so walking in and out of a chunk doesn't restart them.
      final frames = {
        for (final actor
            in actors.where((pose) => pose.kind == kind).take(models.length))
          actor.key: actor,
      };
      final spare = <_ActorSlot>[];
      for (final slot in models) {
        final pose = frames.remove(slot.key);
        if (pose == null) {
          spare.add(slot);
        } else {
          show(slot, pose);
        }
      }
      final rest = frames.values.iterator;
      for (final slot in spare) {
        show(slot, rest.moveNext() ? rest.current : null);
      }
    }
    await Future.wait(pending);
    if (socket case (final slot, final frame)) {
      await slot.show(
        app,
        frame,
        socket: carrierSlot?.parcelPose(
          app.transformManager,
          backpack: carrier?.riderStyle == 2,
        ),
      );
    }
    _visible
      ..clear()
      ..addAll(visible);
  }
}
