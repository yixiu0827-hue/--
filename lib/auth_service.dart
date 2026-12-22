import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'firebase_options.dart';
import 'boss_persona.dart';

/// Windows 版 Google 登入使用的「電腦版應用程式」OAuth 用戶端 ID。
///
/// 把 Google Cloud 主控台顯示的用戶端 ID（結尾是 `.apps.googleusercontent.com`）
/// 貼到 `defaultValue` 的引號內即可。用戶端 ID 不是密碼；請不要貼用戶端密鑰。
/// 也可以改用 `--dart-define=WINDOWS_GOOGLE_OAUTH_CLIENT_ID=...` 傳入。
const String windowsGoogleOAuthClientId = String.fromEnvironment(
  'WINDOWS_GOOGLE_OAUTH_CLIENT_ID',
  defaultValue: '',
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
        // 不等待雲端回應，離線時才不會卡在開啟畫面。
        unawaited(_saveIdentityProfile(FirebaseAuth.instance.currentUser));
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
    unawaited(_saveIdentityProfile(credential.user));
  }

  /// 登入 Google。若訪客改登入一個先前已註冊的 Google 帳號，回傳 true，
  /// 此時 UID 已改變，金幣與角色應以該帳號的雲端資料為準。
  Future<bool> signInWithGoogle() async {
    if (!firebaseReady) {
      throw StateError('Firebase 尚未完成設定，請先完成 Firebase 平台設定。');
    }
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;
    if (isWindows && windowsGoogleOAuthClientId.trim().isEmpty) {
      throw StateError(
        '尚未設定 Windows 版 Google 登入，請先填入「電腦版應用程式」用戶端 ID。',
      );
    }
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.linux) {
      throw UnsupportedError('Google 登入請在 iOS 或 Android 手機版本使用。');
    }

    final google = GoogleSignIn();
    final account = await google.signIn();
    if (account == null) throw StateError('已取消 Google 登入。');
    final googleAuth = await account.authentication;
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
    var switchedAccount = false;
    if (current != null && current.isAnonymous) {
      try {
        // 以連結方式升級訪客帳號，保持 UID 不變，讓之後 Firestore 資料能沿用。
        result = await current.linkWithCredential(credential);
      } on FirebaseAuthException catch (error) {
        if (error.code != 'credential-already-in-use' &&
            error.code != 'email-already-in-use') {
          rethrow;
        }
        // 這個 Google 帳號以前註冊過，不能再連結到訪客，改為直接登入原帳號。
        result = await auth.signInWithCredential(credential);
        switchedAccount = true;
      }
    } else {
      result = await auth.signInWithCredential(credential);
    }
    unawaited(_saveIdentityProfile(result.user));
    return switchedAccount;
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
    // App 重新開啟後也要清除 Google 的登入狀態，下次才能選擇其他帳號。
    if (defaultTargetPlatform == TargetPlatform.windows &&
        windowsGoogleOAuthClientId.trim().isEmpty) {
      return;
    }
    try {
      await GoogleSignIn().signOut();
    } catch (error) {
      debugPrint('Google 登出提示：$error');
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
    if (error is PlatformException) {
      final detail = '${error.code} ${error.message}';
      if (detail.contains('network_error') ||
          detail.contains('ApiException: 7')) {
        return '網路連線失敗，請確認網路後再試一次。';
      }
      if (RegExp(r'ApiException: 10(?!\d)').hasMatch(detail)) {
        return 'Android 尚未完成 Google 登入設定，請在 Firebase 加入這台電腦的 SHA-1 指紋。';
      }
      if (detail.contains('TimeoutException')) {
        return '等待瀏覽器登入逾時，請再試一次，並在一分鐘內完成。';
      }
    }
    if (error is UnsupportedError) return error.message ?? '目前平台不支援 Google 登入。';
    if (error is StateError) return error.message;
    return '登入沒有完成，請確認網路和 Firebase 設定後再試。';
  }
}
