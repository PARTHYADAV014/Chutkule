import 'package:shared_preferences/shared_preferences.dart';

import 'joke_item.dart';
import 'jokes_batch_a.dart';
import 'jokes_batch_b.dart';

/// Every joke in the book, in reading order (ids 1..500).
const List<JokeItem> allJokes = <JokeItem>[
  ...kJokesBatchA,
  ...kJokesBatchB,
];

/// A small persistence-backed helper around the full joke catalogue.
///
/// It keeps favorite ids and read ids in memory for fast UI reads and mirrors
/// every change into `shared_preferences` so progress survives app restarts.
class JokesRepository {
  JokesRepository._();

  /// Shared, app-wide instance used by every screen.
  static final JokesRepository instance = JokesRepository._();

  static const String _favoriteKey = 'portal_favorite_ids';
  static const String _readKey = 'portal_read_ids';

  final Set<int> _favoriteIds = <int>{};
  final Set<int> _readIds = <int>{};
  bool _loaded = false;

  /// Loads favorite and read ids from storage. Safe to call repeatedly.
  Future<void> load() async {
    if (_loaded) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    _favoriteIds
      ..clear()
      ..addAll(_decode(prefs.getStringList(_favoriteKey)));
    _readIds
      ..clear()
      ..addAll(_decode(prefs.getStringList(_readKey)));
    _loaded = true;
  }

  static Iterable<int> _decode(List<String>? raw) =>
      (raw ?? const <String>[]).map(int.tryParse).whereType<int>();

  static List<String> _encode(Set<int> ids) =>
      ids.map((int id) => id.toString()).toList(growable: false);

  // --------------------------------------------------------------- catalogue

  /// Total number of jokes in the book.
  int get totalCount => allJokes.length;

  /// Distinct category names in first-seen order.
  List<String> get categories {
    final List<String> seen = <String>[];
    for (final JokeItem joke in allJokes) {
      if (!seen.contains(joke.category)) {
        seen.add(joke.category);
      }
    }
    return seen;
  }

  /// Number of jokes inside [category].
  int countForCategory(String category) =>
      allJokes.where((JokeItem j) => j.category == category).length;

  /// Returns the joke at [index] clamped inside the valid range.
  JokeItem jokeAt(int index) {
    final int safe = index.clamp(0, allJokes.length - 1);
    return allJokes[safe];
  }

  /// Position of [id] inside [allJokes], or 0 when missing.
  int indexOfId(int id) {
    final int found = allJokes.indexWhere((JokeItem j) => j.id == id);
    return found < 0 ? 0 : found;
  }

  /// Filters the catalogue by category, favorites and free-text [keyword].
  List<JokeItem> filter({
    String? category,
    bool favoritesOnly = false,
    String keyword = '',
  }) {
    final String needle = keyword.trim().toLowerCase();
    return allJokes.where((JokeItem joke) {
      if (favoritesOnly && !_favoriteIds.contains(joke.id)) {
        return false;
      }
      if (category != null && joke.category != category) {
        return false;
      }
      if (needle.isNotEmpty &&
          !joke.text.toLowerCase().contains(needle) &&
          !joke.category.toLowerCase().contains(needle)) {
        return false;
      }
      return true;
    }).toList(growable: false);
  }

  // -------------------------------------------------------------- favorites

  Set<int> get favoriteIds => Set<int>.unmodifiable(_favoriteIds);

  int get favoriteCount => _favoriteIds.length;

  bool isFavorite(int id) => _favoriteIds.contains(id);

  List<JokeItem> get favoriteJokes =>
      allJokes.where((JokeItem j) => _favoriteIds.contains(j.id)).toList();

  /// Flips the favorite marker for [id] and persists the result.
  Future<bool> toggleFavorite(int id) async {
    final bool nowFavorite = !_favoriteIds.contains(id);
    if (nowFavorite) {
      _favoriteIds.add(id);
    } else {
      _favoriteIds.remove(id);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_favoriteKey, _encode(_favoriteIds));
    return nowFavorite;
  }

  // ------------------------------------------------------------------- read

  Set<int> get readIds => Set<int>.unmodifiable(_readIds);

  int get readCount => _readIds.length;

  bool isRead(int id) => _readIds.contains(id);

  /// Marks [id] as read once and persists the updated set.
  Future<void> markRead(int id) async {
    if (_readIds.contains(id)) {
      return;
    }
    _readIds.add(id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_readKey, _encode(_readIds));
  }
}
