// Wiring of all long-lived services, provided to the widget tree.
import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'audio/audio_sync.dart';
import 'auth/sso_client.dart';
import 'data/library.dart';
import 'data/local_store.dart';
import 'data/settings.dart';
import 'editor/asset_images.dart';
import 'pdf/pdf_engine.dart';
import 'recognition/recognizer.dart';
import 'sync/notes_api.dart';
import 'sync/sync_engine.dart';

/// Signed-in state; offline use never requires an account.
class AccountController extends ChangeNotifier {
  AccountController(this.sso);
  final SsoClient sso;
  SessionInfo? session;
  bool checking = false;

  /// True after a network error while restoring (cookie kept, sync will retry).
  bool offline = false;

  bool get signedIn => session?.authenticated == true;

  Future<void> restore() async {
    checking = true;
    notifyListeners();
    try {
      final cookie = await sso.loadCookie();
      if (cookie == null || cookie.isEmpty) {
        session = null;
      } else {
        session = await sso.checkSession();
        offline = false;
      }
    } catch (_) {
      // Offline: assume the stored cookie is still valid; sync will tell.
      offline = true;
      session = const SessionInfo(authenticated: true);
    }
    checking = false;
    notifyListeners();
  }

  void setSession(SessionInfo s) {
    session = s;
    offline = false;
    notifyListeners();
  }

  Future<void> signOut() async {
    await sso.logout();
    session = null;
    notifyListeners();
  }

  /// The server rejected the cookie.
  Future<void> expired() async {
    await sso.clearLocalSession();
    session = null;
    notifyListeners();
  }
}

class AppServices {
  AppServices({
    required this.store,
    required this.settings,
    SsoClient? sso,
    http.Client? httpClient,
    PdfEngine? pdf,
    InkRecognizer? recognizer,
    AudioController? audio,
  }) : library = Library(store),
       client = httpClient ?? http.Client(),
       pdf = pdf ?? PrintingPdfEngine() {
    this.sso = sso ?? SsoClient(httpClient: client);
    account = AccountController(this.sso);
    images = AssetImages(store, this.pdf);
    recognition = RecognitionService(recognizer ?? MlKitInkRecognizer());
    this.audio = audio ?? AudioController(store);
    sync = SyncEngine(
      store: store,
      api: () => NotesApi(origin: this.sso.origin, client: client, headers: () => this.sso.authHeaders()),
    );
    images.download = sync.downloadAsset;
    this.audio.download = sync.downloadAsset;
    sync.onUnauthorized = account.expired;
    account.addListener(_accountChanged);
    settings.addListener(_settingsChanged);
  }

  final LocalStore store;
  final Library library;
  final Settings settings;
  final http.Client client;
  final PdfEngine pdf;
  late final SsoClient sso;
  late final AccountController account;
  late final AssetImages images;
  late final RecognitionService recognition;
  late final AudioController audio;
  late final SyncEngine sync;
  bool _syncStarted = false;

  Future<void> init() async {
    unawaited(recognition.refresh());
    await account.restore();
    unawaited(library.purgeOldTrash());
  }

  void _accountChanged() {
    final on = account.signedIn && settings.autoSync;
    if (on && !_syncStarted) {
      _syncStarted = true;
      sync.start();
    } else if (!account.signedIn && _syncStarted) {
      _syncStarted = false;
      sync.stop();
    }
  }

  void _settingsChanged() {
    if (!account.signedIn) return;
    if (settings.autoSync && !_syncStarted) {
      _syncStarted = true;
      sync.start();
    } else if (!settings.autoSync && _syncStarted) {
      _syncStarted = false;
      sync.stop(to: SyncStatus.disabled);
    }
  }

  void dispose() {
    account.removeListener(_accountChanged);
    settings.removeListener(_settingsChanged);
    sync.dispose();
    audio.dispose();
    images.dispose();
  }
}

class Services extends InheritedWidget {
  const Services({super.key, required this.services, required super.child});
  final AppServices services;

  static AppServices of(BuildContext context) => context.getInheritedWidgetOfExactType<Services>()!.services;

  @override
  bool updateShouldNotify(Services oldWidget) => oldWidget.services != services;
}

extension ServicesContext on BuildContext {
  AppServices get services => Services.of(this);
}
