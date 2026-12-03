import 'dart:async';

import 'package:crypt_engine/reference_runs.dart';
import 'package:crypt_of_the_day/features/menu/data/models/day_seed.dart';
import 'package:crypt_of_the_day/features/menu/data/repositories/day_error.dart';
import 'package:crypt_of_the_day/features/menu/data/repositories/day_repository.dart';
import 'package:crypt_of_the_day/features/menu/presentation/cubit/menu_cubit.dart';
import 'package:crypt_of_the_day/features/menu/presentation/cubit/menu_state.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestRepository implements DayRepository {
  _TestRepository(this.readToday);

  Future<DaySeed> Function() readToday;

  @override
  Future<DaySeed> getToday() => readToday();
}

void main() {
  final day = DaySeed(date: DateTime.utc(2026, 11, 3), seed: 0xAA);

  test('loads the day from the repository', () async {
    final pendingDay = Completer<DaySeed>();
    final cubit = MenuCubit(_TestRepository(() => pendingDay.future));
    addTearDown(cubit.close);

    final loading = cubit.load();
    expect(cubit.state, const MenuState.loading());
    pendingDay.complete(day);
    await loading;

    expect(cubit.state, MenuState.ready(day));
  });

  test('reports an unavailable day and reloads it on retry', () async {
    const error = DayUnavailableError();
    final repository = _TestRepository(() => Future.error(error));
    final cubit = MenuCubit(repository);
    addTearDown(cubit.close);

    await cubit.load();
    expect(cubit.state, const MenuState.error(error));

    final pendingDay = Completer<DaySeed>();
    repository.readToday = () => pendingDay.future;
    final retrying = cubit.load();
    expect(cubit.state, const MenuState.loading());
    pendingDay.complete(day);
    await retrying;

    expect(cubit.state, MenuState.ready(day));
  });

  test('uses a single request when load is called twice before the day arrives', () async {
    final pendingDay = Completer<DaySeed>();
    var requests = 0;
    final cubit = MenuCubit(
      _TestRepository(() {
        requests++;
        return pendingDay.future;
      }),
    );
    addTearDown(cubit.close);
    final loading = cubit.load();

    final duplicateLoad = cubit.load();
    expect(requests, 1);
    pendingDay.complete(day);
    await Future.wait([loading, duplicateLoad]);

    expect(cubit.state, MenuState.ready(day));
  });

  test('can close while a day is loading', () async {
    final pendingDay = Completer<DaySeed>();
    final cubit = MenuCubit(_TestRepository(() => pendingDay.future));
    final loading = cubit.load();
    await cubit.close();
    pendingDay.complete(day);

    await loading;
    expect(cubit.state, const MenuState.loading());
  });

  test('reports the last reference hash when all reference runs match', () async {
    final cubit = MenuCubit(_TestRepository(() async => day));
    addTearDown(cubit.close);
    await cubit.load();

    cubit.checkReferenceRun();

    expect(cubit.state, MenuState.referenceChecked(day: day, expected: 0x623F3958, actual: 0x623F3958));
  });

  test('reports the first expected hash mismatch even when another reference follows', () async {
    final cubit = MenuCubit(_TestRepository(() async => day));
    addTearDown(cubit.close);
    await cubit.load();
    final second = referenceRuns[1];
    final references = [
      referenceRuns.first,
      ReferenceRun(name: second.name, encoded: second.encoded, expectedHash: 0, expectedStatus: second.expectedStatus),
      referenceRuns.last,
    ];

    cubit.checkReferenceRun(runs: references);

    expect(cubit.state, MenuState.referenceChecked(day: day, expected: 0, actual: 0xFDCF851D));
  });
}
