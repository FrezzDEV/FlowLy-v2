import 'package:flowly/features/settings/artist_grid.dart';
import 'package:flowly/features/settings/excluded_tag_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('suggestions keep chosen artists first without repeats', () {
    final list = suggestedArtists(
      chosen: [
        {'name': 'Face'},
      ],
      history: const [],
      popular: [
        {'name': 'face'},
        {'name': 'Other'},
      ],
    );
    expect(list.map((item) => item['name']), ['Face', 'Other']);
  });

  testWidgets('artists stand three in a row and can be tapped', (tester) async {
    String? tapped;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ArtistGrid(
          artists: [
            for (var i = 1; i <= 4; i++) {'name': 'A$i'},
          ],
          selected: const ['A1'],
          onTap: (name) => tapped = name,
        ),
      ),
    ));
    final first = tester.getTopLeft(find.text('A1')).dy;
    expect(tester.getTopLeft(find.text('A3')).dy, first);
    expect(tester.getTopLeft(find.text('A4')).dy, greaterThan(first));
    await tester.tap(find.text('A2'));
    expect(tapped, 'A2');
  });

  testWidgets('a category chip toggles', (tester) async {
    bool? value;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ExcludedTagChips(
          labels: const {'phonk': 'Phonk'},
          excluded: const {},
          onChanged: (tag, excluded) => value = excluded,
        ),
      ),
    ));
    await tester.tap(find.text('Phonk'));
    expect(value, isTrue);
  });
}
