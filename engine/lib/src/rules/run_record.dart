import 'game_action.dart';

final class RunRecord {
  const RunRecord(this.daySeed, this.actions);

  final int daySeed;
  final List<GameAction> actions;

  String encode() {
    final seed = (daySeed & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
    return '$seed:${actions.map((a) => a.code).join()}';
  }

  static RunRecord decode(String s) {
    final colon = s.indexOf(':');
    if (colon != 8) throw FormatException('Expected 8 hex digits and ":"', s);
    final seedText = s.substring(0, 8);
    // int.tryParse допускает знак и пробелы, поэтому форму проверяем явно.
    if (!RegExp(r'^[0-9a-fA-F]{8}$').hasMatch(seedText)) throw FormatException('Seed is not 8 hex digits', s);
    final actions = <GameAction>[];
    for (var i = colon + 1; i < s.length; i++) {
      final code = s.codeUnitAt(i) - 0x30;
      if (code < 0 || code > 9) throw FormatException('Action code is not a digit', s, i);
      actions.add(GameAction.decode(code));
    }
    return RunRecord(int.parse(seedText, radix: 16), actions);
  }
}
