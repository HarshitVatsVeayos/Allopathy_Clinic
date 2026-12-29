// File: lib/features/consultation/data/allergy_checker.dart
// Purpose: Client-side preview of the labelled TEST allergy-to-drugClass check (never displays "safe").

import '../../patients/domain/patient_models.dart';
import '../domain/consultation_models.dart';

/// Matches prescribed medicines against recorded allergies using a clearly labelled TEST list.
/// Why: Alerts the doctor immediately while typing; the server re-checks at signing.
/// Never claims a medicine or combination is safe.
abstract final class AllergyChecker {
  /// Clearly labelled TEST allergy-to-drugClass list for dev/demo verification only.
  static const Map<String, List<String>> testAllergyClassMap = {
    'penicillin': ['penicillin', 'amoxicillin', 'ampicillin'],
    'sulfa': ['sulfonamide', 'sulfamethoxazole', 'cotrimoxazole'],
  };

  /// Returns warning messages for any [lines] matching [allergies] by name, generic, or class.
  /// Returns an empty list if no TEST match is found (an empty list never implies "safe").
  static List<String> findMatches({
    required List<AllergyModel> allergies,
    required List<DraftRxLine> lines,
  }) {
    final warnings = <String>[];
    for (final allergy in allergies) {
      final key = allergy.allergen.trim().toLowerCase();
      if (key.isEmpty) continue;
      final terms = testAllergyClassMap[key] ?? [key];

      for (final line in lines) {
        final name = line.medicineName.trim().toLowerCase();
        final generic = line.genericName.trim().toLowerCase();
        final drugClass = line.drugClass.trim().toLowerCase();

        final matched =
            terms.contains(drugClass) ||
            terms.contains(generic) ||
            terms.contains(name) ||
            (drugClass.isNotEmpty && drugClass == key) ||
            generic.contains(key) ||
            name.contains(key);

        if (matched) {
          warnings.add(
            'Recorded allergy "${allergy.allergen}" matches ${line.medicineName} '
            '(${line.genericName}, class: ${line.drugClass.isEmpty ? 'Unspecified' : line.drugClass}) [TEST list].',
          );
        }
      }
    }
    return warnings;
  }
}
