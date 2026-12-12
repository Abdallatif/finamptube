import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'queue_list.dart';

class QueueButton extends ConsumerWidget {
  const QueueButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(QueueService.queueProvider.select((queue) => queue?.upcomingTrackCount ?? 0));
    return FilledButton.tonalIcon(
      onPressed: () => showQueueBottomSheet(context, ref),
      icon: const Icon(Icons.queue_music_rounded, size: 20),
      label: Text(count > 0 ? '${context.l10n.queue} ($count)' : context.l10n.queue),
    );
  }
}
