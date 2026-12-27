import 'package:flutter/material.dart';

import '../../core/ui/flowly_sheet.dart';
import 'player_controller.dart';

Future<void> showSleepTimerSheet(BuildContext context) {
  final player = PlayerController.instance;
  final left = player.sleepRemaining;
  return showOptionsSheet(
    context,
    title: 'Таймер сна',
    subtitle: player.sleepAfterTrack
        ? 'Выключится после этого трека'
        : left == null
            ? null
            : 'Осталось ${left.inMinutes + 1} мин',
    options: [
      for (final minutes in const [15, 30, 45, 60])
        SheetOption(
          '$minutes минут',
          onTap: () => player.setSleepTimer(Duration(minutes: minutes)),
        ),
      SheetOption('После текущего трека', onTap: player.sleepAfterCurrent),
      if (player.hasSleepTimer)
        SheetOption('Выключить таймер', onTap: player.cancelSleepTimer),
    ],
  );
}
