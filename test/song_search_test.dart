import 'dart:async';

import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/song_search.dart';
import 'package:finamp/services/song_search_matching.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

BaseItemDto song(String name, {List<String>? artists, String? albumArtist}) =>
    BaseItemDto(id: BaseItemId(name), name: name, type: 'Audio', artists: artists, albumArtist: albumArtist);

void main() {
  test('matches Arabic and Latin spellings in both directions', () {
    final index = SongSearchIndex()
      ..addAll([
        song('حَبِـيبِي'),
        song('Habibi'),
        song('Ahwak'),
        song('أهواك'),
        song('اديل'),
        song('The Weeknd'),
        song('فيروز'),
        song('Abdel Halim'),
      ]);

    expect(SongSearchMatches(index, '7abibi').results.map((item) => item.name), ['Habibi', 'حَبِـيبِي']);
    expect(SongSearchMatches(index, 'حبيبي').results.map((item) => item.name), ['حَبِـيبِي', 'Habibi']);
    expect(SongSearchMatches(index, 'أهواك').results.map((item) => item.name), ['أهواك', 'Ahwak']);
    expect(SongSearchMatches(index, 'ahwak').results.map((item) => item.name), ['Ahwak', 'أهواك']);
    expect(SongSearchMatches(index, 'Adele').results.map((item) => item.name), ['اديل']);
    expect(SongSearchMatches(index, 'ذا ويكند').results.map((item) => item.name), ['The Weeknd']);
    expect(SongSearchMatches(index, 'Fairuz').results.map((item) => item.name), ['فيروز']);
    expect(SongSearchMatches(index, 'عبد الحليم').results.map((item) => item.name), ['Abdel Halim']);
  });

  test('matches dialect spellings of qaf without dropping kaf', () {
    final index = SongSearchIndex()..addAll([song('قلبي'), song('كلبي'), song('2albi')]);
    expect(SongSearchMatches(index, '2albi').results.map((item) => item.name), ['2albi', 'قلبي']);
    expect(SongSearchMatches(index, 'albi').results.map((item) => item.name), contains('قلبي'));
    expect(SongSearchMatches(index, 'قلبي').results.map((item) => item.name), ['قلبي', '2albi']);
  });

  test('finds titles and artist names together across scripts', () {
    final track = song('Nour El Ain', artists: ['عمرو دياب']);
    final index = SongSearchIndex()
      ..addAll([
        track,
        song('Unknown', albumArtist: 'عمرو دياب'),
        song('Nour El Layl', artists: ['Anonymous']),
      ]);

    expect(SongSearchMatches(index, '3amr diab').results.map((item) => item.name), ['Nour El Ain', 'Unknown']);
    expect(SongSearchMatches(index, 'نور العين').results, [track]);
    expect(SongSearchMatches(index, 'نور El Ain 3amr diab').results, [track]);
    expect(SongSearchMatches(index, 'نور Unknown 3amr diab').results, isEmpty);
  });

  test('normalizes accents, punctuation and Arabic numerals for literal search', () {
    final track = song('أغنية ٢٠٢٤ – Déjà vu');
    final second = song('أغنية ۲۰۲۵');
    final index = SongSearchIndex()..addAll([track, second, song('Song 2026')]);

    expect(SongSearchMatches(index, 'اغنيه 2024 deja vu').results, [track]);
    expect(SongSearchMatches(index, '٢٠٢٤').results, [track]);
    expect(SongSearchMatches(index, '2025').results, [second]);
    expect(SongSearchMatches(index, '2027').results, isEmpty);
    expect(SongSearchMatches(index, '   ، !').results, isEmpty);
  });

  test('updates ranked results when another catalog page arrives', () {
    final phonetic = song('Habibi');
    final literal = song('حبيبي');
    final index = SongSearchIndex()
      ..addAll([
        phonetic,
        song('Unrelated', artists: ['حبيبي']),
      ]);
    final search = SongSearchMatches(index, 'حبيبي');
    final initialResults = search.results;
    expect(initialResults.map((item) => item.name), ['Unrelated', 'Habibi']);

    index.addAll([literal, phonetic]);
    expect(search.results.map((item) => item.name), ['حبيبي', 'Unrelated', 'Habibi']);
    expect(initialResults.map((item) => item.name), ['Unrelated', 'Habibi']);
  });

  test('publishes matches before the shared catalog finishes loading', () async {
    final pages = StreamController<({SongSearchIndex index, bool complete})>();
    final container = ProviderContainer(overrides: [songSearchCatalogProvider.overrideWith((ref) => pages.stream)]);
    addTearDown(() async {
      container.dispose();
      await pages.close();
    });

    final search = container.listen(songSearchProvider('حبيبي'), (_, _) {});
    final index = SongSearchIndex()..addAll([song('Unrelated')]);
    pages.add((index: index, complete: false));
    await container.pump();
    expect(search.read().isLoading, isTrue);

    final phonetic = song('Habibi');
    index.addAll([phonetic]);
    pages.add((index: index, complete: false));
    await container.pump();
    expect(search.read().requireValue, [phonetic]);
    expect(search.read().isLoading, isTrue);

    final literal = song('حبيبي');
    index.addAll([literal]);
    pages.add((index: index, complete: true));
    await container.pump();
    expect(search.read().requireValue, [literal, phonetic]);
    expect(search.read().isLoading, isFalse);
  });
}
