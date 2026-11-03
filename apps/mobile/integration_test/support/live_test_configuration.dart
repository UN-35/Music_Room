/// Local invocations may omit live credentials; required CI runs must fail closed.
bool validateLiveTestConfiguration(
  Map<String, String> defines, {
  required bool mustRun,
}) {
  final missing = defines.entries
      .where((entry) => entry.value.trim().isEmpty)
      .map((entry) => entry.key)
      .toList();
  if (mustRun && missing.isNotEmpty) {
    // Report define names only. Their values may contain credentials.
    throw StateError(
      'Required live test configuration missing: ${missing.join(', ')}',
    );
  }
  return missing.isEmpty;
}
