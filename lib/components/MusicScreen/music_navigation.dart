import 'package:finamp/components/HomeScreen/home_screen_content.dart';
import 'package:finamp/components/now_playing_bar.dart';
import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/screens/downloads_screen.dart';
import 'package:finamp/screens/home_screen_settings_screen.dart';
import 'package:finamp/screens/playback_history_screen.dart';
import 'package:finamp/screens/tabs_settings_screen.dart';
import 'package:flutter/material.dart';

/// Both layouts use the user's enabled tabs, in their configured order.
class MusicNavigation extends StatelessWidget {
  const MusicNavigation({super.key, required this.tabs, required this.controller, required this.wide});

  final List<ContentType> tabs;
  final TabController controller;
  final bool wide;

  IconData _icon(ContentType tab) => switch (tab) {
    ContentType.home => Icons.home_rounded,
    ContentType.tracks => Icons.music_note_rounded,
    ContentType.playlists => Icons.queue_music_rounded,
    ContentType.genres => Icons.category_outlined,
    ContentType.albums => Icons.album_outlined,
    _ => Icons.mic_none_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    final index = controller.index;
    void openLibrary() => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _LibraryScreen()));
    void customize() => Navigator.pushNamed(context, TabsSettingsScreen.routeName);
    if (wide) {
      Widget link(IconData icon, String label, VoidCallback action, {bool selected = false}) {
        return ListTile(
          selected: selected,
          selectedTileColor: colors.surfaceContainerHigh,
          selectedColor: colors.primary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
          leading: Icon(icon, size: 23),
          minTileHeight: 48,
          horizontalTitleGap: 12,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          title: Text(label, style: TextStyle(fontSize: 15, fontWeight: selected ? FontWeight.w600 : FontWeight.w500)),
          onTap: action,
          onLongPress: customize,
        );
      }

      return SizedBox(
        width: 206,
        child: SafeArea(
          top: false,
          child: ListView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(12, 6, 0, 14),
            children: [
              for (final (i, tab) in tabs.indexed)
                link(
                  _icon(tab),
                  tab.toLocalisedString(context.l10n),
                  () => controller.animateTo(i),
                  selected: i == index,
                ),
              const Divider(height: 32, indent: 12, endIndent: 12),
              link(Icons.library_music_outlined, context.l10n.library, openLibrary),
              link(
                Icons.history_rounded,
                context.l10n.playbackHistory,
                () => Navigator.pushNamed(context, PlaybackHistoryScreen.routeName),
              ),
              link(
                Icons.download_outlined,
                context.l10n.downloads,
                () => Navigator.pushNamed(context, DownloadsScreen.routeName),
              ),
            ],
          ),
        ),
      );
    }

    final count = tabs.length.clamp(0, MediaQuery.widthOf(context) < 370 ? 3 : 4);
    Widget destination(String label, IconData icon, bool active) {
      return SizedBox(
        height: 58,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 24, color: active ? colors.primary : colors.onSurfaceVariant),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: active ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.outlineVariant, width: .5)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (final (i, tab) in tabs.take(count).indexed)
              Expanded(
                child: Semantics(
                  selected: i == index,
                  button: true,
                  child: InkWell(
                    onTap: () => controller.animateTo(i),
                    onLongPress: customize,
                    child: destination(tab.toLocalisedString(context.l10n), _icon(tab), i == index),
                  ),
                ),
              ),
            Expanded(
              child: PopupMenuButton<int>(
                tooltip: context.l10n.songFeedMore,
                onSelected: (choice) {
                  if (choice < 0) {
                    openLibrary();
                  } else {
                    controller.animateTo(choice);
                  }
                },
                itemBuilder: (context) => [
                  for (final (i, tab) in tabs.indexed.skip(count))
                    PopupMenuItem(
                      value: i,
                      child: Row(
                        spacing: 12,
                        children: [
                          Icon(_icon(tab)),
                          Flexible(child: Text(tab.toLocalisedString(context.l10n))),
                        ],
                      ),
                    ),
                  PopupMenuItem(
                    value: -1,
                    child: Row(
                      spacing: 12,
                      children: [const Icon(Icons.library_music_outlined), Text(context.l10n.library)],
                    ),
                  ),
                ],
                child: index < count
                    ? destination(context.l10n.songFeedMore, Icons.more_horiz_rounded, false)
                    : destination(tabs[index].toLocalisedString(context.l10n), _icon(tabs[index]), true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keep custom shortcuts and curated sections accessible independently of the feed.
class _LibraryScreen extends StatelessWidget {
  const _LibraryScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.library),
        actions: [
          IconButton(
            tooltip: context.l10n.customizeHomeScreen,
            onPressed: () => Navigator.pushNamed(context, HomeScreenSettingsScreen.routeName),
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: const HomeScreenContent(),
      bottomNavigationBar: const NowPlayingBar(),
    );
  }
}
