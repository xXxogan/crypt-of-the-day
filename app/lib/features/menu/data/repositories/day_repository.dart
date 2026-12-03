import '../models/day_seed.dart';
import 'day_error.dart';

abstract class DayRepository {
  /// Throws [DayUnavailableError] if the daily dungeon cannot be loaded.
  Future<DaySeed> getToday();
}
