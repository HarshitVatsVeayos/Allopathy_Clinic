// File: lib/features/consultation/data/medicine_master.dart
// Purpose: Clearly labelled TEST medicine master (generic, brand, class, form, strength) & search.

/// Entry in the clinic Medicine master (clearly labelled TEST data when starter-seeded).
class MedicineMasterItem {
  /// Creates a [MedicineMasterItem].
  const MedicineMasterItem({
    required this.id,
    required this.genericName,
    required this.brandName,
    required this.drugClass,
    required this.form,
    required this.strength,
    required this.defaultRoute,
    this.isTestData = false,
  });

  /// Parses a JSON map from `listClinicMedicines`.
  factory MedicineMasterItem.fromJson(Map<String, dynamic> json) =>
      MedicineMasterItem(
        id: json['id'] as String? ?? '',
        genericName: json['genericName'] as String? ?? '',
        brandName: json['brandName'] as String? ?? '',
        drugClass: json['drugClass'] as String? ?? '',
        form: json['form'] as String? ?? 'Tablet',
        strength: json['strength'] as String? ?? '',
        defaultRoute: 'Oral',
        isTestData: false,
      );

  final String id;
  final String genericName;
  final String brandName;
  final String drugClass;
  final String form;
  final String strength;
  final String defaultRoute;
  final bool isTestData;

  /// Display label clearly marking TEST starter records.
  String get displayLabel =>
      '${isTestData ? '[TEST] ' : ''}$brandName ($genericName $strength · $form)';
}

/// Small, clearly labelled TEST medicine list used alongside server `Medicine` records.
/// Why: Provides deterministic demo/test data without inventing clinical pharmacology claims.
const List<MedicineMasterItem> kLabelledTestMedicines = [
  MedicineMasterItem(
    id: 'test-med-para',
    genericName: 'Paracetamol',
    brandName: 'TEST-Crocin 650',
    drugClass: 'Analgesic',
    form: 'Tablet',
    strength: '650 mg',
    defaultRoute: 'Oral',
    isTestData: true,
  ),
  MedicineMasterItem(
    id: 'test-med-amox',
    genericName: 'Amoxicillin',
    brandName: 'TEST-Mox 500',
    drugClass: 'Penicillin',
    form: 'Capsule',
    strength: '500 mg',
    defaultRoute: 'Oral',
    isTestData: true,
  ),
  MedicineMasterItem(
    id: 'test-med-azithro',
    genericName: 'Azithromycin',
    brandName: 'TEST-Azithral 500',
    drugClass: 'Macrolide',
    form: 'Tablet',
    strength: '500 mg',
    defaultRoute: 'Oral',
    isTestData: true,
  ),
  MedicineMasterItem(
    id: 'test-med-cet',
    genericName: 'Cetirizine',
    brandName: 'TEST-Cetzine 10',
    drugClass: 'Antihistamine',
    form: 'Tablet',
    strength: '10 mg',
    defaultRoute: 'Oral',
    isTestData: true,
  ),
  MedicineMasterItem(
    id: 'test-med-panto',
    genericName: 'Pantoprazole',
    brandName: 'TEST-Pan 40',
    drugClass: 'PPI',
    form: 'Tablet',
    strength: '40 mg',
    defaultRoute: 'Oral',
    isTestData: true,
  ),
  MedicineMasterItem(
    id: 'test-med-cotrim',
    genericName: 'Sulfamethoxazole + Trimethoprim',
    brandName: 'TEST-Septran DS',
    drugClass: 'Sulfonamide',
    form: 'Tablet',
    strength: '800/160 mg',
    defaultRoute: 'Oral',
    isTestData: true,
  ),
];

/// Searches [items] by generic name, brand name, or drug class, optionally filtering favourites.
List<MedicineMasterItem> searchMedicineMaster({
  required List<MedicineMasterItem> items,
  required String query,
  Set<String> favouriteIds = const {},
  bool favouritesOnly = false,
}) {
  final q = query.trim().toLowerCase();
  return items.where((m) {
    if (favouritesOnly && !favouriteIds.contains(m.id)) return false;
    if (q.isEmpty) return true;
    return m.genericName.toLowerCase().contains(q) ||
        m.brandName.toLowerCase().contains(q) ||
        m.drugClass.toLowerCase().contains(q);
  }).toList();
}
