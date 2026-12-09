// In-memory services for widget and integration tests: real SQLite (ffi) in a
// temp directory, no platform channels, no network unless a client is given.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noemt_write/app_services.dart';
import 'package:noemt_write/auth/sso_client.dart';
import 'package:noemt_write/data/local_store.dart';
import 'package:noemt_write/data/settings.dart';
import 'package:noemt_write/ink/model.dart';
import 'package:noemt_write/pdf/pdf_engine.dart';
import 'package:noemt_write/recognition/recognizer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeRecognizer implements InkRecognizer {
  final Set<String> downloaded = {};
  String answer = 'hello';
  @override
  Future<bool> isDownloaded(String lang) async => downloaded.contains(lang);
  @override
  Future<bool> download(String lang) async => downloaded.add(lang) || true;
  @override
  Future<bool> delete(String lang) async => downloaded.remove(lang);
  @override
  Future<String?> recognize(List<InkStroke> strokes, String lang, {String preContext = ''}) async => strokes.isEmpty ? null : answer;
}

class FakePdfEngine implements PdfEngine {
  @override
  Future<ui.Image?> renderPage(Uint8List pdf, int pageIndex, double dpi) async => null;
  @override
  Future<List<ui.Size>> pageSizes(Uint8List pdf) async => const [ui.Size(595, 842)];
}

Future<LocalStore> openTestStore() async {
  sqfliteFfiInit();
  final dir = await Directory.systemTemp.createTemp('write_test');
  return LocalStore.open(factory: databaseFactoryFfiNoIsolate, dir: dir);
}

Future<AppServices> testServices({http.Client? client, Settings? settings}) async {
  final store = await openTestStore();
  final c = client ?? MockClient((_) async => http.Response('{"error":"offline"}', 503));
  return AppServices(
    store: store,
    settings: settings ?? Settings.memory(),
    httpClient: c,
    sso: SsoClient(httpClient: c, store: MemoryCookieStore()),
    pdf: FakePdfEngine(),
    recognizer: FakeRecognizer(),
  );
}
