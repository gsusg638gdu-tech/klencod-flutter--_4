import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

typedef DbRow = Map<String, Object?>;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await EmpireStore.open();
  final engine = WorldEngine(store: store);
  await engine.restoreState();
  runApp(HymnexEmpiresApp(engine: engine));
}

enum ActivitySpeed {
  verySlow('بطيء جداً', Duration(seconds: 12)),
  slow('بطيء', Duration(seconds: 7)),
  medium('متوسط', Duration(seconds: 4)),
  normal('عادي', Duration(milliseconds: 2500)),
  fast('سريع', Duration(milliseconds: 1200)),
  veryFast('سريع جداً', Duration(milliseconds: 600));

  final String label;
  final Duration delay;
  const ActivitySpeed(this.label, this.delay);
}

enum BotState {
  active('نشط'),
  busy('مشغول'),
  silent('ساكت'),
  participating('مشارك'),
  locked('مقفل');

  final String label;
  const BotState(this.label);
}

enum RoomType {
  empireMain,
  otherEmpires,
  deputiesCouncil,
  secretSenate,
  imperialDiwan,
  regionAdmin,
  teamChat,
  marketingEmpires,
  marketingTeams,
}

enum DecisionStatus {
  newDecision('جديد'),
  inProgress('قيد التنفيذ'),
  completed('مكتمل'),
  stalled('متعثر'),
  rejected('مرفوض'),
  cancelled('ملغى');

  final String label;
  const DecisionStatus(this.label);
}

class EmpireRoom {
  final String id;
  final String title;
  final RoomType type;
  final bool isSecret;
  final int memberCount;
  final String lastMessage;
  final String lastUpdated;
  final String? empireId;
  final String? regionId;
  final String? teamId;

  const EmpireRoom({
    required this.id,
    required this.title,
    required this.type,
    required this.isSecret,
    required this.memberCount,
    required this.lastMessage,
    required this.lastUpdated,
    this.empireId,
    this.regionId,
    this.teamId,
  });
}

class EmpireBot {
  final String id;
  final String name;
  final String avatar;
  final String persona;
  final String rank;
  final int stars;
  final BotState state;
  final String? empireId;
  final String? regionId;
  final String? teamId;
  final String memorySummary;
  final bool isSecretSenateMember;

  const EmpireBot({
    required this.id,
    required this.name,
    required this.avatar,
    required this.persona,
    required this.rank,
    required this.stars,
    required this.state,
    this.empireId,
    this.regionId,
    this.teamId,
    this.memorySummary = '',
    this.isSecretSenateMember = false,
  });
}

class ChatMessage {
  final String id;
  final String roomId;
  final String senderId;
  final String senderName;
  final String senderRank;
  final String body;
  final String sentAt;
  final String reactions;
  final String? replyToId;

  const ChatMessage({
    required this.id,
    required this.roomId,
    required this.senderId,
    required this.senderName,
    required this.senderRank,
    required this.body,
    required this.sentAt,
    this.reactions = '',
    this.replyToId,
  });
}

class EmpireTask {
  final String id;
  final String title;
  final String requiredRank;
  final String status;
  final String? assignedBotId;
  final String result;
  final int attempts;

  const EmpireTask({
    required this.id,
    required this.title,
    required this.requiredRank,
    required this.status,
    this.assignedBotId,
    this.result = '',
    this.attempts = 0,
  });
}

class ImperialDecision {
  final String id;
  final String title;
  final String body;
  final DecisionStatus status;
  final String targetScope;
  final String createdAt;

  const ImperialDecision({
    required this.id,
    required this.title,
    required this.body,
    required this.status,
    required this.targetScope,
    required this.createdAt,
  });
}

class EmpireLaw {
  final String id;
  final int version;
  final String title;
  final String body;
  final bool isActive;
  final String effectiveFrom;

  const EmpireLaw({
    required this.id,
    required this.version,
    required this.title,
    required this.body,
    required this.isActive,
    required this.effectiveFrom,
  });
}

class ViolationRecord {
  final String id;
  final String botId;
  final String lawId;
  final int lawVersion;
  final String description;
  final String penalty;
  final String occurredAt;

  const ViolationRecord({
    required this.id,
    required this.botId,
    required this.lawId,
    required this.lawVersion,
    required this.description,
    required this.penalty,
    required this.occurredAt,
  });
}

class TournamentRecord {
  final String id;
  final String title;
  final String teamA;
  final String teamB;
  final int durationMinutes;
  final String status;
  final int scoreA;
  final int scoreB;

  const TournamentRecord({
    required this.id,
    required this.title,
    required this.teamA,
    required this.teamB,
    required this.durationMinutes,
    required this.status,
    required this.scoreA,
    required this.scoreB,
  });
}

class AuditEvent {
  final int id;
  final String category;
  final String actor;
  final String action;
  final String reason;
  final String createdAt;

  const AuditEvent({
    required this.id,
    required this.category,
    required this.actor,
    required this.action,
    required this.reason,
    required this.createdAt,
  });
}

abstract class LocalLlmEngine {
  Future<String> generateReply({
    required EmpireBot bot,
    required EmpireRoom room,
    required List<ChatMessage> recentMessages,
    required String promptHint,
  });
}

class AndroidNativeLocalLlmEngine implements LocalLlmEngine {
  static const MethodChannel _channel = MethodChannel('hymnex/local_llm');

  @override
  Future<String> generateReply({
    required EmpireBot bot,
    required EmpireRoom room,
    required List<ChatMessage> recentMessages,
    required String promptHint,
  }) async {
    final contextTail = recentMessages
        .skip(recentMessages.length > 4 ? recentMessages.length - 4 : 0)
        .map((m) => '${m.senderName}: ${m.body}')
        .join('\n');
    try {
      final res = await _channel.invokeMethod<String>('generate', {
        'botId': bot.id,
        'persona': bot.persona,
        'rank': bot.rank,
        'memory': bot.memorySummary,
        'room': room.title,
        'context': contextTail,
        'hint': promptHint,
      });
      if (res != null && res.trim().isNotEmpty) return res.trim();
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}

    final lastRef = recentMessages.isNotEmpty
        ? recentMessages.last.body.split(' ').take(3).join(' ')
        : 'الوضع العام';
    return '[${bot.rank}] ${bot.persona}: متابعة "$lastRef" في ${room.title} — $promptHint';
  }
}

class EmpireStore {
  final Database db;
  EmpireStore._(this.db);

  static Future<EmpireStore> open() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'hymnex_empires_full.db');
    final db = await openDatabase(
      path,
      version: 1,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON;'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE world_state (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            is_running INTEGER NOT NULL DEFAULT 0,
            speed TEXT NOT NULL DEFAULT 'normal',
            emperor_participating INTEGER NOT NULL DEFAULT 0,
            silence_mode INTEGER NOT NULL DEFAULT 0,
            emergency_mode INTEGER NOT NULL DEFAULT 0,
            recruitment_open INTEGER NOT NULL DEFAULT 1,
            last_session_at TEXT NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE empires (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            description TEXT NOT NULL,
            is_main INTEGER NOT NULL DEFAULT 0,
            is_active INTEGER NOT NULL DEFAULT 1,
            recruitment_open INTEGER NOT NULL DEFAULT 1
          );
        ''');
        await db.execute('''
          CREATE TABLE regions (
            id TEXT PRIMARY KEY,
            empire_id TEXT NOT NULL,
            name TEXT NOT NULL,
            is_frozen INTEGER NOT NULL DEFAULT 0,
            recruitment_open INTEGER NOT NULL DEFAULT 1,
            FOREIGN KEY (empire_id) REFERENCES empires(id) ON DELETE CASCADE
          );
        ''');
        await db.execute('''
          CREATE TABLE teams (
            id TEXT PRIMARY KEY,
            region_id TEXT NOT NULL,
            name TEXT NOT NULL,
            is_frozen INTEGER NOT NULL DEFAULT 0,
            recruitment_open INTEGER NOT NULL DEFAULT 1,
            FOREIGN KEY (region_id) REFERENCES regions(id) ON DELETE CASCADE
          );
        ''');
        await db.execute('''
          CREATE TABLE bots (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            avatar TEXT NOT NULL,
            persona TEXT NOT NULL,
            rank TEXT NOT NULL,
            stars INTEGER NOT NULL DEFAULT 0,
            state TEXT NOT NULL DEFAULT 'active',
            empire_id TEXT,
            region_id TEXT,
            team_id TEXT,
            memory_summary TEXT NOT NULL DEFAULT '',
            is_secret_senate INTEGER NOT NULL DEFAULT 0,
            is_banned INTEGER NOT NULL DEFAULT 0
          );
        ''');
        await db.execute('''
          CREATE TABLE unique_seats (
            seat_code TEXT NOT NULL,
            scope_id TEXT NOT NULL,
            bot_id TEXT NOT NULL,
            PRIMARY KEY (seat_code, scope_id),
            FOREIGN KEY (bot_id) REFERENCES bots(id) ON DELETE CASCADE
          );
        ''');
        await db.execute('''
          CREATE TABLE rooms (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            type TEXT NOT NULL,
            is_secret INTEGER NOT NULL DEFAULT 0,
            empire_id TEXT,
            region_id TEXT,
            team_id TEXT,
            last_message TEXT NOT NULL DEFAULT '',
            last_updated TEXT NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE messages (
            id TEXT PRIMARY KEY,
            room_id TEXT NOT NULL,
            sender_id TEXT NOT NULL,
            sender_name TEXT NOT NULL,
            sender_rank TEXT NOT NULL,
            body TEXT NOT NULL,
            sent_at TEXT NOT NULL,
            reactions TEXT NOT NULL DEFAULT '',
            reply_to_id TEXT,
            FOREIGN KEY (room_id) REFERENCES rooms(id) ON DELETE CASCADE
          );
        ''');
        await db.execute('CREATE INDEX idx_msg_room_time ON messages(room_id, sent_at DESC);');
        await db.execute('''
          CREATE TABLE tasks (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            required_rank TEXT NOT NULL,
            status TEXT NOT NULL DEFAULT 'PENDING',
            assigned_bot_id TEXT,
            result TEXT NOT NULL DEFAULT '',
            attempts INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE decisions (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            status TEXT NOT NULL,
            target_scope TEXT NOT NULL,
            created_at TEXT NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE laws (
            id TEXT PRIMARY KEY,
            version INTEGER NOT NULL,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            is_active INTEGER NOT NULL DEFAULT 1,
            effective_from TEXT NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE violations (
            id TEXT PRIMARY KEY,
            bot_id TEXT NOT NULL,
            law_id TEXT NOT NULL,
            law_version INTEGER NOT NULL,
            description TEXT NOT NULL,
            penalty TEXT NOT NULL,
            occurred_at TEXT NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE tournaments (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            team_a TEXT NOT NULL,
            team_b TEXT NOT NULL,
            duration_minutes INTEGER NOT NULL,
            status TEXT NOT NULL,
            score_a INTEGER NOT NULL DEFAULT 0,
            score_b INTEGER NOT NULL DEFAULT 0
          );
        ''');
        await db.execute('''
          CREATE TABLE audit_log (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            category TEXT NOT NULL,
            actor TEXT NOT NULL,
            action TEXT NOT NULL,
            reason TEXT NOT NULL,
            created_at TEXT NOT NULL
          );
        ''');
        await _seed(db);
      },
    );
    return EmpireStore._(db);
  }

  static Future<void> _seed(DatabaseExecutor db) async {
    final now = DateTime.now().toIso8601String();
    await db.insert('world_state', {
      'id': 1,
      'is_running': 0,
      'speed': 'normal',
      'emperor_participating': 0,
      'silence_mode': 0,
      'emergency_mode': 0,
      'recruitment_open': 1,
      'last_session_at': now,
    });
    await db.insert('empires', {
      'id': 'emp_main',
      'name': 'إمبراطوريتي',
      'description': 'الإمبراطورية المركزية',
      'is_main': 1,
      'is_active': 1,
      'recruitment_open': 1,
    });
    await db.insert('empires', {
      'id': 'emp_other_1',
      'name': 'إمبراطورية الشفق',
      'description': 'إمبراطورية مستقلة بذكاء اصطناعي',
      'is_main': 0,
      'is_active': 1,
      'recruitment_open': 1,
    });
    await db.insert('regions', {'id': 'reg_mamalik', 'empire_id': 'emp_main', 'name': 'المماليك', 'is_frozen': 0, 'recruitment_open': 1});
    await db.insert('regions', {'id': 'reg_legends', 'empire_id': 'emp_main', 'name': 'الأساطير', 'is_frozen': 0, 'recruitment_open': 1});
    await db.insert('teams', {'id': 'team_knights', 'region_id': 'reg_mamalik', 'name': 'الفرسان', 'is_frozen': 0, 'recruitment_open': 1});
    await db.insert('teams', {'id': 'team_falcons', 'region_id': 'reg_mamalik', 'name': 'الصقور', 'is_frozen': 0, 'recruitment_open': 1});
    await db.insert('teams', {'id': 'team_dragons', 'region_id': 'reg_legends', 'name': 'التنين', 'is_frozen': 0, 'recruitment_open': 1});

    final bots = [
      {'id': 'bot_1', 'name': 'طارق', 'avatar': '🛡️', 'persona': 'حازم ومنضبط', 'rank': 'رئيس فريق', 'stars': 180, 'state': 'active', 'empire_id': 'emp_main', 'region_id': 'reg_mamalik', 'team_id': 'team_knights', 'memory_summary': 'قائد الفرسان', 'is_secret_senate': 0, 'is_banned': 0},
      {'id': 'bot_2', 'name': 'ليلى', 'avatar': '📜', 'persona': 'محللة قوانين', 'rank': 'مستشار 1', 'stars': 260, 'state': 'active', 'empire_id': 'emp_main', 'region_id': 'reg_mamalik', 'team_id': 'team_falcons', 'memory_summary': 'مستشارة أولى', 'is_secret_senate': 1, 'is_banned': 0},
      {'id': 'bot_3', 'name': 'سيف', 'avatar': '🐉', 'persona': 'سريع في المسابقات', 'rank': 'عضو متميز', 'stars': 75, 'state': 'silent', 'empire_id': 'emp_main', 'region_id': 'reg_legends', 'team_id': 'team_dragons', 'memory_summary': 'عضو التنين', 'is_secret_senate': 0, 'is_banned': 0},
    ];
    for (final b in bots) {
      await db.insert('bots', b);
    }

    await db.insert('unique_seats', {'seat_code': 'TEAM_LEAD', 'scope_id': 'team_knights', 'bot_id': 'bot_1'});
    await db.insert('unique_seats', {'seat_code': 'ADVISOR_1', 'scope_id': 'emp_main', 'bot_id': 'bot_2'});

    final rooms = [
      {'id': 'room_empire_main', 'title': 'إمبراطوريتي', 'type': RoomType.empireMain.name, 'is_secret': 0, 'empire_id': 'emp_main', 'last_message': 'مرحباً بالإمبراطور', 'last_updated': now},
      {'id': 'room_deputies', 'title': 'مجلس النواب والمستشارون', 'type': RoomType.deputiesCouncil.name, 'is_secret': 1, 'empire_id': 'emp_main', 'last_message': 'بانتظار التوجيه', 'last_updated': now},
      {'id': 'room_secret_senate', 'title': 'مجلس الشيوخ السري', 'type': RoomType.secretSenate.name, 'is_secret': 1, 'empire_id': 'emp_main', 'last_message': 'غرفة مغلقة', 'last_updated': now},
      {'id': 'room_diwan', 'title': 'الديوان الإمبراطوري للقرارات', 'type': RoomType.imperialDiwan.name, 'is_secret': 0, 'empire_id': 'emp_main', 'last_message': 'سجل القرارات', 'last_updated': now},
      {'id': 'room_team_knights', 'title': 'فريق الفرسان — المماليك', 'type': RoomType.teamChat.name, 'is_secret': 0, 'empire_id': 'emp_main', 'region_id': 'reg_mamalik', 'team_id': 'team_knights', 'last_message': 'جاهز', 'last_updated': now},
      {'id': 'room_marketing', 'title': 'مجموعات التسويق', 'type': RoomType.marketingTeams.name, 'is_secret': 0, 'empire_id': 'emp_main', 'last_message': 'جذب بوتات التسويق', 'last_updated': now},
    ];
    for (final r in rooms) {
      await db.insert('rooms', r);
    }

    await db.insert('tasks', {
      'id': 'task_1',
      'title': 'مراجعة انضباط الفرسان',
      'required_rank': 'رئيس فريق',
      'status': 'PENDING',
      'assigned_bot_id': null,
      'result': '',
      'attempts': 0,
      'created_at': now,
    });
    await db.insert('laws', {
      'id': 'law_1',
      'version': 1,
      'title': 'قانون الانضباط الأساسي',
      'body': 'احترام الصلاحيات وتنفيذ المهام',
      'is_active': 1,
      'effective_from': now,
    });
    await db.insert('audit_log', {
      'category': 'SYSTEM',
      'actor': 'الإمبراطور',
      'action': 'تهيئة العالم',
      'reason': 'بدء قاعدة البيانات',
      'created_at': now,
    });
  }

  Future<void> logAudit(String category, String actor, String action, String reason) async {
    await db.insert('audit_log', {
      'category': category,
      'actor': actor,
      'action': action,
      'reason': reason,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<String> exportBackupJson() async {
    final tables = [
      'world_state', 'empires', 'regions', 'teams', 'bots', 'unique_seats',
      'rooms', 'messages', 'tasks', 'decisions', 'laws', 'violations',
      'tournaments', 'audit_log'
    ];
    final map = <String, Object?>{};
    for (final t in tables) {
      map[t] = await db.query(t);
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'hymnex_backup_${DateTime.now().millisecondsSinceEpoch}.json'));
    await file.writeAsString(jsonEncode(map));
    return file.path;
  }

  Future<String> assignUniqueSeat(String seatCode, String scopeId, String botId, String rankLabel) async {
    return db.transaction((txn) async {
      final rows = await txn.query('unique_seats', where: 'seat_code = ? AND scope_id = ?', whereArgs: [seatCode, scopeId]);
      if (rows.isNotEmpty && rows.first['bot_id'] != botId) {
        return 'المقعد الفريد ($seatCode) مشغول حالياً';
      }
      await txn.insert('unique_seats', {'seat_code': seatCode, 'scope_id': scopeId, 'bot_id': botId}, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.update('bots', {'rank': rankLabel}, where: 'id = ?', whereArgs: [botId]);
      await txn.insert('audit_log', {'category': 'SEAT', 'actor': 'الإمبراطور', 'action': 'تعيين $botId في $seatCode', 'reason': 'ترقية', 'created_at': DateTime.now().toIso8601String()});
      return 'تم التعيين';
    });
  }

  Future<String> recordViolation(String botId, String description, String penalty) async {
    final laws = await db.query('laws', where: 'is_active = 1', orderBy: 'version DESC', limit: 1);
    if (laws.isEmpty) return 'لا يوجد قانون سارٍ';
    final l = laws.first;
    await db.insert('violations', {
      'id': 'viol_${DateTime.now().microsecondsSinceEpoch}',
      'bot_id': botId,
      'law_id': l['id'],
      'law_version': l['version'],
      'description': description,
      'penalty': penalty,
      'occurred_at': DateTime.now().toIso8601String(),
    });
    await logAudit('VIOLATION', 'الإمبراطور', 'مخالفة $botId (v${l['version']})', penalty);
    return 'تم الربط بالقانون v${l['version']}';
  }

  Future<void> wipeAllData() async {
    await db.transaction((txn) async {
      for (final t in [
        'messages', 'violations', 'tournaments', 'decisions', 'laws',
        'tasks', 'unique_seats', 'bots', 'rooms', 'teams', 'regions',
        'empires', 'audit_log', 'world_state'
      ]) {
        await txn.delete(t);
      }
      await _seed(txn);
    });
  }
}

class WorldEngine extends ChangeNotifier {
  final EmpireStore store;
  final LocalLlmEngine llm = AndroidNativeLocalLlmEngine();

  bool isRunning = false;
  bool emperorParticipating = false;
  bool silenceMode = false;
  bool emergencyMode = false;
  bool recruitmentOpen = true;
  ActivitySpeed speed = ActivitySpeed.normal;
  String? activeRoomId;
  final Set<String> _locks = {};
  Timer? _tournamentTimer;

  WorldEngine({required this.store});

  Future<void> restoreState() async {
    final rows = await store.db.query('world_state', where: 'id = 1');
    if (rows.isNotEmpty) {
      final r = rows.first;
      isRunning = false;
      emperorParticipating = (r['emperor_participating'] as int) == 1;
      silenceMode = (r['silence_mode'] as int) == 1;
      emergencyMode = (r['emergency_mode'] as int) == 1;
      recruitmentOpen = (r['recruitment_open'] as int) == 1;
      speed = ActivitySpeed.values.firstWhere((e) => e.name == r['speed'], orElse: () => ActivitySpeed.normal);
    }
    notifyListeners();
  }

  Future<void> _saveState() async {
    await store.db.update('world_state', {
      'is_running': isRunning ? 1 : 0,
      'speed': speed.name,
      'emperor_participating': emperorParticipating ? 1 : 0,
      'silence_mode': silenceMode ? 1 : 0,
      'emergency_mode': emergencyMode ? 1 : 0,
      'recruitment_open': recruitmentOpen ? 1 : 0,
      'last_session_at': DateTime.now().toIso8601String(),
    }, where: 'id = 1');
  }

  Future<void> toggleWorld() async {
    isRunning = !isRunning;
    if (!isRunning) _locks.clear();
    await _saveState();
    await store.logAudit('WORLD', 'الإمبراطور', isRunning ? 'تشغيل العالم' : 'إيقاف العالم', 'تحكم مباشر');
    notifyListeners();
  }

  Future<void> setSpeed(ActivitySpeed s) async {
    speed = s;
    await _saveState();
    notifyListeners();
  }

  Future<void> setSilence(bool v) async {
    silenceMode = v;
    await _saveState();
    notifyListeners();
  }

  Future<void> setEmergency(bool v) async {
    emergencyMode = v;
    await _saveState();
    await store.logAudit('EMERGENCY', 'الإمبراطور', v ? 'إعلان الطوارئ' : 'إنهاء الطوارئ', 'قيادة');
    notifyListeners();
  }

  Future<void> setRecruitment(bool v) async {
    recruitmentOpen = v;
    await _saveState();
    notifyListeners();
  }

  Future<void> setEmperorParticipating(bool v) async {
    emperorParticipating = v;
    await _saveState();
    notifyListeners();
  }

  void setActiveRoom(String? roomId) => activeRoomId = roomId;

  Future<void> enterTeamAsEmperor(String roomId) async {
    silenceMode = true;
    emperorParticipating = true;
    await _saveState();
    await store.logAudit('RECEPTION', 'الإمبراطور', 'دخول الفريق $roomId', 'إشعار النواب والصمت');
    await sendEmperorMessage(roomId, 'دخول الإمبراطور — التزموا بالصمت حتى الإذن بالكلام.');
  }

  Future<void> allowSpeechInTeam(String roomId) async {
    silenceMode = false;
    await _saveState();
    await sendEmperorMessage(roomId, 'تم السماح بالكلام.');
  }

  Future<List<EmpireRoom>> getRooms({String query = ''}) async {
    final rows = await store.db.query('rooms', orderBy: "CASE WHEN id = 'room_empire_main' THEN 0 ELSE 1 END, title ASC");
    final rooms = rows.map((r) => EmpireRoom(
      id: r['id'] as String,
      title: r['title'] as String,
      type: RoomType.values.firstWhere((e) => e.name == r['type'], orElse: () => RoomType.teamChat),
      isSecret: (r['is_secret'] as int) == 1,
      memberCount: 3,
      lastMessage: (r['last_message'] as String?) ?? '',
      lastUpdated: (r['last_updated'] as String?) ?? '',
      empireId: r['empire_id'] as String?,
      regionId: r['region_id'] as String?,
      teamId: r['team_id'] as String?,
    )).toList();
    if (query.trim().isEmpty) return rooms;
    return rooms.where((r) => r.title.contains(query) || r.lastMessage.contains(query)).toList();
  }

  Future<List<ChatMessage>> getMessagesPage(String roomId, {int limit = 20, int offset = 0}) async {
    final rows = await store.db.query('messages', where: 'room_id = ?', whereArgs: [roomId], orderBy: 'sent_at DESC', limit: limit, offset: offset);
    return rows.reversed.map((r) => ChatMessage(
      id: r['id'] as String,
      roomId: r['room_id'] as String,
      senderId: r['sender_id'] as String,
      senderName: r['sender_name'] as String,
      senderRank: r['sender_rank'] as String,
      body: r['body'] as String,
      sentAt: r['sent_at'] as String,
      reactions: (r['reactions'] as String?) ?? '',
      replyToId: r['reply_to_id'] as String?,
    )).toList();
  }

  Future<void> sendEmperorMessage(String roomId, String text, {String? replyToId}) async {
    final now = DateTime.now().toIso8601String();
    await store.db.insert('messages', {
      'id': 'msg_${DateTime.now().microsecondsSinceEpoch}',
      'room_id': roomId,
      'sender_id': 'emperor',
      'sender_name': 'الإمبراطور',
      'sender_rank': 'الإمبراطور',
      'body': text,
      'sent_at': now,
      'reactions': '',
      'reply_to_id': replyToId,
    });
    await store.db.update('rooms', {'last_message': text, 'last_updated': now}, where: 'id = ?', whereArgs: [roomId]);
    notifyListeners();
  }

  Future<void> addReaction(String messageId, String emoji) async {
    final rows = await store.db.query('messages', where: 'id = ?', whereArgs: [messageId]);
    if (rows.isEmpty) return;
    final cur = (rows.first['reactions'] as String?) ?? '';
    final next = cur.contains(emoji) ? cur : '$cur $emoji'.trim();
    await store.db.update('messages', {'reactions': next}, where: 'id = ?', whereArgs: [messageId]);
    notifyListeners();
  }

  Future<void> triggerQueuedBotReply(String roomId) async {
    if (!isRunning || silenceMode || emperorParticipating) return;
    final key = 'room::$roomId';
    if (!_locks.add(key)) return;
    try {
      final botRows = await store.db.query('bots', where: "is_banned = 0 AND state != 'locked' AND state != 'silent'", limit: 1);
      if (botRows.isEmpty) return;
      final b = botRows.first;
      final bot = EmpireBot(
        id: b['id'] as String,
        name: b['name'] as String,
        avatar: b['avatar'] as String,
        persona: b['persona'] as String,
        rank: b['rank'] as String,
        stars: b['stars'] as int,
        state: BotState.values.firstWhere((e) => e.name == b['state'], orElse: () => BotState.active),
        memorySummary: (b['memory_summary'] as String?) ?? '',
      );
      final roomRows = await store.db.query('rooms', where: 'id = ?', whereArgs: [roomId]);
      if (roomRows.isEmpty) return;
      final rr = roomRows.first;
      final room = EmpireRoom(
        id: rr['id'] as String,
        title: rr['title'] as String,
        type: RoomType.values.firstWhere((e) => e.name == rr['type'], orElse: () => RoomType.teamChat),
        isSecret: (rr['is_secret'] as int) == 1,
        memberCount: 3,
        lastMessage: (rr['last_message'] as String?) ?? '',
        lastUpdated: (rr['last_updated'] as String?) ?? '',
      );
      final recent = await getMessagesPage(roomId, limit: 8);
      final reply = await llm.generateReply(bot: bot, room: room, recentMessages: recent, promptHint: 'تحديث');
      final now = DateTime.now().toIso8601String();
      await store.db.insert('messages', {
        'id': 'msg_${DateTime.now().microsecondsSinceEpoch}',
        'room_id': roomId,
        'sender_id': bot.id,
        'sender_name': '${bot.avatar} ${bot.name}',
        'sender_rank': bot.rank,
        'body': reply,
        'sent_at': now,
        'reactions': '👍',
      });
      await store.db.update('rooms', {'last_message': reply, 'last_updated': now}, where: 'id = ?', whereArgs: [roomId]);
      notifyListeners();
    } finally {
      _locks.remove(key);
    }
  }

  Future<void> createRegion(String name) async {
    final id = 'reg_${DateTime.now().microsecondsSinceEpoch}';
    await store.db.insert('regions', {'id': id, 'empire_id': 'emp_main', 'name': name, 'is_frozen': 0, 'recruitment_open': 1});
    await store.logAudit('REGION', 'الإمبراطور', 'إنشاء إقليم: $name', 'إدارة');
    notifyListeners();
  }

  Future<void> createTeam(String regionId, String name) async {
    final id = 'team_${DateTime.now().microsecondsSinceEpoch}';
    await store.db.insert('teams', {'id': id, 'region_id': regionId, 'name': name, 'is_frozen': 0, 'recruitment_open': 1});
    await store.db.insert('rooms', {
      'id': 'room_$id',
      'title': 'فريق $name',
      'type': RoomType.teamChat.name,
      'is_secret': 0,
      'empire_id': 'emp_main',
      'region_id': regionId,
      'team_id': id,
      'last_message': 'تم إنشاء الفريق',
      'last_updated': DateTime.now().toIso8601String(),
    });
    await store.logAudit('TEAM', 'الإمبراطور', 'إنشاء فريق: $name', 'إدارة');
    notifyListeners();
  }

  Future<List<DbRow>> getRegions() async => store.db.query('regions');
  Future<List<DbRow>> getTeams() async => store.db.query('teams');

  Future<void> createTask(String title, String rank) async {
    await store.db.insert('tasks', {
      'id': 'task_${DateTime.now().microsecondsSinceEpoch}',
      'title': title,
      'required_rank': rank,
      'status': 'PENDING',
      'assigned_bot_id': null,
      'result': '',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    notifyListeners();
  }

  Future<void> lockAndExecuteTask(String taskId, String botId) async {
    if (!_locks.add('task::$taskId')) return;
    try {
      final rows = await store.db.query('tasks', where: 'id = ?', whereArgs: [taskId]);
      if (rows.isEmpty || rows.first['status'] == 'COMPLETED') return;
      final attempts = (rows.first['attempts'] as int) + 1;
      await store.db.update('tasks', {
        'status': 'COMPLETED',
        'assigned_bot_id': botId,
        'result': 'منجز بواسطة $botId',
        'attempts': attempts,
      }, where: 'id = ?', whereArgs: [taskId]);
      await addStars(botId, 10);
      await store.logAudit('TASK', botId, 'إنجاز مهمة $taskId', 'تنفيذ');
      notifyListeners();
    } finally {
      _locks.remove('task::$taskId');
    }
  }

  Future<List<EmpireTask>> getTasks() async {
    final rows = await store.db.query('tasks', orderBy: 'created_at DESC');
    return rows.map((r) => EmpireTask(
      id: r['id'] as String,
      title: r['title'] as String,
      requiredRank: r['required_rank'] as String,
      status: r['status'] as String,
      assignedBotId: r['assigned_bot_id'] as String?,
      result: (r['result'] as String?) ?? '',
      attempts: (r['attempts'] as int?) ?? 0,
    )).toList();
  }

  Future<void> startTournament(String title, String teamA, String teamB, int minutes) async {
    final id = 'tour_${DateTime.now().microsecondsSinceEpoch}';
    await store.db.insert('tournaments', {
      'id': id,
      'title': title,
      'team_a': teamA,
      'team_b': teamB,
      'duration_minutes': minutes,
      'status': 'RUNNING',
      'score_a': 10,
      'score_b': 8,
    });
    await store.logAudit('TOURNAMENT', 'الإمبراطور', 'بدء مسابقة $title ($minutes د)', '$teamA ضد $teamB');
    _tournamentTimer?.cancel();
    _tournamentTimer = Timer(const Duration(seconds: 20), () async {
      await store.db.update('tournaments', {'status': 'FINISHED', 'score_a': 25, 'score_b': 22}, where: 'id = ?', whereArgs: [id]);
      notifyListeners();
    });
    notifyListeners();
  }

  Future<List<TournamentRecord>> getTournaments() async {
    final rows = await store.db.query('tournaments');
    return rows.map((r) => TournamentRecord(
      id: r['id'] as String,
      title: r['title'] as String,
      teamA: r['team_a'] as String,
      teamB: r['team_b'] as String,
      durationMinutes: r['duration_minutes'] as int,
      status: r['status'] as String,
      scoreA: r['score_a'] as int,
      scoreB: r['score_b'] as int,
    )).toList();
  }

  Future<List<EmpireBot>> getBots() async {
    final rows = await store.db.query('bots', orderBy: 'stars DESC');
    return rows.map((b) => EmpireBot(
      id: b['id'] as String,
      name: b['name'] as String,
      avatar: b['avatar'] as String,
      persona: b['persona'] as String,
      rank: b['rank'] as String,
      stars: b['stars'] as int,
      state: BotState.values.firstWhere((e) => e.name == b['state'], orElse: () => BotState.active),
      empireId: b['empire_id'] as String?,
      regionId: b['region_id'] as String?,
      teamId: b['team_id'] as String?,
      isSecretSenateMember: (b['is_secret_senate'] as int) == 1,
    )).toList();
  }

  Future<void> addStars(String botId, int delta) async {
    final rows = await store.db.query('bots', where: 'id = ?', whereArgs: [botId]);
    if (rows.isEmpty) return;
    final next = ((rows.first['stars'] as int) + delta).clamp(0, 999999);
    await store.db.update('bots', {'stars': next}, where: 'id = ?', whereArgs: [botId]);
    notifyListeners();
  }

  Future<void> setBotState(String botId, BotState state) async {
    await store.db.update('bots', {'state': state.name}, where: 'id = ?', whereArgs: [botId]);
    await store.logAudit('BOT', 'الإمبراطور', 'حالة $botId -> ${state.label}', 'تحكم');
    notifyListeners();
  }

  Future<void> issueDecision(String title, String body, String scope) async {
    await store.db.insert('decisions', {
      'id': 'dec_${DateTime.now().microsecondsSinceEpoch}',
      'title': title,
      'body': body,
      'status': DecisionStatus.newDecision.name,
      'target_scope': scope,
      'created_at': DateTime.now().toIso8601String(),
    });
    await store.logAudit('DIWAN', 'الإمبراطور', 'قرار: $title', scope);
    notifyListeners();
  }

  Future<void> setDecisionStatus(String id, DecisionStatus status) async {
    await store.db.update('decisions', {'status': status.name}, where: 'id = ?', whereArgs: [id]);
    await store.logAudit('DIWAN', 'الإمبراطور', 'تحديث قرار $id -> ${status.label}', 'متابعة');
    notifyListeners();
  }

  Future<List<ImperialDecision>> getDecisions() async {
    final rows = await store.db.query('decisions', orderBy: 'created_at DESC');
    return rows.map((r) => ImperialDecision(
      id: r['id'] as String,
      title: r['title'] as String,
      body: r['body'] as String,
      status: DecisionStatus.values.firstWhere((e) => e.name == r['status'], orElse: () => DecisionStatus.newDecision),
      targetScope: r['target_scope'] as String,
      createdAt: r['created_at'] as String,
    )).toList();
  }

  Future<void> addLaw(String title, String body) async {
    final existing = await store.db.query('laws', where: 'title = ?', orderBy: 'version DESC', limit: 1);
    final ver = existing.isEmpty ? 1 : (existing.first['version'] as int) + 1;
    await store.db.insert('laws', {
      'id': 'law_${DateTime.now().microsecondsSinceEpoch}',
      'version': ver,
      'title': title,
      'body': body,
      'is_active': 1,
      'effective_from': DateTime.now().toIso8601String(),
    });
    await store.logAudit('LAW', 'الإمبراطور', 'قانون v$ver: $title', 'تشريع');
    notifyListeners();
  }

  Future<List<EmpireLaw>> getLaws() async {
    final rows = await store.db.query('laws', orderBy: 'effective_from DESC');
    return rows.map((r) => EmpireLaw(
      id: r['id'] as String,
      version: r['version'] as int,
      title: r['title'] as String,
      body: r['body'] as String,
      isActive: (r['is_active'] as int) == 1,
      effectiveFrom: r['effective_from'] as String,
    )).toList();
  }

  Future<List<ViolationRecord>> getViolations() async {
    final rows = await store.db.query('violations', orderBy: 'occurred_at DESC');
    return rows.map((r) => ViolationRecord(
      id: r['id'] as String,
      botId: r['bot_id'] as String,
      lawId: r['law_id'] as String,
      lawVersion: r['law_version'] as int,
      description: r['description'] as String,
      penalty: r['penalty'] as String,
      occurredAt: r['occurred_at'] as String,
    )).toList();
  }

  Future<List<AuditEvent>> getAuditLog() async {
    final rows = await store.db.query('audit_log', orderBy: 'id DESC', limit: 150);
    return rows.map((r) => AuditEvent(
      id: r['id'] as int,
      category: r['category'] as String,
      actor: r['actor'] as String,
      action: r['action'] as String,
      reason: r['reason'] as String,
      createdAt: r['created_at'] as String,
    )).toList();
  }
}

class HymnexEmpiresApp extends StatelessWidget {
  final WorldEngine engine;
  const HymnexEmpiresApp({super.key, required this.engine});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'H Y M N E X EMPIRES',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
      home: HomeChatsScreen(engine: engine),
    );
  }
}

class HomeChatsScreen extends StatefulWidget {
  final WorldEngine engine;
  const HomeChatsScreen({super.key, required this.engine});

  @override
  State<HomeChatsScreen> createState() => _HomeChatsScreenState();
}

class _HomeChatsScreenState extends State<HomeChatsScreen> {
  String _q = '';

  @override
  void initState() {
    super.initState();
    widget.engine.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.engine.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final e = widget.engine;
    return Scaffold(
      drawer: _DrawerNav(engine: e),
      appBar: AppBar(
        title: const Text('الإمبراطوريات'),
        actions: [
          IconButton(icon: const Icon(Icons.notifications_active_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AuditScreen(engine: e)))),
          FilledButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CommandCenterScreen(engine: e))), icon: const Icon(Icons.tune, size: 18), label: const Text('الأزرار')),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث في الغرف...', border: OutlineInputBorder()), onChanged: (v) => setState(() => _q = v)),
          ),
          Expanded(
            child: FutureBuilder<List<EmpireRoom>>(
              future: e.getRooms(query: _q),
              builder: (_, snap) {
                final rooms = snap.data ?? [];
                return ListView.separated(
                  itemCount: rooms.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final r = rooms[i];
                    return ListTile(
                      leading: CircleAvatar(child: Icon(r.isSecret ? Icons.lock : Icons.forum)),
                      title: Text(r.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(r.lastMessage, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Text('${r.memberCount}'),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RoomChatScreen(engine: e, room: r))),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawerNav extends StatelessWidget {
  final WorldEngine engine;
  const _DrawerNav({required this.engine});

  @override
  Widget build(BuildContext context) {
    final labels = [
      '1. إمبراطوريتي',
      '2. الإمبراطوريات الأخرى',
      '3. مجلس النواب والمستشارون',
      '4. مجلس الشيوخ السري',
      '5. الديوان الإمبراطوري للقرارات',
      '6. الأقاليم',
      '7. الفرق',
      '8. مجموعات التسويق',
      '9. مركز القيادة',
      '10. الإحصائيات والتصنيفات',
      '11. الإعدادات',
    ];
    return Drawer(
      child: ListView(
        children: [
          DrawerHeader(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('H Y M N E X EMPIRES', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)), const SizedBox(height: 6), Text(engine.isRunning ? 'الحالة: يعمل' : 'الحالة: متوقف')])),
          ...labels.asMap().entries.map((entry) => ListTile(
                title: Text(entry.value),
                onTap: () {
                  Navigator.pop(context);
                  if (entry.key == 9) {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => BotsScreen(engine: engine)));
                  } else if (entry.key == 4) {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => RecordsScreen(engine: engine)));
                  } else {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => CommandCenterScreen(engine: engine)));
                  }
                },
              )),
        ],
      ),
    );
  }
}

class RoomChatScreen extends StatefulWidget {
  final WorldEngine engine;
  final EmpireRoom room;
  const RoomChatScreen({super.key, required this.engine, required this.room});

  @override
  State<RoomChatScreen> createState() => _RoomChatScreenState();
}

class _RoomChatScreenState extends State<RoomChatScreen> {
  final _ctrl = TextEditingController();
  int _limit = 20;

  @override
  void initState() {
    super.initState();
    widget.engine.setActiveRoom(widget.room.id);
    widget.engine.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.engine.setActiveRoom(null);
    widget.engine.removeListener(_refresh);
    _ctrl.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final e = widget.engine;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.room.title),
        actions: [
          IconButton(icon: const Icon(Icons.login), tooltip: 'دخول الفريق', onPressed: () => e.enterTeamAsEmperor(widget.room.id)),
          IconButton(icon: const Icon(Icons.record_voice_over), tooltip: 'اسمح بالكلام', onPressed: () => e.allowSpeechInTeam(widget.room.id)),
          IconButton(icon: const Icon(Icons.smart_toy), tooltip: 'دور بوت', onPressed: () => e.triggerQueuedBotReply(widget.room.id)),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: FutureBuilder<List<ChatMessage>>(
              future: e.getMessagesPage(widget.room.id, limit: _limit),
              builder: (_, snap) {
                final msgs = snap.data ?? [];
                return ListView.builder(
                  padding: const EdgeInsets.all(10),
                  itemCount: msgs.length + 1,
                  itemBuilder: (_, i) {
                    if (i == 0) return TextButton(onPressed: () => setState(() => _limit += 20), child: const Text('تحميل رسائل أقدم'));
                    final m = msgs[i - 1];
                    return Card(child: ListTile(title: Text('${m.senderName} • ${m.senderRank}'), subtitle: Text('${m.body}\n${m.reactions}'), onLongPress: () => e.addReaction(m.id, '❤️')));
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Row(
              children: [
                Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: TextField(controller: _ctrl))),
                IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: () async {
                    final t = _ctrl.text.trim();
                    if (t.isEmpty) return;
                    _ctrl.clear();
                    await e.sendEmperorMessage(widget.room.id, t);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CommandCenterScreen extends StatelessWidget {
  final WorldEngine engine;
  const CommandCenterScreen({super.key, required this.engine});

  @override
  Widget build(BuildContext context) {
    final decCtrl = TextEditingController();
    final lawCtrl = TextEditingController();
    final violCtrl = TextEditingController();
    final regCtrl = TextEditingController();
    final teamCtrl = TextEditingController();
    final taskCtrl = TextEditingController();

    return Scaffold(
      appBar: AppBar(title: const Text('مركز القيادة — الأزرار')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          SwitchListTile(title: const Text('تشغيل / إيقاف العالم'), value: engine.isRunning, onChanged: (_) => engine.toggleWorld()),
          SwitchListTile(title: const Text('إعلان الطوارئ'), value: engine.emergencyMode, onChanged: (v) => engine.setEmergency(v)),
          SwitchListTile(title: const Text('فتح / إغلاق التجنيد'), value: engine.recruitmentOpen, onChanged: (v) => engine.setRecruitment(v)),
          SwitchListTile(title: const Text('وضع الصمت'), value: engine.silenceMode, onChanged: (v) => engine.setSilence(v)),
          SwitchListTile(title: const Text('مشاركة الإمبراطور'), value: engine.emperorParticipating, onChanged: (v) => engine.setEmperorParticipating(v)),
          DropdownButtonFormField<ActivitySpeed>(
            value: engine.speed,
            decoration: const InputDecoration(labelText: 'سرعة النشاط'),
            items: ActivitySpeed.values.map((s) => DropdownMenuItem(value: s, child: Text(s.label))).toList(),
            onChanged: (s) {
              if (s != null) engine.setSpeed(s);
            },
          ),
          const Divider(height: 20),
          Wrap(
            spacing: 8,
            children: [5, 15, 30, 60].map((m) => ActionChip(
              label: Text('مسابقة $m د'),
              onPressed: () async {
                await engine.startTournament('بطولة الفرق', 'الفرسان', 'التنين', m);
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('بدأت مسابقة $m دقيقة')));
              },
            )).toList(),
          ),
          const SizedBox(height: 12),
          TextField(controller: regCtrl, decoration: const InputDecoration(labelText: 'إنشاء إقليم جديد', border: OutlineInputBorder())),
          const SizedBox(height: 6),
          OutlinedButton(onPressed: () async { if (regCtrl.text.trim().isEmpty) return; await engine.createRegion(regCtrl.text.trim()); regCtrl.clear(); }, child: const Text('إضافة إقليم')),
          const SizedBox(height: 10),
          TextField(controller: teamCtrl, decoration: const InputDecoration(labelText: 'إنشاء فريق في المماليك', border: OutlineInputBorder())),
          const SizedBox(height: 6),
          OutlinedButton(onPressed: () async { if (teamCtrl.text.trim().isEmpty) return; await engine.createTeam('reg_mamalik', teamCtrl.text.trim()); teamCtrl.clear(); }, child: const Text('إضافة فريق')),
          const SizedBox(height: 10),
          TextField(controller: taskCtrl, decoration: const InputDecoration(labelText: 'مهمة جديدة', border: OutlineInputBorder())),
          const SizedBox(height: 6),
          OutlinedButton(onPressed: () async { if (taskCtrl.text.trim().isEmpty) return; await engine.createTask(taskCtrl.text.trim(), 'عضو متميز'); taskCtrl.clear(); }, child: const Text('إضافة مهمة')),
          const SizedBox(height: 10),
          TextField(controller: decCtrl, decoration: const InputDecoration(labelText: 'قرار إمبراطوري جديد', border: OutlineInputBorder())),
          const SizedBox(height: 6),
          FilledButton(onPressed: () async { if (decCtrl.text.trim().isEmpty) return; await engine.issueDecision(decCtrl.text.trim(), 'تنفيذ', 'الإمبراطورية'); decCtrl.clear(); }, child: const Text('إصدار القرار')),
          const SizedBox(height: 10),
          TextField(controller: lawCtrl, decoration: const InputDecoration(labelText: 'قانون جديد', border: OutlineInputBorder())),
          const SizedBox(height: 6),
          OutlinedButton(onPressed: () async { if (lawCtrl.text.trim().isEmpty) return; await engine.addLaw(lawCtrl.text.trim(), 'نص القانون'); lawCtrl.clear(); }, child: const Text('حفظ القانون')),
          const SizedBox(height: 10),
          TextField(controller: violCtrl, decoration: const InputDecoration(labelText: 'مخالفة على bot_1', border: OutlineInputBorder())),
          const SizedBox(height: 6),
          OutlinedButton(onPressed: () async { if (violCtrl.text.trim().isEmpty) return; final msg = await engine.store.recordViolation('bot_1', violCtrl.text.trim(), 'إنذار'); violCtrl.clear(); if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg))); }, child: const Text('تسجيل مخالفة')),
          const Divider(height: 20),
          ListTile(title: const Text('الأعضاء والمقاعد الفريدة'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BotsScreen(engine: engine)))),
          ListTile(title: const Text('المهام والقرارات والقوانين والمخالفات والمسابقات'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RecordsScreen(engine: engine)))),
          ListTile(title: const Text('سجل التدقيق'), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AuditScreen(engine: engine)))),
          ListTile(
            title: const Text('تصدير نسخة احتياطية JSON'),
            onTap: () async {
              final path = await engine.store.exportBackupJson();
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('حُفظ: $path')));
            },
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white),
            icon: const Icon(Icons.delete_forever),
            label: const Text('إعادة ضبط البيانات بالكامل'),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('تأكيد إعادة الضبط'),
                  content: const Text('سيتم حذف جميع البيانات والعودة للحالة الأولية.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
                    FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأكيد')),
                  ],
                ),
              );
              if (ok == true) {
                await engine.store.wipeAllData();
                await engine.restoreState();
              }
            },
          ),
        ],
      ),
    );
  }
}

class BotsScreen extends StatelessWidget {
  final WorldEngine engine;
  const BotsScreen({super.key, required this.engine});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الأعضاء والمقاعد الفريدة')),
      body: FutureBuilder<List<EmpireBot>>(
        future: engine.getBots(),
        builder: (_, snap) {
          final bots = snap.data ?? [];
          return ListView.builder(
            itemCount: bots.length,
            itemBuilder: (_, i) {
              final b = bots[i];
              return ListTile(
                leading: Text(b.avatar, style: const TextStyle(fontSize: 24)),
                title: Text('${b.name} — ${b.rank} (${b.stars}★)'),
                subtitle: Text('الحالة: ${b.state.label}'),
                trailing: Wrap(
                  spacing: 2,
                  children: [
                    IconButton(icon: const Icon(Icons.star), onPressed: () => engine.addStars(b.id, 15)),
                    IconButton(icon: const Icon(Icons.lock_clock), onPressed: () => engine.setBotState(b.id, b.state == BotState.locked ? BotState.active : BotState.locked)),
                    IconButton(
                      icon: const Icon(Icons.workspace_premium),
                      onPressed: () async {
                        final res = await engine.store.assignUniqueSeat('ADVISOR_2', 'emp_main', b.id, 'مستشار 2');
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res)));
                      },
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class RecordsScreen extends StatelessWidget {
  final WorldEngine engine;
  const RecordsScreen({super.key, required this.engine});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('السجلات والأنظمة'),
          bottom: const TabBar(isScrollable: true, tabs: [
            Tab(text: 'المهام'),
            Tab(text: 'القرارات'),
            Tab(text: 'القوانين'),
            Tab(text: 'المخالفات'),
            Tab(text: 'المسابقات'),
          ]),
        ),
        body: TabBarView(
          children: [
            FutureBuilder<List<EmpireTask>>(
              future: engine.getTasks(),
              builder: (_, s) => ListView(
                children: (s.data ?? []).map((t) => ListTile(
                  title: Text(t.title),
                  subtitle: Text('${t.status} • محاولات: ${t.attempts} • ${t.result}'),
                  trailing: t.status == 'COMPLETED' ? null : IconButton(icon: const Icon(Icons.play_arrow), onPressed: () => engine.lockAndExecuteTask(t.id, 'bot_1')),
                )).toList(),
              ),
            ),
            FutureBuilder<List<ImperialDecision>>(
              future: engine.getDecisions(),
              builder: (_, s) => ListView(
                children: (s.data ?? []).map((d) => ListTile(
                  title: Text(d.title),
                  subtitle: Text('${d.status.label} • ${d.targetScope}'),
                  trailing: IconButton(icon: const Icon(Icons.check), onPressed: () => engine.setDecisionStatus(d.id, DecisionStatus.completed)),
                )).toList(),
              ),
            ),
            FutureBuilder<List<EmpireLaw>>(
              future: engine.getLaws(),
              builder: (_, s) => ListView(children: (s.data ?? []).map((l) => ListTile(title: Text('${l.title} (v${l.version})'), subtitle: Text(l.body))).toList()),
            ),
            FutureBuilder<List<ViolationRecord>>(
              future: engine.getViolations(),
              builder: (_, s) => ListView(children: (s.data ?? []).map((v) => ListTile(title: Text('بوت ${v.botId} — ${v.penalty}'), subtitle: Text('${v.description} (v${v.lawVersion})'))).toList()),
            ),
            FutureBuilder<List<TournamentRecord>>(
              future: engine.getTournaments(),
              builder: (_, s) => ListView(children: (s.data ?? []).map((t) => ListTile(title: Text('${t.title}: ${t.teamA} vs ${t.teamB}'), subtitle: Text('${t.status} • ${t.scoreA} - ${t.scoreB} (${t.durationMinutes} د)'))).toList()),
            ),
          ],
        ),
      ),
    );
  }
}

class AuditScreen extends StatelessWidget {
  final WorldEngine engine;
  const AuditScreen({super.key, required this.engine});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('جرس الإمبراطور وسجل التدقيق')),
      body: FutureBuilder<List<AuditEvent>>(
        future: engine.getAuditLog(),
        builder: (_, s) => ListView.builder(
          itemCount: (s.data ?? []).length,
          itemBuilder: (_, i) {
            final ev = s.data![i];
            return ListTile(title: Text('[${ev.category}] ${ev.action}'), subtitle: Text('${ev.actor} • ${ev.reason}\n${ev.createdAt}'));
          },
        ),
      ),
    );
  }
}