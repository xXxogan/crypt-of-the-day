import 'dart:ui';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:flame/events.dart';
import 'package:flame/game.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult;

import '../../../../app/theme/app_colors.dart';
import '../input/key_bindings.dart';
import '../render/field_renderer.dart';
import '../render/screen_builder.dart';
import 'camera_math.dart';
import 'isometric_field.dart';

class CryptGame extends FlameGame with KeyboardEvents {
  CryptGame({required this.onAction});

  final void Function(GameAction) onAction;
  final _renderer = FieldRenderer();

  GameState? _state;
  int _revision = -1;
  bool _dirty = false;
  double fieldScale = 1;
  double devicePixelRatio = 1;
  bool reduceMotion = false;
  Map<Pos, bool> graves = const {};
  double _elapsed = 0;
  FloorMap? _map;
  Pos? _previewTarget;
  double? _previewTimeLeft;
  static const _previewDuration = .24;

  StepPreview? get stepPreview {
    final state = _state;
    final target = _previewTarget;
    if (state == null ||
        target == null ||
        !state.map.inBounds(target) ||
        state.visible[target.y * FloorMap.width + target.x] == 0) {
      return null;
    }
    return (pos: target, blocked: state.map.at(target) == Tile.wall);
  }

  void previewMove(Direction? direction) {
    final state = _state;
    _previewTarget = state == null || direction == null ? null : state.playerPos + direction;
    _previewTimeLeft = null;
  }

  void act(GameAction action) {
    previewMove(action is Move ? action.direction : null);
    _previewTimeLeft = _previewTarget == null ? null : _previewDuration;
    onAction(action);
  }

  FieldOverlay overlay = CameraMath.noOverlay;

  @override
  Color backgroundColor() => AppColors.background;

  void show(GameState state, int revision) {
    if (identical(state, _state) && revision == _revision) return;
    if (!identical(_map, state.map)) {
      _map = state.map;
      previewMove(null);
    }
    _state = state;
    _revision = revision;
    _dirty = true;
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (!reduceMotion) _elapsed += dt;
    final timeLeft = _previewTimeLeft;
    if (timeLeft != null) {
      if (timeLeft <= dt) {
        previewMove(null);
      } else {
        _previewTimeLeft = timeLeft - dt;
      }
    }
    final state = _state;
    if (_dirty && state != null) {
      _renderer.update(ScreenBuilder.build(state));
      _dirty = false;
    }
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    final state = _state;
    if (state == null) return;
    final field = size.toSize();
    final safe = CameraMath.safeArea(field, overlay.dpad, top: overlay.top, bottom: overlay.bottom);
    final origin = IsometricField.origin(
      state.playerPos,
      safe: safe,
      focus: overlay.focusOnCenter ? field.center(Offset.zero) : safe.center,
      scale: fieldScale,
    );
    final vial = state.vial;
    final vialIndex = vial == null ? null : vial.y * FloorMap.width + vial.x;
    _renderer.render(
      canvas,
      size: field,
      origin: origin,
      scale: fieldScale,
      pixelRatio: devicePixelRatio,
      seconds: reduceMotion ? 0 : _elapsed,
      stepPreview: stepPreview,
      graves: graves,
      vial: vial != null && vialIndex != null && state.explored[vialIndex] != 0
          ? (pos: vial, dim: state.visible[vialIndex] == 0)
          : null,
    );
  }

  @override
  KeyEventResult onKeyEvent(KeyEvent event, Set<LogicalKeyboardKey> keysPressed) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    // Shift + '.' на разных раскладках приходит как period с символом '>'.
    final state = _state;
    final action = event.character == '>'
        ? const Descend()
        : KeyBindings.actionFor(event.logicalKey, tile: state?.map.at(state.playerPos));
    if (action == null) return KeyEventResult.ignored;
    act(action);
    return KeyEventResult.handled;
  }

  @override
  void onGameResize(Vector2 size) {
    if (hasLayout && size != canvasSize) previewMove(null);
    super.onGameResize(size);
  }

  @override
  void onRemove() {
    previewMove(null);
    _renderer.dispose();
    super.onRemove();
  }
}
