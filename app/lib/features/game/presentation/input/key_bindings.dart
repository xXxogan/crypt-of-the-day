import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/services.dart';

abstract final class KeyBindings {
  static final Map<LogicalKeyboardKey, GameAction> _bindings = {
    LogicalKeyboardKey.arrowUp: const Move(Direction.n),
    LogicalKeyboardKey.arrowDown: const Move(Direction.s),
    LogicalKeyboardKey.arrowLeft: const Move(Direction.w),
    LogicalKeyboardKey.arrowRight: const Move(Direction.e),
    LogicalKeyboardKey.keyW: const Move(Direction.n),
    LogicalKeyboardKey.keyA: const Move(Direction.w),
    LogicalKeyboardKey.keyS: const Move(Direction.s),
    LogicalKeyboardKey.keyD: const Move(Direction.e),
    LogicalKeyboardKey.keyQ: const Move(Direction.nw),
    LogicalKeyboardKey.keyE: const Move(Direction.ne),
    LogicalKeyboardKey.keyZ: const Move(Direction.sw),
    LogicalKeyboardKey.keyC: const Move(Direction.se),
    LogicalKeyboardKey.numpad8: const Move(Direction.n),
    LogicalKeyboardKey.numpad9: const Move(Direction.ne),
    LogicalKeyboardKey.numpad6: const Move(Direction.e),
    LogicalKeyboardKey.numpad3: const Move(Direction.se),
    LogicalKeyboardKey.numpad2: const Move(Direction.s),
    LogicalKeyboardKey.numpad1: const Move(Direction.sw),
    LogicalKeyboardKey.numpad4: const Move(Direction.w),
    LogicalKeyboardKey.numpad7: const Move(Direction.nw),
    LogicalKeyboardKey.numpad5: const Wait(),
    LogicalKeyboardKey.period: const Wait(),
    LogicalKeyboardKey.space: const Wait(),
    LogicalKeyboardKey.greater: const Descend(),
    LogicalKeyboardKey.enter: const Descend(),
  };

  static GameAction? actionFor(LogicalKeyboardKey key, {Tile? tile}) =>
      key == LogicalKeyboardKey.enter && tile == Tile.campfire ? const Finish() : _bindings[key];
}
