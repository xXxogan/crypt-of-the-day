import 'dart:ui';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/app/theme/app_fonts.dart';
import 'package:crypt_of_the_day/features/game/presentation/flame/isometric_field.dart';
import 'package:crypt_of_the_day/features/game/presentation/render/field_renderer.dart';
import 'package:crypt_of_the_day/features/game/presentation/render/screen_builder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('idle poses animate without advancing the run; a frozen pose is repeatable', () async {
    await AppFonts.ensureLoaded();
    final game = GameSession.start(42);
    final before = game.stateHash();
    final renderer = FieldRenderer()..update(ScreenBuilder.build(game.state));
    addTearDown(renderer.dispose);
    Future<List<int>> pixels(double seconds, {StepPreview? preview}) async {
      final recorder = PictureRecorder();
      renderer.render(
        Canvas(recorder),
        size: const Size(160, 128),
        origin: const Offset(80, 83) - IsometricField.center(game.state.playerPos),
        scale: 1,
        pixelRatio: 1,
        seconds: seconds,
        stepPreview: preview,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(160, 128);
      final bytes = await image.toByteData();
      image.dispose();
      picture.dispose();
      return bytes!.buffer.asUint8List();
    }

    final still = await pixels(0);
    expect(still.any((byte) => byte != 0), isTrue);
    expect(await pixels(0.8), isNot(orderedEquals(still)));
    expect(await pixels(0), orderedEquals(still));
    final east = game.state.playerPos + Direction.e;
    final highlighted = await pixels(0, preview: (pos: east, blocked: false));
    // The east tile is centered at (108, 96), its lower rim near (108, 105).
    const pixel = (105 * 160 + 108) * 4;
    expect(highlighted[pixel], greaterThan(still[pixel]));
    expect(highlighted.take(160 * 4), orderedEquals(still.take(160 * 4)));
    expect(game.stateHash(), before);
    expect(game.state.turn, 0);
  });

  test('lantern brightens the visible floor without changing remembered floor', () async {
    await AppFonts.ensureLoaded();
    const hero = Pos(0, 0);
    const remembered = Pos(1, 0);
    SceneCell floor(Pos pos, {required bool dim}) => (
      pos: pos,
      tile: Tile.floor,
      dim: dim,
      tall: false,
      variation: 0,
      rightFace: false,
      fixture: null,
      thresholdEdges: 0,
      corridorEdges: 0,
    );
    final cells = [floor(hero, dim: false), floor(remembered, dim: true)];
    final renderer = FieldRenderer();
    addTearDown(renderer.dispose);

    Future<List<int>> pixels({required bool showHero}) async {
      renderer.update((cells: cells, actors: [if (showHero) (pos: hero, kind: null, phase: 0)]));
      final recorder = PictureRecorder();
      renderer.render(
        Canvas(recorder),
        size: const Size(120, 100),
        origin: const Offset(40, 50),
        scale: 1,
        pixelRatio: 1,
        seconds: 0,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(120, 100);
      final bytes = await image.toByteData();
      image.dispose();
      picture.dispose();
      return bytes!.buffer.asUint8List();
    }

    final dark = await pixels(showHero: false);
    final lit = await pixels(showHero: true);
    const visiblePixel = (56 * 120 + 40) * 4;
    const rememberedPixel = (63 * 120 + 68) * 4;
    expect(lit[visiblePixel], greaterThan(dark[visiblePixel]));
    expect(lit.sublist(rememberedPixel, rememberedPixel + 4), dark.sublist(rememberedPixel, rememberedPixel + 4));
  });

  test('the campfire flickers only while visible and leaves a remembered tile marker', () async {
    final renderer = FieldRenderer();
    addTearDown(renderer.dispose);
    Future<List<int>> pixels(Tile tile, {required bool dim, required double seconds}) async {
      renderer.update((
        cells: [
          (
            pos: const Pos(0, 0),
            tile: tile,
            dim: dim,
            tall: false,
            variation: 0,
            rightFace: false,
            fixture: null,
            thresholdEdges: 0,
            corridorEdges: 0,
          ),
        ],
        actors: [],
      ));
      final recorder = PictureRecorder();
      renderer.render(
        Canvas(recorder),
        size: const Size(100, 100),
        origin: const Offset(50, 50),
        scale: 1,
        pixelRatio: 1,
        seconds: seconds,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(100, 100);
      final bytes = await image.toByteData();
      image.dispose();
      picture.dispose();
      return bytes!.buffer.asUint8List();
    }

    final lit = await pixels(Tile.campfire, dim: false, seconds: 0);
    expect(await pixels(Tile.campfire, dim: false, seconds: .8), isNot(orderedEquals(lit)));
    final remembered = await pixels(Tile.campfire, dim: true, seconds: 0);
    expect(await pixels(Tile.campfire, dim: true, seconds: .8), orderedEquals(remembered));
    expect(await pixels(Tile.floor, dim: true, seconds: 0), isNot(orderedEquals(remembered)));
  });
}
