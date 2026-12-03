import 'dart:math' as math;
import 'dart:ui';

import 'package:crypt_engine/crypt_engine.dart';

import '../../../../app/theme/app_colors.dart';
import '../flame/isometric_field.dart';
import 'creature_renderer.dart';
import 'crypt_terrain.dart';
import 'screen_builder.dart';

typedef StepPreview = ({Pos pos, bool blocked});

class FieldRenderer {
  final _terrain = CryptTerrain();
  final _creatures = CreatureRenderer();
  FieldScene _scene = (cells: [], actors: []);
  final _fixtures = <SceneCell>[];
  SceneCell? _campfire;
  final _wallHeights = <Pos, double>{};
  Path _litFloor = Path();
  Path _litWalls = Path();
  Image? _floor;
  (Size, Offset, double, double)? _view;

  void update(FieldScene scene) {
    _scene = scene;
    _view = null;
  }

  void render(
    Canvas canvas, {
    required Size size,
    required Offset origin,
    required double scale,
    required double pixelRatio,
    required double seconds,
    StepPreview? stepPreview,
    Map<Pos, bool> graves = const {},
    ({Pos pos, bool dim})? vial,
  }) {
    if (size.isEmpty) return;
    final view = (size, origin, scale, pixelRatio);
    if (_view != view) {
      _cacheTerrain(size, origin, scale, pixelRatio);
      _view = view;
    }
    final image = _floor!;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint(),
    );
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(scale);
    _lightFloor(canvas, seconds);
    _lightWalls(canvas, seconds);
    for (final cell in _fixtures) {
      final point = IsometricField.center(cell.pos);
      canvas.save();
      canvas.translate(point.dx, point.dy);
      _terrain.fixture(
        canvas,
        torch: cell.fixture == WallFixture.torch,
        seconds: seconds,
        rightFace: cell.rightFace,
        variation: cell.variation,
      );
      canvas.restore();
    }
    if (_campfire case final campfire?) {
      final point = IsometricField.center(campfire.pos) + CryptTerrain.campfireOffset;
      canvas.save();
      canvas.translate(point.dx, point.dy);
      _terrain.campfire(canvas, seconds: seconds, variation: campfire.variation);
      canvas.restore();
    }
    if (stepPreview != null) _drawStep(canvas, stepPreview);
    if (vial case (pos: final pos, dim: final dim)) {
      final point = IsometricField.center(pos);
      if (_inView(point, origin, scale, size)) {
        canvas.save();
        canvas.translate(point.dx, point.dy);
        _drawVial(canvas, dim);
        canvas.restore();
      }
    }
    for (final MapEntry(key: pos, value: dim) in graves.entries) {
      final point = IsometricField.center(pos);
      if (!_inView(point, origin, scale, size)) continue;
      canvas.save();
      canvas.translate(point.dx, point.dy);
      _drawGrave(canvas, dim);
      canvas.restore();
    }
    for (final actor in _scene.actors) {
      final point = IsometricField.center(actor.pos);
      canvas.save();
      canvas.translate(point.dx, point.dy);
      _creatures.draw(canvas, actor.kind, seconds, phase: actor.phase);
      canvas.restore();
    }
    canvas.restore();
  }

  bool _inView(Offset point, Offset origin, double scale, Size size) =>
      (Offset.zero & size).inflate(20 * scale).contains(origin + point * scale);

  void _drawVial(Canvas canvas, bool dim) {
    final paint = Paint()..color = AppColors.background.withValues(alpha: .75);
    canvas.drawOval(const Rect.fromLTWH(-8, -2, 16, 5), paint);
    final bottle = Path()
      ..moveTo(-3, -15)
      ..lineTo(-3, -11)
      ..quadraticBezierTo(-8, -9, -7, -5)
      ..quadraticBezierTo(0, 0, 7, -5)
      ..quadraticBezierTo(8, -9, 3, -11)
      ..lineTo(3, -15)
      ..close();
    paint.color = dim ? const Color(0xFF36534E) : const Color(0xFF54C6AB);
    canvas.drawPath(bottle, paint);
    paint.color = dim ? AppColors.divider : AppColors.accent;
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-3.5, -17, 7, 3), const Radius.circular(1)), paint);
    paint.color = dim ? AppColors.outline : const Color(0xFFB4F1D7);
    paint
      ..style = .stroke
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(-4, -7), const Offset(-2, -9), paint);
  }

  void _drawGrave(Canvas canvas, bool dim) {
    final paint = Paint()..color = AppColors.background.withValues(alpha: .75);
    canvas.drawOval(const Rect.fromLTWH(-9, -1, 18, 5), paint);
    final stone = Path()
      ..moveTo(-7, 0)
      ..lineTo(-7, -11)
      ..quadraticBezierTo(0, -20, 7, -11)
      ..lineTo(7, 0)
      ..close();
    paint.color = dim ? AppColors.panel : AppColors.divider;
    canvas.drawPath(stone, paint);
    paint
      ..color = dim ? AppColors.divider : AppColors.muted
      ..style = .stroke
      ..strokeWidth = 1.5;
    canvas.drawPath(stone, paint);
    canvas.drawLine(const Offset(-3.5, -8), const Offset(3.5, -8), paint);
    canvas.drawLine(const Offset(0, -11), const Offset(0, -3.5), paint);
  }

  void _lightFloor(Canvas canvas, double seconds) {
    canvas.save();
    canvas.clipPath(_litFloor, doAntiAlias: false);
    for (final cell in _fixtures) {
      if (cell.fixture != WallFixture.torch) continue;
      final offset = cell.rightFace ? 17.0 : -17.0;
      final center = IsometricField.center(cell.pos).translate(offset, 12);
      final flicker = CryptTerrain.torchFlicker(seconds, cell.variation);
      _glow(canvas, center, 78 + flicker * 5, .29 + flicker * .045);
    }
    for (final actor in _scene.actors) {
      if (actor.kind == null) {
        _glow(canvas, IsometricField.center(actor.pos).translate(9, 2), 59, .27);
      }
    }
    if (_campfire case final campfire?) {
      final center = IsometricField.center(campfire.pos) + CryptTerrain.campfireOffset;
      final flicker = CryptTerrain.torchFlicker(seconds, campfire.variation);
      _glow(canvas, center, 90 + flicker * 6, .44 + flicker * .05);
    }
    canvas.restore();
  }

  void _lightWalls(Canvas canvas, double seconds) {
    canvas.save();
    canvas.clipPath(_litWalls, doAntiAlias: false);
    for (final cell in _fixtures) {
      if (cell.fixture != WallFixture.torch) continue;
      final center = IsometricField.center(cell.pos).translate(cell.rightFace ? 14 : -14, -16.5);
      final flicker = CryptTerrain.torchFlicker(seconds, cell.variation);
      _glow(canvas, center, 40 + flicker * 4, .40 + flicker * .065, stretch: 1);
    }
    canvas.restore();
  }

  void _glow(
    Canvas canvas,
    Offset center,
    double radius,
    double opacity, {
    double stretch = IsometricField.halfHeight / IsometricField.halfWidth,
  }) {
    const amber = Color(0xffffa250);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(1, stretch);
    canvas.drawCircle(
      Offset.zero,
      radius,
      Paint()
        ..shader = Gradient.radial(
          Offset.zero,
          radius,
          [amber.withValues(alpha: opacity), amber.withValues(alpha: opacity * .37), amber.withValues(alpha: 0)],
          [0, .55, 1],
        ),
    );
    canvas.restore();
  }

  void _drawStep(Canvas canvas, StepPreview preview) {
    final height = _wallHeights[preview.pos] ?? 0;
    final center = IsometricField.center(preview.pos).translate(0, -height);
    final cue = _diamond(center, inset: 2);
    final color = preview.blocked ? const Color(0xffed886f) : const Color(0xffffd394);
    canvas.drawPath(cue, Paint()..color = color.withValues(alpha: .22));
    canvas.drawPath(
      cue,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.45,
    );
  }

  Path _diamond(Offset center, {double inset = 0}) {
    final w = IsometricField.halfWidth - inset;
    final h = IsometricField.halfHeight - inset;
    return Path()
      ..moveTo(center.dx - w, center.dy)
      ..lineTo(center.dx, center.dy - h)
      ..lineTo(center.dx + w, center.dy)
      ..lineTo(center.dx, center.dy + h)
      ..close();
  }

  /// Rasterize only the viewport on turns or resize. Idle frames reuse this image.
  void _cacheTerrain(Size size, Offset origin, double scale, double pixelRatio) {
    final ratio = math.min(pixelRatio, 4096 / size.longestSide);
    final width = (size.width * ratio).ceil();
    final height = (size.height * ratio).ceil();
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(width / size.width, height / size.height)
      ..translate(origin.dx, origin.dy)
      ..scale(scale);
    // Include raised masonry and the outer reach of the torch glow.
    final bounds = (Offset.zero & size).inflate(96 * scale);
    _fixtures.clear();
    _campfire = null;
    _wallHeights.clear();
    final floor = Path();
    final walls = Path();
    final rememberedWalls = Path();
    final visibleWalls = Path();
    for (final cell in _scene.cells) {
      final point = IsometricField.center(cell.pos);
      if (!bounds.contains(origin + point * scale)) continue;
      canvas.save();
      canvas.translate(point.dx, point.dy);
      _terrain.tile(
        canvas,
        cell.tile,
        variation: cell.variation,
        dim: cell.dim,
        tall: cell.tall,
        thresholdEdges: cell.thresholdEdges,
        corridorEdges: cell.corridorEdges,
      );
      canvas.restore();
      if (cell.tile == Tile.wall) {
        final height = CryptTerrain.wallHeight(cell.tall);
        final shape = _wallSilhouette(point, height);
        walls.addPath(shape, Offset.zero);
        if (cell.dim) {
          rememberedWalls.addPath(shape, Offset.zero);
        } else {
          visibleWalls.addPath(shape, Offset.zero);
          _wallHeights[cell.pos] = height;
        }
      } else if (!cell.dim) {
        floor.addPath(_diamond(point), Offset.zero);
        if (cell.tile == Tile.campfire) _campfire = cell;
      }
      if (cell.fixture != null) _fixtures.add(cell);
    }
    // Raised stone overlaps earlier floor tiles in the isometric projection.
    _litFloor = Path.combine(PathOperation.difference, floor, walls);
    _litWalls = Path.combine(PathOperation.difference, visibleWalls, rememberedWalls);
    final picture = recorder.endRecording();
    _floor?.dispose();
    _floor = picture.toImageSync(width, height);
    picture.dispose();
  }

  Path _wallSilhouette(Offset point, double height) {
    final Offset(:dx, :dy) = point;
    const w = IsometricField.halfWidth;
    const h = IsometricField.halfHeight;
    return Path()
      ..moveTo(dx - w, dy - height)
      ..lineTo(dx, dy - height - h)
      ..lineTo(dx + w, dy - height)
      ..lineTo(dx + w, dy)
      ..lineTo(dx, dy + h)
      ..lineTo(dx - w, dy)
      ..close();
  }

  void dispose() {
    _floor?.dispose();
    _floor = null;
    _view = null;
    _terrain.dispose();
    _creatures.dispose();
  }
}
