import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../player/player_controller.dart';
import 'settings_screen.dart' show ArtistPicker;

const _key = 'flowly.onboarding.artists.v1';

/// True only for someone who has just installed the app.
Future<bool> needsArtistOnboarding() async {
  try {
    final store = await SharedPreferences.getInstance();
    final player = PlayerController.instance;
    return !(store.getBool(_key) ?? false) &&
        player.favoriteArtists.isEmpty &&
        player.recentlyPlayed.isEmpty;
  } catch (_) {
    return false;
  }
}

Future<void> showArtistOnboarding(BuildContext context) async {
  final selected = await showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    useSafeArea: true,
    backgroundColor: const Color(0xFF15171B),
    builder: (_) => const ArtistPicker(
      initial: <String>[],
      title: 'Выберите любимых артистов',
    ),
  );
  try {
    (await SharedPreferences.getInstance()).setBool(_key, true);
  } catch (_) {
    // It will be asked again next time.
  }
  if (selected == null || selected.isEmpty) return;
  final player = PlayerController.instance;
  await player.setFavoriteArtists(selected);
  final api = FlowLyApiService.instance;
  if (!api.isConfigured) return;
  try {
    await api.saveDiscoveryPreferences(
      preferredArtists: selected,
      excludedTags: player.excludedTags.toList(),
    );
  } catch (_) {
    // The choice stays on the phone.
  }
}
