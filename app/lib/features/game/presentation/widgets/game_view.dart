import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:crypt_engine/crypt_engine.dart';
import 'package:flame/game.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/router/app_router.dart';
import '../../../../core/network/daily_api.dart';
import '../../../../l10n/l10n.dart';
import '../cubit/game_cubit.dart';
import '../cubit/game_state.dart';
import '../flame/crypt_game.dart';
import '../input/swipe_interpreter.dart';
import 'dpad.dart';
import 'game_layout.dart';

class GameView extends StatefulWidget {
  const GameView({super.key, this.attemptDate, this.loadGraves});

  final DateTime? attemptDate;
  final Future<List<DailyGrave>> Function(DateTime, int)? loadGraves;

  @override
  State<GameView> createState() => _GameViewState();
}

class _GameViewState extends State<GameView> {
  static const _turnLimitWarningMargin = 100;

  Offset _swipe = Offset.zero;
  final _gameFocus = FocusNode();
  final _graveFocus = FocusNode(debugLabel: 'Grave action');
  (DateTime, int)? _graveScope;
  Object? _graveRequest;
  List<DailyGrave> _graves = const [];
  List<DailyGrave> _exploredGraves = const [];

  late final CryptGame _game = CryptGame(onAction: context.read<GameCubit>().act);

  @override
  void initState() {
    super.initState();
    final state = context.read<GameCubit>().state;
    if (state case GameFinished(:final summary)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.router.replace(ResultRoute(summary: summary));
      });
    } else {
      _show(state);
      if (_isNearTurnLimit(state)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showTurnLimitWarning();
        });
      }
    }
  }

  bool _isNearTurnLimit(GameUiState state) =>
      widget.attemptDate != null &&
      state is GamePlaying &&
      state.game.turn >= RunRecord.networkActionLimit - _turnLimitWarningMargin;

  void _showTurnLimitWarning() {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.attemptTurnLimitNear(RunRecord.networkActionLimit))));
  }

  void _show(GameUiState state) {
    if (state case GamePlaying(:final game, :final revision)) {
      _game.show(game, revision);
      final date = widget.attemptDate;
      final load = widget.loadGraves;
      final scope = date != null && load != null ? (date, game.floorNumber) : null;
      if (_graveScope != scope) {
        _graveScope = scope;
        _graveRequest = null;
        _graves = const [];
        if (scope != null && load != null) unawaited(_loadGraves(scope, load));
      }
      _updateGraves(game);
    }
  }

  Future<void> _loadGraves((DateTime, int) scope, Future<List<DailyGrave>> Function(DateTime, int) load) async {
    final request = _graveRequest = Object();
    try {
      final graves = await load(scope.$1, scope.$2);
      if (!mounted || !identical(request, _graveRequest)) return;
      if (context.read<GameCubit>().state case GamePlaying(:final game) when game.floorNumber == scope.$2) {
        _graves = graves.where((grave) => grave.date == scope.$1 && grave.floor == scope.$2).toList();
        _updateGraves(game);
      }
    } on DailyApiError {
      // The layer was already cleared on entry. Game input continues independently.
    }
  }

  void _updateGraves(GameState game) {
    final explored = _graves.where((grave) {
      final position = grave.pos;
      return game.map.inBounds(position) && game.explored[position.y * FloorMap.width + position.x] != 0;
    }).toList();
    _game.graves = {
      for (final grave in explored) grave.pos: game.visible[grave.pos.y * FloorMap.width + grave.pos.x] == 0,
    };
    if (!listEquals(explored, _exploredGraves)) {
      setState(() => _exploredGraves = explored);
    }
  }

  @override
  void didUpdateWidget(covariant GameView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attemptDate != widget.attemptDate || oldWidget.loadGraves != widget.loadGraves) {
      _graveScope = null;
      _graveRequest = null;
      _graves = const [];
      _show(context.read<GameCubit>().state);
    }
  }

  Future<void> _readGraves() async {
    final graves = _exploredGraves;
    final l10n = context.l10n;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.graveRead),
        scrollable: true,
        content: Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          children: [
            for (final (index, grave) in graves.indexed) ...[
              if (index != 0) const Divider(),
              Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(grave.message)),
            ],
          ],
        ),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.of(context).pop(), child: Text(l10n.graveClose)),
        ],
      ),
    );
    if (mounted) _gameFocus.requestFocus();
  }

  @override
  void dispose() {
    _graveFocus.dispose();
    _gameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _game
      ..devicePixelRatio = MediaQuery.devicePixelRatioOf(context)
      ..reduceMotion = MediaQuery.disableAnimationsOf(context);
    return MultiBlocListener(
      listeners: [
        BlocListener<GameCubit, GameUiState>(
          listener: (context, state) {
            if (state case GameFinished(:final summary)) {
              context.router.replace(ResultRoute(summary: summary));
            } else {
              _show(state);
            }
          },
        ),
        BlocListener<GameCubit, GameUiState>(
          listenWhen: (previous, current) => !_isNearTurnLimit(previous) && _isNearTurnLimit(current),
          listener: (_, _) => _showTurnLimitWarning(),
        ),
        BlocListener<GameCubit, GameUiState>(
          listenWhen: (prev, curr) => prev is GamePlaying && curr is GamePlaying && curr.rejections > prev.rejections,
          listener: (context, state) {
            final l10n = context.l10n;
            final message = switch (state) {
              GamePlaying(lastRejection: RejectReason.notOnStairs) => l10n.toastNotOnStairs,
              GamePlaying(lastRejection: RejectReason.notAtCampfire) => l10n.toastNotAtCampfire,
              _ => null,
            };
            if (message == null) return;
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(message), duration: const Duration(milliseconds: 1500)));
          },
        ),
      ],
      child: SafeArea(
        child: GameLayout(
          dpad: Dpad.visibleFor(width: MediaQuery.sizeOf(context).width, platform: defaultTargetPlatform, isWeb: kIsWeb)
              ? BlocBuilder<GameCubit, GameUiState>(
                  builder: (context, state) => Dpad(
                    onAction: _game.act,
                    onPreview: _game.previewMove,
                    interactionTile: state is GamePlaying ? state.game.map.at(state.game.playerPos) : null,
                  ),
                )
              : null,
          field: (scale, overlay) {
            _game
              ..fieldScale = scale
              ..overlay = overlay;
            // Направление — по сумме смещений за весь жест и один раз, при отпускании.
            final field = GestureDetector(
              behavior: .opaque,
              onPanStart: (_) => _swipe = Offset.zero,
              onPanUpdate: (details) {
                _swipe += details.delta;
                _game.previewMove(SwipeInterpreter.directionOf(_swipe));
              },
              onPanCancel: () => _game.previewMove(null),
              onPanEnd: (_) {
                final direction = SwipeInterpreter.directionOf(_swipe);
                if (direction == null) {
                  _game.previewMove(null);
                } else {
                  _game.act(Move(direction));
                }
              },
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent &&
                      event.logicalKey == LogicalKeyboardKey.tab &&
                      !HardwareKeyboard.instance.isShiftPressed &&
                      _exploredGraves.isNotEmpty) {
                    // The game has its own focus scope. Let Tab reach the grave action outside it.
                    _graveFocus.requestFocus();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: GameWidget(game: _game, focusNode: _gameFocus),
              ),
            );
            return Stack(
              fit: .expand,
              children: [
                field,
                if (_exploredGraves.isNotEmpty)
                  PositionedDirectional(
                    top: overlay.top + 8,
                    start: 12,
                    child: FilledButton.tonal(
                      focusNode: _graveFocus,
                      onPressed: _readGraves,
                      child: Text(context.l10n.graveRead),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
