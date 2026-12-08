import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:group_project/data/network.dart';
import 'package:group_project/data/job_presets.dart';

/*
자소서·면접 기록 데이터베이스 구조 — ResumeDatabase

Firestore 문서 경로
  자소서: resumeOwners/{userId}/resumes/{resumeId}
  면접 회차: 자소서 문서 아래의 interviews/{sessionId}

1. 공통 Firestore 처리
   _runFirestore() — 네트워크 요청 실행 및 연결 오류 변환
   _resumeRef() — 사용자 ID와 자소서 ID로 자소서 문서 참조 생성

2. 자소서 관리
   saveResumeToFirestore() — 새 자소서 저장 또는 같은 제목의 자소서 갱신
   getResumesFromFirestore() — 저장한 자소서 목록을 최신순으로 조회
   getResumeFromFirestore() — 자소서 한 건의 전체 데이터 조회
   getResumeOriginalTextFromFirestore() — 면접 질문 생성에 사용할 원문 조회
   deleteResumeFromFirestore() — 자소서와 연결된 면접 기록 함께 삭제

3. 면접 기록 관리
   newInterviewSessionId() — 면접 연습 시작 시 회차 ID 생성
   saveInterviewSessionToFirestore() — 회차 저장 및 연습 횟수 증가
   getInterviewHistoryFromFirestore() — 회차별 기록을 질문 단위로 변환해 반환
   deleteInterviewSessionFromFirestore() — 회차 전체 삭제 및 연습 횟수 갱신
*/

//AI 사용 코드

// 자소서 저장 결과와 확인창 종류
enum ResumeSaveResult {
  created,
  replaced,
  needsReplacementConfirmation,
}

class ResumeDatabase {
  // Firestore 연결 오류를 앱의 공통 네트워크 오류로 변환한다.
  static Future<T> _runFirestore<T>(
      Future<T> Function() request, {
        bool waitForCommit = false,
      }) async {
    try {
      if (!waitForCommit) return await Network.run(request);

      // 자소서 저장은 Firestore가 트랜잭션 결과를 반환할 때까지 기다린다.
      if (!await Network.isOnline()) throw Network.offline;
      return await request();
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }

  // 사용자 ID와 자소서 ID로 해당 자소서의 문서 참조를 만든다.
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

  // 신규 저장, 기존 문서 교체, 교체 확인 필요 여부를 결과로 반환한다.
  static Future<ResumeSaveResult> saveResumeToFirestore({
    required String userId,
    required String title,
    required String? job,
    required String originalText,
    required String editedText,
    bool allowOverwrite = false,
  }) {
    final db = fs.FirebaseFirestore.instance;
    final owner = db.collection('resumeOwners').doc(userId);
    final resumes = owner.collection('resumes');

    final values = <String, Object?>{
      'job': jobDisplayName(job),
      'original_text': originalText,
      'edited_text': editedText,
    };

    return _runFirestore(() => db.runTransaction<ResumeSaveResult>((txn) async {
      // 동시 저장으로 소유자 문서가 바뀌면 제목 조회부터 재시도하도록 먼저 읽는다.
      await txn.get(owner);

      final existing = await resumes
          .where('title', isEqualTo: title)
          .limit(1)
          .get(const fs.GetOptions(source: fs.Source.server));

      // 같은 제목이면 덮어쓰기 확인 후 직무, 원문, 첨삭 결과를 갱신한다.
      final resume =
      existing.docs.isEmpty ? null : existing.docs.first.reference;
      final saved = resume == null ? null : (await txn.get(resume)).data();

      if (resume != null && saved != null) {
        if (!allowOverwrite) {
          return ResumeSaveResult.needsReplacementConfirmation;
        }

        // 면접 기록 삭제와 저장 날짜 갱신을 한 트랜잭션으로 처리
        final interviews = await resume.collection('interviews').get(
          const fs.GetOptions(source: fs.Source.server),
        );

        for (final interview in interviews.docs) {
          txn.delete(interview.reference);
        }

        txn.update(resume, {
          ...values,
          'interview_count': 0,
          'created_at': fs.FieldValue.serverTimestamp(),
        });

        return ResumeSaveResult.replaced;
      }

      // 새 문서에 최초 저장 시각을 기록하고 연습 횟수를 0으로 설정한다.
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

      return ResumeSaveResult.created;
    }), waitForCommit: true);
  }

  // 사용자의 자소서 목록을 최초 저장 시각 기준으로 최신순 조회한다.
  static Future<List<Map<String, Object?>>> getResumesFromFirestore(
      String userId, {
        bool includeContent = false,
      }) async {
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
          'job': jobDisplayName(doc.data()['job'] as String?),
          'interview_count': doc.data()['interview_count'] ?? 0,
          if (includeContent) ...{
            'original_text': doc.data()['original_text'],
            'edited_text': doc.data()['edited_text'],
            'created_at': (doc.data()['created_at'] as fs.Timestamp?)
                ?.millisecondsSinceEpoch,
          },
        },
    ];
  }

  // 선택한 자소서 문서의 전체 데이터를 조회한다.
  static Future<Map<String, dynamic>?> getResumeFromFirestore(
      String userId,
      String resumeId,
      ) async {
    final doc = await _runFirestore(
          () => _resumeRef(userId, resumeId).get(
        const fs.GetOptions(source: fs.Source.server),
      ),
    );
    return doc.data();
  }

  // 면접 질문 생성에 사용할 원문을 가져오고, 원문이 비어 있으면 오류를 발생시킨다.
  static Future<String> getResumeOriginalTextFromFirestore(
      String userId,
      String resumeId,
      ) async {
    final saved = await getResumeFromFirestore(userId, resumeId);
    final originalText = saved?['original_text'] as String?;

    if (originalText == null || originalText.trim().isEmpty) {
      throw StateError('저장된 자소서 원문이 없어요.');
    }

    return originalText.trim();
  }

  // 자소서와 그 아래에 저장된 면접 회차를 한 트랜잭션에서 삭제한다.
  static Future<void> deleteResumeFromFirestore(
      String userId,
      String resumeId,
      ) {
    final db = fs.FirebaseFirestore.instance;
    final resume = _resumeRef(userId, resumeId);

    return _runFirestore(() => db.runTransaction<void>((txn) async {
      final saved = await txn.get(resume);
      if (!saved.exists) return;

      final interviews = await resume.collection('interviews').get(
        const fs.GetOptions(source: fs.Source.server),
      );

      for (final interview in interviews.docs) {
        txn.delete(interview.reference);
      }
      txn.delete(resume);
    }));
  }

  // 면접 연습을 시작할 때 사용할 회차 ID를 생성한다.
  static String newInterviewSessionId(String userId, String resumeId) =>
      _resumeRef(userId, resumeId).collection('interviews').doc().id;

  // 면접 회차를 저장하고 자소서의 연습 횟수를 하나 늘린다.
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
      // 같은 회차가 이미 저장되어 있으면 그대로 종료한다.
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

  // 선택한 자소서의 면접 기록을 최신 회차부터 조회한다.
  static Future<List<Map<String, Object?>>> getInterviewHistoryFromFirestore(
      String userId,
      String resumeId,
      ) async {
    final snapshot = await _runFirestore(() => _resumeRef(userId, resumeId)
        .collection('interviews')
        .orderBy('created_at', descending: true)
        .get(const fs.GetOptions(source: fs.Source.server)));

    final history = <Map<String, Object?>>[];

    // 화면에서 같은 회차끼리 묶을 수 있도록 질문별 기록에 회차 ID와 시각을 붙인다.
    for (final doc in snapshot.docs) {
      final data = doc.data();
      final createdAt =
          (data['created_at'] as fs.Timestamp).millisecondsSinceEpoch;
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

  // 면접 회차를 삭제하고 갱신된 연습 횟수를 반환한다.
  static Future<int> deleteInterviewSessionFromFirestore(
      String userId,
      String resumeId,
      String sessionId,
      ) {
    final db = fs.FirebaseFirestore.instance;
    final resume = _resumeRef(userId, resumeId);
    final session = resume.collection('interviews').doc(sessionId);

    return _runFirestore(() => db.runTransaction<int>((txn) async {
      final savedResume = await txn.get(resume);
      if (!savedResume.exists) return 0;

      final count = savedResume.data()?['interview_count'] as int? ?? 0;
      final savedSession = await txn.get(session);

      // 이미 삭제된 회차라면 현재 연습 횟수를 그대로 반환한다.
      if (!savedSession.exists) return count;

      final nextCount = count > 0 ? count - 1 : 0;
      txn.delete(session);
      txn.update(resume, {'interview_count': nextCount});
      return nextCount;
    }));
  }
}