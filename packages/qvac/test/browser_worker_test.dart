// QvacBrowserWorker in a real browser: dart test -p chrome test/browser_worker_test.dart
@TestOn('browser')
library;

import 'package:qvac/web.dart';
import 'package:test/test.dart';

void main() {
  test('a worker script that is missing fails with a plain sentence, not a hang', () async {
    final clock = Stopwatch()..start();
    await expectLater(
      QvacBrowserWorker.start(
        scriptUrl: 'no-such-folder/worker.browser.mjs',
        startTimeout: const Duration(seconds: 20),
      ),
      throwsA(
        isA<QvacWorkerException>()
            .having((e) => e.code, 'code', 'WORKER_EXITED')
            .having((e) => e.message, 'message', isNotEmpty),
      ),
    );
    expect(clock.elapsed, lessThan(const Duration(seconds: 15)));
  });

  test('hasWebGpu answers in this browser', () {
    expect(QvacBrowserWorker.hasWebGpu, isA<bool>());
  });
}
