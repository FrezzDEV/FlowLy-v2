import 'dart:async';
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
      // Keep the media notification attached to the foreground service on Android 10,
      // including while paused; users must not accidentally dismiss playback controls.
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: false,
    ),
  );
  await FlowLyAccent.initialize();
  runApp(const FlowLyApp());
  unawaited(PlayerController.instance.initialize());
}
