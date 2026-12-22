import 'dart:math' as math;
import 'dart:convert';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'boss_persona.dart';

part 'memo_sync_store.dart';

// ==========================================
// 備忘錄資料模型
// ==========================================

class Memo {
  final int? id;
  final String title;
  final String content;
  final String category;
  final String priority;
  final String dueDate;
  final int isCompleted;
  final String createdAt;

  // Jiba 2.0 原有擴充欄位
  final String memoType;
  final int isInbox;
  final String? coverImage;
  final int backgroundColor;
  final int isPinned;

  // Jiba V3 新增欄位
  final String? completedAt;
  final int reminderEnabled;
  final String? reminderTime;
  final String reminderRepeat;
  final String notificationOffsets;

  const Memo({
    this.id,
    required this.title,
    required this.content,
    required this.category,
    required this.priority,
    required this.dueDate,
    required this.isCompleted,
    required this.createdAt,
    this.memoType = 'note',
    this.isInbox = 0,
    this.coverImage,
    this.backgroundColor = 4294967295,
    this.isPinned = 0,
    this.completedAt,
    this.reminderEnabled = 0,
    this.reminderTime,
    this.reminderRepeat = 'none',
    this.notificationOffsets = '[1440,60]',
  });

  // 將備忘錄轉換成資料庫 Map
  Map<String, dynamic> toMap({bool includeId = true}) {
    final map = <String, dynamic>{
      'title': title,
      'content': content,
      'category': category,
      'priority': priority,
      'dueDate': dueDate,
      'isCompleted': isCompleted,
      'createdAt': createdAt,
      'memoType': memoType,
      'isInbox': isInbox,
      'coverImage': coverImage,
      'backgroundColor': backgroundColor,
      'isPinned': isPinned,
      'completedAt': completedAt,
      'reminderEnabled': reminderEnabled,
      'reminderTime': reminderTime,
      'reminderRepeat': reminderRepeat,
      'notificationOffsets': notificationOffsets,
    };

    if (includeId && id != null) {
      map['id'] = id;
    }

    return map;
  }

  // 從資料庫 Map 建立備忘錄
  factory Memo.fromMap(Map<String, dynamic> map) {
    return Memo(
      id: map['id'] as int?,
      title: map['title'] as String? ?? '',
      content: map['content'] as String? ?? '',
      category: map['category'] as String? ?? '其他',
      priority: map['priority'] as String? ?? '中',
      dueDate: map['dueDate'] as String? ?? '',
      isCompleted: map['isCompleted'] as int? ?? 0,
      createdAt: map['createdAt'] as String? ?? '',
      memoType: map['memoType'] as String? ?? 'note',
      isInbox: map['isInbox'] as int? ?? 0,
      coverImage: map['coverImage'] as String?,
      backgroundColor: map['backgroundColor'] as int? ?? 4294967295,
      isPinned: map['isPinned'] as int? ?? 0,
      completedAt: map['completedAt'] as String?,
      reminderEnabled: map['reminderEnabled'] as int? ?? 0,
      reminderTime: map['reminderTime'] as String?,
      reminderRepeat: map['reminderRepeat'] as String? ?? 'none',
      notificationOffsets: map['notificationOffsets'] as String? ?? '[1440,60]',
    );
  }

  // 複製並修改備忘錄
  Memo copyWith({
    String? title,
    String? content,
    String? category,
    String? priority,
    String? dueDate,
    int? isCompleted,
    String? memoType,
    int? isInbox,
    String? coverImage,
    int? backgroundColor,
    int? isPinned,
    String? completedAt,
    bool clearCompletedAt = false,
    int? reminderEnabled,
    String? reminderTime,
    bool clearReminderTime = false,
    String? reminderRepeat,
    String? notificationOffsets,
    bool clearCoverImage = false,
  }) {
    return Memo(
      id: id,
      title: title ?? this.title,
      content: content ?? this.content,
      category: category ?? this.category,
      priority: priority ?? this.priority,
      dueDate: dueDate ?? this.dueDate,
      isCompleted: isCompleted ?? this.isCompleted,
      createdAt: createdAt,
      memoType: memoType ?? this.memoType,
      isInbox: isInbox ?? this.isInbox,
      coverImage: clearCoverImage ? null : (coverImage ?? this.coverImage),
      backgroundColor: backgroundColor ?? this.backgroundColor,
      isPinned: isPinned ?? this.isPinned,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminderTime: clearReminderTime
          ? null
          : (reminderTime ?? this.reminderTime),
      reminderRepeat: reminderRepeat ?? this.reminderRepeat,
      notificationOffsets: notificationOffsets ?? this.notificationOffsets,
    );
  }
}

// ==========================================
// 子任務資料模型
// ==========================================

class Subtask {
  final int? id;
  final int memoId;
  final String title;
  final int isCompleted;
  final int sortOrder;

  const Subtask({
    this.id,
    required this.memoId,
    required this.title,
    this.isCompleted = 0,
    this.sortOrder = 0,
  });

  Map<String, dynamic> toMap({bool includeId = true}) {
    final map = <String, dynamic>{
      'memoId': memoId,
      'title': title,
      'isCompleted': isCompleted,
      'sortOrder': sortOrder,
    };

    if (includeId && id != null) {
      map['id'] = id;
    }

    return map;
  }

  factory Subtask.fromMap(Map<String, dynamic> map) {
    return Subtask(
      id: map['id'] as int?,
      memoId: map['memoId'] as int,
      title: map['title'] as String? ?? '',
      isCompleted: map['isCompleted'] as int? ?? 0,
      sortOrder: map['sortOrder'] as int? ?? 0,
    );
  }
}

/// 一次專注的紀錄，供週報統計。
class FocusRecord {
  final DateTime completedAt;
  final int seconds;

  const FocusRecord(this.completedAt, this.seconds);
}

// ==========================================
// 資料庫管理
// ==========================================

class MemoStore {
  static final MemoStore instance = MemoStore._init();

  static Database? _database;

  MemoStore._init();

  Future<Database> get database async {
    if (_database != null) return _database!;

    _database = await _initDB('jiba_pro.db');
    return _database!;
  }

  // 初始化資料庫
  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return openDatabase(
      path,
      version: 9,

      // 啟用外鍵功能
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },

      // 第一次建立資料庫
      onCreate: (db, version) async {
        await _createMemosTable(db);
        await _createSubtasksTable(db);
        await _createMemoLinksTable(db);
        await _createAffectionTables(db);
        await _createFocusSessionsTable(db);
        await _createPersonaTables(db);
        await _createNotificationStateTable(db);
        await _createSyncTables(db);
      },

      // 舊資料庫升級
      onUpgrade: (db, oldVersion, newVersion) async {
        // V1 升級至 V2
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE memos ADD COLUMN memoType TEXT NOT NULL DEFAULT 'note'",
          );

          await db.execute(
            'ALTER TABLE memos ADD COLUMN isInbox INTEGER NOT NULL DEFAULT 0',
          );

          await db.execute('ALTER TABLE memos ADD COLUMN coverImage TEXT');

          await db.execute(
            'ALTER TABLE memos ADD COLUMN backgroundColor INTEGER NOT NULL DEFAULT 4294967295',
          );

          await db.execute(
            'ALTER TABLE memos ADD COLUMN isPinned INTEGER NOT NULL DEFAULT 0',
          );

          await _createSubtasksTable(db);
          await _createMemoLinksTable(db);
        }

        // V2 升級至 V3
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE memos ADD COLUMN completedAt TEXT');

          await db.execute(
            'ALTER TABLE memos ADD COLUMN reminderEnabled INTEGER NOT NULL DEFAULT 0',
          );

          await db.execute('ALTER TABLE memos ADD COLUMN reminderTime TEXT');

          await db.execute(
            "ALTER TABLE memos ADD COLUMN reminderRepeat TEXT NOT NULL DEFAULT 'none'",
          );
        }

        // V3 升級至 V4：新增顧北辰好感度及變化紀錄，不影響既有備忘錄。
        if (oldVersion < 4) {
          await _createAffectionTables(db);
        }

        if (oldVersion < 5) {
          await _createFocusSessionsTable(db);
        }

        if (oldVersion < 6) {
          await db.execute(
            "ALTER TABLE memos ADD COLUMN notificationOffsets TEXT NOT NULL DEFAULT '[1440,60]'",
          );
        }
        if (oldVersion < 7) {
          await _createPersonaTables(db);
        }
        if (oldVersion < 8) {
          await _createNotificationStateTable(db);
        }
        if (oldVersion < 9) {
          await _createSyncTables(db);
        }
      },
    );
  }

  // ==========================================
  // 建立資料表
  // ==========================================

  static Future<void> _createNotificationStateTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS notification_state (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        progressDirty INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.insert('notification_state', {
      'id': 1,
      'progressDirty': 0,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> _createMemosTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE memos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        content TEXT NOT NULL DEFAULT '',
        category TEXT NOT NULL DEFAULT '其他',
        priority TEXT NOT NULL DEFAULT '中',
        dueDate TEXT NOT NULL DEFAULT '',
        isCompleted INTEGER NOT NULL DEFAULT 0,
        createdAt TEXT NOT NULL,

        memoType TEXT NOT NULL DEFAULT 'note',
        isInbox INTEGER NOT NULL DEFAULT 0,
        coverImage TEXT,
        backgroundColor INTEGER NOT NULL DEFAULT 4294967295,
        isPinned INTEGER NOT NULL DEFAULT 0,

        completedAt TEXT,
        reminderEnabled INTEGER NOT NULL DEFAULT 0,
        reminderTime TEXT,
        reminderRepeat TEXT NOT NULL DEFAULT 'none',
        notificationOffsets TEXT NOT NULL DEFAULT '[1440,60]'
      )
    ''');
  }

  static Future<void> _createSubtasksTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS subtasks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        memoId INTEGER NOT NULL,
        title TEXT NOT NULL,
        isCompleted INTEGER NOT NULL DEFAULT 0,
        sortOrder INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (memoId) REFERENCES memos(id)
          ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _createMemoLinksTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS memo_links (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        memoId INTEGER NOT NULL,
        linkedMemoId INTEGER NOT NULL,
        UNIQUE(memoId, linkedMemoId),
        CHECK(memoId != linkedMemoId),
        FOREIGN KEY (memoId) REFERENCES memos(id)
          ON DELETE CASCADE,
        FOREIGN KEY (linkedMemoId) REFERENCES memos(id)
          ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _createPersonaTables(DatabaseExecutor db) async {
    await db.execute(
      "ALTER TABLE user_affection ADD COLUMN selectedPersona TEXT NOT NULL DEFAULT 'gu'",
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS persona_unlocks (
        personaId TEXT PRIMARY KEY,
        unlockedAt TEXT NOT NULL
      )
    ''');
    await db.insert('persona_unlocks', {
      'personaId': guPersona.id,
      'unlockedAt': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> _createAffectionTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_affection (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        affectionPoints INTEGER NOT NULL DEFAULT 0,
        updatedAt TEXT NOT NULL
      )
    ''');
    await db.insert('user_affection', {
      'id': 1,
      'affectionPoints': 0,
      'updatedAt': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    await db.execute('''
      CREATE TABLE IF NOT EXISTS affection_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        memoId INTEGER UNIQUE,
        pointsChange INTEGER NOT NULL,
        reason TEXT NOT NULL,
        createdAt TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _createFocusSessionsTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS focus_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        memoId INTEGER NOT NULL,
        durationSeconds INTEGER NOT NULL,
        completedAt TEXT NOT NULL,
        FOREIGN KEY (memoId) REFERENCES memos(id) ON DELETE CASCADE
      )
    ''');
  }

  // ==========================================
  // 備忘錄 CRUD
  // ==========================================

  Future<int> insertMemo(Memo memo) async {
    final db = await database;

    return db.insert('memos', {
      ...memo.toMap(includeId: false),
      'syncKey': newMemoSyncKey(),
    });
  }

  Future<int> updateMemo(Memo memo) async {
    if (memo.id == null) {
      throw ArgumentError('更新備忘錄時必須提供 id');
    }

    final db = await database;

    return db.update(
      'memos',
      memo.toMap(includeId: false),
      where: 'id = ?',
      whereArgs: [memo.id],
    );
  }

  Future<int> deleteMemo(int id) async {
    final db = await database;

    return db.delete('memos', where: 'id = ?', whereArgs: [id]);
  }

  Future<Memo?> fetchMemo(int id) async {
    final db = await database;
    final rows = await db.query(
      'memos',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Memo.fromMap(rows.first);
  }

  Future<void> setNotificationSnooze(int id, DateTime time) async {
    final db = await database;
    await db.update(
      'memos',
      {'reminderTime': time.toIso8601String()},
      where: 'id = ? AND isCompleted = 0',
      whereArgs: [id],
    );
  }

  Future<bool> hasPendingNotificationProgress() async {
    final db = await database;
    final rows = await db.query(
      'notification_state',
      where: 'id = 1',
      limit: 1,
    );
    return rows.isNotEmpty && rows.first['progressDirty'] == 1;
  }

  Future<void> clearPendingNotificationProgress() async {
    final db = await database;
    await db.update('notification_state', {
      'progressDirty': 0,
    }, where: 'id = 1');
  }

  Future<List<Memo>> fetchMemos() async {
    final db = await database;

    final rows = await db.query(
      'memos',
      orderBy: 'isPinned DESC, createdAt DESC, id DESC',
    );

    return rows.map((row) => Memo.fromMap(row)).toList();
  }

  /// 將舊版「機密檔案」資料保留並歸入記事，不刪除任何內容。
  Future<void> migrateInboxToNotes() async {
    final db = await database;
    await db.update(
      'memos',
      {'isInbox': 0, 'memoType': 'note'},
      where: 'isInbox = ?',
      whereArgs: [1],
    );
  }

  // 取得收集箱內容
  Future<List<Memo>> fetchInboxMemos() async {
    final db = await database;

    final rows = await db.query(
      'memos',
      where: 'isInbox = ?',
      whereArgs: [1],
      orderBy: 'createdAt DESC',
    );

    return rows.map((row) => Memo.fromMap(row)).toList();
  }

  // 依照備忘錄類型取得資料
  Future<List<Memo>> fetchMemosByType(String type) async {
    final db = await database;

    final rows = await db.query(
      'memos',
      where: 'memoType = ? AND isInbox = 0',
      whereArgs: [type],
      orderBy: 'isPinned DESC, createdAt DESC',
    );

    return rows.map((row) => Memo.fromMap(row)).toList();
  }

  // ==========================================
  // 完成狀態與時間紀錄
  // ==========================================

  Future<int> updateCompletionStatus(int memoId, bool isCompleted) async {
    final db = await database;

    return db.update(
      'memos',
      {
        'isCompleted': isCompleted ? 1 : 0,
        'completedAt': isCompleted ? DateTime.now().toIso8601String() : null,
      },
      where: 'id = ?',
      whereArgs: [memoId],
    );
  }

  Future<PersonaProgress> _readPersonaProgress(DatabaseExecutor db) async {
    final rows = await db.query(
      'user_affection',
      columns: ['affectionPoints', 'selectedPersona'],
      where: 'id = 1',
      limit: 1,
    );
    final unlocks = await db.query('persona_unlocks', columns: ['personaId']);
    final owned = <String>{
      guPersona.id,
      for (final row in unlocks) row['personaId'] as String,
    };
    final selected = rows.first['selectedPersona'] as String? ?? guPersona.id;
    return PersonaProgress(
      coins: rows.first['affectionPoints'] as int? ?? 0,
      owned: owned,
      selected: owned.contains(selected) ? selected : guPersona.id,
    );
  }

  Future<PersonaProgress> fetchPersonaProgress() async {
    return _readPersonaProgress(await database);
  }

  /// 還原雲端進度時一起更新餘額、已解鎖角色與目前角色。
  Future<void> setPersonaProgress(PersonaProgress progress) async {
    final db = await database;
    await db.transaction((txn) async {
      final validIds = bossPersonas.map((p) => p.id).toSet();
      final owned = progress.owned.intersection(validIds)..add(guPersona.id);
      final selected = owned.contains(progress.selected)
          ? progress.selected
          : guPersona.id;
      await txn.update('user_affection', {
        'affectionPoints': math.max(0, progress.coins),
        'selectedPersona': selected,
        'updatedAt': DateTime.now().toIso8601String(),
      }, where: 'id = 1');
      await txn.delete('persona_unlocks');
      for (final id in owned) {
        await txn.insert('persona_unlocks', {
          'personaId': id,
          'unlockedAt': DateTime.now().toIso8601String(),
        });
      }
    });
  }

  /// 在同一筆交易扣除金幣並永久解鎖角色，避免重複扣款。
  Future<PersonaProgress?> unlockPersona(BossPersona persona) async {
    final db = await database;
    return db.transaction<PersonaProgress?>((txn) async {
      final progress = await _readPersonaProgress(txn);
      if (progress.owned.contains(persona.id)) return progress;
      if (progress.coins < persona.cost) return null;
      await txn.rawUpdate(
        'UPDATE user_affection SET affectionPoints = affectionPoints - ?, updatedAt = ? WHERE id = 1',
        [persona.cost, DateTime.now().toIso8601String()],
      );
      await txn.insert('persona_unlocks', {
        'personaId': persona.id,
        'unlockedAt': DateTime.now().toIso8601String(),
      });
      return _readPersonaProgress(txn);
    });
  }

  Future<PersonaProgress?> selectPersona(String id) async {
    final db = await database;
    return db.transaction<PersonaProgress?>((txn) async {
      final progress = await _readPersonaProgress(txn);
      if (!progress.owned.contains(id)) return null;
      await txn.update('user_affection', {
        'selectedPersona': id,
        'updatedAt': DateTime.now().toIso8601String(),
      }, where: 'id = 1');
      return _readPersonaProgress(txn);
    });
  }

  /// 取得金幣餘額；沿用原有好感度欄位以保留舊資料。
  Future<int> fetchAffectionPoints() async {
    final db = await database;
    await db.insert('user_affection', {
      'id': 1,
      'affectionPoints': 0,
      'updatedAt': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    final rows = await db.query(
      'user_affection',
      columns: ['affectionPoints'],
      where: 'id = 1',
      limit: 1,
    );
    return (rows.first['affectionPoints'] as int?) ?? 0;
  }

  Future<void> setAffectionPoints(int points) async {
    final db = await database;
    await db.insert('user_affection', {
      'id': 1,
      'affectionPoints': 0,
      'updatedAt': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    await db.update('user_affection', {
      'affectionPoints': math.max(0, points),
      'updatedAt': DateTime.now().toIso8601String(),
    }, where: 'id = 1');
  }

  /// 完成任務時更新完成時間。準時 +10 金幣，逾期 +5；每個任務只結算一次。
  Future<int> completeMemoAndAward(
    int memoId,
    String dueDate, {
    bool fromNotification = false,
  }) async {
    final db = await database;
    return db.transaction<int>((txn) async {
      final now = DateTime.now();
      final rows = await txn.query(
        'memos',
        columns: ['isCompleted'],
        where: 'id = ?',
        whereArgs: [memoId],
        limit: 1,
      );
      if (rows.isEmpty || rows.first['isCompleted'] == 1) return 0;
      await txn.update(
        'memos',
        {
          'isCompleted': 1,
          'completedAt': now.toIso8601String(),
          'reminderTime': null,
        },
        where: 'id = ?',
        whereArgs: [memoId],
      );

      final alreadyAwarded = await txn.query(
        'affection_logs',
        columns: ['id'],
        where: 'memoId = ?',
        whereArgs: [memoId],
        limit: 1,
      );
      if (alreadyAwarded.isNotEmpty) return 0;

      final parsedDue = DateTime.tryParse(dueDate);
      final today = now.toIso8601String().substring(0, 10);
      final isDateOnly = dueDate.length <= 10;
      final isOnTime =
          dueDate.isEmpty ||
          parsedDue == null ||
          (isDateOnly
              ? dueDate.compareTo(today) >= 0
              : !parsedDue.isBefore(now));
      final points = isOnTime ? 10 : 5;
      await txn.insert('affection_logs', {
        'memoId': memoId,
        'pointsChange': points,
        'reason': isOnTime ? '準時完成任務' : '逾期完成任務',
        'createdAt': now.toIso8601String(),
      });
      await txn.rawUpdate(
        'UPDATE user_affection SET affectionPoints = MAX(0, affectionPoints + ?), updatedAt = ? WHERE id = 1',
        [points, now.toIso8601String()],
      );
      if (fromNotification) {
        await txn.update('notification_state', {
          'progressDirty': 1,
        }, where: 'id = 1');
      }
      return points;
    });
  }

  Future<void> recordFocusSession(int memoId, int durationSeconds) async {
    final db = await database;
    await db.transaction((txn) async {
      final now = DateTime.now().toIso8601String();
      await txn.insert('focus_sessions', {
        'memoId': memoId,
        'durationSeconds': durationSeconds,
        'completedAt': now,
      });
      await txn.insert('affection_logs', {
        'memoId': null,
        'pointsChange': 5,
        'reason': '完成專注時段',
        'createdAt': now,
      });
      await txn.rawUpdate(
        'UPDATE user_affection SET affectionPoints = affectionPoints + 5, updatedAt = ? WHERE id = 1',
        [now],
      );
    });
  }

  Future<List<FocusRecord>> fetchFocusRecords() async {
    final db = await database;
    final rows = await db.query(
      'focus_sessions',
      columns: ['completedAt', 'durationSeconds'],
    );
    return [
      for (final row in rows)
        if (DateTime.tryParse(row['completedAt'] as String) case final time?)
          FocusRecord(time, row['durationSeconds'] as int),
    ];
  }

  Future<List<Map<String, dynamic>>> fetchAffectionLogs({
    int limit = 20,
  }) async {
    final db = await database;
    return db.query('affection_logs', orderBy: 'createdAt DESC', limit: limit);
  }

  // ==========================================
  // 提醒功能資料
  // ==========================================

  Future<List<Memo>> fetchEnabledReminders() async {
    final db = await database;

    final rows = await db.query(
      'memos',
      where: 'reminderEnabled = ? AND reminderTime IS NOT NULL',
      whereArgs: [1],
      orderBy: 'reminderTime ASC',
    );

    return rows.map((row) => Memo.fromMap(row)).toList();
  }

  // 取得已逾期且尚未完成的備忘錄
  Future<List<Memo>> fetchOverdueMemos() async {
    final db = await database;

    final now = DateTime.now();
    final today = now.toIso8601String().substring(0, 10);
    final nowIso = now.toIso8601String();

    final rows = await db.query(
      'memos',
      where: "dueDate != '' AND ((length(dueDate) = 10 AND dueDate < ?) OR (length(dueDate) > 10 AND dueDate < ?)) AND isCompleted = ?",
      whereArgs: [today, nowIso, 0],
      orderBy: 'dueDate ASC',
    );

    return rows.map((row) => Memo.fromMap(row)).toList();
  }

  // ==========================================
  // 子任務 CRUD
  // ==========================================

  Future<int> insertSubtask(Subtask subtask) async {
    final db = await database;

    return db.insert('subtasks', subtask.toMap(includeId: false));
  }

  Future<int> updateSubtask(Subtask subtask) async {
    if (subtask.id == null) {
      throw ArgumentError('更新子任務時必須提供 id');
    }

    final db = await database;

    return db.update(
      'subtasks',
      subtask.toMap(includeId: false),
      where: 'id = ?',
      whereArgs: [subtask.id],
    );
  }

  Future<int> deleteSubtask(int id) async {
    final db = await database;

    return db.delete('subtasks', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Subtask>> fetchSubtasks(int memoId) async {
    final db = await database;

    final rows = await db.query(
      'subtasks',
      where: 'memoId = ?',
      whereArgs: [memoId],
      orderBy: 'sortOrder ASC, id ASC',
    );

    return rows.map((row) => Subtask.fromMap(row)).toList();
  }

  // ==========================================
  // 備忘錄關聯
  // ==========================================

  Future<int> linkMemos(int memoId, int linkedMemoId) async {
    if (memoId == linkedMemoId) {
      throw ArgumentError('不能將備忘錄與自己建立關聯');
    }

    final db = await database;

    return db.insert('memo_links', {
      'memoId': memoId,
      'linkedMemoId': linkedMemoId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<int> unlinkMemos(int memoId, int linkedMemoId) async {
    final db = await database;

    return db.delete(
      'memo_links',
      where: 'memoId = ? AND linkedMemoId = ?',
      whereArgs: [memoId, linkedMemoId],
    );
  }

  Future<List<Memo>> fetchLinkedMemos(int memoId) async {
    final db = await database;

    final rows = await db.rawQuery(
      '''
      SELECT memos.*
      FROM memos
      INNER JOIN memo_links
      ON memos.id = memo_links.linkedMemoId
      WHERE memo_links.memoId = ?
      ORDER BY memos.createdAt DESC
    ''',
      [memoId],
    );

    return rows.map((row) => Memo.fromMap(row)).toList();
  }

  // ==========================================
  // 關閉資料庫
  // ==========================================

  Future<void> close() async {
    if (_database == null) return;

    await _database!.close();
    _database = null;
  }
}
