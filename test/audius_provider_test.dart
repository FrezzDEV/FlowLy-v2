import 'dart:convert';

import 'package:flowly/core/data/providers/audius/audius_provider.dart';
import 'package:flowly/core/data/providers/common/stream_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const query = TrackQuery(
  title: 'Song',
  artist: 'Band, Guest',
  duration: Duration(seconds: 200),
);

Map<String, Object> row(String id, String title, String user, int duration) => {
      'id': id,
      'title': title,
      'user': {'name': user},
      'duration': duration,
    };

void main() {
  test('only the same song by the same artist is used', () async {
    final provider = AudiusProvider(
      apiKey: 'key',
      client: MockClient((_) async => http.Response(
            jsonEncode({
              'data': [
                row('1', 'Song (Remix)', 'Band', 200),
                row('2', 'Song', 'Someone', 200),
                row('3', 'Song', 'Band', 90),
                row('4', 'Song', 'Band', 202),
              ],
            }),
            200,
          )),
    );

    expect(await provider.find(query), ['4']);
    expect(provider.streamUrl('4'), contains('/v1/tracks/4/stream'));
  });

  test('without a key or on an error it returns nothing', () async {
    final failing = MockClient((_) async => http.Response('no', 500));

    expect(await AudiusProvider(apiKey: '', client: failing).find(query),
        isEmpty);
    expect(await AudiusProvider(apiKey: 'key', client: failing).find(query),
        isEmpty);
  });
}
