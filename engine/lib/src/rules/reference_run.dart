import 'run_record.dart';
import 'run_status.dart';

/// Эталонный забег для проверки детерминизма: хэш снят на Dart VM и должен совпасть на любой платформе.
final class ReferenceRun {
  const ReferenceRun({
    required this.name,
    required this.encoded,
    required this.expectedHash,
    required this.expectedStatus,
  });

  final String name;

  /// [RunRecord.encode] — строкой, чтобы список эталонов оставался `const`.
  final String encoded;
  final int expectedHash;
  final RunStatus expectedStatus;

  RunRecord get record => RunRecord.decode(encoded);
}
