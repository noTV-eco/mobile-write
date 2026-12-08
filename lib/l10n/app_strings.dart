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
    'add_page': 'Add page',
    'previous_page': 'Previous page',
    'next_page': 'Next page',
    'pencil': 'Pencil',
    'highlighter': 'Highlighter',
    'ink_color': 'Ink color',
    'paper': 'Paper',
    'paper_blank': 'Blank',
    'paper_lined': 'Ruled',
    'paper_grid': 'Grid',
    'paper_dotted': 'Dotted',
    'stroke_size': 'Stroke width',
    'canvas': 'Handwriting canvas',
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
    'add_page': 'Seite hinzufügen',
    'previous_page': 'Vorherige Seite',
    'next_page': 'Nächste Seite',
    'pencil': 'Bleistift',
    'highlighter': 'Textmarker',
    'ink_color': 'Tintenfarbe',
    'paper': 'Papier',
    'paper_blank': 'Leer',
    'paper_lined': 'Liniert',
    'paper_grid': 'Kariert',
    'paper_dotted': 'Punktiert',
    'stroke_size': 'Strichbreite',
    'canvas': 'Schreibfläche',
  };
  String tr(String key) => (language == 'de' ? de : en)[key]!;
}
