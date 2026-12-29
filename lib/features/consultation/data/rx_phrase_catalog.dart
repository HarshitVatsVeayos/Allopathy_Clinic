// File: lib/features/consultation/data/rx_phrase_catalog.dart
// Purpose: Fixed, human-reviewed English, Hindi, and Marathi patient instruction phrases (never machine-translated).

/// Supported patient instruction languages for Prescription review & PDF.
enum RxInstructionLanguage {
  english('English', 'EN'),
  hindi('हिन्दी (Hindi)', 'HI'),
  marathi('मराठी (Marathi)', 'MR');

  const RxInstructionLanguage(this.label, this.shortCode);
  final String label;
  final String shortCode;
}

/// Fixed, human-reviewed patient instructions for English, Hindi, and Marathi.
/// Why: Free text is never machine-translated; only curated fixed clinical phrases
/// are mapped across languages to avoid dangerous dosing mistranslations.
abstract final class RxPhraseCatalog {
  /// Human-reviewed frequency schedules.
  static const Map<String, Map<RxInstructionLanguage, String>> frequencies = {
    '1-0-0': {
      RxInstructionLanguage.english: '1 dose in the morning',
      RxInstructionLanguage.hindi: 'सुबह १ खुराक लें',
      RxInstructionLanguage.marathi: 'सकाळी १ मात्रा घ्या',
    },
    '0-0-1': {
      RxInstructionLanguage.english: '1 dose at night',
      RxInstructionLanguage.hindi: 'रात को १ खुराक लें',
      RxInstructionLanguage.marathi: 'रात्री १ मात्रा घ्या',
    },
    '1-0-1': {
      RxInstructionLanguage.english: '1 dose in the morning and 1 at night',
      RxInstructionLanguage.hindi: 'सुबह १ और रात को १ खुराक लें',
      RxInstructionLanguage.marathi: 'सकाळी १ आणि रात्री १ मात्रा घ्या',
    },
    '1-1-1': {
      RxInstructionLanguage.english: '1 dose morning, afternoon and night',
      RxInstructionLanguage.hindi: 'सुबह, दोपहर और रात को १-१ खुराक लें',
      RxInstructionLanguage.marathi: 'सकाळी, दुपारी आणि रात्री १-१ मात्रा घ्या',
    },
    '1-1-1-1': {
      RxInstructionLanguage.english: '1 dose four times a day',
      RxInstructionLanguage.hindi: 'दिन में ४ बार १-१ खुराक लें',
      RxInstructionLanguage.marathi: 'दिवसातून ४ वेळा १-१ मात्रा घ्या',
    },
    'SOS': {
      RxInstructionLanguage.english: 'Take only if needed (SOS)',
      RxInstructionLanguage.hindi: 'केवल आवश्यकता होने पर लें (SOS)',
      RxInstructionLanguage.marathi: 'केवळ गरज असल्यास घ्या (SOS)',
    },
    'Stat': {
      RxInstructionLanguage.english: 'Take immediately (single dose)',
      RxInstructionLanguage.hindi: 'तुरंत एक खुराक लें',
      RxInstructionLanguage.marathi: 'त्वरित एक मात्रा घ्या',
    },
  };

  /// Human-reviewed meal-timing phrases.
  static const Map<String, Map<RxInstructionLanguage, String>> mealTimings = {
    'After food': {
      RxInstructionLanguage.english: 'After food',
      RxInstructionLanguage.hindi: 'भोजन के बाद',
      RxInstructionLanguage.marathi: 'जेवणानंतर',
    },
    'Before food': {
      RxInstructionLanguage.english: 'Before food',
      RxInstructionLanguage.hindi: 'भोजन से पहले',
      RxInstructionLanguage.marathi: 'जेवणापूर्वी',
    },
    'Empty stomach': {
      RxInstructionLanguage.english: 'On an empty stomach',
      RxInstructionLanguage.hindi: 'खाली पेट लें',
      RxInstructionLanguage.marathi: 'रिकाम्या पोटी घ्या',
    },
    'With water': {
      RxInstructionLanguage.english: 'With a glass of water',
      RxInstructionLanguage.hindi: 'पानी के साथ लें',
      RxInstructionLanguage.marathi: 'पाण्यासोबत घ्या',
    },
    'At bedtime': {
      RxInstructionLanguage.english: 'At bedtime',
      RxInstructionLanguage.hindi: 'सोते समय लें',
      RxInstructionLanguage.marathi: 'झोपण्यापूर्वी घ्या',
    },
  };

  /// Human-reviewed route phrases.
  static const Map<String, Map<RxInstructionLanguage, String>> routes = {
    'Oral': {
      RxInstructionLanguage.english: 'By mouth',
      RxInstructionLanguage.hindi: 'मुंह से लें',
      RxInstructionLanguage.marathi: 'तोंडाने घ्या',
    },
    'Topical': {
      RxInstructionLanguage.english: 'Apply externally',
      RxInstructionLanguage.hindi: 'बाहरी त्वचा पर लगाएं',
      RxInstructionLanguage.marathi: 'बाह्य त्वचेवर लावा',
    },
    'Drops': {
      RxInstructionLanguage.english: 'Use as drops',
      RxInstructionLanguage.hindi: 'बूंदों के रूप में उपयोग करें',
      RxInstructionLanguage.marathi: 'थेंबांच्या स्वरूपात वापरा',
    },
    'Inhalation': {
      RxInstructionLanguage.english: 'Inhale as directed',
      RxInstructionLanguage.hindi: 'निर्देशानुसार भाप/सांस से लें',
      RxInstructionLanguage.marathi: 'सूचनेनुसार श्वासाद्वारे घ्या',
    },
  };

  /// Fixed, human-reviewed general advice chips doctors can append without free-text translation.
  static const List<Map<RxInstructionLanguage, String>> fixedAdvicePresets = [
    {
      RxInstructionLanguage.english: 'Complete the full prescribed course.',
      RxInstructionLanguage.hindi:
          'निर्धारित दवा का पूरा कोर्स समय पर पूरा करें।',
      RxInstructionLanguage.marathi:
          'दिलेल्या औषधांचा पूर्ण कोर्स वेळेवर पूर्ण करा.',
    },
    {
      RxInstructionLanguage.english:
          'Drink plenty of clean drinking water and take rest.',
      RxInstructionLanguage.hindi:
          'पर्याप्त स्वच्छ पानी पिएं और पूरा आराम करें।',
      RxInstructionLanguage.marathi:
          'पुरेसे स्वच्छ पाणी प्या आणि पूर्ण विश्रांती घ्या.',
    },
    {
      RxInstructionLanguage.english:
          'Return immediately if fever worsens, breathing difficulty, or rash appears.',
      RxInstructionLanguage.hindi:
          'तेज बुखार, सांस लेने में तकलीफ या त्वचा पर दाने होने पर तुरंत संपर्क करें।',
      RxInstructionLanguage.marathi:
          'ताप वाढल्यास, श्वास घेण्यास त्रास किंवा अंगावर पुरळ आल्यास त्वरित भेटा.',
    },
  ];

  /// Formats a structured medicine instruction using only fixed human-reviewed phrases.
  /// Unrecognized values and free-text notes remain verbatim; never machine-translated.
  static String formatDosageInstruction({
    required RxInstructionLanguage language,
    required String frequency,
    required String mealTiming,
    required String route,
    required int durationDays,
    String customInstructions = '',
  }) {
    final freqText =
        frequencies[frequency.trim()]?[language] ?? frequency.trim();
    final mealText =
        mealTimings[mealTiming.trim()]?[language] ?? mealTiming.trim();
    final routeText = routes[route.trim()]?[language] ?? route.trim();
    final daysSuffix = switch (language) {
      RxInstructionLanguage.english => '$durationDays days',
      RxInstructionLanguage.hindi => '$durationDays दिन तक',
      RxInstructionLanguage.marathi => '$durationDays दिवस',
    };

    final parts = <String>[
      if (freqText.isNotEmpty) freqText,
      if (mealText.isNotEmpty) mealText,
      if (routeText.isNotEmpty) routeText,
      daysSuffix,
      if (customInstructions.trim().isNotEmpty) customInstructions.trim(),
    ];
    return parts.join(' · ');
  }
}
