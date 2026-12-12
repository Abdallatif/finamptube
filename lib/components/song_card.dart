import 'package:finamp/components/PlayerScreen/player_split_screen_scaffold.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/components/now_playing_bar.dart';
import 'package:finamp/components/print_duration.dart';
import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/menus/track_menu.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/screens/artist_screen.dart';
import 'package:finamp/services/album_image_provider.dart';
import 'package:finamp/services/item_by_id_provider.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:finamp/services/song_recommendations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

extension SongCredits on BaseItemDto {
  List<NameIdPair> get credits => (artistItems?.isNotEmpty ?? false) ? artistItems! : albumArtists ?? const [];

  String artistLabel(BuildContext context) {
    final names = credits.map((artist) => artist.name).whereType<String>().where((name) => name.isNotEmpty);
    if (names.isNotEmpty) return names.join(', ');
    return (artists?.isNotEmpty ?? false) ? artists!.join(', ') : albumArtist ?? context.l10n.unknownArtist;
  }
}

/// The portrait opens the lead artist. A shared billing lets you choose a collaborator.
class ArtistChannel extends ConsumerWidget {
  const ArtistChannel({super.key, required this.track, this.portrait = false, this.size = 38, this.style});

  final BaseItemDto track;
  final bool portrait;
  final double size;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credit = track.credits.firstOrNull;
    final name = track.artistLabel(context);
    final artist = !portrait || credit == null ? null : ref.watch(itemByIdProvider(credit.id)).valueOrNull;
    final colors = ColorScheme.of(context);
    final child = portrait
        ? ClipOval(
            child: SizedBox.square(
              dimension: size,
              child: _Artwork(
                item: artist,
                fallback: ColoredBox(
                  color: colors.primaryContainer,
                  child: Center(
                    child: Text(
                      name.characters.firstOrNull?.toUpperCase() ?? '♪',
                      style: TextStyle(
                        fontSize: size * .43,
                        fontWeight: FontWeight.w600,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        : Text(
            name,
            style: style ?? TextStyle(fontSize: 14, height: 1.3, color: colors.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
    if (credit == null) return child;
    return Semantics(
      button: true,
      label: portrait ? context.l10n.goToArtist : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(portrait ? size / 2 : 4),
        onTap: () async {
          final selected = !portrait && track.credits.length > 1
              ? await showDialog<NameIdPair>(
                  context: context,
                  builder: (context) => SimpleDialog(
                    title: Text(context.l10n.goToArtist),
                    children: [
                      for (final artist in track.credits)
                        SimpleDialogOption(
                          onPressed: () => Navigator.pop(context, artist),
                          child: Text(artist.name ?? context.l10n.unknownArtist),
                        ),
                    ],
                  ),
                )
              : credit;
          if (selected == null || !context.mounted) return;
          // A compact suggestion has no portrait. Resolve its artist on demand
          // instead of requesting an artist record for every suggestion.
          final resolved = await ref.read(itemByIdProvider(selected.id).future).catchError((Object _) => null);
          if (!context.mounted) return;
          await Navigator.pushNamed(
            context,
            ArtistScreen.routeName,
            arguments: resolved ?? BaseItemDto(id: selected.id, name: selected.name, type: 'MusicArtist'),
          );
        },
        child: child,
      ),
    );
  }
}

class _Artwork extends ConsumerWidget {
  const _Artwork({required this.item, required this.fallback});

  final BaseItemDto? item;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (item?.imageId == null) return fallback;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Round up so a small window resize doesn't refetch all visible covers.
        final side = ((constraints.maxWidth * MediaQuery.devicePixelRatioOf(context) / 64).ceil() * 64).clamp(64, 1280);
        final artwork = ref.watch(albumImageProvider(AlbumImageRequest(item: item!, maxWidth: side, maxHeight: side)));
        if (artwork.image == null) return fallback;
        return Image(
          image: artwork.image!,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => fallback,
          frameBuilder: (_, child, frame, _) => frame == null ? fallback : child,
        );
      },
    );
  }
}

class _SongThumbnail extends StatelessWidget {
  const _SongThumbnail({required this.track, required this.active, required this.compact});

  final BaseItemDto track;
  final bool active;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final duration = track.runTimeTicksDuration();
    return ClipRRect(
      borderRadius: BorderRadius.circular(compact ? 9 : 13),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _Artwork(
              item: track,
              fallback: ColoredBox(
                color: colors.surfaceContainerHigh,
                child: Center(
                  child: Icon(Icons.graphic_eq_rounded, size: compact ? 32 : 60, color: colors.primary),
                ),
              ),
            ),
            if (duration != null || active)
              PositionedDirectional(
                bottom: compact ? 5 : 8,
                end: compact ? 5 : 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: const Color(0xD9000000), borderRadius: BorderRadius.circular(5)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    child: active
                        ? Icon(
                            Icons.equalizer_rounded,
                            color: Colors.white,
                            size: 18,
                            semanticLabel: context.l10n.songFeedPlaying,
                          )
                        : Text(
                            printDuration(duration, leadingZeroes: false),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: compact ? 11 : 12,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [FontFeature.tabularFigures()],
                              color: Colors.white,
                            ),
                          ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class SongCard extends ConsumerStatefulWidget {
  const SongCard({super.key, required this.track, this.compact = false});

  final BaseItemDto track;

  /// Compact recommendations are already on the player route.
  final bool compact;

  @override
  ConsumerState<SongCard> createState() => _SongCardState();
}

class _SongCardState extends ConsumerState<SongCard> {
  bool _busy = false;

  Future<void> _play({required bool next}) async {
    if (_busy) return;
    final track = widget.track;
    final wasEmpty = ref.read(QueueService.queueProvider)?.currentTrack == null;
    setState(() => _busy = true);
    try {
      if (next) {
        await playSongNext(track);
        if (!wasEmpty) {
          GlobalSnackbar.message((context) => context.l10n.confirmPlayNext('track'), isConfirmation: true);
        }
      } else {
        await playSongNow(track);
        if (mounted && !widget.compact && !usingPlayerSplitScreen && (ModalRoute.isCurrentOf(context) ?? false)) {
          FocusManager.instance.primaryFocus?.unfocus();
          NowPlayingBar.openPlayerScreen().ignore();
        }
      }
    } catch (error) {
      GlobalSnackbar.error(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final colors = ColorScheme.of(context);
    final active = ref.watch(QueueService.queueProvider.select((queue) => queue?.currentTrack?.baseItemId == track.id));
    final compact = widget.compact;
    final thumbnail = _SongThumbnail(track: track, active: active, compact: compact);
    final label = track.name ?? context.l10n.unknownName;
    void menu() => showModalTrackMenu(context: context, item: track);
    final details = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!compact) ...[ArtistChannel(track: track, portrait: true), const SizedBox(width: 11)],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: compact ? 15 : 16,
                  height: 1.24,
                  letterSpacing: -.18,
                  fontWeight: FontWeight.w600,
                  color: active ? colors.primary : colors.onSurface,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              ArtistChannel(track: track),
            ],
          ),
        ),
        IconButton(
          tooltip: context.l10n.playNext,
          onPressed: _busy ? null : () => _play(next: true),
          icon: _busy
              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.playlist_add_rounded, size: 25),
        ),
        if (!compact)
          IconButton(
            tooltip: context.l10n.trackMenuButtonTooltip,
            visualDensity: VisualDensity.compact,
            onPressed: menu,
            icon: const Icon(Icons.more_vert_rounded, size: 21),
          ),
      ],
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => _play(next: false),
        onLongPress: menu,
        onSecondaryTap: menu,
        child: compact
            ? Row(
                children: [
                  SizedBox(width: 124, child: thumbnail),
                  const SizedBox(width: 12),
                  Expanded(child: details),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [thumbnail, const SizedBox(height: 12), details],
              ),
      ),
    );
  }
}
