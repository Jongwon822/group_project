/*
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
*/

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:group_project/data/network.dart';


//혹시 db파일 열어보고싶으면 VS Code에 SQLite Viewer 설치하면됨
//editing screen에서 자소서 저장하면 resumes 테이블에 추가됨

class ResumeDatabase {
  /*
  static Future<Database> open() async {
    // Windows와 Android에서 같은 SQLite 실행 방식을 사용한다.
    sqfliteFfiInit();

    // 앱 전용 폴더에 저장할 DB 파일의 경로를 정한다.
    final directory = await getApplicationSupportDirectory();
    final dbPath = p.join(directory.path, 'resume.db');

    print(dbPath); //자소서 저장하면 db저장경로 출력

    return databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,

        // DB를 열 때 외래키 제약을 적용한다.
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),

        // DB 파일을 처음 만들 때 테이블 세 개를 생성한다.
        onCreate: (db, version) async {
          // 1. 자소서
          await db.execute('''
            CREATE TABLE resumes (
              id INTEGER PRIMARY KEY,
              user_id TEXT NOT NULL,
              title TEXT NOT NULL,
              job TEXT,
              original_text TEXT NOT NULL,
              edited_text TEXT NOT NULL,
              UNIQUE (user_id, title)
            )
          ''');

          // 2. 면접 회차. resume_id로 자소서와 연결한다.
          // created_at에는 생성 시각을 밀리초 단위 정수로 저장한다.
          await db.execute('''
            CREATE TABLE interview_sessions (
              id INTEGER PRIMARY KEY,
              resume_id INTEGER NOT NULL,
              created_at INTEGER NOT NULL,
              FOREIGN KEY (resume_id) REFERENCES resumes (id)
            )
          ''');

          // 3. 피드백 기록. 같은 회차에서는 질문 번호가 겹칠 수 없다.
          await db.execute('''
            CREATE TABLE feedback_records (
              session_id INTEGER NOT NULL,
              question_no INTEGER NOT NULL CHECK (question_no >= 1),
              question TEXT NOT NULL,
              answer TEXT NOT NULL,
              feedback TEXT NOT NULL,
              PRIMARY KEY (session_id, question_no),
              FOREIGN KEY (session_id) REFERENCES interview_sessions (id)
            )
          ''');
        },
      ),
    );
  }

  // 기존 자소서를 갱신하면 true, 새로 저장하면 false를 반환한다.
  static Future<bool> saveResume({
    required String userId,
    required String title,
    required String? job,
    required String originalText,
    required String editedText,
  }) async {
    final db = await open();

    final values = <String, Object?>{
      'job': job,
      'original_text': originalText,
      'edited_text': editedText,
    };

    // 갱신 시도와 필요할 때의 삽입을 한 트랜잭션으로 처리한다.
    return db.transaction((txn) async {
      // 현재 사용자와 저장 제목이 모두 일치하는 행을 갱신한다.
      final updated = await txn.update(
        'resumes', // 갱신할 테이블
        values, // 바꿀 열과 새 값
        where: 'user_id = ? AND title = ?',
        whereArgs: [userId, title],
      );

      if (updated > 0) return true;

      // 갱신된 행이 없으면 새 자소서를 추가한다.
      await txn.insert('resumes', {
        'user_id': userId,
        'title': title,
        ...values,
      });

      return false;
    });
  }

  //feedback_screen에서 조회
  //자소서 목록과 각 자소서에 저장된 면접 회차 수를 함께 가져온다.
  static Future<List<Map<String, Object?>>> getResumes(String userId) async {
    final db = await open();

    return db.rawQuery('''
      SELECT r.id, r.title, r.job,
             (SELECT COUNT(*)
              FROM interview_sessions s
              WHERE s.resume_id = r.id) AS interview_count
      FROM resumes r
      WHERE r.user_id = ?
      ORDER BY r.id DESC
    ''', [userId]);
  }

  // 선택한 자소서에 면접 회차를 만들고 답변을 함께 저장한다.
  static Future<void> saveInterviewSession(
    String userId,
    int resumeId,
    List<Map<String, Object?>> records,
  ) async {
    final db = await open();

    await db.transaction((txn) async {
      final resumes = await txn.query(
        'resumes',
        columns: ['id'],
        where: 'id = ? AND user_id = ?',
        whereArgs: [resumeId, userId],
      );

      if (resumes.isEmpty) {
        throw StateError('선택한 자소서를 찾을 수 없습니다.');
      }

      final sessionId = await txn.insert('interview_sessions', {
        'resume_id': resumeId,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });

      for (final record in records) {
        await txn.insert('feedback_records', {
          ...record,
          'session_id': sessionId,
        });
      }
    });
  }

  //로그인한 사용자가 선택한 자소서의 면접 기록을 불러온ㄷ
  static Future<List<Map<String, Object?>>> getInterviewHistory(
    String userId,
    int resumeId,
  ) async {
    final db = await open();

    return db.rawQuery('''
    SELECT s.id AS session_id, s.created_at, f.question_no,
           f.question, f.answer, f.feedback
    FROM interview_sessions s
    JOIN resumes r ON r.id = s.resume_id
    JOIN feedback_records f ON f.session_id = s.id
    WHERE r.user_id = ? AND r.id = ?
    ORDER BY s.created_at DESC, s.id DESC, f.question_no ASC
  ''', [userId, resumeId]);
  }
  */
  // Firestore의 연결 및 응답 오류를 팀의 공통 네트워크 메시지로 전달한다.
  static Future<T> _runFirestore<T>(Future<T> Function() request) async {
    try {
      return await Network.run(request);
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }

  // 같은 제목의 자소서를 갱신하면 true, 새로 저장하면 false를 반환한다.
  static Future<bool> saveResumeToFirestore({
    required String userId,
    required String title,
    required String? job,
    required String originalText,
    required String editedText,
  }) {
    final db = fs.FirebaseFirestore.instance;
    final owner = db.collection('resumeOwners').doc(userId);
    final resumes = owner.collection('resumes');

    final values = <String, Object?>{
      'job': job,
      'original_text': originalText,
      'edited_text': editedText,
    };

    return _runFirestore(() => db.runTransaction<bool>((txn) async {
      // 동시에 새 자소서를 저장하면 같은 제목이 있는지 다시 확인한다.
      await txn.get(owner);

      final existing = await resumes
          .where('title', isEqualTo: title)
          .limit(1)
          .get(const fs.GetOptions(source: fs.Source.server));

      // 같은 제목이면 첨삭 내용과 직무를 갱신한다.
      if (existing.docs.isNotEmpty) {
        txn.update(existing.docs.first.reference, values);
        return true;
      }

      // 같은 제목이 없으면 자동 ID로 새 자소서를 저장한다.
      txn.set(resumes.doc(), {
        'title': title,
        ...values,
        'created_at': fs.FieldValue.serverTimestamp(),
        'interview_count': 0,
      });
      txn.set(
        owner,
        {'resume_write_version': fs.FieldValue.increment(1)},
        fs.SetOptions(merge: true),
      );

      return false;
    }));
  }

  // 로그인한 사용자가 Firestore에 저장한 자소서 목록을 불러온다.
  static Future<List<Map<String, Object?>>> getResumesFromFirestore(
      String userId,
      ) async {
    final db = fs.FirebaseFirestore.instance;
    final snapshot = await _runFirestore(() => db
        .collection('resumeOwners')
        .doc(userId)
        .collection('resumes')
        .orderBy('created_at', descending: true)
        .get(const fs.GetOptions(source: fs.Source.server)));

    return [
      for (final doc in snapshot.docs)
        {
          'id': doc.id,
          'title': doc.data()['title'],
          'job': doc.data()['job'],
          'interview_count': doc.data()['interview_count'] ?? 0,
        },
    ];
  }

  // 사용자 ID와 자소서 ID로 해당 자소서의 Firestore 문서 참조를 만든다.
  static fs.DocumentReference<Map<String, dynamic>> _resumeRef(
      String userId,
      String resumeId,
      ) {
    return fs.FirebaseFirestore.instance
        .collection('resumeOwners')
        .doc(userId)
        .collection('resumes')
        .doc(resumeId);
  }

  // 면접 질문을 만들 때 선택한 자소서의 원문을 불러온다.
  static Future<String> getResumeOriginalTextFromFirestore(
      String userId,
      String resumeId,
      ) async {
    final doc = await _runFirestore(
          () => _resumeRef(userId, resumeId)
          .get(const fs.GetOptions(source: fs.Source.server)),
    );

    final originalText = doc.data()?['original_text'] as String?;
    if (originalText == null || originalText.trim().isEmpty) {
      throw StateError('저장된 자소서 원문이 없어요.');
    }

    return originalText.trim();
  }

// 연습을 시작할 때 그 회차의 ID를 한 번 만든다.
  static String newInterviewSessionId(String userId, String resumeId) =>
      _resumeRef(userId, resumeId).collection('interviews').doc().id;

// 면접 기록을 저장하고 횟수를 1 늘린다. 이미 저장된 회차면 건너뛴다.
  static Future<void> saveInterviewSessionToFirestore(
      String userId,
      String resumeId,
      List<Map<String, Object?>> records, {
        required String sessionId,
      }) async {
    final db = fs.FirebaseFirestore.instance;
    final resume = _resumeRef(userId, resumeId);
    final session = resume.collection('interviews').doc(sessionId);

    await _runFirestore(() => db.runTransaction<void>((txn) async {
      final existing = await txn.get(session);
      if (existing.exists) return;

      txn.set(session, {
        'created_at': fs.FieldValue.serverTimestamp(),
        'records': records,
      });
      txn.update(resume, {
        'interview_count': fs.FieldValue.increment(1),
      });
    }));
  }

  // 선택한 자소서의 지난 면접 기록을 최신순으로 불러온다.
  static Future<List<Map<String, Object?>>> getInterviewHistoryFromFirestore(
      String userId,
      String resumeId,
      ) async {
    final snapshot = await _runFirestore(() => _resumeRef(userId, resumeId)
        .collection('interviews')
        .orderBy('created_at', descending: true)
        .get(const fs.GetOptions(source: fs.Source.server)));

    final history = <Map<String, Object?>>[];

    // 질문별 기록에 회차 ID와 연습 시각을 붙인다.
    for (final doc in snapshot.docs) {
      final data = doc.data();
      final createdAt = (data['created_at'] as fs.Timestamp)
          .millisecondsSinceEpoch;
      final records = data['records'] as List<dynamic>;

      for (final record in records) {
        history.add({
          ...Map<String, Object?>.from(record as Map),
          'session_id': doc.id,
          'created_at': createdAt,
        });
      }
    }

    return history;
  }
}
