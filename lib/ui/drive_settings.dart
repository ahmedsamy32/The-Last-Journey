import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../game/control_settings.dart';
import '../game/drive_game.dart';
import '../storage/drive_store.dart';
import 'about_screen.dart';
import 'drive_controls.dart';
import 'drive_theme.dart';
import 'drive_viewport.dart';

class DriveSettingsFlow extends StatefulWidget {
  const DriveSettingsFlow({
    super.key,
    required this.save,
    required this.onClose,
    this.embedded = false,
  });

  final DriveStore save;
  final VoidCallback onClose;
  final bool embedded;

  @override
  State<DriveSettingsFlow> createState() => _DriveSettingsFlowState();
}

class _DriveSettingsFlowState extends State<DriveSettingsFlow> {
  bool _editing = false;

  void _close() {
    if (_editing) {
      setState(() => _editing = false);
    } else {
      widget.onClose();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: !widget.embedded && !_editing,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _close();
    },
    child: Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          _close();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: _editing
          ? Stack(
              fit: StackFit.expand,
              children: [
                if (!widget.embedded)
                  _SettingsViewport(config: widget.save.settings.value),
                ControlLayoutEditorOverlay(
                  config: widget.save.settings.value,
                  onCancel: _close,
                  onSave: (layout) {
                    widget.save.saveSettings(
                      widget.save.settings.value.copyWith(
                        placements: layout.placements,
                      ),
                    );
                    _close();
                  },
                ),
              ],
            )
          : ValueListenableBuilder<ControlLayoutConfig>(
              valueListenable: widget.save.settings,
              builder: (context, config, _) => _SettingsPanel(
                config: config,
                onSave: widget.save.saveSettings,
                onSoundChanged: widget.save.setSound,
                onEdit: () => setState(() => _editing = true),
                onClose: _close,
              ),
            ),
    ),
  );
}

class _SettingsViewport extends StatefulWidget {
  const _SettingsViewport({required this.config});
  final ControlLayoutConfig config;

  @override
  State<_SettingsViewport> createState() => _SettingsViewportState();
}

class _SettingsViewportState extends State<_SettingsViewport> {
  late final DrivingGame _game = DrivingGame(settings: widget.config);

  @override
  void dispose() {
    _game.disposeSession();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      DriveViewport(game: _game, showModels: false);
}

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({
    required this.config,
    required this.onSave,
    required this.onSoundChanged,
    required this.onEdit,
    required this.onClose,
  });

  final ControlLayoutConfig config;
  final ValueChanged<ControlLayoutConfig> onSave;
  final ValueChanged<bool> onSoundChanged;
  final VoidCallback onEdit, onClose;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xee11162b),
    child: SafeArea(
      minimum: const EdgeInsets.all(8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1060),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    const Icon(Icons.settings, color: lanternGold),
                    const SizedBox(width: 9),
                    const Expanded(
                      child: Text(
                        'الإعدادات',
                        style: TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => AboutScreen.open(context),
                      child: const Text('عن اللعبة'),
                    ),
                    TextButton(onPressed: onClose, child: const Text('رجوع')),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final driving = _SettingsSection(
                      title: 'التحكم والقيادة',
                      icon: Icons.gamepad_outlined,
                      children: [
                        InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'نوع توجيه المركبات',
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<SteeringMode>(
                              isExpanded: true,
                              isDense: true,
                              value: config.steeringMode,
                              items: [
                                for (final mode in SteeringMode.values)
                                  DropdownMenuItem(
                                    value: mode,
                                    child: Text(mode.label),
                                  ),
                              ],
                              onChanged: (value) {
                                if (value != null) {
                                  onSave(config.copyWith(steeringMode: value));
                                }
                              },
                            ),
                          ),
                        ),
                        _SettingSlider(
                          label: 'حساسية التوجيه',
                          value: config.steeringSensitivity,
                          min: .5,
                          max: 2,
                          divisions: 15,
                          display: _multiplier,
                          onCommit: (value) => onSave(
                            config.copyWith(steeringSensitivity: value),
                          ),
                        ),
                        _SettingSlider(
                          label: 'حساسية دوران الكاميرا',
                          value: config.cameraSensitivity,
                          min: .5,
                          max: 2,
                          divisions: 15,
                          display: _multiplier,
                          onCommit: (value) =>
                              onSave(config.copyWith(cameraSensitivity: value)),
                        ),
                        const _SettingLabel('وضع اليد'),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final hand in ControlHandedness.values)
                              ChoiceChip(
                                label: Text(hand.label),
                                selected: config.handedness == hand,
                                onSelected: (selected) {
                                  if (selected) {
                                    onSave(config.copyWith(handedness: hand));
                                  }
                                },
                              ),
                          ],
                        ),
                        Text(
                          config.handedness == ControlHandedness.standard
                              ? 'التوجيه يسار والبنزين يمين'
                              : 'التوجيه يمين والبنزين يسار',
                          style: const TextStyle(
                            color: nightMuted,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 12),
                        NightButton(
                          text: 'تخصيص لوحة التحكم',
                          icon: Icons.open_with,
                          primary: true,
                          onPressed: onEdit,
                        ),
                      ],
                    );
                    final preferences = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SettingsSection(
                          title: 'الصوت والاهتزاز',
                          icon: config.soundEnabled
                              ? Icons.volume_up_outlined
                              : Icons.volume_off_outlined,
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: config.soundEnabled,
                              title: const Text('المؤثرات الصوتية'),
                              onChanged: onSoundChanged,
                            ),
                            _SettingSlider(
                              label: 'مستوى الصوت',
                              value: config.volume,
                              min: 0,
                              max: 1,
                              divisions: 20,
                              display: _percent,
                              onCommit: config.soundEnabled
                                  ? (value) =>
                                        onSave(config.copyWith(volume: value))
                                  : null,
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: config.hapticsEnabled,
                              title: const Text(
                                'الاهتزاز عند التفاعل والاصطدام',
                              ),
                              onChanged: (value) => onSave(
                                config.copyWith(hapticsEnabled: value),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _SettingsSection(
                          title: 'العرض والأداء',
                          icon: Icons.display_settings_outlined,
                          children: [
                            const _SettingLabel('جودة الرسومات'),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                for (final quality in GraphicsQuality.values)
                                  ChoiceChip(
                                    label: Text(quality.label),
                                    selected: config.graphicsQuality == quality,
                                    onSelected: (selected) {
                                      if (selected) {
                                        onSave(
                                          config.copyWith(
                                            graphicsQuality: quality,
                                          ),
                                        );
                                      }
                                    },
                                  ),
                              ],
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: config.showHints,
                              title: const Text('إظهار تلميحات الأزرار'),
                              onChanged: (value) =>
                                  onSave(config.copyWith(showHints: value)),
                            ),
                          ],
                        ),
                      ],
                    );
                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(6),
                      child: box.maxWidth >= 690
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: driving),
                                const SizedBox(width: 10),
                                Expanded(child: preferences),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                driving,
                                const SizedBox(height: 10),
                                preferences,
                              ],
                            ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

String _multiplier(double value) =>
    '${arabicDigits(value.toStringAsFixed(2))}×';
String _percent(double value) => '${arabicDigits((value * 100).round())}٪';

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.icon,
    required this.children,
  });
  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: nightPanel,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: nightBorder),
      borderRadius: BorderRadius.circular(14),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: lanternGold, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
}

class _SettingLabel extends StatelessWidget {
  const _SettingLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 13,
      color: nightMuted,
      fontWeight: FontWeight.w700,
    ),
  );
}

class _SettingSlider extends StatefulWidget {
  const _SettingSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.display,
    required this.onCommit,
  });

  final String label;
  final double value, min, max;
  final int divisions;
  final String Function(double) display;
  final ValueChanged<double>? onCommit;

  @override
  State<_SettingSlider> createState() => _SettingSliderState();
}

class _SettingSliderState extends State<_SettingSlider> {
  double? _pending;

  @override
  Widget build(BuildContext context) {
    final commit = widget.onCommit;
    final current = _pending ?? widget.value;
    return _SliderLine(
      label: widget.label,
      value: current,
      min: widget.min,
      max: widget.max,
      display: widget.display(current),
      divisions: widget.divisions,
      onChanged: commit == null
          ? null
          : (value) => setState(() => _pending = value),
      onChangeEnd: commit == null
          ? null
          : (value) {
              setState(() => _pending = null);
              commit(value);
            },
    );
  }
}

class _SliderLine extends StatelessWidget {
  const _SliderLine({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.divisions,
    required this.onChanged,
    this.onChangeEnd,
    this.compact = false,
  });

  final String label, display;
  final double value, min, max;
  final int divisions;
  final bool compact;
  final ValueChanged<double>? onChanged, onChangeEnd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: nightMuted, fontSize: 12),
            ),
          ),
          Text(
            display,
            style: const TextStyle(color: lanternGold, fontSize: 12),
          ),
        ],
      ),
      SizedBox(
        height: compact ? 31 : 38,
        child: Slider(
          min: min,
          max: max,
          value: value,
          label: display,
          divisions: divisions,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
          semanticFormatterCallback: (_) => '$label $display',
        ),
      ),
    ],
  );
}

class ControlLayoutEditorOverlay extends StatefulWidget {
  const ControlLayoutEditorOverlay({
    super.key,
    required this.config,
    required this.onSave,
    required this.onCancel,
  });
  final ControlLayoutConfig config;
  final ValueChanged<ControlLayoutConfig> onSave;
  final VoidCallback onCancel;

  @override
  State<ControlLayoutEditorOverlay> createState() =>
      _ControlLayoutEditorOverlayState();
}

class _ControlLayoutEditorOverlayState
    extends State<ControlLayoutEditorOverlay> {
  late ControlLayoutConfig _draft = widget.config;
  DriveControl _selected = DriveControl.steering;
  int? _pointer;
  bool _driving = true;
  DriveControl? _dragId;
  Offset _dragStart = Offset.zero;
  Offset _startingCenter = Offset.zero;
  bool _moved = false;

  void _transform(
    ControlBoardLayout layout,
    DriveControl id,
    Offset wanted, {
    double? scale,
    bool snap = false,
  }) {
    final current = _draft.placement(id);
    final next = scale ?? current.scale;
    final keepDock = scale != null && _draft.usesUtilityRow(id);
    final center = keepDock
        ? null
        : layout.editCenter(id, wanted, next, snap: snap);
    if (center == null && !keepDock) return;
    setState(
      () => _draft = _draft.copyWith(
        placements: {
          ..._draft.placements,
          id: current.copyWith(
            center: center == null ? current.center : layout.normalized(center),
            scale: next,
          ),
        },
      ),
    );
  }

  void _setOpacity(double value) => setState(
    () => _draft = _draft.copyWith(
      placements: {
        ..._draft.placements,
        _selected: _draft.placement(_selected).copyWith(opacity: value),
      },
    ),
  );

  void _reset() {
    _stopDrag();
    setState(() => _draft = _draft.resetLayout());
  }

  void _stopDrag() {
    _pointer = null;
    _dragId = null;
    _moved = false;
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0x57101427),
    child: SafeArea(
      minimum: const EdgeInsets.all(8),
      child: LayoutBuilder(
        builder: (context, viewport) {
          final layout = ControlBoardLayout(
            viewport.biggest,
            _draft,
            editing: true,
          );
          return Stack(
            children: [
              for (final entry in layout.boxes.entries)
                Positioned.fromRect(
                  key: ValueKey('editor-${entry.key.name}'),
                  rect: entry.value,
                  child: Semantics(
                    label: entry.key.label,
                    selected: entry.key == _selected,
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (event) {
                        if (_pointer != null) return;
                        _pointer = event.pointer;
                        _dragId = entry.key;
                        _dragStart = event.position;
                        _startingCenter = entry.value.center;
                        _moved = false;
                        setState(() => _selected = entry.key);
                      },
                      onPointerMove: (event) {
                        if (_pointer != event.pointer || _dragId != entry.key) {
                          return;
                        }
                        final delta = event.position - _dragStart;
                        if (!_moved && delta.distance < 3) return;
                        _moved = true;
                        _transform(layout, entry.key, _startingCenter + delta);
                      },
                      onPointerUp: (event) {
                        if (_pointer != event.pointer) return;
                        if (_moved) {
                          _transform(
                            layout,
                            entry.key,
                            _startingCenter + event.position - _dragStart,
                            snap: true,
                          );
                        }
                        _stopDrag();
                      },
                      onPointerCancel: (event) {
                        if (_pointer == event.pointer) _stopDrag();
                      },
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          border: Border.all(
                            width: entry.key == _selected ? 2 : 1,
                            color: entry.key == _selected
                                ? lanternGold
                                : nightBorder,
                          ),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Opacity(
                          opacity: _draft.placement(entry.key).opacity,
                          child: ControlPreview(
                            id: entry.key,
                            settings: _draft,
                            driving: _driving,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: layout.area.top,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 660),
                    child: _toolbar(context, layout, viewport.maxWidth < 625),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _toolbar(
    BuildContext context,
    ControlBoardLayout layout,
    bool compact,
  ) {
    final placement = _draft.placement(_selected);
    final rect = layout.boxes[_selected];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: nightPanel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: nightBorder),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _selected.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                _action(
                  _driving ? 'معاينة المشي' : 'معاينة القيادة',
                  _driving ? Icons.directions_walk : Icons.two_wheeler,
                  () => setState(() => _driving = !_driving),
                  compact: compact,
                ),
                _action(
                  'استعادة الافتراضي',
                  Icons.restart_alt,
                  _reset,
                  compact: compact,
                ),
                _action(
                  'إلغاء',
                  Icons.close,
                  widget.onCancel,
                  compact: compact,
                ),
                _action(
                  'حفظ التخطيط',
                  Icons.check,
                  () => widget.onSave(_draft),
                  compact: compact,
                  primary: true,
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: _SliderLine(
                    label: 'حجم الزر',
                    value: placement.scale,
                    min: .7,
                    max: 1.4,
                    display: _multiplier(placement.scale),
                    divisions: 14,
                    compact: true,
                    onChanged: rect == null
                        ? null
                        : (value) => _transform(
                            layout,
                            _selected,
                            rect.center,
                            scale: value,
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SliderLine(
                    label: 'الشفافية',
                    value: placement.opacity,
                    min: .4,
                    max: 1,
                    display: _percent(placement.opacity),
                    divisions: 12,
                    compact: true,
                    onChanged: _setOpacity,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _action(
    String label,
    IconData icon,
    VoidCallback callback, {
    required bool compact,
    bool primary = false,
  }) {
    final color = primary ? lanternGold : warmPaper;
    if (compact) {
      return IconButton(
        icon: Icon(icon, size: 19),
        color: color,
        tooltip: label,
        onPressed: callback,
        style: IconButton.styleFrom(
          minimumSize: const Size(37, 38),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );
    }
    return TextButton(
      onPressed: callback,
      style: TextButton.styleFrom(
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        minimumSize: const Size(0, 38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }
}
