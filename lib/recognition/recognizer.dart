// Handwriting recognition: on-device digital ink models (downloaded on
// demand, German and English) index pages into `recognizedText` and convert
// selections to text. Everything degrades to "not available" when the
// platform plugin is missing or a model is not downloaded.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart' as mlkit;
import 'package:material_ui/material_ui.dart';

import '../ink/model.dart';

enum ModelState { unknown, missing, downloading, ready, unavailable, failed }

abstract class InkRecognizer {
  Future<bool> isDownloaded(String lang);
  Future<bool> download(String lang);
  Future<bool> delete(String lang);

  /// Best candidate for the strokes, or null.
  Future<String?> recognize(List<InkStroke> strokes, String lang, {String preContext = ''});
}

/// ML Kit model tags for our app languages.
const recognitionModels = {'de': 'de-DE', 'en': 'en-US'};

class MlKitInkRecognizer implements InkRecognizer {
  final _manager = mlkit.DigitalInkRecognizerModelManager();
  final Map<String, mlkit.DigitalInkRecognizer> _recognizers = {};

  @override
  Future<bool> isDownloaded(String lang) => _manager.isModelDownloaded(recognitionModels[lang]!);

  @override
  Future<bool> download(String lang) => _manager.downloadModel(recognitionModels[lang]!, isWifiRequired: false);

  @override
  Future<bool> delete(String lang) async {
    await _recognizers.remove(lang)?.close();
    return _manager.deleteModel(recognitionModels[lang]!);
  }

  @override
  Future<String?> recognize(List<InkStroke> strokes, String lang, {String preContext = ''}) async {
    if (strokes.isEmpty) return '';
    final r = _recognizers[lang] ??= mlkit.DigitalInkRecognizer(languageCode: recognitionModels[lang]!);
    final ink = mlkit.Ink();
    for (final s in strokes) {
      final st = mlkit.Stroke();
      var t = s.ts;
      for (final p in s.points) {
        t += p == s.points.first ? 0 : p.dt;
        st.points.add(mlkit.StrokePoint(x: p.x, y: p.y, t: t));
      }
      ink.strokes.add(st);
    }
    final candidates = await r.recognize(
      ink,
      context: preContext.isEmpty ? null : mlkit.DigitalInkRecognitionContext(preContext: preContext),
    );
    return candidates.isEmpty ? null : candidates.first.text;
  }
}

/// Groups handwriting strokes into text lines (top to bottom, left to right).
/// Highlighter strokes, snapped shapes and large drawings are skipped.
List<List<InkStroke>> groupLines(Iterable<InkStroke> strokes) {
  final ink = [
    for (final s in strokes)
      if (s.tool != 'highlighter' && s.shape == null && s.points.length > 1 && s.bounds.height < 160 && s.bounds.width < 500) s,
  ];
  if (ink.isEmpty) return const [];
  ink.sort((a, b) => a.bounds.center.dy.compareTo(b.bounds.center.dy));
  final heights = [for (final s in ink) s.bounds.height]..sort();
  final typical = math.max(8.0, heights[heights.length ~/ 2]);
  final lines = <(double, double, List<InkStroke>)>[]; // top, bottom, strokes
  for (final s in ink) {
    final b = s.bounds;
    final c = b.center.dy;
    var placed = false;
    for (var i = lines.length - 1; i >= 0 && i >= lines.length - 3; i--) {
      final (top, bottom, list) = lines[i];
      final mid = (top + bottom) / 2;
      if ((c - mid).abs() < typical * 0.7) {
        list.add(s);
        lines[i] = (math.min(top, b.top), math.max(bottom, b.bottom), list);
        placed = true;
        break;
      }
    }
    if (!placed) lines.add((b.top, b.bottom, [s]));
  }
  for (final l in lines) {
    l.$3.sort((a, b) => a.bounds.left.compareTo(b.bounds.left));
  }
  return [for (final l in lines) l.$3];
}

class RecognitionService extends ChangeNotifier {
  RecognitionService(this.engine);
  final InkRecognizer engine;
  final Map<String, ModelState> states = {for (final l in recognitionModels.keys) l: ModelState.unknown};
  bool available = true;

  Future<void> refresh() async {
    for (final lang in recognitionModels.keys) {
      try {
        states[lang] = await engine.isDownloaded(lang) ? ModelState.ready : ModelState.missing;
      } on MissingPluginException {
        available = false;
        states[lang] = ModelState.unavailable;
      } catch (_) {
        states[lang] = ModelState.unavailable;
      }
    }
    notifyListeners();
  }

  Future<bool> download(String lang) async {
    states[lang] = ModelState.downloading;
    notifyListeners();
    try {
      final ok = await engine.download(lang);
      states[lang] = ok ? ModelState.ready : ModelState.failed;
    } on MissingPluginException {
      available = false;
      states[lang] = ModelState.unavailable;
    } catch (_) {
      states[lang] = ModelState.failed;
    }
    notifyListeners();
    return states[lang] == ModelState.ready;
  }

  Future<void> deleteModel(String lang) async {
    try {
      await engine.delete(lang);
      states[lang] = ModelState.missing;
    } catch (_) {}
    notifyListeners();
  }

  /// First ready language, preferring [preferred].
  String? readyLanguage(List<String> preferred) {
    for (final l in preferred) {
      if (states[l] == ModelState.ready) return l;
    }
    return null;
  }

  /// Recognises strokes line by line. Returns null when no model is ready.
  Future<String?> recognize(Iterable<InkStroke> strokes, List<String> preferred) async {
    final lang = readyLanguage(preferred);
    if (lang == null) return null;
    final out = StringBuffer();
    var context = '';
    for (final line in groupLines(strokes)) {
      try {
        final t = await engine.recognize(line, lang, preContext: context);
        if (t == null || t.trim().isEmpty) continue;
        if (out.isNotEmpty) out.write('\n');
        out.write(t.trim());
        context = t.length > 20 ? t.substring(t.length - 20) : t;
      } catch (_) {
        return out.isEmpty ? null : out.toString();
      }
    }
    return out.toString();
  }
}

/// Debounced background indexer: re-recognises a page a few seconds after
/// the last edit and hands the text back.
class RecognitionIndexer {
  RecognitionIndexer(this.service, {this.delay = const Duration(seconds: 4)});
  final RecognitionService service;
  final Duration delay;
  final Map<String, Timer> _timers = {};

  void schedule(String pageId, InkPage Function() page, List<String> langs, void Function(String text) onText) {
    _timers[pageId]?.cancel();
    _timers[pageId] = Timer(delay, () async {
      _timers.remove(pageId);
      final p = page();
      final text = await service.recognize(p.strokes, langs);
      if (text != null) onText(text);
    });
  }

  void dispose() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
  }
}
