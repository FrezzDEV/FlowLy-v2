import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart';
import 'app.dart';
import 'core/theme/flowly_accent.dart';
import 'features/player/player_controller.dart';
import 'features/player/flowly_audio_handler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AudioService.init<FlowLyAudioHandler>(
    builder: () => FlowLyAudioHandler(PlayerController.instance),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.frezzdev.flowly.audio',
      androidNotificationChannelName: 'FlowLy — воспроизведение',
      androidNotificationChannelDescription: 'Управление воспроизведением музыки',
      // Keep media controls visible on Android 10, including while paused.
      androidNotificationOngoing: true,
      // Keep media foreground service alive during track-to-track stream resolution.
      androidStopForegroundOnPause: false,
    ),
  );
  await FlowLyAccent.initialize();
  // Restore the local library before the first player widget is built.
  // Remote catalog discovery is started in the background by initialize().
  await PlayerController.instance.initialize();
  runApp(const FlowLyApp());
}
