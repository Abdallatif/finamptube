import 'dart:math';

import 'package:diacritic/diacritic.dart';

import '../models/jellyfin_models.dart';

/// An index of song titles and artist names, populated as catalog pages arrive.
class SongSearchIndex {
  final _songs = <_Song>[];
  final _ids = <BaseItemId>{};
  final _artistNames = <String, _SearchText>{};

  void addAll(Iterable<BaseItemDto> songs) {
    for (final song in songs) {
      if (!_ids.add(song.id)) continue;
      final artists = {
        ...?song.artists,
        ...?song.artistItems?.map((artist) => artist.name),
        song.albumArtist,
        ...?song.albumArtists?.map((artist) => artist.name),
      }.nonNulls.where((name) => name.isNotEmpty);
      _songs.add(
        _Song(song, _SearchText(song.name ?? ''), [
          for (final name in artists) _artistNames.putIfAbsent(name, () => _SearchText(name)),
        ]),
      );
    }
  }
}

/// Matches and ranks each page once for this query, even when more pages arrive.
class SongSearchMatches {
  SongSearchMatches(this.index, String query) : _query = _SearchText(query);

  final SongSearchIndex index;
  final _SearchText _query;
  final _matches = <(_Song, int)>[];
  List<BaseItemDto> _results = const [];
  int _scanned = 0;

  List<BaseItemDto> get results {
    if (_query.words.isEmpty) return const [];

    final previousCount = _matches.length;
    while (_scanned < index._songs.length) {
      final song = index._songs[_scanned++];
      final score = song.score(_query);
      if (score > 0) _matches.add((song, score));
    }

    if (_matches.length != previousCount) {
      _matches.sort((a, b) {
        final relevance = b.$2.compareTo(a.$2);
        if (relevance != 0) return relevance;
        final title = a.$1.title.literal.compareTo(b.$1.title.literal);
        if (title != 0) return title;
        return a.$1.item.id.raw.compareTo(b.$1.item.id.raw);
      });
      _results = List.unmodifiable(_matches.map((match) => match.$1.item));
    }
    return _results;
  }
}

class _Song {
  _Song(this.item, this.title, this.artists);

  final BaseItemDto item;
  final _SearchText title;
  final List<_SearchText> artists;

  int score(_SearchText query) {
    var score = title.score(query);
    if (score > 0) score += 5;
    if (score >= 100) return score;

    for (final artist in artists) {
      score = max(score, artist.score(query));
    }
    if (score >= 92 || query.words.length < 2) return score;

    // A complete query can include words from both the title and artist.
    final combined = _wordScore(query.words, [title, ...artists].expand((field) => field.words));
    return max(score, combined);
  }
}

class _SearchText {
  _SearchText(String text) : words = _words(text) {
    literal = words.map((word) => word.literal).join(' ');
    sound = words.map((word) => word.sound).join();
    consonants = words.map((word) => word.consonants).join();
    arabic = words.any((word) => word.arabic);
    arabizi = words.any((word) => word.arabizi);
    latin = words.any((word) => word.latin);
  }

  final List<_Word> words;
  late final String literal;
  late final String sound;
  late final String consonants;
  late final bool arabic;
  late final bool arabizi;
  late final bool latin;

  int score(_SearchText query) {
    if (literal == query.literal) return 100;
    if (literal.startsWith(query.literal)) return 98;
    if (literal.contains(query.literal)) return 96;

    var score = 0;
    if (canCompareSounds(query)) {
      score = _soundScore(sound, consonants, query.sound, query.consonants);
    }
    return max(score, _wordScore(query.words, words));
  }

  bool canCompareSounds(_SearchText other) =>
      (arabic && other.latin) || (latin && other.arabic) || arabizi || other.arabizi;
}

class _Word {
  _Word(this.literal)
    : arabic = _arabicLetter.hasMatch(literal),
      latin = _latinLetter.hasMatch(literal),
      arabizi = _latinLetter.hasMatch(literal) && _arabiziDigit.hasMatch(literal) && !_digitPair.hasMatch(literal) {
    sound = arabic ? _arabicSound(literal) : _latinSound(literal, arabizi: arabizi);
    // Medial and final ي and و often represent vowels absent from Latin
    // spellings. Softening them is a fallback after the closer sound match.
    consonants = _consonants(sound);
    // In Levantine and Egyptian spellings ق is often a glottal stop
    // (2albi) or omitted altogether (albi). Keep ك distinct.
    if (arabic && literal.contains('ق')) {
      softQaf = _consonants(_arabicSound(literal.replaceAll('ق', 'ʾ')));
    }
  }

  final String literal;
  final bool arabic;
  final bool latin;
  final bool arabizi;
  late final String sound;
  late final String consonants;

  String? softQaf;

  int score(_Word query) {
    if (literal == query.literal) return 94;
    if (literal.startsWith(query.literal)) return 93;
    if (literal.contains(query.literal)) return 92;
    if ((arabic && query.latin) || (latin && query.arabic) || arabizi || query.arabizi) {
      final score = _soundScore(sound, consonants, query.sound, query.consonants);
      if (score == 0 && (softQaf != null || query.softQaf != null)) {
        final other = query.softQaf ?? query.consonants;
        if (other.length >= 2 && (softQaf ?? consonants) == other) return 72;
      }
      return score;
    }
    return 0;
  }
}

String _consonants(String sound) => sound.replaceAll(_weakSounds, '').replaceAll('g', 'j');

int _wordScore(List<_Word> query, Iterable<_Word> words) {
  var score = 94;
  for (final term in query) {
    var best = 0;
    for (final word in words) {
      best = max(best, word.score(term));
      if (best == 94) break;
    }
    if (best == 0) return 0;
    score = min(score, best);
  }
  return score;
}

int _soundScore(String sound, String consonants, String querySound, String queryConsonants) {
  if (querySound.length >= 2 && sound == querySound) return 88;
  if (queryConsonants.length >= 2 && consonants == queryConsonants) return 84;
  if (querySound.length >= 3 && sound.startsWith(querySound)) return 80;
  if (queryConsonants.length >= 3 && consonants.startsWith(queryConsonants)) return 76;
  return 0;
}

final _marks = RegExp(r'\p{M}|[ـ\u061C\u200C\u200D\u200E\u200F]', unicode: true);
final _wordPattern = RegExp(
  r"(?:(?=\p{L})\p{Script=Arabic})+|(?:[2356789]'|(?!\p{Script=Arabic})[\p{L}\p{N}])+",
  unicode: true,
);
final _arabicLetter = RegExp(r'\p{Script=Arabic}', unicode: true);
final _latinLetter = RegExp('[a-z]');
final _arabiziDigit = RegExp('[2356789]');
final _digitPair = RegExp(r'\d{2}');
final _weakSounds = RegExp(r'(?<=.)[wy]|[ʾʿ]|h$');
final _soundParts = RegExp(r"[2356789]'|sh|kh|gh|th|dh|ch|ph|[a-z0-9]");
final _arabicDigits = RegExp('[٠-٩۰-۹]');
final _arabicVariants = RegExp('[أإآٱؤئءىیےکة]');
const _normalizedArabic = {
  'أ': 'ا',
  'إ': 'ا',
  'آ': 'ا',
  'ٱ': 'ا',
  'ؤ': 'و',
  'ئ': 'ي',
  'ء': 'ا',
  'ى': 'ي',
  'ی': 'ي',
  'ے': 'ي',
  'ک': 'ك',
  'ة': 'ه',
};

List<_Word> _words(String text) {
  final normalized = removeDiacritics(text.toLowerCase())
      .replaceAll(_marks, '')
      .replaceAll('’', "'")
      .replaceAllMapped(_arabicVariants, (match) => _normalizedArabic[match[0]]!)
      .replaceAllMapped(_arabicDigits, (match) {
        final code = match[0]!.codeUnitAt(0);
        return (code - (code < 0x06f0 ? 0x0660 : 0x06f0)).toString();
      });
  return _wordPattern.allMatches(normalized).map((match) => _Word(match[0]!)).toList();
}

const _arabicSounds = {
  'ا': '',
  'ب': 'b',
  'ت': 't',
  'ث': 't',
  'ج': 'j',
  'ح': 'h',
  'خ': 'ḵ',
  'د': 'd',
  'ذ': 'd',
  'ر': 'r',
  'ز': 'z',
  'س': 's',
  'ش': 'š',
  'ص': 's',
  'ض': 'd',
  'ط': 't',
  'ظ': 'z',
  'ع': 'ʿ',
  'غ': 'ğ',
  'ف': 'f',
  'ق': 'k',
  'ك': 'k',
  'ل': 'l',
  'م': 'm',
  'ن': 'n',
  'ه': 'h',
  'و': 'w',
  'ي': 'y',
  'پ': 'b',
  'چ': 'š',
  'ژ': 'j',
  'ڤ': 'f',
  'گ': 'g',
};

String _arabicSound(String text) {
  final buffer = StringBuffer();
  for (final char in _collapseSounds(text).split('')) {
    buffer.write(_arabicSounds[char] ?? char);
  }
  return buffer.toString().replaceAll('tš', 'š');
}

const _latinSounds = {
  'a': '',
  'e': '',
  'i': '',
  'o': '',
  'u': '',
  'p': 'b',
  'q': 'k',
  'v': 'f',
  'x': 'ks',
  'sh': 'š',
  'kh': 'ḵ',
  'gh': 'ğ',
  'th': 't',
  'dh': 'd',
  'ch': 'š',
  'ph': 'f',
};

const _arabiziSounds = {
  '2': 'ʾ',
  '3': 'ʿ',
  "3'": 'ğ',
  '5': 'ḵ',
  "5'": 'ḵ',
  '6': 't',
  "6'": 'z',
  '7': 'h',
  "7'": 'ḵ',
  '8': 'k',
  '9': 's',
  "9'": 'd',
};

String _latinSound(String text, {required bool arabizi}) {
  if (!_latinLetter.hasMatch(text)) return text;
  if (text == 'the') return 'd';

  final buffer = StringBuffer();
  final spelling = _collapseSounds(text);
  for (final match in _soundParts.allMatches(spelling)) {
    final part = match[0]!;
    if (part == 'c') {
      final isSoft = match.end < spelling.length && 'eiy'.contains(spelling[match.end]);
      buffer.write(isSoft ? 's' : 'k');
    } else {
      buffer.write((arabizi ? _arabiziSounds[part] : null) ?? _latinSounds[part] ?? part);
    }
  }
  return buffer.toString();
}

// Collapse letters doubled in spellings like "Habbibi" or "Weeknd".
final _doubledSounds = RegExp(r'(\D)\1+');
String _collapseSounds(String value) => value.replaceAllMapped(_doubledSounds, (match) => match[1]!);
