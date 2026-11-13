import 'package:crypt_engine/crypt_engine.dart';
import 'package:test/test.dart';

void main() {
  group('RunRecord', () {
    test('encode: 8 lowercase hex digits, colon, action codes', () {
      final r = RunRecord(0xABCDEF, [const Move(Direction.n), const Move(Direction.nw), const Wait(), const Descend()]);
      expect(r.encode(), '00abcdef:0789');
    });

    test('round-trips, including empty action list and max seed', () {
      for (final r in [
        const RunRecord(0, []),
        const RunRecord(0xFFFFFFFF, [Wait()]),
        RunRecord(12345, [for (var c = 0; c < 10; c++) GameAction.decode(c)]),
      ]) {
        final back = RunRecord.decode(r.encode());
        expect(back.daySeed, r.daySeed);
        expect(back.actions, orderedEquals(r.actions));
        expect(back.encode(), r.encode());
      }
    });

    test('decode rejects malformed input with FormatException', () {
      for (final bad in [
        '',
        '00000001',
        '0000001:01',
        '000000001:01',
        'zzzzzzzz:01',
        '0000000G:01',
        '00000001:0a',
        '00000001:0 1',
        '00000001:-1',
        '00000001:01:2',
      ]) {
        expect(() => RunRecord.decode(bad), throwsFormatException, reason: bad);
      }
    });

    test('decode accepts uppercase hex seed', () {
      expect(RunRecord.decode('0000ABCD:').daySeed, 0xABCD);
    });
  });
}
