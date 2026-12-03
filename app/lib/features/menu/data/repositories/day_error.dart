sealed class DayError implements Exception {
  const DayError();
}

final class DayUnavailableError extends DayError {
  const DayUnavailableError();
}
