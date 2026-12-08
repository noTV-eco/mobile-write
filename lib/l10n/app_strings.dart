import 'dart:ui';

class AppStrings {
  AppStrings(Locale locale)
    : language = locale.languageCode == 'de' ? 'de' : 'en';
  final String language;
  static const en = {
    'title': 'noemt Write',
    'pen': 'Pen',
    'eraser': 'Eraser',
    'undo': 'Undo',
    'redo': 'Redo',
    'finger': 'Draw with finger',
    'loading': 'Loading notes…',
    'save_error': 'Could not save your notes',
    'load_error':
        'Could not load your notes. Your saved data has not been overwritten.',
    'retry': 'Retry',
    'clear': 'Clear page',
    'cancel': 'Cancel',
    'confirm_clear': 'Clear all strokes?',
    'clear_action': 'Clear',
  };
  static const de = {
    'title': 'noemt Write',
    'pen': 'Stift',
    'eraser': 'Radierer',
    'undo': 'Rückgängig',
    'redo': 'Wiederholen',
    'finger': 'Mit dem Finger zeichnen',
    'loading': 'Notizen werden geladen…',
    'save_error': 'Notizen konnten nicht gespeichert werden',
    'load_error': 'Notizen konnten nicht geladen werden. Die gespeicherten Daten wurden nicht überschrieben.',
    'retry': 'Erneut versuchen',
    'clear': 'Seite leeren',
    'cancel': 'Abbrechen',
    'confirm_clear': 'Alle Striche löschen?',
    'clear_action': 'Leeren',
  };
  String tr(String key) => (language == 'de' ? de : en)[key]!;
}
