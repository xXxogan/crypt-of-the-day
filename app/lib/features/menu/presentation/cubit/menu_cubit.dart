import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/reference_runs.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

import '../../data/repositories/day_error.dart';
import '../../data/repositories/day_repository.dart';
import 'menu_state.dart';

@injectable
class MenuCubit extends Cubit<MenuState> {
  MenuCubit(this._repository) : super(const MenuState.loading());

  final DayRepository _repository;
  bool _loading = false;

  Future<void> load() async {
    if (_loading || isClosed) return;
    _loading = true;
    emit(const MenuState.loading());

    MenuState next;
    try {
      next = MenuState.ready(await _repository.getToday());
    } on DayError catch (error) {
      next = MenuState.error(error);
    } finally {
      _loading = false;
    }
    if (!isClosed) emit(next);
  }

  void checkReferenceRun({List<ReferenceRun> runs = const [twoFloorReference, ...referenceRuns]}) {
    final day = switch (state) {
      MenuReady(:final day) || MenuReferenceChecked(:final day) || MenuReferenceFailed(:final day) => day,
      _ => null,
    };
    if (isClosed || day == null) return;

    ({int expected, int actual})? result;
    for (final reference in runs) {
      try {
        final record = reference.record;
        final actual = GameSession.replay(record.daySeed, record.actions).stateHash();
        // Keep the first mismatch, or the final match if every run succeeds.
        if (result == null || result.expected == result.actual) {
          result = (expected: reference.expectedHash, actual: actual);
        }
      } on FormatException {
        emit(MenuState.referenceFailed(day: day, name: reference.name));
        return;
      }
    }
    if (result != null) {
      emit(MenuState.referenceChecked(day: day, expected: result.expected, actual: result.actual));
    }
  }
}
