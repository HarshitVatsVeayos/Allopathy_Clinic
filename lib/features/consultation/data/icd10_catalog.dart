// File: lib/features/consultation/data/icd10_catalog.dart
// Purpose: Searchable ICD-10 lookup using ONLY a user-provided code list (never invents codes).

import '../domain/consultation_models.dart';

/// Holds the clinic's reviewed ICD-10 code list.
/// Why: Clinical safety rules forbid inventing ICD-10 codes; when no list is provided,
/// [entries] stays empty and search returns no matches.
class Icd10Catalog {
  /// Creates an [Icd10Catalog] from an explicit reviewed list.
  const Icd10Catalog({this.entries = const []});

  final List<Icd10Entry> entries;

  /// Searches the provided ICD-10 list by code or title.
  List<Icd10Entry> search(String query) {
    final q = query.trim().toLowerCase();
    if (entries.isEmpty || q.isEmpty) return const [];
    return entries
        .where(
          (e) =>
              e.code.toLowerCase().contains(q) ||
              e.title.toLowerCase().contains(q),
        )
        .take(15)
        .toList();
  }
}
