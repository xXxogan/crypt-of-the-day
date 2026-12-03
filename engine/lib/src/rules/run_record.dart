import 'game_action.dart';

final class RunRecord {
  const RunRecord(this.daySeed, this.actions);

  static const formatVersion = 3;
  static const networkActionLimit = 10000;
  static const _prefix = '$formatVersion:';

  final int daySeed;
  final List<GameAction> actions;

  String encode() {
    final seed = (daySeed & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
    final encoded = StringBuffer('$_prefix$seed:');
    for (final action in actions) {
      encoded.write(action.code.toRadixString(16));
    }
    return encoded.toString();
  }

  static RunRecord decode(String s) {
    if (!s.startsWith(_prefix)) throw FormatException('Unsupported record format', s);
    final seedStart = _prefix.length;
    final colon = s.indexOf(':', seedStart);
    if (colon != seedStart + 8) throw FormatException('Expected 8 hex digits and ":"', s);
    final seedText = s.substring(seedStart, colon);
    // int.tryParse допускает знак и пробелы, поэтому форму проверяем явно.
    if (!RegExp(r'^[0-9a-fA-F]{8}$').hasMatch(seedText)) throw FormatException('Seed is not 8 hex digits', s);
    final actions = <GameAction>[];
    for (var i = colon + 1; i < s.length; i++) {
      if (s[i] == 'a') {
        actions.add(const Finish());
        continue;
      }
      final code = s.codeUnitAt(i) - 0x30;
      if (code < 0 || code > 9) throw FormatException('Action code is not a digit', s, i);
      actions.add(GameAction.decode(code));
    }
    return RunRecord(int.parse(seedText, radix: 16), actions);
  }
}
