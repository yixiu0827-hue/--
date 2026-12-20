import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'firebase_options.dart';
import 'boss_persona.dart';

/// 以 `--dart-define=WINDOWS_GOOGLE_OAUTH_CLIENT_ID=...` 注入桌面 OAuth 用戶端 ID。
const String windowsGoogleOAuthClientId = String.fromEnvironment(
  'WINDOWS_GOOGLE_OAUTH_CLIENT_ID',
);

class CloudAffectionSnapshot {
  final int? points;
  final Set<String> owned;
  final String selected;

  const CloudAffectionSnapshot(this.points, this.owned, this.selected);
}

/// Firebase 尚未完成平台設定時，訪客仍可進入本機版 App。
/// Firebase 設定好後，訪客會使用匿名帳號，登入 Google 時可保留同一 UID。
class AuthService {
  AuthService._();

  static final AuthService instance = AuthService._();
  static final Stream<User?> _guestAuthStateChanges = Stream<User?>.value(null)
      .asBroadcastStream();

  bool firebaseReady = false;
  String? initializationError;
  bool _googleInitialized = false;
  Future<void> _progressWriteQueue = Future<void>.value();

  User? get currentUser =>
      firebaseReady ? FirebaseAuth.instance.currentUser : null;

  Stream<User?> get authStateChanges => firebaseReady
      ? FirebaseAuth.instance.authStateChanges()
      : _guestAuthStateChanges;

  Future<void> initialize() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      firebaseReady = Firebase.apps.isNotEmpty;
      initializationError = null;
      if (firebaseReady) {
        await _saveIdentityProfile(FirebaseAuth.instance.currentUser);
      }
    } catch (error) {
      firebaseReady = false;
      initializationError = error.toString();
      debugPrint('Firebase 尚未設定：$error');
    }
  }

  Future<void> continueAsGuest() async {
    if (!firebaseReady) return;

    final auth = FirebaseAuth.instance;
    if (auth.currentUser?.isAnonymous == true) return;
    if (auth.currentUser != null) await auth.signOut();
    final credential = await auth.signInAnonymously();
    await _saveIdentityProfile(credential.user);
  }

  Future<UserCredential> signInWithGoogle() async {
    if (!firebaseReady) {
      throw StateError('Firebase 尚未完成設定，請先完成 Firebase 平台設定。');
    }
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;
    if (isWindows && windowsGoogleOAuthClientId.trim().isEmpty) {
      throw StateError(
        '尚未設定 Windows Google 登入。請建立 Google Cloud「桌面應用程式」OAuth Client ID，並以 WINDOWS_GOOGLE_OAUTH_CLIENT_ID 傳入。',
      );
    }
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.linux) {
      throw UnsupportedError('Google 登入請在 iOS 或 Android 手機版本使用。');
    }

    final google = GoogleSignIn();
    final account = await google.signIn();
    if (account == null) throw StateError('已取消 Google 登入。');
    final googleAuth = await account.authentication;
    _googleInitialized = true;
    final idToken = googleAuth.idToken;
    final accessToken = googleAuth.accessToken;
    if ((idToken == null || idToken.isEmpty) &&
        (accessToken == null || accessToken.isEmpty)) {
      throw StateError('Google 沒有提供登入憑證，請確認 Firebase 的 Google 登入設定。');
    }

    final credential = GoogleAuthProvider.credential(
      idToken: idToken,
      accessToken: accessToken,
    );
    final auth = FirebaseAuth.instance;
    final current = auth.currentUser;
    late final UserCredential result;
    if (current?.isAnonymous == true) {
      // 以連結方式升級訪客帳號，保持 UID 不變，讓之後 Firestore 資料能沿用。
      result = await current!.linkWithCredential(credential);
    } else {
      result = await auth.signInWithCredential(credential);
    }
    await _saveIdentityProfile(result.user);
    return result;
  }

  Future<void> _saveIdentityProfile(User? user) async {
    if (!firebaseReady || user == null) return;
    try {
      final reference = FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid);
      final snapshot = await reference.get();
      final profile = <String, dynamic>{
        'displayName': user.displayName ?? (user.isAnonymous ? '訪客' : ''),
        'email': user.email,
        'photoUrl': user.photoURL,
        'isAnonymous': user.isAnonymous,
      };
      await reference.set({
        'profile': profile,
        'updatedAt': FieldValue.serverTimestamp(),
        if (!snapshot.exists) 'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (error) {
      // 登入本身可離線完成；雲端個人檔案會在下次登入時補寫。
      debugPrint('雲端個人檔案同步失敗：$error');
    }
  }

  Future<CloudAffectionSnapshot?> fetchCloudAffectionPoints() async {
    final user = currentUser;
    if (!firebaseReady || user == null) return null;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      final data = snapshot.data();
      final points = data?['coins'] ?? data?['affectionPoints'];
      final owned = data?['ownedPersonas'];
      return CloudAffectionSnapshot(
        points is num ? points.toInt() : null,
        owned is List ? owned.whereType<String>().toSet() : {guPersona.id},
        data?['selectedPersona'] as String? ?? guPersona.id,
      );
    } catch (error) {
      debugPrint('讀取雲端好感度失敗：$error');
      return null;
    }
  }

  Future<void> saveCloudPersonaProgress(
    PersonaProgress progress, {
    bool throwOnError = false,
  }) {
    final user = currentUser;
    if (!firebaseReady || user == null) return Future<void>.value();
    final operation = _progressWriteQueue.then((_) async {
      try {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'coins': progress.coins,
          'affectionPoints': progress.coins,
          'ownedPersonas': progress.owned.toList(),
          'selectedPersona': progress.selected,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (error) {
        debugPrint('寫入雲端角色進度失敗：$error');
        if (throwOnError) rethrow;
      }
    });
    _progressWriteQueue = operation;
    return operation;
  }

  Future<void> signOut() async {
    if (!firebaseReady) return;
    await FirebaseAuth.instance.signOut();
    if (_googleInitialized) {
      try {
        await GoogleSignIn().signOut();
      } on PlatformException catch (error) {
        debugPrint('Google 登出提示：${error.message}');
      }
    }
  }

  static String userMessage(Object error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'account-exists-with-different-credential':
          return '這個 Google 帳號已用其他方式註冊，請改用原本的登入方式。';
        case 'credential-already-in-use':
          return '這個 Google 帳號已綁定其他帳號；訪客資料仍保留在本機。';
        case 'network-request-failed':
          return '網路連線失敗，請確認網路後再試一次。';
        case 'operation-not-allowed':
          return 'Firebase 尚未啟用 Google 登入，請到 Firebase Authentication 開啟。';
        default:
          return error.message ?? '登入失敗，請稍後再試。';
      }
    }
    if (error is UnsupportedError) return error.message ?? '目前平台不支援 Google 登入。';
    if (error is StateError) return error.message;
    return '登入沒有完成，請確認網路和 Firebase 設定後再試。';
  }
}
