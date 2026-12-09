// Audio recording synced to ink. Strokes carry `ts` (epoch ms); each audio
// mark says "position offsetMs of asset X was recorded at startedAt". A
// paused and resumed recording adds a mark per segment.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../data/local_store.dart';
import '../editor/ink_canvas.dart';
import '../ink/model.dart';

/// A recording on a page: all marks that share one asset, in time order.
class Recording {
  Recording(this.assetId, this.marks);
  final String assetId;
  final List<AudioMark> marks;
  int get startedAt => marks.first.startedAt;
}

List<Recording> recordingsOf(InkPage page) {
  final by = <String, List<AudioMark>>{};
  for (final m in page.audioMarks) {
    (by[m.assetId] ??= []).add(m);
  }
  final out = [for (final e in by.entries) Recording(e.key, e.value..sort((a, b) => a.offsetMs.compareTo(b.offsetMs)))];
  out.sort((a, b) => a.startedAt.compareTo(b.startedAt));
  return out;
}

/// Wall-clock time for a playback position.
int epochAt(Recording r, int positionMs) {
  var seg = r.marks.first;
  for (final m in r.marks) {
    if (m.offsetMs <= positionMs) seg = m;
  }
  return seg.startedAt + (positionMs - seg.offsetMs);
}

/// Playback position for a wall-clock time, or null if the recording was not
/// running then. [durationMs] bounds the last segment when known.
int? positionAt(Recording r, int epochMs, {int? durationMs}) {
  for (var i = r.marks.length - 1; i >= 0; i--) {
    final m = r.marks[i];
    if (epochMs >= m.startedAt) {
      final pos = m.offsetMs + (epochMs - m.startedAt);
      final segEnd = i + 1 < r.marks.length ? r.marks[i + 1].offsetMs : (durationMs ?? 1 << 40);
      return pos <= segEnd ? pos : null;
    }
  }
  return null;
}

/// The recording that was running when [stroke] was written.
Recording? recordingForStroke(List<Recording> recs, InkStroke stroke, Map<String, int> durations) {
  for (final r in recs.reversed) {
    if (positionAt(r, stroke.ts, durationMs: durations[r.assetId]) != null) return r;
  }
  return null;
}

enum RecorderState { idle, recording, paused }

class AudioController extends ChangeNotifier {
  AudioController(this.store, {AudioRecorder? recorder, AudioPlayer? player}) : _playerOverride = player {
    _recorder = recorder;
  }

  final LocalStore store;
  AudioRecorder? _recorder;
  final AudioPlayer? _playerOverride;
  AudioPlayer? _player;
  static const _service = MethodChannel('dev.noemt.write/recording');

  /// Fetches an audio asset that is not on the device yet.
  Future<bool> Function(String assetId)? download;

  RecorderState state = RecorderState.idle;
  String? recordingPage;
  int _segmentStart = 0;
  int _offsetBefore = 0;
  final List<(int startedAt, int offsetMs)> _segments = [];
  String? _path;
  Timer? _ticker;
  Duration elapsed = Duration.zero;
  String? error;

  // playback
  Recording? playing;
  String? playingPage;
  bool isPlaying = false;
  double speed = 1;
  Duration position = Duration.zero, duration = Duration.zero;
  final ValueNotifier<PlaybackView?> view = ValueNotifier(null);
  final Map<String, int> durations = {};
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<PlayerState>? _stateSub;
  void Function(InkStroke)? _onSeekStroke;

  /// Position inside the current recording (ms), for stroke timing.
  int? currentOffsetMs() {
    if (state != RecorderState.recording) return null;
    return _offsetBefore + (DateTime.now().millisecondsSinceEpoch - _segmentStart);
  }

  Future<bool> start(String pageId) async {
    if (state != RecorderState.idle) return false;
    error = null;
    final rec = _recorder ??= AudioRecorder();
    try {
      if (!await rec.hasPermission()) {
        error = 'permission';
        notifyListeners();
        return false;
      }
      final dir = await getTemporaryDirectory();
      _path = '${dir.path}/rec_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _startService();
      await rec.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 32000, numChannels: 1), path: _path!);
    } catch (e) {
      error = 'failed';
      await _stopService();
      notifyListeners();
      return false;
    }
    recordingPage = pageId;
    _segments.clear();
    _offsetBefore = 0;
    _segmentStart = DateTime.now().millisecondsSinceEpoch;
    _segments.add((_segmentStart, 0));
    state = RecorderState.recording;
    _startTicker();
    HapticFeedback.mediumImpact();
    notifyListeners();
    return true;
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final cur = currentOffsetMs();
      if (cur != null) elapsed = Duration(milliseconds: cur);
      notifyListeners();
    });
  }

  Future<void> pause() async {
    if (state != RecorderState.recording) return;
    await _recorder?.pause();
    _offsetBefore += DateTime.now().millisecondsSinceEpoch - _segmentStart;
    state = RecorderState.paused;
    _ticker?.cancel();
    notifyListeners();
  }

  Future<void> resume() async {
    if (state != RecorderState.paused) return;
    await _recorder?.resume();
    _segmentStart = DateTime.now().millisecondsSinceEpoch;
    _segments.add((_segmentStart, _offsetBefore));
    state = RecorderState.recording;
    _startTicker();
    notifyListeners();
  }

  /// Stops and stores the recording; returns the marks for the page.
  Future<List<AudioMark>> stop() async {
    if (state == RecorderState.idle) return const [];
    _ticker?.cancel();
    String? path;
    try {
      path = await _recorder?.stop();
    } catch (_) {}
    await _stopService();
    state = RecorderState.idle;
    elapsed = Duration.zero;
    final file = File(path ?? _path ?? '');
    final marks = <AudioMark>[];
    if (await file.exists() && await file.length() > 0) {
      final id = await store.putAssetFile(file, 'audio/mp4');
      for (final (startedAt, offset) in _segments) {
        marks.add(AudioMark(assetId: id, startedAt: startedAt, offsetMs: offset));
      }
    } else {
      error = 'failed';
    }
    notifyListeners();
    return marks;
  }

  Future<void> _startService() async {
    try {
      await _service.invokeMethod('start');
    } catch (_) {
      // iOS keeps recording via UIBackgroundModes=audio; tests have no channel.
    }
  }

  Future<void> _stopService() async {
    try {
      await _service.invokeMethod('stop');
    } catch (_) {}
  }

  // ------------------------------------------------------------ playback
  AudioPlayer get _p => _player ??= _playerOverride ?? AudioPlayer();

  Future<bool> play(String pageId, Recording r, {required void Function(InkStroke) onSeekStroke, int? startEpoch}) async {
    error = null;
    var f = store.assetFile(r.assetId);
    if (!await f.exists()) {
      final dl = download;
      if (dl == null || !await dl(r.assetId)) {
        error = 'missing';
        notifyListeners();
        return false;
      }
      f = store.assetFile(r.assetId);
    }
    try {
      if (playing?.assetId != r.assetId) {
        final d = await _p.setFilePath(f.path);
        duration = d ?? Duration.zero;
        durations[r.assetId] = duration.inMilliseconds;
      }
      playing = r;
      playingPage = pageId;
      _onSeekStroke = onSeekStroke;
      await _p.setSpeed(speed);
      _posSub ??= _p.positionStream.listen(_onPosition);
      _stateSub ??= _p.playerStateStream.listen((s) {
        isPlaying = s.playing && s.processingState != ProcessingState.completed;
        if (s.processingState == ProcessingState.completed) {
          _p.pause();
          _p.seek(Duration.zero);
        }
        notifyListeners();
      });
      if (startEpoch != null) {
        final pos = positionAt(r, startEpoch, durationMs: duration.inMilliseconds);
        if (pos != null) await _p.seek(Duration(milliseconds: pos));
      }
      _onPosition(_p.position);
      unawaited(_p.play());
      return true;
    } catch (_) {
      error = 'failed';
      notifyListeners();
      return false;
    }
  }

  void _onPosition(Duration p) {
    position = p;
    final r = playing;
    if (r != null) {
      view.value = PlaybackView(epochMs: epochAt(r, p.inMilliseconds), onSeekStroke: (s) => _onSeekStroke?.call(s));
    }
    notifyListeners();
  }

  Future<void> togglePlay() async {
    if (playing == null) return;
    if (_p.playing) {
      await _p.pause();
    } else {
      unawaited(_p.play());
    }
  }

  Future<void> seek(Duration d) => _p.seek(d);

  Future<void> seekToEpoch(int epochMs) async {
    final r = playing;
    if (r == null) return;
    final pos = positionAt(r, epochMs, durationMs: duration.inMilliseconds);
    if (pos != null) await _p.seek(Duration(milliseconds: pos));
  }

  Future<void> setSpeed(double s) async {
    speed = s;
    if (playing != null) await _p.setSpeed(s);
    notifyListeners();
  }

  Future<void> closePlayer() async {
    await _player?.stop();
    playing = null;
    playingPage = null;
    isPlaying = false;
    view.value = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _posSub?.cancel();
    _stateSub?.cancel();
    _player?.dispose();
    _recorder?.dispose();
    view.dispose();
    super.dispose();
  }
}
