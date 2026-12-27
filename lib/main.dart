import 'package:flutter/material.dart';

import 'app.dart';
import 'core/firebase/flowly_firebase.dart';
import 'core/theme/flowly_accent.dart';
import 'features/player/flowly_audio_handler.dart';
import 'features/player/player_controller.dart';
import 'features/settings/artist_onboarding.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await FlowLyAccent.initialize();
  await FlowLyFirebase.initialize();
  await PlayerController.instance.initialize();
  await initFlowLyAudioService();

  runApp(FlowLyApp(askForArtists: await needsArtistOnboarding()));
}
