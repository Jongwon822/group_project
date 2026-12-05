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
      String userId,{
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
          'job': doc.data()['job'],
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

  // 면접 질문을 만들 때 선택한 자소서의 원문을 불러온다.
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
