import 'package:finamp/l10n/app_localizations.dart';
import 'package:finamp/services/datetime_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../extensions/localizations.dart';
import '../../models/jellyfin_models.dart';
import '../../screens/album_screen.dart';
import '../global_snackbar.dart';
import '../../services/finamp_settings_helper.dart';
import '../../services/item_by_id_provider.dart';

final _borderRadius = BorderRadius.circular(4);

class AlbumChips extends StatelessWidget {
  const AlbumChips({super.key, this.baseItem, this.backgroundColor, this.color, this.includeReleaseDate});

  final BaseItemDto? baseItem;
  final Color? backgroundColor;
  final Color? color;
  final bool? includeReleaseDate;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: AlbumChip(
          key: const ValueKey(null),
          includeReleaseDate: includeReleaseDate,
          backgroundColor: backgroundColor,
          color: color,
          item: baseItem,
        ),
      ),
    );
  }
}

class AlbumChip extends StatelessWidget {
  const AlbumChip({super.key, this.item, this.backgroundColor, this.color, this.includeReleaseDate});

  final BaseItemDto? item;
  final Color? backgroundColor;
  final Color? color;
  final bool? includeReleaseDate;

  @override
  Widget build(BuildContext context) {
    if (item == null) return const _EmptyAlbumChip();

    return Container(
      constraints: const BoxConstraints(minWidth: 10),
      child: _AlbumChipContent(
        item: item!,
        color: color,
        backgroundColor: backgroundColor,
        includeReleaseDate: includeReleaseDate,
      ),
    );
  }
}

class _EmptyAlbumChip extends StatelessWidget {
  const _EmptyAlbumChip();

  @override
  Widget build(BuildContext context) {
    return SizedBox(width: 64, height: 20, child: Material(borderRadius: _borderRadius));
  }
}

class ReleaseDate extends StatelessWidget {
  const ReleaseDate({super.key, this.baseItem, this.backgroundColor, this.color, this.inParentheses = false});

  final BaseItemDto? baseItem;
  final Color? backgroundColor;
  final Color? color;
  final bool inParentheses;

  @override
  Widget build(BuildContext context) {
    final releaseDate = ReleaseDateHelper.autoFormat(baseItem);

    return Semantics.fromProperties(
      properties: SemanticsProperties(label: "Release date: $releaseDate", button: true),
      excludeSemantics: true,
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2.0, vertical: 1.0),
        child: Text(
          inParentheses ? "(${releaseDate ?? context.l10n.unknown})" : releaseDate ?? context.l10n.unknown,
          overflow: TextOverflow.ellipsis,
          softWrap: false,
          style: TextStyle(color: color ?? Theme.of(context).textTheme.bodySmall!.color ?? Colors.white),
        ),
      ),
    );
  }
}

class _AlbumChipContent extends ConsumerWidget {
  const _AlbumChipContent({
    required this.item,
    required this.backgroundColor,
    required this.color,
    this.includeReleaseDate,
  });

  final BaseItemDto item;
  final Color? backgroundColor;
  final Color? color;
  final bool? includeReleaseDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albumName = item.album ?? AppLocalizations.of(context)!.noAlbum;

    return Semantics.fromProperties(
      properties: SemanticsProperties(label: "$albumName (${AppLocalizations.of(context)!.album})", button: true),
      excludeSemantics: true,
      container: true,
      child: Material(
        color: backgroundColor ?? Colors.white.withValues(alpha: 0.1),
        borderRadius: _borderRadius,
        child: InkWell(
          borderRadius: _borderRadius,
          onTap: item.albumId != null
              ? () async {
                  try {
                    final album = await ref.read(itemByIdProvider(item.albumId!).future);
                    if (!context.mounted) return;
                    if (album == null) {
                      GlobalSnackbar.message((context) => context.l10n.notAvailableInOfflineMode);
                      return;
                    }
                    await Navigator.of(context).pushNamed(AlbumScreen.routeName, arguments: album);
                  } catch (error) {
                    GlobalSnackbar.error(error);
                  }
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 2.0,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    albumName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color ?? Theme.of(context).textTheme.bodySmall!.color ?? Colors.white),
                  ),
                ),
                if ((includeReleaseDate ?? ref.watch(finampSettingsProvider.showAlbumReleaseDateOnPlayerScreen)) &&
                    ReleaseDateHelper.autoFormat(item) != null)
                  ReleaseDate(baseItem: item, color: color, inParentheses: true),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
