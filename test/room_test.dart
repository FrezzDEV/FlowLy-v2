import 'package:flowly/features/rooms/room_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a member follows the host position and only fixes real drift', () {
    final state = RoomState.fromJson(const {
      'code': 'ABC234',
      'is_host': false,
      'members': [
        {'name': 'Host', 'host': true},
      ],
      'track': {'title': 'Song', 'artist': 'Singer'},
      'upcoming': <dynamic>[],
      'position_ms': 10000,
      'playing': true,
      'age_ms': 2000,
      'requests': <dynamic>[],
    });
    expect(state.expectedPosition, const Duration(seconds: 12));
    expect(
        needsSeek(const Duration(seconds: 11), state.expectedPosition), isFalse);
    expect(
        needsSeek(const Duration(seconds: 3), state.expectedPosition), isTrue);
  });
}
