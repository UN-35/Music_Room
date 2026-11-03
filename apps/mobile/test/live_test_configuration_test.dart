import 'package:flutter_test/flutter_test.dart';

import '../integration_test/support/live_test_configuration.dart';

void main() {
  test('unconfigured local invocation can skip the live suite', () {
    expect(
      validateLiveTestConfiguration({'OWNER': ''}, mustRun: false),
      isFalse,
    );
  });

  test(
    'required live suite rejects absent and blank defines without secrets',
    () {
      expect(
        () => validateLiveTestConfiguration({
          'OWNER': '',
          'BACKEND': '   ',
          'PASSWORD': 'private-value-that-must-not-appear',
        }, mustRun: true),
        throwsA(
          isA<StateError>()
              .having(
                (e) => e.message,
                'missing names',
                contains('OWNER, BACKEND'),
              )
              .having(
                (e) => e.message,
                'safe diagnostic',
                isNot(contains('private-value')),
              ),
        ),
      );
    },
  );

  test('configured live suite runs in both local and required modes', () {
    for (final mustRun in [false, true]) {
      expect(
        validateLiveTestConfiguration({'OWNER': 'listener'}, mustRun: mustRun),
        isTrue,
      );
    }
  });
}
