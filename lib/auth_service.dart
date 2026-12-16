import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'firebase_options.dart';

class CloudAffectionSnapshot {
  final int? points;

  const CloudAffectionSnapshot(this.points);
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
    if (kIsWeb ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux) {
      throw UnsupportedError('Google 登入請在 iOS 或 Android 手機版本使用。');
    }

    final google = GoogleSignIn.instance;
    if (!_googleInitialized) {
      await google.initialize();
      _googleInitialized = true;
    }

    final account = await google.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Google 沒有提供登入憑證，請確認 Firebase 的 Google 登入設定。');
    }

    final credential = GoogleAuthProvider.credential(idToken: idToken);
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
      final points = snapshot.data()?['affectionPoints'];
      return CloudAffectionSnapshot(points is num ? points.toInt() : null);
    } catch (error) {
      debugPrint('讀取雲端好感度失敗：$error');
      return null;
    }
  }

  Future<void> saveCloudAffectionPoints(int points) async {
    final user = currentUser;
    if (!firebaseReady || user == null) return;
    try {
      final level = points >= 300
          ? '專屬默契'
          : points >= 150
          ? '高度信任'
          : points >= 50
          ? '逐漸熟悉'
          : '初步合作';
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'affectionPoints': points,
        'affectionLevel': level,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (error) {
      // SQLite 仍是本機快取；短暫連線失敗不阻止任務完成。
      debugPrint('寫入雲端好感度失敗：$error');
    }
  }

  Future<void> signOut() async {
    if (!firebaseReady) return;
    await FirebaseAuth.instance.signOut();
    if (_googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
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
