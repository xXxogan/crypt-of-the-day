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

class CryptGame extends FlameGame with KeyboardEvents {
  CryptGame({required this.onAction});

  final void Function(GameAction) onAction;
  final _renderer = FieldRenderer();

  GameState? _state;
  int _revision = -1;
  bool _dirty = false;
  double _fontSize = 16;

  double get fontSize => _fontSize;

  /// Новый размер шрифта перестраивает растр поля на следующем update.
  set fontSize(double value) {
    if (value == _fontSize) return;
    _fontSize = value;
    _dirty = true;
  }

  double _devicePixelRatio = 1;

  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) return;
    _devicePixelRatio = value;
    _dirty = true;
  }

  @override
  Color backgroundColor() => AppColors.background;

  void show(GameState state, int revision) {
    if (identical(state, _state) && revision == _revision) return;
    _state = state;
    _revision = revision;
    _dirty = true;
  }

  @override
  void update(double dt) {
    super.update(dt);
    final state = _state;
    if (_dirty && state != null) {
      _renderer.update(ScreenBuilder.build(state), _fontSize, _devicePixelRatio);
      _dirty = false;
    }
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    final state = _state;
    if (state == null) return;
    // Канвас Flame не обрезан по GameWidget: смещённая камерой карта залезала на HUD.
    canvas
      ..save()
      ..clipRect(Offset.zero & size.toSize());
    _renderer.render(canvas, _origin(state.playerPos));
    canvas.restore();
  }

  /// Центрирует `@`, но не уводит край карты внутрь экрана, если карта больше экрана.
  Offset _origin(Pos player) {
    final cell = _renderer.cell;
    double axis(double viewport, double cellSize, int count, int at) {
      final map = cellSize * count;
      if (map <= viewport) return (viewport - map) / 2;
      final centered = viewport / 2 - (at + 0.5) * cellSize;
      return centered.clamp(viewport - map, 0);
    }

    return Offset(
      axis(size.x, cell.width, FloorMap.width, player.x),
      axis(size.y, cell.height, FloorMap.height, player.y),
    );
  }

  @override
  KeyEventResult onKeyEvent(KeyEvent event, Set<LogicalKeyboardKey> keysPressed) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    // Shift + '.' на разных раскладках приходит как period с символом '>'.
    final action = event.character == '>' ? const Descend() : KeyBindings.actionFor(event.logicalKey);
    if (action == null) return KeyEventResult.ignored;
    onAction(action);
    return KeyEventResult.handled;
  }

  @override
  void onRemove() {
    _renderer.dispose();
    super.onRemove();
  }
}
