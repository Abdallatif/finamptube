import 'dart:io';
import 'dart:math';

import 'package:balanced_text/balanced_text.dart';
import 'package:finamp/components/favorite_button.dart';
import 'package:finamp/components/PlayerScreen/queue_source_helper.dart';
import 'package:finamp/components/Buttons/simple_button.dart';
import 'package:finamp/components/HomeScreen/song_feed.dart';
import 'package:finamp/components/PlayerScreen/album_chip.dart';
import 'package:finamp/components/PlayerScreen/feature_chips.dart';
import 'package:finamp/components/PlayerScreen/player_buttons.dart';
import 'package:finamp/components/PlayerScreen/player_buttons_more.dart';
import 'package:finamp/components/PlayerScreen/player_download_button.dart';
import 'package:finamp/components/PlayerScreen/progress_slider.dart';
import 'package:finamp/components/PlayerScreen/remix_stage.dart';
import 'package:finamp/components/song_card.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/song_recommendations.dart';
import 'package:finamp/components/PlayerScreen/player_screen_album_image.dart';
import 'package:finamp/components/PlayerScreen/player_split_screen_scaffold.dart';
import 'package:finamp/components/PlayerScreen/queue_button.dart';
import 'package:finamp/components/PlayerScreen/queue_list.dart';
import 'package:finamp/components/finamp_app_bar_back_button.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/extensions/text_scaler.dart';
import 'package:finamp/menus/output_menu.dart';
import 'package:finamp/menus/playlist_actions_menu.dart';
import 'package:finamp/menus/track_menu.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/screens/lyrics_screen.dart';
import 'package:finamp/services/current_track_metadata_provider.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';
import 'package:simple_gesture_detector/simple_gesture_detector.dart';

import '../extensions/localizations.dart';

const double _defaultToolbarHeight = 53.0;

class PlayerScreen extends ConsumerWidget {
  const PlayerScreen({super.key});

  static const routeName = "/nowplaying";

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(QueueService.queueProvider);
    ref.listen(QueueService.queueProvider, (previous, next) {
      if (next == null || (next.currentTrack == null && !next.saveState.isRestoring)) {
        Navigator.of(context).popUntil(
          (route) => ![
            PlayerScreen.routeName,
            QueueList.routeName,
            TrackMenu.routeName,
            playlistActionsMenuRouteName,
            LyricsScreen.routeName,
          ].contains(route.settings.name),
        );
      }
    });
    if (queue != null && queue.saveState.isRestoring) return buildLoadingScreen(context, queue.saveState);
    if (queue == null || queue.currentTrack == null) return const SizedBox.shrink();
    return _PlayerScreenContent(queue: queue);
  }

  Widget buildLoadingScreen(BuildContext context, SavedQueueState state) {
    assert(state.isRestoring);
    double imageSize = min(MediaQuery.widthOf(context), MediaQuery.heightOf(context)) / 2;

    final queueService = GetIt.instance<QueueService>();

    return SimpleGestureDetector(
      onTap: state == SavedQueueState.failed ? queueService.retryQueueLoad : null,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          leading: usingPlayerSplitScreen
              ? null
              : FinampAppBarBackButton(
                  dismissDirection: AxisDirection.down,
                  onPressed: () {
                    assert(GlobalSnackbar.navigatorState == Navigator.of(context));
                    GlobalSnackbar.navigatorState?.maybePop();
                  },
                ),
          actions: [],
          titleSpacing: 0.0,
        ),
        backgroundColor: Color.alphaBlend(
          Theme.brightnessOf(context) == Brightness.dark
              ? IconTheme.of(context).color!.withValues(alpha: 0.35)
              : IconTheme.of(context).color!.withValues(alpha: 0.5),
          Theme.brightnessOf(context) == Brightness.dark ? Colors.black : Colors.white,
        ),
        // Required for sleep timer input
        resizeToAvoidBottomInset: false,
        extendBodyBehindAppBar: true,
        body: SafeArea(
          minimum: const EdgeInsets.only(top: _defaultToolbarHeight),
          child: SizedBox.expand(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Spacer(),
                state.isFailed
                    ? Icon(Icons.refresh, size: imageSize)
                    : SizedBox(width: imageSize, height: imageSize, child: const CircularProgressIndicator.adaptive()),
                const Spacer(),
                BalancedText(
                  switch (state) {
                    SavedQueueState.loading => context.l10n.queueLoadingMessage,
                    SavedQueueState.failed => context.l10n.queueRetryMessage,
                    SavedQueueState.failedOversized => context.l10n.queueAutorestoreOversized,
                    _ => "ERROR",
                  },
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 20, height: 26 / 20),
                ),
                SizedBox(height: 15.0),
                if (state == SavedQueueState.failedOversized) ...[
                  SimpleButton(
                    text: context.l10n.oversizedQueueTruncate(
                      FinampSettingsHelper.finampSettings.playerQueueLimit ?? DefaultSettings.playerQueueLimit,
                    ),
                    icon: TablerIcons.cut,
                    onPressed: () =>
                        queueService.retryQueueLoad(oversizeHandling: OversizedSavedQueueHandling.truncate),
                  ),
                  SizedBox(height: 5),
                  SimpleButton(
                    text: context.l10n.oversizedQueueContinue,
                    icon: TablerIcons.arrow_right,
                    onPressed: () =>
                        queueService.retryQueueLoad(oversizeHandling: OversizedSavedQueueHandling.loadFully),
                  ),
                  SizedBox(height: 5),
                ],
                SimpleButton(
                  text: context.l10n.queueRestoreCancel,
                  icon: TablerIcons.cancel,
                  onPressed: queueService.cancelQueueLoad,
                ),
                const Spacer(flex: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerScreenContent extends ConsumerStatefulWidget {
  const _PlayerScreenContent({required this.queue});

  final FinampQueueInfo queue;

  @override
  ConsumerState<_PlayerScreenContent> createState() => _PlayerScreenContentState();
}

class _PlayerScreenContentState extends ConsumerState<_PlayerScreenContent> {
  bool _fullscreen = false;

  void _dismiss() {
    if (_fullscreen) {
      setState(() => _fullscreen = false);
    } else if (usingPlayerSplitScreen) {
      minimizeSplitScreen.value = true;
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _openLyrics() {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: LyricsScreen.routeName),
        pageBuilder: (_, _, _) => const LyricsScreen(),
        transitionsBuilder: (context, animation, _, child) {
          if (MediaQuery.disableAnimationsOf(context)) return child;
          return SlideTransition(
            position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(animation),
            child: child,
          );
        },
      ),
    );
  }

  void _toggleSplit() {
    final dock = !usingPlayerSplitScreen;
    WidgetsBinding.instance.addPostFrameCallback((_) => FinampSetters.setAllowSplitScreen(dock));
    if (dock) {
      GlobalSnackbar.navigatorState?.pop();
    } else {
      GlobalSnackbar.navigatorState?.pushNamed(PlayerScreen.routeName);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.queue.currentTrack!;
    final track = current.baseItem;
    final metadata = ref.watch(currentTrackMetadataProvider).unwrapPrevious();
    final lyrics = metadata.valueOrNull;
    final hasLyrics = (lyrics?.hasLyrics ?? false) && lyrics?.lyrics != null;
    final gestures = !ref.watch(finampSettingsProvider.disableGesture);
    final actions = !ref.watch(finampSettingsProvider.hidePlayerBottomActions) && MediaQuery.heightOf(context) > 340;
    final stage = PlayerScreenAlbumImage(
      showHiddenPlayerActions: !actions,
      child: RemixStage(track: track),
    );

    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _fullscreen) _dismiss();
      },
      child: SimpleGestureDetector(
        onVerticalSwipe: (direction) {
          if (!gestures) return;
          if (direction == SwipeDirection.down) {
            _dismiss();
          } else if (direction == SwipeDirection.up) {
            showQueueBottomSheet(context, ref);
          }
        },
        onHorizontalSwipe: (direction) {
          if (gestures && direction == SwipeDirection.left && hasLyrics) _openLyrics();
        },
        child: _fullscreen
            ? Scaffold(
                backgroundColor: Colors.black,
                body: SafeArea(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Center(
                        child: AspectRatio(aspectRatio: 16 / 9, child: stage),
                      ),
                      PositionedDirectional(
                        top: 8,
                        end: 8,
                        child: IconButton.filled(
                          tooltip: context.l10n.songFeedExitFullScreen,
                          style: IconButton.styleFrom(foregroundColor: Colors.white, backgroundColor: Colors.black54),
                          onPressed: _dismiss,
                          icon: const Icon(Icons.fullscreen_exit_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : Scaffold(
                resizeToAvoidBottomInset: false,
                appBar: AppBar(
                  leading: IconButton(
                    tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                    icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
                    onPressed: _dismiss,
                  ),
                  title: Text(
                    context.l10n.songFeedPlaying,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                  titleSpacing: 0,
                  centerTitle: false,
                  toolbarHeight: _defaultToolbarHeight,
                  scrolledUnderElevation: 0,
                  actions: [
                    PlayerDownloadButton(key: ValueKey(track.id), track: track),
                    ValueListenableBuilder(
                      valueListenable: splitScreenAvailable,
                      builder: (context, available, _) => available
                          ? IconButton(
                              tooltip: usingPlayerSplitScreen
                                  ? context.l10n.maximizePlayer
                                  : context.l10n.collapsePlayer,
                              icon: Icon(
                                usingPlayerSplitScreen
                                    ? TablerIcons.arrows_diagonal_2
                                    : TablerIcons.layout_sidebar_right_collapse,
                              ),
                              onPressed: _toggleSplit,
                            )
                          : const SizedBox.shrink(),
                    ),
                    IconButton(
                      tooltip: context.l10n.songFeedFullScreen,
                      icon: const Icon(Icons.fullscreen_rounded),
                      onPressed: () => setState(() => _fullscreen = true),
                    ),
                    PlayerButtonsMore(item: track, queueItem: current, showHiddenPlayerActions: !actions),
                    const SizedBox(width: 6),
                  ],
                ),
                body: SafeArea(
                  top: false,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 920;
                      final outer = wide ? 24.0 : 0.0;
                      final sidebar = wide ? (constraints.maxWidth * .33).clamp(342.0, 450.0) : 0.0;
                      final videoWidth = constraints.maxWidth - sidebar - outer * 3;
                      final pinStage = videoWidth * 9 / 16 < constraints.maxHeight * .57;
                      final video = ClipRRect(
                        borderRadius: BorderRadius.circular(wide ? 15 : 0),
                        child: AspectRatio(aspectRatio: 16 / 9, child: stage),
                      );
                      final details = _SongDetails(
                        current: current,
                        track: track,
                        compact: !wide,
                        bottomActions: actions ? _buildBottomActions(context, metadata.isLoading, hasLyrics) : null,
                      );
                      return Padding(
                        padding: EdgeInsets.symmetric(horizontal: outer),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                children: [
                                  if (pinStage) video,
                                  Expanded(
                                    child: CustomScrollView(
                                      key: ValueKey(current.id),
                                      primary: false,
                                      physics: const ClampingScrollPhysics(),
                                      slivers: [
                                        if (!pinStage) SliverToBoxAdapter(child: video),
                                        SliverToBoxAdapter(child: details),
                                        if (!wide)
                                          SliverPadding(
                                            padding: const EdgeInsets.symmetric(horizontal: 16),
                                            sliver: _SuggestedSongs(track: track),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (wide) ...[
                              SizedBox(width: outer),
                              SizedBox(
                                width: sidebar,
                                child: CustomScrollView(
                                  key: ValueKey(track.id),
                                  primary: false,
                                  slivers: [_SuggestedSongs(track: track)],
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildBottomActions(BuildContext context, bool loading, bool hasLyrics) {
    final colors = ColorScheme.of(context);
    return FilledButtonTheme(
      data: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: EdgeInsets.symmetric(horizontal: MediaQuery.widthOf(context) < 360 ? 7 : 13),
          minimumSize: const Size(48, 40),
          backgroundColor: colors.surfaceContainerHigh,
          foregroundColor: colors.onSurface,
          iconColor: colors.primary,
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          const QueueButton(),
          FilledButton.tonalIcon(
            label: Text(context.l10n.lyricsScreenButtonTitle),
            icon: Icon(loading || hasLyrics ? TablerIcons.microphone_2 : TablerIcons.microphone_2_off, size: 18),
            onPressed: _openLyrics,
          ),
          FilledButton.tonalIcon(
            label: Text(context.l10n.outputMenuButtonTitle),
            icon: const Icon(TablerIcons.device_speaker, size: 18),
            onPressed: () => showOutputMenu(context: context),
            onLongPress: () => GetIt.instance<MusicPlayerBackgroundTask>().openBluetoothSettings(),
          ),
        ],
      ),
    );
  }
}

class _SongDetails extends ConsumerWidget {
  const _SongDetails({required this.current, required this.track, required this.compact, required this.bottomActions});

  final FinampQueueItem current;
  final BaseItemDto track;
  final bool compact;
  final Widget? bottomActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ColorScheme.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(compact ? 16 : 0, 6, compact ? 16 : 0, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ProgressSlider(horizontalPadding: 0),
          const SizedBox(height: 12),
          Text(
            current.item.title,
            style: TextStyle(
              fontSize: compact ? 21 : 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -.45,
              height: 1.18,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              ArtistChannel(track: track, portrait: true, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ArtistChannel(
                      track: track,
                      style: const TextStyle(fontSize: 16, height: 1.4, fontWeight: FontWeight.w600),
                    ),
                    if (track.album?.isNotEmpty ?? false)
                      AlbumChip(item: track, color: colors.onSurfaceVariant, backgroundColor: Colors.transparent),
                  ],
                ),
              ),
              FavoriteButton(item: track, color: colors.primary),
              if (!ref.watch(finampSettingsProvider.isOffline))
                IconButton(
                  icon: const Icon(Icons.playlist_add_rounded),
                  tooltip: context.l10n.addToPlaylistTooltip,
                  onPressed: () => showPlaylistActionsMenu(
                    context: context,
                    items: [track],
                    parentPlaylist: queueItemInPlaylist(current) ? current.source.item : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: const PlayerButtons.remix()),
          ),
          if (bottomActions != null) ...[const SizedBox(height: 10), Center(child: bottomActions)],
          if (ref.watch(finampSettingsProvider.featureChipsConfiguration).enabled) ...[
            const SizedBox(height: 10),
            const FeatureChips(),
          ],
        ],
      ),
    );
  }
}

/// Preview the actual next song separately from recommendations. Opening it
/// exposes the complete draggable queue without changing playback.
class _UpNext extends ConsumerWidget {
  const _UpNext();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = ref.watch(
      QueueService.queueProvider.select((queue) => queue?.nextUp.firstOrNull ?? queue?.queue.firstOrNull),
    );
    if (next == null) return const SizedBox.shrink();
    final colors = ColorScheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding: const EdgeInsetsDirectional.only(start: 14, end: 12),
          leading: Icon(Icons.queue_music_rounded, color: colors.primary),
          title: Text(
            context.l10n.nextUp,
            style: TextStyle(color: colors.primary, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            next.item.title,
            style: const TextStyle(fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => showQueueBottomSheet(context, ref),
        ),
      ),
    );
  }
}

class _SuggestedSongs extends ConsumerWidget {
  const _SuggestedSongs({required this.track});

  final BaseItemDto track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = relatedSongsProvider(track);
    final suggestions = ref.watch(provider);
    // Queue edits should update the list without fetching suggestions again.
    final queue = ref.watch(QueueService.queueProvider);
    final upcoming = {
      ...?queue?.nextUp.map((entry) => entry.baseItemId),
      ...?queue?.queue.take(3).map((entry) => entry.baseItemId),
    };
    return SliverMainAxisGroup(
      slivers: [
        const SliverToBoxAdapter(child: _UpNext()),
        SliverToBoxAdapter(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.songFeedRelated,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -.3),
                ),
              ),
              const DownloadedRecommendationsButton(),
              IconButton(
                tooltip: context.l10n.refresh,
                onPressed: () => ref.invalidate(provider),
                icon: const Icon(Icons.refresh_rounded, size: 21),
              ),
            ],
          ),
        ),
        suggestions.when(
          loading: () => const SliverToBoxAdapter(child: LinearProgressIndicator()),
          error: (_, _) => SliverToBoxAdapter(
            child: SongFeedMessage(message: context.l10n.errorLoadingItems, retry: () => ref.invalidate(provider)),
          ),
          data: (songs) {
            final tracks = songs.where((song) => !upcoming.contains(song.id)).toList();
            if (tracks.isEmpty) {
              return SliverToBoxAdapter(child: SongFeedMessage(message: context.l10n.songFeedEmptyRelated));
            }
            return SliverList.builder(
              itemCount: tracks.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: SongCard(track: tracks[index], compact: true, key: ValueKey(tracks[index].id)),
              ),
            );
          },
        ),
      ],
    );
  }
}

enum PlayerHideable {
  bigPlayButton(14, 14, 1, []),
  bottomActions(0, 27, 2, [14]),
  progressSlider(0, 20, 4, [11]),
  // The font size here is technically inaccurate, as I have multiplied the textHeight factor before scaling,
  // hopefully this isn't noticeable.
  twoLineTitle(0, 46, 3, [21.6]),
  features(0, 20, 3, [11]),
  loopShuffleButtons(96, 0, 0, []),
  unhideableElements(144, 165, 0, [21.6, 14, 14]),
  controlsPaddingSmall(0, 8, 2, []),
  controlsPaddingBig(0, 12, 1, []);

  // The width/height added to the overall player screen when this item is shown.
  // Calculated by shrinking player screen control area until overflow both with
  // element shown and with element hidden, and then comparing those values.  These
  // are added together to predict the size of a player screen layout before it actually
  // gets built.
  final double width;
  final double height;

  // The maximum amount to shrink the cover image, per side, in order to show this element.
  // Needs to be multiplied by finampSettings.prioritizeCoverFactor.
  final double maxShrink;

  // Font sizes of any internal text, to allow size to be updated by the textScaler.  TextScalers can theoretically be
  // nonlinear, so we take a list of the font sizes of every individual line in the hideable so the scaling height offsets
  // can be calculated separately.
  final List<double> textHeight;

  const PlayerHideable(this.width, this.height, this.maxShrink, this.textHeight);
}

/// Controls what elements of the player screen are shown/hidden.
class PlayerHideableController {
  final verticalHideOrder = [
    PlayerHideable.controlsPaddingBig,
    PlayerHideable.bigPlayButton,
    PlayerHideable.bottomActions,
    PlayerHideable.controlsPaddingSmall,
    PlayerHideable.features,
    PlayerHideable.twoLineTitle,
    PlayerHideable.progressSlider,
  ];

  List<PlayerHideable> _visible = [];
  Size? _target;
  Size? _album;
  bool? _useLandscape;
  TextScaler? _textScale;

  /// Update player screen hidden elements based on usable area in portrait mode.
  void _updateLayoutPortrait(Size size, WidgetRef ref) {
    var minAlbumPadding = ref.watch(finampSettingsProvider.playerScreenCoverMinimumPadding);
    var maxAlbumSize = min(size.width, size.height);

    var targetWidth = min(size.width, 1000.0);
    _updateLayoutFromWidth(targetWidth);

    // Update _visible based on a target height.  Removes elements in order of priority
    // until target is met.
    for (var element in verticalHideOrder) {
      // Allow shrinking album by up to (element.maxShrink)% of screen width per side beyond the user specified minimum value
      // if it allows us to show more controls.  Allow shrinking by greater amounts as album size grows.
      var maxDesiredPadding =
          minAlbumPadding +
          element.maxShrink *
              ref.watch(finampSettingsProvider.prioritizeCoverFactor) *
              ((maxAlbumSize - 300) / 300.0).clamp(1.0, 3.0);
      // Calculate max allowable control height to avoid shrinking album cover beyond maxPadding.
      var targetHeight = size.height - maxAlbumSize * (1 - (maxDesiredPadding / 100.0) * 2);
      if (_getSize().height < targetHeight) {
        break;
      }
      _visible.remove(element);
    }
    var desiredHeight = size.height - maxAlbumSize * (1 - (minAlbumPadding / 100.0) * 2);
    var paddedControlsHeight = max(_getSize().height, desiredHeight);
    _target = Size(targetWidth, _controlsInternalHeight(paddedControlsHeight));
    // 1/3 of padding goes under the controls and is added by the Column, the other
    // 2/3 should be included in the album cover region
    var controlsBottomPadding = (paddedControlsHeight - _target!.height) / 3.0;
    // Do not let album size go negative, use full width
    _album = Size(size.width, max(1.0, size.height - _target!.height - controlsBottomPadding));
  }

  /// Update player screen hidden elements based on usable area in landscape mode.
  void _updateLayoutLandscape(Size size, WidgetRef ref) {
    // We never want to allocate extra width to album covers while some controls
    // are hidden.
    var desiredControlsWidth = min(max(_getSize().width, size.width / 2), size.width - size.height);

    // Never expand the controls beyond 65% unless the remaining space is just album padding
    var widthPercent = ref.watch(finampSettingsProvider.prioritizeCoverFactor) * 2 + 49;
    var maxControlsWidth = max(size.width * (widthPercent / 100), size.width - size.height);
    _updateLayoutFromWidth(maxControlsWidth);

    var maxHeight = size.height;
    // Prevent allocating extra space between 50% and maxControlsWidth if we're just
    // going to shrink the play button anyway.
    if (_getSize().height >= maxHeight) {
      _visible.remove(PlayerHideable.bigPlayButton);
    }
    // Force controls width to always be at least 50% of screen.
    var minPercent = ref.watch(finampSettingsProvider.prioritizeCoverFactor) * 2 + 34;
    var minControlsWidth = max(_getSize().width, size.width * (minPercent / 100));
    // If the minimum and maximum sizes do not form a valid range, prioritize the minimum
    // and shrink the album to avoid the controls clipping.
    double targetWidth = desiredControlsWidth.clamp(minControlsWidth, max(minControlsWidth, maxControlsWidth));

    // Update _visible based on a target height.  Removes elements in order of priority
    // until target is met.
    for (var element in verticalHideOrder) {
      if (_getSize().height < maxHeight) {
        break;
      }
      _visible.remove(element);
    }

    _target = Size(min(targetWidth, 800.0), _controlsInternalHeight(maxHeight));
    // Do not let album size go negative, use full height & full left half
    _album = Size(max(1.0, size.width - targetWidth), size.height);
  }

  /// Update _visible based on a target width.  Only shrink player button if it would fit the constraints,
  /// otherwise only hide loop & shuffle buttons if that would fit the constraints, otherwise do both.
  void _updateLayoutFromWidth(double target) {
    var maxWidth = _getSize().width;
    if (maxWidth >= target) {
      if (maxWidth - PlayerHideable.bigPlayButton.width < target) {
        _visible.remove(PlayerHideable.bigPlayButton);
      } else if (maxWidth - PlayerHideable.loopShuffleButtons.width < target) {
        _visible.remove(PlayerHideable.loopShuffleButtons);
      } else {
        _visible.remove(PlayerHideable.bigPlayButton);
        _visible.remove(PlayerHideable.loopShuffleButtons);
      }
    }
  }

  void setSize(Size size, Orientation screenOrientation, WidgetRef ref) {
    _reset(ref);
    assert(_target == null && _album == null && _useLandscape == null);
    // Estimate control height as average of min and max
    var controlsSize = Size(
      PlayerHideable.unhideableElements.width,
      (PlayerHideable.unhideableElements.height + _getSize().height) / 2.0,
    );
    var landscapeWidth = max(controlsSize.width, size.width / 2.0);
    var landscapeAlbum = min(size.width - landscapeWidth, size.height);
    var portraitAlbum = min(size.width, size.height - controlsSize.height);
    if (Platform.isIOS || Platform.isAndroid) {
      _useLandscape = screenOrientation == Orientation.landscape;
    } else {
      _useLandscape = landscapeAlbum > portraitAlbum;
    }
    if (_useLandscape!) {
      _updateLayoutLandscape(size, ref);
    } else {
      _updateLayoutPortrait(size, ref);
    }
  }

  /// Reset controller to visibility
  void _reset(WidgetRef ref) {
    _target = null;
    _album = null;
    _useLandscape = null;
    _textScale = MediaQuery.textScalerOf(ref.context);
    _visible = List.from(PlayerHideable.values);
    if (ref.watch(finampSettingsProvider.hidePlayerBottomActions)) {
      _visible.remove(PlayerHideable.bottomActions);
    }
    if (ref.watch(finampSettingsProvider.suppressPlayerPadding)) {
      _visible.remove(PlayerHideable.controlsPaddingSmall);
      _visible.remove(PlayerHideable.controlsPaddingBig);
    }
    if (!ref.watch(finampSettingsProvider.featureChipsConfiguration).enabled) {
      _visible.remove(PlayerHideable.features);
    }
  }

  /// If we have space for vertical padding, put 33% between control elements and
  /// the rest around them, up until controls have 40% padding internally.  Then
  /// switch to only external padding.
  double _controlsInternalHeight(double totalHeight) =>
      min((totalHeight - _getSize().height) / 3.0 + _getSize().height, _getSize().height * 1.4);

  /// Gets predicted size of player controls based on current _visible items.
  Size _getSize() {
    double height = 0;
    double width = 0;
    for (var element in _visible) {
      height += element.height;

      if (_textScale != null) {
        for (final text in element.textHeight) {
          height += _textScale!.heightAdjustment(text);
        }
      }
      width += element.width;
    }
    return Size(width, height);
  }

  /// Get player controls target size
  Size get controlsSize => _target!;

  /// Get player album target size
  Size get albumSize => _album!;

  /// Get whether a player control element should be shown or hidden based on screen size.
  bool shouldShow(PlayerHideable element) {
    assert(_target != null && _album != null);
    return _visible.contains(element);
  }

  bool get useLandscape => _useLandscape!;
}
