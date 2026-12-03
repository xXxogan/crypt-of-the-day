import 'package:injectable/injectable.dart';

import '../models/day_seed.dart';
import 'day_repository.dart';

@Environment('local')
@LazySingleton(as: DayRepository)
class FakeDayRepository implements DayRepository {
  @override
  Future<DaySeed> getToday() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final now = DateTime.now().toUtc();
    // return DaySeed(date: DateTime.utc(now.year, now.month, now.day), seed: 0x1F2E3D4C);
    return DaySeed(date: DateTime.utc(now.year, now.month, now.day), seed: 42);
  }
}
