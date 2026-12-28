// Tags are stored as a single comma-separated column on `scan_sets`
// (`parseTags`/`formatTags`) rather than a separate table — the app is
// personal-scale, so a normalized many-to-many schema isn't earning its
// keep. See DECISIONS.md. All tags are lowercased so search/grouping is
// case-insensitive without extra bookkeeping.

List<String> parseTags(String stored) {
  if (stored.trim().isEmpty) return const [];
  return stored
      .split(',')
      .map((t) => t.trim().toLowerCase())
      .where((t) => t.isNotEmpty)
      .toSet()
      .toList()
    ..sort();
}

String formatTags(Iterable<String> tags) => parseTags(tags.join(',')).join(',');
