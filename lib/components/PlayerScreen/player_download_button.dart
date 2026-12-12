import 'package:finamp/components/AlbumScreen/download_dialog.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

class PlayerDownloadButton extends ConsumerStatefulWidget {
  const PlayerDownloadButton({super.key, required this.track});

  final BaseItemDto track;

  @override
  ConsumerState<PlayerDownloadButton> createState() => _PlayerDownloadButtonState();
}

class _PlayerDownloadButtonState extends ConsumerState<PlayerDownloadButton> {
  bool _starting = false;

  Future<void> _download(Future<void> Function() start) async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      await start();
    } catch (error) {
      GlobalSnackbar.error(error);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (BaseItemDtoType.fromItem(widget.track) != BaseItemDtoType.track) return const SizedBox.shrink();

    final downloads = GetIt.instance<DownloadsService>();
    final stub = DownloadStub.fromItem(type: DownloadItemType.track, item: widget.track);
    final status = ref.watch(downloads.stateProvider(stub));
    final offline = ref.watch(finampSettingsProvider.isOffline);
    final l10n = context.l10n;
    final colors = ColorScheme.of(context);
    final state = status.valueOrNull;
    final syncing =
        state == DownloadItemState.notDownloaded && ref.watch(downloads.statusProvider((stub, null))).isDownloaded;

    if (_starting ||
        syncing ||
        state == DownloadItemState.enqueued ||
        state == DownloadItemState.downloading ||
        state == DownloadItemState.needsRedownload) {
      return IconButton(
        tooltip: l10n.activeDownloadSize,
        onPressed: null,
        icon: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary)),
      );
    }

    if (state?.isComplete ?? false) {
      return IconButton(
        tooltip: l10n.isFullyDownloadedFilter,
        onPressed: null,
        icon: Icon(TablerIcons.circle_check, color: colors.primary),
      );
    }

    final failed = state == DownloadItemState.failed || state == DownloadItemState.syncFailed;
    final (label, icon) = switch ((offline, failed)) {
      (true, _) => (l10n.notAvailableInOfflineMode, TablerIcons.download_off),
      (false, true) => (l10n.retry, TablerIcons.refresh),
      (false, false) => (l10n.downloadItem, TablerIcons.download),
    };
    return IconButton(
      tooltip: label,
      icon: Icon(icon),
      onPressed: offline || (status.isLoading && !status.hasValue)
          ? null
          : () => _download(() => failed ? downloads.resync(stub, null) : DownloadDialog.show(context, stub, null)),
    );
  }
}
