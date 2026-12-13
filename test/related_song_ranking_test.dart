import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/services/related_song_ranking.dart';
import 'package:flutter_test/flutter_test.dart';

BaseItemDto _song(String id, {String? artist, List<String>? genres, String? title}) => BaseItemDto(
  id: BaseItemId(id),
  type: 'Audio',
  name: title ?? id,
  artists: artist == null ? null : [artist],
  genres: genres,
);

List<BaseItemDto> _rank(
  BaseItemDto current,
  List<BaseItemDto> candidates, {
  List<BaseItemDto> mix = const [],
  Map<BaseItemId, int> following = const {},
  Set<BaseItemId> recent = const {},
}) => rankRelatedSongs(
  current: current,
  candidates: candidates,
  playlists: const {},
  following: following,
  recent: recent,
  instantMix: mix,
  limit: 24,
);

void main() {
  test('Neighbors keep direction, duplicate entries count once, and independent playlists reinforce a match', () {
    const seed = BaseItemId('seed');
    const next = BaseItemId('next');
    const before = BaseItemId('before');
    const other = BaseItemId('other');
    final single = playlistAffinity(seed, const [
      [before, seed, next],
    ]);
    final twice = playlistAffinity(seed, const [
      [before, seed, next, next, seed, next],
      [other, next],
    ]);
    expect(single[next], greaterThan(single[before]!));
    expect(twice[next], single[next]);
    expect(twice, isNot(contains(other)));
    expect(twice, isNot(contains(seed)));
    final multiple = playlistAffinity(seed, const [
      [seed, next],
      [seed, other, next],
    ]);
    expect(multiple[next], greaterThan(multiple[other]!));
  });

  test('Repeated follow-ups outrank ordinary artist matches and recent listens move down', () {
    final seed = _song('seed', artist: 'Lead');
    final repeat = _song('repeat');
    final fresh = _song('fresh', artist: 'Lead');
    final justHeard = _song('just heard', artist: 'Lead');
    final candidates = [fresh, justHeard, repeat];
    final ranked = _rank(seed, candidates, following: {repeat.id: 2}, recent: {justHeard.id}, mix: [justHeard]);
    expect(ranked, [repeat, fresh, justHeard]);
  });

  test('The server order breaks ties even when returned song IDs sort in reverse order', () {
    final seed = _song('seed');
    final first = _song('z');
    final next = _song('a');
    expect(_rank(seed, [next, first], mix: [seed, first, first, next]), [first, next]);
  });

  test('Specific genres and shared tags outrank a broad match, without double counting IDs and names', () {
    final seed = _song('seed', genres: ['Rock', 'Post-punk'])
      ..genreItems = [NameLongIdPair(id: const BaseItemId('rock'), name: 'Rock')]
      ..tags = ['Late Night'];
    final general = _song('general', genres: ['Rock'])..genreItems = seed.genreItems;
    final precise = _song('specific', genres: ['rock', 'post-punk']);
    final mood = _song('mood', genres: ['Rock', 'Post-punk'])..tags = ['late NIGHT'];
    expect(_rank(seed, [general, precise, mood]), [mood, precise, general]);
  });

  test('Performer credits and Arabic names work across metadata shapes without linking compilation artists', () {
    final seed = _song('seed', artist: 'فَيْرُوز')..albumArtist = 'Various Artists';
    final same = _song('same')..artistItems = [NameIdPair(id: const BaseItemId('artist'), name: 'فيروز')];
    final unrelated = _song('unrelated', artist: 'Another singer')..albumArtist = 'Various Artists';
    final noPerformer = _song('unknown')..albumArtist = 'Various Artists';
    expect(_rank(seed, [unrelated, same, noPerformer]), [same]);
    expect(_rank(noPerformer, [seed, unrelated, _song('other')..albumArtist = 'Various Artists']), isEmpty);
  });

  test('A credited collaborator can match, and copies of the same recording do not crowd out a remix', () {
    final seed = _song('seed', artist: 'Singer', title: 'Love')..artists = ['Singer', 'Guest'];
    final duplicate = _song('dupe', artist: 'singer', title: 'LOVE');
    final remix = _song('remix', artist: 'Singer', title: 'Love (Remix)');
    final guest = _song('guest', artist: 'Guest');
    final secondCopy = _song('second copy', artist: 'Guest', title: 'guest');
    final results = _rank(seed, [duplicate, guest, seed, remix, secondCopy]);
    expect(results, hasLength(2));
    expect(results.first, remix);
    expect(results.last, anyOf(guest, secondCopy));
  });

  test('A single performer does not bury other close matches', () {
    final seed = _song('seed', artist: 'Singer', genres: ['Folk']);
    final artist = List.generate(20, (i) => _song('song-$i', artist: 'Singer'));
    final related = _song('other', artist: 'Other singer', genres: ['Folk']);
    final results = _rank(seed, [...artist, related], mix: [related]);
    expect(results.take(3), contains(related));
    expect(results, hasLength(21));
  });
}
