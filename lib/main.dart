import 'package:flutter/material.dart';

import 'app.dart';
import 'core/firebase/flowly_firebase.dart';
import 'core/theme/flowly_accent.dart';
import 'features/player/flowly_audio_handler.dart';
import 'features/player/player_controller.dart';
import 'features/plugins/plugin_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await FlowLyAccent.initialize();
  await PluginStore.instance.initialize();
  await FlowLyFirebase.initialize();
  await PlayerController.instance.initialize();
  await initFlowLyAudioService();

  runApp(const FlowLyApp());
}
