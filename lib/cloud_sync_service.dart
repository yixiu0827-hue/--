import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'boss_persona.dart';
import 'memo_store.dart';

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length && a.keys.every((key) => b.containsKey(key) && _same(a[key], b[key]));
  }
  if (a is List && b is List) {
    return a.length == b.length && List.generate(a.length, (i) => i).every((i) => _same(a[i], b[i]));
  }
  return a == b;
}

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

// Three-way merge preserves simultaneous edits as a separate copy.
Map<String, dynamic> mergeSyncSnapshots(
  Map<String, dynamic> base,
  Map<String, dynamic> local,
  Map<String, dynamic> remote,
) {
  final before = _map(base['memos']);
  final ours = _map(local['memos']);
  final theirs = _map(remote['memos']);
  final result = <String, dynamic>{};
  for (final key in {...before.keys, ...ours.keys, ...theirs.keys}) {
    final b = before[key], l = ours[key], r = theirs[key];
    if (_same(l, b)) {
      if (r != null) result[key] = r;
    } else if (_same(r, b) || _same(l, r)) {
      if (l != null) result[key] = l;
    } else {
      if (r != null) result[key] = r;
      if (l != null) result[r == null ? key : newMemoSyncKey()] = l;
    }
  }
  final bp = _map(base['progress']);
  final lp = _map(local['progress']);
  final rp = _map(remote['progress']);
  if (_same(lp, bp)) return {'memos': result, 'progress': rp};
  if (_same(rp, bp)) return {'memos': result, 'progress': lp};
  final baseOwned = (bp['owned'] as List? ?? const []).whereType<String>().toSet();
  final localOwned = (lp['owned'] as List? ?? const []).whereType<String>().toSet();
  final remoteOwned = (rp['owned'] as List? ?? const []).whereType<String>().toSet();
  final owned = {...localOwned, ...remoteOwned, guPersona.id};
  // Refund a duplicate purchase made independently on two devices.
  final duplicates = localOwned.intersection(remoteOwned)..removeAll(baseOwned);
  final refund = bossPersonas.where((p) => duplicates.contains(p.id)).fold<int>(0, (n, p) => n + p.cost);
  final coins = (rp['coins'] as int? ?? 0) + (lp['coins'] as int? ?? 0) -
      (bp['coins'] as int? ?? 0) + refund;
  final selected = lp['selected'] != bp['selected'] ? lp['selected'] : rp['selected'];
  return {
    'memos': result,
    'progress': {
      'coins': coins < 0 ? 0 : coins,
      'owned': owned.toList()..sort(),
      'selected': owned.contains(selected) ? selected : guPersona.id,
    },
  };
}

class _RevisionChanged implements Exception {}

class CloudSyncService {
  CloudSyncService._();
  static final instance = CloudSyncService._();
  Future<void> _tail = Future<void>.value();

  Future<void> sync(String? uid) {
    final operation = _tail.then((_) => _sync(uid));
    _tail = operation.catchError((Object _) {});
    return operation;
  }

  void _checkUser(String uid) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous || user.uid != uid) {
      throw StateError('登入帳號已變更');
    }
  }

  DocumentReference<Map<String, dynamic>> _user(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid);

  Stream<int> revisions(String uid) => _user(uid)
      .snapshots(includeMetadataChanges: true)
      .where((s) => !s.metadata.isFromCache && !s.metadata.hasPendingWrites)
      .map((s) => (s.data()?['syncRevision'] as num?)?.toInt() ?? 0)
      .distinct();

  Future<void> _sync(String? uid) async {
    if (uid == null) {
      await MemoStore.instance.prepareSyncOwner(null);
      return;
    }
    _checkUser(uid);
    final baseline = await MemoStore.instance.prepareSyncOwner(uid);
    final captured = await MemoStore.instance.readSyncSnapshot();
    final userRef = _user(uid);
    final memosRef = userRef.collection('memos');
    const server = GetOptions(source: Source.server);
    for (var attempt = 0; attempt < 5; attempt++) {
      _checkUser(uid);
      final first = await userRef.get(server).timeout(const Duration(seconds: 12));
      final revision = (first.data()?['syncRevision'] as num?)?.toInt() ?? 0;
      final docs = await memosRef.get(server).timeout(const Duration(seconds: 12));
      final last = await userRef.get(server).timeout(const Duration(seconds: 12));
      if (((last.data()?['syncRevision'] as num?)?.toInt() ?? 0) != revision) continue;
      final data = last.data();
      final remoteMemos = {for (final doc in docs.docs) doc.id: doc.data()};
      final rawOwned = data?['ownedPersonas'];
      final points = data?['coins'] ?? data?['affectionPoints'];
      final owned = <String>{
        guPersona.id,
        if (rawOwned is List) ...rawOwned.whereType<String>(),
      };
      final selected = data?['selectedPersona'] as String? ?? guPersona.id;
      final remote = <String, dynamic>{
        'memos': remoteMemos,
        'progress': {
          'coins': points is num ? points.toInt() : 0,
          'owned': owned.toList()..sort(),
          'selected': owned.contains(selected) ? selected : guPersona.id,
        },
      };
      final empty = <String, dynamic>{
        'memos': <String, dynamic>{},
        'progress': {'coins': 0, 'owned': [guPersona.id], 'selected': guPersona.id},
      };
      // On the first migration, existing cloud purchases and balance take precedence.
      final base = baseline ?? empty;
      final local = Map<String, dynamic>.from(captured);
      if (baseline == null && points is num) local['progress'] = remote['progress'];
      final merged = mergeSyncSnapshots(base, local, remote);
      final mergedMemos = _map(merged['memos']);
      final changed = mergedMemos.keys.where((key) => !_same(mergedMemos[key], remoteMemos[key])).toList();
      final deleted = remoteMemos.keys.where((key) => !mergedMemos.containsKey(key)).toList();
      final needsWrite = changed.isNotEmpty || deleted.isNotEmpty ||
          !_same(merged['progress'], remote['progress']) || data?['syncRevision'] == null;
      if (changed.length + deleted.length > 450) {
        throw StateError('單次同步變更過多，請保留本機資料並聯絡開發者。');
      }
      try {
        if (needsWrite) {
          await FirebaseFirestore.instance.runTransaction((txn) async {
            final current = await txn.get(userRef);
            if (((current.data()?['syncRevision'] as num?)?.toInt() ?? 0) != revision) {
              throw _RevisionChanged();
            }
            final progress = _map(merged['progress']);
            for (final key in changed) {
              txn.set(memosRef.doc(key), _map(mergedMemos[key]));
            }
            for (final key in deleted) {
              txn.delete(memosRef.doc(key));
            }
            txn.set(userRef, {
              'syncRevision': revision + 1,
              'coins': progress['coins'],
              'affectionPoints': progress['coins'],
              'ownedPersonas': progress['owned'],
              'selectedPersona': progress['selected'],
              'syncUpdatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
          });
        }
        _checkUser(uid);
        await MemoStore.instance.finishSync(
          uid: uid,
          captured: captured,
          remote: merged,
          merge: mergeSyncSnapshots,
        );
        return;
      } on _RevisionChanged {
        continue;
      }
    }
    throw StateError('其他裝置正在更新，請稍後重試。');
  }
}
