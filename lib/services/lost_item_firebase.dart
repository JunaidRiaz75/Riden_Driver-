import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/lost_item.dart';
import 'package:riden_driver_app/services/lost_item_realtime.dart';
import 'package:riden_driver_app/services/lost_item_repository.dart';
import 'package:riden_driver_app/utils/single_flight.dart';

/// Firebase Realtime Database access for the lost-item chat.
///
/// The app already uses the DEFAULT Firebase app (Messaging, and Auth for
/// Google sign-in). This must never sign that user out or replace it, so the
/// chat gets its own SECONDARY app, 'riden-lost-item', configured with the
/// default app's options. The backend mints a Firebase CUSTOM token (uid =
/// the platform user id) and the secondary app's Auth signs in with it; that
/// identity is what the database rules check. Clients only READ — every write
/// goes through the REST endpoints.
///
/// Needs a device and a real Firebase project to exercise; the chat
/// controller is tested against a fake [LostItemRealtime].
class LostItemFirebase implements LostItemRealtime {
  LostItemFirebase({LostItemRepository? repo})
    : _repo = repo ?? LostItemRepository.I;

  static final LostItemFirebase I = LostItemFirebase();

  static const String appName = 'riden-lost-item';

  final LostItemRepository _repo;

  FirebaseApp? _app;

  /// The sign-in is cached: the Firebase SDK keeps the session and refreshes
  /// its own ID token, so a custom token is minted again only when there is
  /// no usable session for the current platform user.
  String? _mintedUid;
  String? _mintedFor;
  String? _databaseUrl;
  final SingleFlight<void> _signIn = SingleFlight<void>();

  /// Feeds currently open. The database connection is taken offline when the
  /// last one closes, so an idle app doesn't hold a socket open.
  int _openFeeds = 0;
  FirebaseDatabase? _db;

  String get _platformUser => Get.isRegistered<AuthController>()
      ? Get.find<AuthController>().userId.value
      : '';

  Future<FirebaseApp> _secondaryApp() async {
    final existing = _app;
    if (existing != null) return existing;
    try {
      return _app = Firebase.app(appName);
    } on FirebaseException {
      // Not created yet in this process.
    }
    // Throws when the default app was never initialised (Firebase config
    // missing) — surfaced to the caller as "realtime unavailable".
    final options = Firebase.app().options;
    return _app = await Firebase.initializeApp(name: appName, options: options);
  }

  Future<void> _ensureSignedIn({required bool force}) {
    final platformUser = _platformUser;
    return _signIn.run(() async {
      final auth = FirebaseAuth.instanceFor(app: await _secondaryApp());
      final current = auth.currentUser;
      if (!force &&
          current != null &&
          current.uid == _mintedUid &&
          _mintedFor == platformUser) {
        try {
          // Returns the cached ID token, or refreshes it — which fails when
          // the session was revoked or has been dead for too long.
          await current.getIdToken();
          return;
        } catch (_) {
          // Fall through and mint a fresh custom token.
        }
      }
      final minted = await _repo.firebaseToken();
      final cred = await auth.signInWithCustomToken(minted.token);
      _mintedUid = cred.user?.uid ?? minted.uid;
      _mintedFor = platformUser;
      if (minted.databaseUrl != null) _databaseUrl = minted.databaseUrl;
    });
  }

  @override
  Future<LostItemFeed> open(
    String rideId, {
    String? databaseUrl,
    bool forceReauth = false,
  }) async {
    try {
      await _ensureSignedIn(force: forceReauth);
      final app = await _secondaryApp();
      final url = databaseUrl ?? _databaseUrl;
      final db = url == null
          ? FirebaseDatabase.instanceFor(app: app)
          : FirebaseDatabase.instanceFor(app: app, databaseURL: url);
      if (_openFeeds == 0) {
        // It may have been taken offline when the last feed closed.
        unawaited(db.goOnline().catchError((_) {}));
      }
      _openFeeds++;
      _db = db;
      return _FirebaseFeed(db, rideId, onClose: _feedClosed);
    } on LostItemFailure catch (e) {
      throw LostItemRealtimeUnavailable(e.message);
    } catch (e) {
      throw LostItemRealtimeUnavailable('$e');
    }
  }

  void _feedClosed() {
    if (_openFeeds > 0) _openFeeds--;
    if (_openFeeds == 0) {
      unawaited(_db?.goOffline().catchError((_) {}) ?? Future<void>.value());
    }
  }

  /// Logout: sign the secondary app out and forget the cached sign-in. The
  /// default Firebase user is untouched. Safe when nothing was ever signed in.
  @override
  Future<void> signOut() async {
    _mintedUid = null;
    _mintedFor = null;
    _databaseUrl = null;
    try {
      // The session persists across launches, so the app may exist natively
      // even if this process never opened a chat: create it to sign it out.
      final auth = FirebaseAuth.instanceFor(app: await _secondaryApp());
      await auth.signOut();
    } catch (_) {
      // Firebase not initialised: nothing to sign out of.
    }
  }
}

class _FirebaseFeed implements LostItemFeed {
  _FirebaseFeed(this._db, String rideId, {required void Function() onClose})
    : _root = _db.ref('lost_items/$rideId'),
      _onClose = onClose;

  final FirebaseDatabase _db;
  final DatabaseReference _root;
  final void Function() _onClose;
  bool _closed = false;

  @override
  Stream<LostItemMessage> get messages =>
      _root.child('messages').onChildAdded.expand((event) {
        final m = LostItemMessage.tryParse(
          event.snapshot.value,
          fallbackId: event.snapshot.key,
        );
        return m == null ? const <LostItemMessage>[] : <LostItemMessage>[m];
      });

  @override
  Stream<String> get status => _root.child('status').onValue.expand((event) {
    final s = event.snapshot.value?.toString().trim().toLowerCase() ?? '';
    return s.isEmpty ? const <String>[] : <String>[s];
  });

  @override
  Stream<bool> get connected => _db
      .ref('.info/connected')
      .onValue
      .map((event) => event.snapshot.value == true);

  @override
  Future<void> close() async {
    // Listeners are owned by the subscriptions the controller cancels; this
    // only releases the shared connection once the last feed is gone.
    if (_closed) return;
    _closed = true;
    _onClose();
  }
}
