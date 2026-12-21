part of 'memo_store.dart';

String newMemoSyncKey() {
  final random = math.Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

Future<void> _createSyncTables(DatabaseExecutor db) async {
  await db.execute('ALTER TABLE memos ADD COLUMN syncKey TEXT');
  await db.execute("UPDATE memos SET syncKey = lower(hex(randomblob(16))) WHERE syncKey IS NULL");
  await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS memos_sync_key ON memos(syncKey)');
  await db.execute('''CREATE TABLE IF NOT EXISTS sync_device_state (
    id INTEGER PRIMARY KEY CHECK (id = 1), owner TEXT, baseline TEXT
  )''');
  await db.insert('sync_device_state', {'id': 1}, conflictAlgorithm: ConflictAlgorithm.ignore);
  await db.execute('''CREATE TABLE IF NOT EXISTS sync_account_archive (
    owner TEXT PRIMARY KEY, data TEXT NOT NULL
  )''');
}

extension MemoSyncStore on MemoStore {
  static const _archiveTables = [
    'memos', 'subtasks', 'memo_links', 'focus_sessions', 'affection_logs',
    'user_affection', 'persona_unlocks', 'notification_state',
  ];

  Future<Map<String, dynamic>> _snapshot(DatabaseExecutor db) async {
    final rows = await db.query('memos');
    final memos = <String, dynamic>{};
    for (final row in rows) {
      final data = Map<String, dynamic>.from(row);
      final key = data.remove('syncKey') as String;
      data.remove('id');
      memos[key] = data;
    }
    final progress = await _readPersonaProgress(db);
    return {
      'memos': memos,
      'progress': {
        'coins': progress.coins,
        'owned': progress.owned.toList()..sort(),
        'selected': progress.selected,
      },
    };
  }

  Future<Map<String, dynamic>?> prepareSyncOwner(String? uid) async {
    final db = await database;
    return db.transaction((txn) async {
      final state = (await txn.query('sync_device_state')).single;
      final owner = state['owner'] as String?;
      if (owner == uid) {
        final base = state['baseline'] as String?;
        return base == null ? null : Map<String, dynamic>.from(jsonDecode(base) as Map);
      }
      // Keep each signed-in account's local data separate, including offline edits.
      if (owner != null) {
        final tables = <String, dynamic>{};
        for (final table in _archiveTables) {
          tables[table] = await txn.query(table);
        }
        await txn.insert('sync_account_archive', {
          'owner': owner,
          'data': jsonEncode({'tables': tables, 'baseline': state['baseline']}),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        for (final table in _archiveTables.reversed) {
          await txn.delete(table);
        }
        await txn.insert('user_affection', {
          'id': 1, 'affectionPoints': 0, 'selectedPersona': guPersona.id,
          'updatedAt': DateTime.now().toIso8601String(),
        });
        await txn.insert('persona_unlocks', {
          'personaId': guPersona.id, 'unlockedAt': DateTime.now().toIso8601String(),
        });
        await txn.insert('notification_state', {'id': 1, 'progressDirty': 0});
      }
      String? baseline;
      if (uid != null) {
        final archive = await txn.query('sync_account_archive', where: 'owner = ?', whereArgs: [uid]);
        if (archive.isNotEmpty) {
          final data = jsonDecode(archive.first['data'] as String) as Map;
          final tables = data['tables'] as Map;
          for (final table in _archiveTables.reversed) {
            await txn.delete(table);
          }
          for (final table in _archiveTables) {
            for (final row in tables[table] as List) {
              await txn.insert(table, Map<String, Object?>.from(row as Map));
            }
          }
          baseline = data['baseline'] as String?;
        }
      }
      // A guest's data remains in place when first linking a Google account.
      await txn.update('sync_device_state', {'owner': uid, 'baseline': baseline}, where: 'id = 1');
      return baseline == null ? null : Map<String, dynamic>.from(jsonDecode(baseline) as Map);
    });
  }

  Future<Map<String, dynamic>> readSyncSnapshot() async {
    final db = await database;
    return db.transaction(_snapshot);
  }

  Future<void> _applySyncSnapshot(DatabaseExecutor db, Map<String, dynamic> snapshot) async {
    final incoming = Map<String, dynamic>.from(snapshot['memos'] as Map);
    final existing = await db.query('memos', columns: ['id', 'syncKey']);
    final ids = {for (final row in existing) row['syncKey'] as String: row['id'] as int};
    for (final entry in ids.entries) {
      if (!incoming.containsKey(entry.key)) {
        await db.delete('memos', where: 'id = ?', whereArgs: [entry.value]);
      }
    }
    for (final entry in incoming.entries) {
      final data = Map<String, Object?>.from(entry.value as Map)
        ..remove('id')..remove('syncKey');
      final id = ids[entry.key];
      if (id == null) {
        final newId = await db.insert('memos', {...data, 'syncKey': entry.key});
        if (data['isCompleted'] == 1 && data['memoType'] == 'task') {
          await db.insert('affection_logs', {
            'memoId': newId, 'pointsChange': 0, 'reason': '雲端已完成',
            'createdAt': DateTime.now().toIso8601String(),
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      } else {
        await db.update('memos', data, where: 'id = ?', whereArgs: [id]);
        if (data['isCompleted'] == 1 && data['memoType'] == 'task') {
          await db.insert('affection_logs', {
            'memoId': id, 'pointsChange': 0, 'reason': '雲端已完成',
            'createdAt': DateTime.now().toIso8601String(),
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
    }
    final progress = snapshot['progress'] as Map;
    final valid = bossPersonas.map((p) => p.id).toSet();
    final owned = (progress['owned'] as List).whereType<String>().toSet().intersection(valid)..add(guPersona.id);
    final selected = progress['selected'] as String?;
    await db.update('user_affection', {
      'affectionPoints': math.max(0, progress['coins'] as int),
      'selectedPersona': owned.contains(selected) ? selected : guPersona.id,
      'updatedAt': DateTime.now().toIso8601String(),
    }, where: 'id = 1');
    await db.delete('persona_unlocks');
    for (final id in owned) {
      await db.insert('persona_unlocks', {'personaId': id, 'unlockedAt': DateTime.now().toIso8601String()});
    }
    await db.update('notification_state', {'progressDirty': 0}, where: 'id = 1');
  }

  Future<void> finishSync({
    required String uid,
    required Map<String, dynamic> captured,
    required Map<String, dynamic> remote,
    required Map<String, dynamic> Function(Map<String, dynamic>, Map<String, dynamic>, Map<String, dynamic>) merge,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final state = (await txn.query('sync_device_state')).single;
      if (state['owner'] != uid) throw StateError('同步帳號已切換');
      final latest = await _snapshot(txn);
      final result = merge(captured, latest, remote);
      await _applySyncSnapshot(txn, result);
      await txn.update('sync_device_state', {'baseline': jsonEncode(remote)}, where: 'id = 1');
    });
  }
}
