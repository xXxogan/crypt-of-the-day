import 'dart:typed_data';
import 'dart:ui';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/app/theme/app_fonts.dart';
import 'package:crypt_of_the_day/features/game/presentation/render/creature_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all four silhouettes animate while feet and contact shadow stay fixed', () async {
    await AppFonts.ensureLoaded();
    final painter = CreatureRenderer();
    addTearDown(painter.dispose);
    Future<Uint8List> frame(MonsterKind? kind, double seconds) async {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder)..translate(32, 52);
      painter.draw(canvas, kind, seconds);
      final picture = recorder.endRecording();
      final image = await picture.toImage(64, 64);
      final bytes = await image.toByteData();
      image.dispose();
      picture.dispose();
      return bytes!.buffer.asUint8List();
    }

    final silhouettes = <Uint8List>[];
    for (final kind in [null, ...MonsterKind.values]) {
      final idle = await frame(kind, 0);
      final next = await frame(kind, .8);
      expect(idle, isNot(orderedEquals(next)), reason: '$kind has an idle animation');
      const feet = 49 * 64 * 4;
      expect(next.sublist(feet), orderedEquals(idle.sublist(feet)), reason: '$kind stays planted');
      for (final previous in silhouettes) {
        expect(idle, isNot(orderedEquals(previous)));
      }
      silhouettes.add(idle);
    }
  });
}
