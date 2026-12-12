import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:logging/logging.dart';

/// The same persistent collection powers the Downloads screen and the switch
/// in Settings. Removing that collection anywhere opts this device out.
class PlaylistDownloads {
  PlaylistDownloads(this._downloads, this._users);

  final DownloadsService _downloads;
  final FinampUserHelper _users;
  final _logger = Logger('PlaylistDownloads');

  static final all = DownloadStub.fromFinampCollection(FinampCollection(type: FinampCollectionType.allPlaylists));
  static final metadata = DownloadStub.fromFinampCollection(
    FinampCollection(type: FinampCollectionType.allPlaylistsMetadata),
  );

  bool get enabled => _downloads.getStatus(all, null).isRequired;

  Future<void> enable() async {
    if (enabled) return; // Retain custom profiles from manually downloaded collections.
    final settings = FinampSettingsHelper.finampSettings;
    final location = settings.defaultDownloadLocation;
    // Automatic sync can't prompt for each playlist when the app is in the background.
    final profile = settings.shouldTranscodeDownloads == TranscodeDownloadsSetting.always
        ? settings.downloadTranscodingProfile
        : DownloadProfile(transcodeCodec: FinampTranscodingCodec.original);
    profile.downloadLocationId = settings.downloadLocationsMap.containsKey(location)
        ? location
        : settings.internalTrackDir.id;
    await _downloads.addDownload(stub: all, transcodeProfile: profile);
  }

  /// Enroll once on both fresh installs and upgrades from metadata-only sync.
  /// An existing startup sweep will visit every subscribed collection already.
  Future<void> onSignIn({required bool startupSyncScheduled}) async {
    if (_users.currentUser == null) return;
    try {
      if (!FinampSettingsHelper.finampSettings.hasInitializedPlaylistDownloads) {
        final alreadyEnabled = enabled;
        if (!alreadyEnabled) await enable();
        FinampSetters.setHasInitializedPlaylistDownloads(true);
        if (!alreadyEnabled) return;
      }
      if (!startupSyncScheduled && enabled) await refresh();
    } catch (error, stack) {
      _logger.warning('Could not initialize automatic playlist downloads', error, stack);
    }
  }

  /// A running sync caches playlist membership. Wait for a fresh pass so a
  /// concurrent edit cannot be swallowed by a cached response or a claimed task.
  Future<void> refresh({BaseItemDto? playlist, bool forceSync = false}) async {
    final user = _users.currentUser;
    if (user == null) return;
    try {
      while (_downloads.syncBuffer.isRunning) {
        await _downloads.syncBuffer.executeSyncs();
      }
      final current = _users.currentUser;
      if (current == null || current.id != user.id || current.serverId != user.serverId) return;

      if (playlist != null) {
        final stub = DownloadStub.fromItem(type: DownloadItemType.collection, item: playlist);
        // A new playlist made in another client may not have a local link yet.
        if (!enabled || _downloads.isRequiredBy(stub, all)) {
          await _downloads.resync(stub, null, keepSlow: true, forceSync: forceSync);
          return;
        }
      }
      if (enabled) {
        await _downloads.resync(all, null, keepSlow: true);
      } else if (_downloads.getStatus(metadata, null).isRequired) {
        await _downloads.resync(metadata, null, keepSlow: true);
      }
    } catch (error, stack) {
      // Playlist mutations have already succeeded on Jellyfin at this point.
      _logger.warning('Could not refresh playlist downloads', error, stack);
    }
  }
}
