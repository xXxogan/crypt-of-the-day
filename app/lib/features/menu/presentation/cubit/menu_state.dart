import 'package:freezed_annotation/freezed_annotation.dart';

import '../../data/models/day_seed.dart';
import '../../data/repositories/day_error.dart';

part 'menu_state.freezed.dart';

@freezed
sealed class MenuState with _$MenuState {
  const factory MenuState.loading() = MenuLoading;
  const factory MenuState.ready(DaySeed day) = MenuReady;
  const factory MenuState.error(DayError error) = MenuFailure;
  const factory MenuState.referenceChecked({required DaySeed day, required int expected, required int actual}) =
      MenuReferenceChecked;
  const factory MenuState.referenceFailed({required DaySeed day, required String name}) = MenuReferenceFailed;
}
