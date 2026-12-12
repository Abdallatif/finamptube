import 'dart:async';
import 'dart:math';

import 'package:finamp/components/MusicScreen/music_screen_tab_view.dart';
import 'package:finamp/components/song_card.dart';
import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/song_recommendations.dart';
import 'package:finamp/services/song_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

extension SongMixLabel on SongMix {
  String label(BuildContext context) => switch (this) {
    SongMix.forYou => context.l10n.songFeedForYou,
    SongMix.mostPlayed => context.l10n.mostPlayed,
    SongMix.playlists => context.l10n.songFeedPlaylists,
    SongMix.random => context.l10n.random,
  };
}

final selectedSongMixProvider = Provider((ref) {
  final choice = ref.watch(finampSettingsProvider.homeSongMix);
  return SongMix.values.where((mix) => mix.name == choice).firstOrNull ?? SongMix.forYou;
});

class SongMixSelector extends ConsumerWidget {
  const SongMixSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedSongMixProvider);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(context.l10n.songFeedMix),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.l10n.songFeedMixHint),
          DropdownButton<SongMix>(
            isExpanded: true,
            value: selected,
            items: [for (final mode in SongMix.values) DropdownMenuItem(value: mode, child: Text(mode.label(context)))],
            onChanged: (mode) {
              if (mode != null) FinampSetters.setHomeSongMix(mode.name);
            },
          ),
        ],
      ),
    );
  }
}

class SongFeed extends ConsumerStatefulWidget {
  const SongFeed({super.key, this.query, required this.refresh, this.searchOnly = false});

  final bool searchOnly;

  final String? query;
  final MusicRefreshCallback? refresh;

  @override
  ConsumerState<SongFeed> createState() => _SongFeedState();
}

class _SongFeedState extends ConsumerState<SongFeed> with AutomaticKeepAliveClientMixin {
  late final StreamSubscription<void> _updates;
  final _scroll = ScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _updates = musicScreenRefreshStream.stream.listen((_) => _reload());
  }

  @override
  void dispose() {
    _updates.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SongFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != null && widget.query != null && oldWidget.query != widget.query && _scroll.hasClients) {
      _scroll.jumpTo(0);
    }
  }

  Future<void> _reload() async {
    if (widget.query != null) {
      ref.invalidate(songSearchCatalogProvider);
      return;
    }
    try {
      final provider = homeSongsProvider(ref.read(selectedSongMixProvider));
      ref.invalidate(provider);
      await ref.read(provider.future);
    } catch (_) {
      // The feed renders the provider's error with a retry button.
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    widget.refresh?.callback = _reload;
    final query = widget.query;
    final mode = ref.watch(selectedSongMixProvider);
    // Stay subscribed while searching from Home so clearing the query returns
    // to the same randomized set of songs. Tracks only needs search results.
    final home = widget.searchOnly && query != null ? null : ref.watch(homeSongsProvider(mode));
    final songs = query == null ? home! : ref.watch(songSearchProvider(query));
    final offline = ref.watch(finampSettingsProvider.isOffline);
    final downloadsOnly = ref.watch(finampSettingsProvider.downloadedRecommendationsOnly);
    ref.listen(finampSettingsProvider.downloadedRecommendationsOnly, (_, _) {
      if (widget.query == null && _scroll.hasClients) _scroll.jumpTo(0);
    });
    final empty = query != null
        ? context.l10n.noSearchResults
        : offline
        ? context.l10n.songFeedEmptyOffline
        : downloadsOnly
        ? context.l10n.noDownloadedRecommendations
        : mode == SongMix.playlists
        ? context.l10n.songFeedEmptyPlaylists
        : context.l10n.songFeedEmpty;
    return SafeArea(
      top: false,
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final inset = constraints.maxWidth < 600 ? 12.0 : 24.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (query == null)
                _MixBar(
                  inset: inset,
                  selected: mode,
                  onSelect: (mix) {
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                    if (mix != mode) FinampSetters.setHomeSongMix(mix.name);
                  },
                  onRefresh: _reload,
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _reload,
                  child: CustomScrollView(
                    key: query == null ? PageStorageKey(mode) : const ValueKey('search'),
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      if (songs.isRefreshing) const SliverToBoxAdapter(child: LinearProgressIndicator()),
                      songs.when(
                        data: (items) => items.isEmpty
                            ? SliverFillRemaining(hasScrollBody: false, child: SongFeedMessage(message: empty))
                            : SliverPadding(
                                padding: EdgeInsets.fromLTRB(
                                  inset,
                                  12,
                                  inset,
                                  MediaQuery.paddingOf(context).bottom + 20,
                                ),
                                sliver: _SongGrid(items: items),
                              ),
                        error: (_, _) => SliverFillRemaining(
                          hasScrollBody: false,
                          child: SongFeedMessage(message: context.l10n.errorLoadingItems, retry: _reload),
                        ),
                        loading: () => const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(child: CircularProgressIndicator.adaptive()),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class DownloadedRecommendationsButton extends ConsumerWidget {
  const DownloadedRecommendationsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(finampSettingsProvider.isOffline);
    final active = offline || ref.watch(finampSettingsProvider.downloadedRecommendationsOnly);
    final colors = ColorScheme.of(context);
    return IconButton(
      isSelected: active,
      onPressed: offline ? null : () => FinampSetters.setDownloadedRecommendationsOnly(!active),
      tooltip: context.l10n.downloadedRecommendationsOnly,
      icon: const Icon(Icons.offline_pin_outlined),
      selectedIcon: const Icon(Icons.offline_pin_rounded),
      style: IconButton.styleFrom(
        foregroundColor: active ? colors.primary : colors.onSurfaceVariant,
        backgroundColor: active ? colors.primary.withValues(alpha: .15) : null,
      ),
    );
  }
}

class _MixBar extends StatefulWidget {
  const _MixBar({required this.inset, required this.selected, required this.onSelect, required this.onRefresh});

  final double inset;
  final SongMix selected;
  final ValueChanged<SongMix> onSelect;
  final VoidCallback onRefresh;

  @override
  State<_MixBar> createState() => _MixBarState();
}

class _MixBarState extends State<_MixBar> {
  final _keys = {for (final mode in SongMix.values) mode: GlobalKey()};

  @override
  void initState() {
    super.initState();
    _revealSelection();
  }

  @override
  void didUpdateWidget(_MixBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _revealSelection();
  }

  void _revealSelection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chip = _keys[widget.selected]!.currentContext;
      if (chip == null) return;
      // Only adjust the chip strip, never its enclosing tab view.
      Scrollable.of(chip).position.ensureVisible(chip.findRenderObject()!, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(end: widget.inset - 8, top: 4),
      child: Row(
        children: [
          Expanded(
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: const [Colors.black, Colors.transparent],
                stops: [1 - 18 / max(18, bounds.width), 1],
              ).createShader(bounds, textDirection: Directionality.of(context)),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsetsDirectional.only(start: widget.inset, end: 18),
                child: Row(
                  spacing: 8,
                  children: [
                    for (final mode in SongMix.values)
                      ChoiceChip(
                        key: _keys[mode],
                        selected: mode == widget.selected,
                        label: Text(mode.label(context)),
                        showCheckmark: false,
                        selectedColor: colors.onSurface,
                        backgroundColor: colors.surfaceContainerHigh,
                        side: BorderSide.none,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                        labelStyle: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: mode == widget.selected ? colors.surface : colors.onSurface,
                        ),
                        onSelected: (_) => widget.onSelect(mode),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const DownloadedRecommendationsButton(),
          IconButton(
            onPressed: widget.onRefresh,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: context.l10n.refresh,
          ),
        ],
      ),
    );
  }
}

class _SongGrid extends StatelessWidget {
  const _SongGrid({required this.items});

  final List<BaseItemDto> items;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        const gap = 18.0;
        final width = constraints.crossAxisExtent;
        final columns = max(1, ((width + gap) / 325).floor());
        final itemWidth = (width - gap * (columns - 1)) / columns;
        final scale = MediaQuery.textScalerOf(context);
        final metadataHeight = max(48.0, scale.scale(16) * 2.5 + scale.scale(14) * 1.3 + 6);
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: 14,
            mainAxisExtent: itemWidth * 9 / 16 + 12 + metadataHeight,
          ),
          itemCount: items.length,
          itemBuilder: (_, index) => SongCard(key: ValueKey(items[index].id), track: items[index]),
        );
      },
    );
  }
}

class SongFeedMessage extends StatelessWidget {
  const SongFeedMessage({super.key, required this.message, this.retry});

  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              style: TextStyle(color: ColorScheme.of(context).onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            if (retry != null)
              TextButton.icon(
                onPressed: retry,
                label: Text(context.l10n.retry),
                icon: const Icon(Icons.refresh_rounded),
              ),
          ],
        ),
      ),
    );
  }
}
