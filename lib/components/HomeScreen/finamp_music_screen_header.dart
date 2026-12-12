import 'dart:async';
import 'dart:io';

import 'package:finamp/components/MusicScreen/item_wrapper.dart';
import 'package:finamp/components/finamp_app_bar_back_button.dart';
import 'package:finamp/components/finamp_icon.dart';
import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/menus/home_section_menu.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/music_models.dart';
import 'package:finamp/screens/album_screen.dart';
import 'package:finamp/screens/artist_screen.dart';
import 'package:finamp/screens/downloads_screen.dart';
import 'package:finamp/screens/genre_screen.dart';
import 'package:finamp/screens/quick_settings_screen.dart';
import 'package:finamp/screens/settings_screen.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/item_by_id_provider.dart';
import 'package:finamp/services/music_providers.dart';
import 'package:finamp/utils/platform_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';

class FinampMusicScreenHeader extends ConsumerWidget implements PreferredSizeWidget {
  const FinampMusicScreenHeader({
    super.key,
    required this.sortedTabs,
    required this.tabController,
    required this.textEditingController,
    required this.isSearching,
    required this.refreshTab,
    this.searchFocus,
    this.onSearch,
    this.onStopSearch,
    this.onUpdateSearchQuery,
    this.onQueue,
    this.singleTabConfig,
  });

  final List<ContentType> sortedTabs;
  final TabController? tabController;
  final TextEditingController textEditingController;
  final FocusNode? searchFocus;
  final bool isSearching;
  final VoidCallback? onSearch;
  final VoidCallback? onStopSearch;
  final VoidCallback? onQueue;
  final ValueChanged<String>? onUpdateSearchQuery;
  final VoidCallback refreshTab;
  final HomeScreenSectionConfiguration? singleTabConfig;

  static const _height = 64.0;

  @override
  Size get preferredSize =>
      Size.fromHeight(_height + (FinampSettingsHelper.finampSettings.showQuickActionsBanner ? 48 : 0));

  Future<void> _openSectionMenu(BuildContext context, WidgetRef ref) async {
    final config = singleTabConfig!;
    final playable = await ref.read(resolveSectionProvider(config).future);
    if (!context.mounted) return;
    if (playable case FinampPlayableDto(:final item)) {
      openItemMenu(context: context, item: item);
    } else {
      await showModalHomeSectionMenu(context: context, section: config);
    }
  }

  Future<void> _openCollection(BuildContext context, WidgetRef ref, CollectionHomeSection collection) async {
    final item = await ref.read(itemByIdProvider(collection.itemId).future);
    if (item == null || !context.mounted) return;
    final route = switch (BaseItemDtoType.fromItem(item)) {
      BaseItemDtoType.artist => ArtistScreen.routeName,
      BaseItemDtoType.genre => GenreScreen.routeName,
      BaseItemDtoType.album || BaseItemDtoType.playlist => AlbumScreen.routeName,
      _ => null,
    };
    if (route != null) await Navigator.pushNamed(context, route, arguments: item);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ColorScheme.of(context);
    final wide = MediaQuery.widthOf(context) >= 850;
    final config = singleTabConfig;
    final tab = sortedTabs[tabController?.index ?? 0];
    final offline = ref.watch(finampSettingsProvider.isOffline);
    final syncing = ref.watch(isDownloadingOrSyncingPollingProvider);
    final songs = config == null && (tab == ContentType.home || tab == ContentType.tracks);
    final showSearch = config == null || isSearching;
    final search = _SearchBox(
      controller: textEditingController,
      focus: searchFocus,
      onClear: onStopSearch,
      onChanged: onUpdateSearchQuery,
      songs: songs,
      scope: tab.toLocalisedString(context.l10n),
      autofocus: config != null,
    );

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          SizedBox(
            height: _height,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: wide ? 16 : 5),
              child: Row(
                children: [
                  if (config != null)
                    const FinampAppBarBackButton()
                  else ...[
                    IconButton(
                      tooltip: context.l10n.globalMenu,
                      onPressed: () => Scaffold.of(context).openDrawer(),
                      icon: Badge(
                        isLabelVisible: offline || syncing,
                        backgroundColor: colors.primary,
                        child: Icon(Icons.menu_rounded, semanticLabel: context.l10n.globalMenu),
                      ),
                    ),
                    if (wide || (MediaQuery.widthOf(context) >= 370 && !isSearching)) ...[
                      FinampIcon(31, 31, overrideColor: colors.primary),
                      if (wide)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 6),
                          child: Text(
                            context.l10n.finamp,
                            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -.9),
                          ),
                        ),
                      const SizedBox(width: 12),
                    ],
                  ],
                  if (showSearch)
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: search),
                      ),
                    )
                  else
                    Expanded(
                      child: Text(
                        config.getTitle(context.l10n),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextTheme.of(context).titleLarge,
                      ),
                    ),
                  if (!showSearch && config.base is TabsHomeSection)
                    IconButton(tooltip: context.l10n.search, onPressed: onSearch, icon: const Icon(Icons.search)),
                  if (config?.base case CollectionHomeSection collection)
                    IconButton(
                      tooltip: config!.getTitle(context.l10n),
                      icon: const Icon(Icons.open_in_new_rounded),
                      onPressed: () => _openCollection(context, ref, collection),
                    ),
                  if (wide && tab != ContentType.home)
                    IconButton(tooltip: context.l10n.refresh, onPressed: refreshTab, icon: const Icon(Icons.refresh)),
                  if (config != null)
                    IconButton(
                      tooltip: context.l10n.globalMenu,
                      icon: const Icon(Icons.more_vert),
                      onPressed: () => _openSectionMenu(context, ref),
                    )
                  else ...[
                    if (wide) const SizedBox(width: 28),
                    if (syncing && wide)
                      IconButton(
                        tooltip: context.l10n.downloads,
                        onPressed: () => Navigator.pushNamed(context, DownloadsScreen.routeName),
                        icon: const Icon(Icons.downloading_outlined),
                      ),
                    if (onQueue != null)
                      IconButton(
                        tooltip: context.l10n.queue,
                        onPressed: onQueue,
                        icon: const Icon(Icons.queue_music_rounded),
                      ),
                    if (wide || onQueue == null)
                      IconButton(
                        tooltip: context.l10n.settings,
                        icon: const Icon(Icons.settings_outlined),
                        onPressed: () => Navigator.pushNamed(context, SettingsScreen.routeName),
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (ref.watch(finampSettingsProvider.showQuickActionsBanner))
            Material(
              color: colors.primaryContainer,
              child: InkWell(
                onTap: () {
                  Navigator.pushNamed(context, QuickSettingsScreen.routeName);
                  FinampSetters.setShowQuickActionsBanner(false);
                },
                child: SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(context.l10n.quickActionBanner, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      IconButton(
                        tooltip: context.l10n.close,
                        icon: Icon(Icons.close, semanticLabel: context.l10n.close),
                        onPressed: () => FinampSetters.setShowQuickActionsBanner(false),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SearchBox extends StatelessWidget {
  const _SearchBox({
    required this.controller,
    required this.focus,
    required this.onClear,
    required this.onChanged,
    required this.songs,
    required this.scope,
    required this.autofocus,
  });

  final TextEditingController controller;
  final FocusNode? focus;
  final VoidCallback? onClear;
  final ValueChanged<String>? onChanged;
  final bool songs;
  final String scope;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(28),
      borderSide: BorderSide(color: colors.outlineVariant),
    );
    return ListenableBuilder(
      listenable: Listenable.merge([controller, focus]),
      builder: (context, _) {
        final focused = focus?.hasFocus ?? autofocus;
        final showClear = focused || controller.text.isNotEmpty || autofocus;
        return TextField(
          controller: controller,
          focusNode: focus,
          autofocus: autofocus,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          onChanged: onChanged,
          onSubmitted: (value) {
            onChanged?.call(value);
            focus?.unfocus();
          },
          style: const TextStyle(fontSize: 16),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 11, horizontal: 16),
            filled: true,
            fillColor: colors.surfaceContainerLow,
            enabledBorder: border,
            focusedBorder: border.copyWith(borderSide: BorderSide(color: colors.primary, width: 1.5)),
            prefixIcon: const Icon(Icons.search_rounded, size: 23),
            hintStyle: TextStyle(fontSize: 15, color: colors.onSurfaceVariant),
            hintText: songs
                ? focused
                      ? context.l10n.songFeedSearchHint
                      : MediaQuery.widthOf(context) < 365
                      ? context.l10n.search
                      : context.l10n.songFeedSearch
                : '${context.l10n.search} • $scope',
            suffixIcon: showClear
                ? IconButton(
                    icon: const Icon(Icons.close_rounded, size: 21),
                    onPressed: onClear,
                    tooltip: context.l10n.clear,
                  )
                : isDesktop && MediaQuery.widthOf(context) >= 850
                ? Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (Platform.isMacOS)
                          Icon(Icons.keyboard_command_key_rounded, size: 14, color: colors.onSurfaceVariant),
                        Text(
                          Platform.isMacOS ? ' K' : 'Ctrl K',
                          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
                        ),
                      ],
                    ),
                  )
                : null,
          ),
        );
      },
    );
  }
}

final isDownloadingOrSyncingPollingProvider = Provider((Ref ref) {
  final downloadsService = GetIt.instance<DownloadsService>();
  // Schedule this provider to be re-polled in 4 seconds
  final timer = Timer(const Duration(seconds: 4), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  // TODO do we want to show downloading separate from syncing?
  return downloadsService.syncBuffer.isRunning ||
      downloadsService.deleteBuffer.isRunning ||
      downloadsService.downloadTaskQueue.isRunning;
});
