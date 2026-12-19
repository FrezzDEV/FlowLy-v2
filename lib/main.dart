import 'package:flutter/material.dart';

import 'app.dart';
import 'core/theme/flowly_accent.dart';
import 'features/player/flowly_audio_handler.dart';
import 'features/player/player_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await FlowLyAccent.initialize();
  await PlayerController.instance.initialize();
  await initFlowLyAudioService();

  runApp(const FlowLyApp());
}
