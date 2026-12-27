import 'package:flowly/features/player/stream_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the next candidate is used when the first does not open', () async {
    final opened = <String>[];
    await openFirstPlayable(
      Stream.fromIterable(['a', 'a', 'b', 'c']),
      (id) async {
        opened.add(id);
        if (id == 'a') throw StateError('dead');
      },
      isCancelled: () => false,
    );
    expect(opened, ['a', 'b']);
  });

  test('the error is returned when nothing opens', () async {
    final opened = <String>[];
    await expectLater(
      openFirstPlayable(
        Stream.fromIterable(['a', 'b', 'c', 'd']),
        (id) async {
          opened.add(id);
          throw StateError(id);
        },
        isCancelled: () => false,
      ),
      throwsStateError,
    );
    expect(opened, ['a', 'b', 'c']);
  });

  test('offline errors are told apart from unavailable tracks', () {
    expect(isNetworkError('SocketException: Failed host lookup'), isTrue);
    expect(isNetworkError('Video unavailable'), isFalse);
  });
}
