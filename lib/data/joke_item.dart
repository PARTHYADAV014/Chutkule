/// A single, clean, family-friendly joke entry.
///
/// [category] groups the joke for browsing, and [text] holds the multi-line
/// joke body (line breaks are encoded with `\n`).
class JokeItem {
  const JokeItem({
    required this.id,
    required this.category,
    required this.text,
  });

  /// Stable identifier, unique across every joke batch.
  final int id;

  /// Browsing group, for example 'Teacher & Student'.
  final String category;

  /// The joke body; multi-line entries separate lines with `\n`.
  final String text;
}
