import 'dart:developer';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:group_project/data/network.dart';
import 'user_data.dart';
import 'dart:convert';
import 'open_router.dart';

class CertificationRecommendationService {
  // Firestore 전체 자격증 저장 문서 (certifications/all)
  static final CollectionReference<Map<String, dynamic>> _certsCollectionRef =
  FirebaseFirestore.instance.collection('certifications');

  static const String _legacyAllDocId = 'all';

  static String? _lastPrunedSessionId;

  // 자격증 ID를 Firestore 문서 ID 규칙에 맞게 안전하게 변환
  static String _toDocId(String rawId) {
    final sanitized = rawId.trim().replaceAll('/', '_');
    if (sanitized.isEmpty ||
        sanitized == '.' ||
        sanitized == '..' ||
        sanitized == _legacyAllDocId) {
      return 'cert_${sanitized.hashCode.abs()}';
    }
    return sanitized;
  }

  // Firestore WriteBatch 상한(500건)을 넘지 않도록 450건 단위로 분할 커밋
  static Future<void> _commitBatchOperations({
    List<DocumentReference<Map<String, dynamic>>> deleteRefs = const [],
    List<MapEntry<DocumentReference<Map<String, dynamic>>,Map<String, dynamic>>> docsToWrite = const [],
  }) async {
    const int maxBatchOps = 450;
    final ops = <void Function(WriteBatch)>[
      for (final ref in deleteRefs) (batch) => batch.delete(ref),
      for (final entry in docsToWrite)
            (batch) => batch.set(entry.key, entry.value),
    ];

    for (int i = 0; i < ops.length; i += maxBatchOps) {
      final end = (i + maxBatchOps < ops.length) ? i + maxBatchOps : ops.length;
      final batch = FirebaseFirestore.instance.batch();
      for (int j = i; j < end; j++) {
        ops[j](batch);
      }
      await Network.run(() => batch.commit());
    }
  }

  // Firestore에 저장된 전체 자격증 목록 불러오기
  static Future<List<Certification>> fetchAllCertificationsFromDb() async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    try {
      final snapshot = await Network.run(
        () => _certsCollectionRef.get(const GetOptions(source: Source.server)),
      );

      final certs = <Certification>[];
      for (final doc in snapshot.docs) {
        // 기존 통합 문서('all')가 DB에 남아있더라도 무시
        if (doc.id == _legacyAllDocId) continue;

        final data = doc.data();
        if (data['title'] == null) continue;

        try {
          final cert = Certification.fromJson(Map<String, dynamic>.from(data));
          if (cert.id.isNotEmpty) {
            certs.add(cert);
          }
        } catch (e) {
          log('개별 자격증 문서 파싱 건너뜀 (${doc.id}): $e');
        }
      }
      return certs;
    } on FirebaseException catch (e) {
      log('Firestore 전체 자격증 조회 실패: ${e.code} / ${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }

  // 특정 ID의 자격증 1건 조회 (이미 불러온 목록이 있으면 cachedCerts 재사용 가능)
  static Future<Certification?> fetchCertificationById(
      String id, {
        List<Certification>? cachedCerts,
      }) async {
    if (id.trim().isEmpty) return null;

    if (cachedCerts != null) {
      for (final cert in cachedCerts) {
        if (cert.id == id) return cert;
      }
      return null;
    }

    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    try {
      final doc = await Network.run(
            () => _certsCollectionRef
            .doc(_toDocId(id))
            .get(const GetOptions(source: Source.server)),
      );
      final data = doc.data();
      if (!doc.exists || data == null || data['title'] == null) {
        return null;
      }
      return Certification.fromJson(Map<String, dynamic>.from(data));
    } on FirebaseException catch (e) {
      log('Firestore 자격증 단건 조회 실패 ($id): ${e.code} / ${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }

  // 전체 자격증 목록을 Firestore에 덮어쓰기 저장
  static Future<int> saveAllCertificationsToDb(
    List<Certification> certs,
  ) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    // 중복 ID 제거 (뒤에 들어온 항목 우선) 및 빈 ID 제외
    final dedupedByDocId = <String, Certification>{};
    for (final cert in certs) {
      if (cert.id.isNotEmpty) {
        dedupedByDocId[_toDocId(cert.id)] = cert;
      }
    }
    try {
      final snapshot = await Network.run(
            () => _certsCollectionRef.get(const GetOptions(source: Source.server)),
      );

      final deleteRefs = <DocumentReference<Map<String, dynamic>>>[];
      for (final doc in snapshot.docs) {
        if (doc.id == _legacyAllDocId || !dedupedByDocId.containsKey(doc.id)) {
          deleteRefs.add(doc.reference);
        }
      }

      final docsToWrite = dedupedByDocId.entries
          .map(
            (entry) => MapEntry(
          _certsCollectionRef.doc(entry.key),
          {
            ...entry.value.toJson(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
        ),
      )
          .toList();

      await _commitBatchOperations(
        deleteRefs: deleteRefs,
        docsToWrite: docsToWrite,
      );

      log('Firestore certifications 개별 문서 전체 저장 완료: ${dedupedByDocId.length}건 (삭제: ${deleteRefs.length}건)');
      return dedupedByDocId.length;
    } on FirebaseException catch (e) {
      log('Firestore 전체 자격증 저장 실패: ${e.code} / ${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }

  // 기존 DB 데이터를 유지하면서 신규 자격증 추가 또는 동일 ID 갱신
  static Future<int> upsertCertificationsToDb(
    List<Certification> targetCerts,
  ) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    final dedupedTargetMap = <String, Certification>{};
    for (final cert in targetCerts) {
      if (cert.id.isNotEmpty) {
        dedupedTargetMap[_toDocId(cert.id)] = cert;
      }
    }

    try {
      final snapshot = await Network.run(
            () => _certsCollectionRef.get(const GetOptions(source: Source.server)),
      );

      final existingDocIds = <String>{};
      final deleteRefs = <DocumentReference<Map<String, dynamic>>>[];

      for (final doc in snapshot.docs) {
        if (doc.id == _legacyAllDocId) {
          deleteRefs.add(doc.reference);
          continue;
        }
        existingDocIds.add(doc.id);
      }

      if (dedupedTargetMap.isEmpty) {
        if (deleteRefs.isNotEmpty) {
          await _commitBatchOperations(deleteRefs: deleteRefs);
        }
        log('추가하거나 갱신할 유효한 자격증이 없어 Firestore 쓰기를 생략합니다.');
        return existingDocIds.length;
      }

      int addedCount = 0;
      int updatedCount = 0;
      final docsToWrite = <MapEntry<DocumentReference<Map<String, dynamic>>,Map<String, dynamic>>>[];

      for (final entry in dedupedTargetMap.entries) {
        final docId = entry.key;
        final cert = entry.value;

        if (existingDocIds.contains(docId)) {
          updatedCount++;
        } else {
          addedCount++;
          existingDocIds.add(docId);
        }

        docsToWrite.add(
          MapEntry(
            _certsCollectionRef.doc(docId),
            {
              ...cert.toJson(),
              'updatedAt': FieldValue.serverTimestamp(),
            },
          ),
        );
      }

      await _commitBatchOperations(
        deleteRefs: deleteRefs,
        docsToWrite: docsToWrite,
      );

      final totalCount = existingDocIds.length;
      log('자격증 DB 개별 Upsert 요약 -> 신규: $addedCount건, 갱신: $updatedCount건, 총합: $totalCount건');
      return totalCount;
    } on FirebaseException catch (e) {
      log('Firestore 자격증 Upsert 실패: ${e.code} / ${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }

  // 자격증 단건 추가 또는 수정 편의 함수
  static Future<int> upsertCertification(Certification cert) {
    return upsertCertificationsToDb([cert]);
  }

  // 특정 ID의 자격증을 DB에서 삭제 (삭제 성공 시 true, 대상이 없으면 false)
  static Future<bool> deleteCertificationFromDb(String id) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    if (id.trim().isEmpty) {
      return false;
    }

    try {
      final docRef = _certsCollectionRef.doc(_toDocId(id));
      final doc = await Network.run(
            () => docRef.get(const GetOptions(source: Source.server)),
      );

      if (!doc.exists) {
        log('삭제할 자격증($id)이 DB에 존재하지 않습니다.');
        return false;
      }

      await Network.run(() => docRef.delete());
      log('자격증($id) 개별 문서 삭제 완료');
      return true;
    } on FirebaseException catch (e) {
      log('Firestore 자격증 삭제 실패 ($id): ${e.code} / ${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }

  /// AI 생성 코드
  /// 개별 시험 일정의 만료(이미 지난 날짜) 여부 판단
  /// 날짜가 비어있는 상시/정기 문구형 일정(예: TOEIC)은 만료로 보지 않음
  static bool isScheduleExpired(
      CertExamSchedule schedule, {
        DateTime? referenceDate,
      }) {
    final now = referenceDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final targetDate = schedule.examEnd ??
        schedule.examStart ??
        schedule.applyEnd ??
        schedule.applyStart;

    if (targetDate == null) return false;

    final targetDay =
    DateTime(targetDate.year, targetDate.month, targetDate.day);
    return targetDay.isBefore(today);
  }

  /// 자격증에 이미 지난 시험 일정이 1건 이상 포함되어 있는지 확인
  static bool hasExpiredSchedules(
      Certification cert, {
        DateTime? referenceDate,
      }) {
    return cert.schedules.any(
          (s) => isScheduleExpired(s, referenceDate: referenceDate),
    );
  }

  /// schedules만 교체한 새 Certification 객체 생성
  static Certification _copyWithSchedules(
      Certification cert,
      List<CertExamSchedule> schedules,
      ) {
    return Certification(
      id: cert.id,
      title: cert.title,
      aliases: cert.aliases,
      category: cert.category,
      relatedJobs: cert.relatedJobs,
      certType: cert.certType,
      grade: cert.grade,
      agency: cert.agency,
      scheduleType: cert.scheduleType,
      schedules: schedules,
      eligibility: cert.eligibility,
      hasRestriction: cert.hasRestriction,
      examFormat: cert.examFormat,
      passCriteria: cert.passCriteria,
      validityMonths: cert.validityMonths,
      officialUrl: cert.officialUrl,
      description: cert.description,
    );
  }

  /// 자격증 상세 진입 전 만료된 시험 일정을 체크하여 DB 및 메모리(ud.certList)에서 삭제
  /// 중간 장애 발생 시 메모리와 DB를 원복(롤백)하고 예외를 던짐
  static Future<({Certification cert, int removedCount})>
  pruneExpiredSchedulesForCert(
      Certification cert, {
        UserData? ud,
      }) async {
    final now = DateTime.now();
    final validSchedules = cert.schedules
        .where((s) => !isScheduleExpired(s, referenceDate: now))
        .toList();
    final removedCount = cert.schedules.length - validSchedules.length;

    if (removedCount == 0) {
      return (cert: cert, removedCount: 0);
    }

    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    final updatedCert = _copyWithSchedules(cert, validSchedules);
    final docRef = _certsCollectionRef.doc(_toDocId(cert.id));

    try {
      // 1) 전체 자격증 컬렉션(Firestore)에서 만료 일정 제거 반영
      await Network.run(
            () => docRef.set({
          ...updatedCert.toJson(),
          'updatedAt': FieldValue.serverTimestamp(),
        }),
      );

      // 2) 유저 추천 자격증 목록(ud.certList)에 해당 자격증이 있다면 함께 동기화
      if (ud != null) {
        final idx = ud.certList.indexWhere((c) => c.id == cert.id);
        if (idx != -1) {
          final prevCertList = List<Certification>.from(ud.certList);
          ud.certList[idx] = updatedCert;

          final saved = await UserManager.save(ud);
          if (!saved) {
            // 장애 복구: 메모리 롤백 + 자격증 DB 원복 시도
            ud.certList = prevCertList;
            try {
              await Network.run(
                    () => docRef.set({
                  ...cert.toJson(),
                  'updatedAt': FieldValue.serverTimestamp(),
                }),
              );
            } catch (rollbackError) {
              log('자격증 만료 일정 정리 롤백 실패 (${cert.id}): $rollbackError');
            }
            throw Network.noResponse;
          }
        }
      }

      log('자격증(${cert.id}) 만료 시험일정 $removedCount건 DB/메모리 삭제 완료');
      return (cert: updatedCert, removedCount: removedCount);
    } on FirebaseException catch (e) {
      log('Firestore 자격증 만료 시험일정 정리 실패 (${cert.id}): ${e.code} / ${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }



  // 공고 추천 기능 기반 생성 코드
  // --- [추가] OpenRouter AI 기반 추천 자격증 선별 및 ud.certList 동기화 ---
  // 현재 유저의 UserSettings(희망 직무/기업)와 보유 자격증(myCertList)을 기반으로
  // AI가 적합한 자격증을 선별해 ud.certList에 저장
  static Future<int> syncRecommendedCertifications(
      UserData ud, {
        bool saveToDb = true,
        List<Certification>? cachedAllCerts,
        bool excludeOwned = true,
      }) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    // 1. 전체 자격증 DB 조회
    final allCerts = cachedAllCerts ?? await fetchAllCertificationsFromDb();
    if (allCerts.isEmpty) {
      log('추천 가능한 자격증이 DB에 없습니다.');
      if (ud.certList.isNotEmpty) {
        await saveRecommendedCertificationsForUser(
          ud,
          const [],
          saveToDb: saveToDb,
        );
      }
      if (ud.activeSessionId != null) {
        _lastPrunedSessionId = ud.activeSessionId;
      }
      return 0;
    }

    // 2. 이미 취득해 유효한 자격증(만료되지 않은 myCertList) 파악
    final ownedCertIds = <String>{};
    final ownedTitlesLower = <String>{};
    final ownedTitlesForPrompt = <String>[];

    for (final myCert in ud.myCertList) {
      if (myCert.isExpired) continue;
      if (myCert.certId != null && myCert.certId!.trim().isNotEmpty) {
        ownedCertIds.add(myCert.certId!.trim());
      }
      final title = myCert.title.trim();
      if (title.isNotEmpty) {
        ownedTitlesLower.add(title.toLowerCase());
        ownedTitlesForPrompt.add(title);
      }
    }

    final candidates = excludeOwned
        ? allCerts.where((cert) => !_isOwnedCert(cert, ownedCertIds, ownedTitlesLower)).toList()
        : allCerts;

    if (candidates.isEmpty) {
      log('미취득 추천 후보 자격증이 없습니다.');
      if (ud.certList.isNotEmpty) {
        await saveRecommendedCertificationsForUser(
          ud,
          const [],
          saveToDb: saveToDb,
        );
      }
      if (ud.activeSessionId != null) {
        _lastPrunedSessionId = ud.activeSessionId;
      }
      return 0;
    }

    final settings = ud.userSettings;
    final targetJobs = settings.jobs;
    final targetCompanies = settings.companies;

    // 3. OpenRouter 프롬프트 구성 (토큰 절약을 위해 핵심 필드만 전달)
    const systemPrompt = '''
You are a certification recommendation assistant for job seekers.
Select the certifications that best match the user's target job roles and target companies, and return only the "id" values of those certifications as a JSON array of strings.
Rules:
1. Output strictly a raw JSON array in the format ["id1", "id2"].
2. Do not include Markdown code blocks (```), greetings, or additional explanations under any circumstances.
3. Order the IDs from most relevant to least relevant.
4. Do not recommend certifications the user already holds unless explicitly needed.
5. If no certifications match the criteria, return an empty array [].
''';

    final summaryList = candidates
        .map((c) => {
      'id': c.id,
      'title': c.title,
      'category': c.category,
      'relatedJobs': c.relatedJobs,
      'certType': c.certType,
      'grade': c.grade,
    })
        .toList();

    final userPrompt = '''
[User Preferences]
- Target Job Roles: ${targetJobs.isEmpty ? 'No restrictions (Select top 5 generally useful certifications)' : targetJobs.join(', ')}
- Target Companies: ${targetCompanies.isEmpty ? 'Not specified' : targetCompanies.join(', ')}
- Already Held Valid Certifications: ${ownedTitlesForPrompt.isEmpty ? 'None' : ownedTitlesForPrompt.join(', ')}

[Certifications List]
${jsonEncode(summaryList)}
''';

    // 4. OpenRouter 호출 및 ID 배열 파싱
    final aiResponse = await OpenRouterService.sendPrompt(
      prompt: userPrompt,
      systemPrompt: systemPrompt,
    );

    final selectedIds = _parseIdList(aiResponse);

    // 5. 선택된 ID로 새 추천 목록 구성 (중복 제거 및 유효성 검증)
    final certMap = {for (final cert in candidates) cert.id: cert};
    final addedIds = <String>{};
    final newRecommended = <Certification>[];

    for (final id in selectedIds) {
      if (addedIds.add(id) && certMap.containsKey(id)) {
        newRecommended.add(certMap[id]!);
      }
    }

    // 6. 기존 유저 추천 자격증에 덮어쓰기 (저장 실패 시 롤백 포함)
    await saveRecommendedCertificationsForUser(
      ud,
      newRecommended,
      saveToDb: saveToDb,
    );

    // 최신 DB 기준으로 재추천 완료했으므로 현재 세션 정리 완료 표시
    if (ud.activeSessionId != null) {
      _lastPrunedSessionId = ud.activeSessionId;
    }

    log('OpenRouter 추천 자격증 동기화 완료: ${newRecommended.length}건');
    return newRecommended.length;
  }

  // [추가] 보유 자격증(certId 또는 자격증명/별칭) 일치 여부 확인
  static bool _isOwnedCert(
      Certification cert,
      Set<String> ownedCertIds,
      Set<String> ownedTitlesLower,
      ) {
    if (ownedCertIds.contains(cert.id)) return true;
    if (ownedTitlesLower.contains(cert.title.trim().toLowerCase())) return true;
    for (final alias in cert.aliases) {
      if (ownedTitlesLower.contains(alias.trim().toLowerCase())) return true;
    }
    return false;
  }

  // [추가] LLM 응답 앞뒤에 마크다운이나 설명이 붙어도 안전하게 JSON 문자열 배열만 추출
  static List<String> _parseIdList(String rawResponse) {
    try {
      final start = rawResponse.indexOf('[');
      final end = rawResponse.lastIndexOf(']');
      if (start == -1 || end == -1 || end <= start) return [];

      final jsonSlice = rawResponse.substring(start, end + 1);
      final List<dynamic> list = jsonDecode(jsonSlice);
      return list.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
    } catch (e) {
      log('AI 응답 자격증 ID 파싱 실패: $e / 원본: $rawResponse');
      return [];
    }
  }

  // [추가] 로그인/진입 시 ud.certList가 전체 자격증 DB에 살아있는지 확인하고,
  // 삭제된 항목 제거 + 남은 항목은 최신 일정/정보로 동기화
  static Future<int> pruneStaleRecommendedCertifications(
      UserData ud, {
        List<Certification>? cachedAllCerts,
        bool skipIfPrunedForSession = false,
      }) async {
    if (skipIfPrunedForSession &&
        ud.activeSessionId != null &&
        _lastPrunedSessionId == ud.activeSessionId) {
      return 0;
    }

    if (ud.certList.isEmpty) {
      if (ud.activeSessionId != null) {
        _lastPrunedSessionId = ud.activeSessionId;
      }
      return 0;
    }

    if (cachedAllCerts == null && !await Network.isOnline()) {
      return 0;
    }

    final allCerts = cachedAllCerts ?? await fetchAllCertificationsFromDb();
    final activeCertMap = <String, Certification>{
      for (final cert in allCerts)
        if (cert.id.isNotEmpty) cert.id: cert,
    };

    final prevCount = ud.certList.length;
    final aliveRecommended = <Certification>[];

    for (final cert in ud.certList) {
      final latest = activeCertMap[cert.id];
      if (latest != null) {
        // 전체 DB의 최신 자격증 정보(시험 일정 등)로 갱신 유지
        aliveRecommended.add(latest);
      }
    }

    final removedCount = prevCount - aliveRecommended.length;
    ud.certList = aliveRecommended;

    if (removedCount > 0) {
      final saved = await UserManager.save(ud);
      if (!saved) {
        log('사라진 추천 자격증 정리 결과 Firestore 저장 실패 (로컬 목록만 반영)');
        return removedCount;
      }
      log('사라진 추천 자격증 $removedCount건 제거 완료 (남은 추천: ${aliveRecommended.length}건)');
    }

    if (ud.activeSessionId != null) {
      _lastPrunedSessionId = ud.activeSessionId;
    }
    return removedCount;
  }
  // --- [추가 끝] ---

  // 개별 유저의 추천 자격증(ud.certList) 저장 (실패 시 로컬 상태 롤백)
  static Future<int> saveRecommendedCertificationsForUser(
      UserData ud,
      List<Certification> recommendedCerts, {
        bool saveToDb = true,
      }) async {
    if (saveToDb && !await Network.isOnline()) {
      throw Network.offline;
    }

    // 중복 ID 제거
    final deduped = <String, Certification>{
      for (final cert in recommendedCerts)
        if (cert.id.isNotEmpty) cert.id: cert,
    }.values.toList();

    final prevCertList = List<Certification>.from(ud.certList);
    ud.certList = deduped;

    if (saveToDb) {
      final saved = await UserManager.save(ud);
      if (!saved) {
        ud.certList = prevCertList;
        throw Network.noResponse;
      }
    }

    log('유저(${ud.id}) 추천 자격증 저장 완료: ${ud.certList.length}건');
    return ud.certList.length;
  }

  // 개별 유저의 '나의 자격증(ud.myCertList)' 추가 또는 수정 (동일 id면 수정)
  static Future<void> upsertMyCertification(
      UserData ud,
      UserCertification myCert, {
        bool saveToDb = true,
      }) async {
    if (saveToDb && !await Network.isOnline()) {
      throw Network.offline;
    }

    final prevMyCertList = List<UserCertification>.from(ud.myCertList);
    final updatedList = List<UserCertification>.from(ud.myCertList);

    final index = updatedList.indexWhere((c) => c.id == myCert.id);
    if (index >= 0) {
      updatedList[index] = myCert;
    } else {
      updatedList.add(myCert);
    }

    ud.myCertList = updatedList;

    if (saveToDb) {
      final saved = await UserManager.save(ud);
      if (!saved) {
        ud.myCertList = prevMyCertList;
        throw Network.noResponse;
      }
    }

    log('유저(${ud.id}) 나의 자격증 저장 완료: ${myCert.title} (총 ${ud.myCertList.length}건)');
  }

  // 개별 유저의 '나의 자격증(ud.myCertList)' 삭제
  static Future<bool> removeMyCertification(
      UserData ud,
      String myCertId, {
        bool saveToDb = true,
      }) async {
    if (saveToDb && !await Network.isOnline()) {
      throw Network.offline;
    }

    final prevMyCertList = List<UserCertification>.from(ud.myCertList);
    final updatedList =
    ud.myCertList.where((c) => c.id != myCertId).toList();

    if (updatedList.length == prevMyCertList.length) {
      return false;
    }

    ud.myCertList = updatedList;

    if (saveToDb) {
      final saved = await UserManager.save(ud);
      if (!saved) {
        ud.myCertList = prevMyCertList;
        throw Network.noResponse;
      }
    }

    log('유저(${ud.id}) 나의 자격증 삭제 완료: $myCertId (남은 ${ud.myCertList.length}건)');
    return true;
  }

  // 개별 유저의 최신 자격증 정보(certList, myCertList)를 서버에서 새로 불러오기
  static Future<UserData?> reloadUserCertifications(String userId) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }
    return UserManager.fetchUser(userId);
  }

  /// [테스트/초기 세팅용] 기존 DB에 없는 샘플 자격증만 추가 / true면 덮어쓰기
  static Future<int> seedInitialCertificationsToDb({
    bool overwriteExisting = false,
  }) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    final sampleCerts = <Certification>[
      Certification(
        id: 'cert_eip',
        title: '정보처리기사',
        aliases: const ['정처기', 'Engineer Information Processing'],
        category: 'IT/소프트웨어',
        relatedJobs: const [
          'Backend Development',
          'Software Engineering',
          'AI / ML Engineering'
        ],
        certType: '국가기술자격',
        grade: '기사',
        agency: '한국산업인력공단',
        scheduleType: '정기',
        schedules: [
          CertExamSchedule(
            round: '2027년 1회',
            stage: '필기',
            applyStart: DateTime(2027, 1, 18),
            applyEnd: DateTime(2027, 1, 21),
            examStart: DateTime(2027, 2, 12),
            examEnd: DateTime(2027, 3, 5),
            resultDate: DateTime(2027, 3, 12),
            fee: 19400,
          ),
          CertExamSchedule(
            round: '2027년 1회',
            stage: '실기',
            applyStart: DateTime(2027, 3, 22),
            applyEnd: DateTime(2027, 3, 25),
            examStart: DateTime(2027, 4, 17),
            examEnd: DateTime(2027, 5, 2),
            resultDate: DateTime(2027, 6, 11),
            fee: 22600,
          ),
        ],
        eligibility: '관련학과 4년제 졸업(예정)자, 실무경력 4년 이상, 산업기사 취득 후 실무경력 1년 이상 등',
        hasRestriction: true,
        examFormat: '필기(CBT 객관식 100문항) + 실기(필답형)',
        passCriteria: '필기 과목당 40점 이상 및 전 과목 평균 60점 이상 / 실기 60점 이상',
        validityMonths: null,
        officialUrl: 'https://www.q-net.or.kr',
        description: '소프트웨어 개발·설계·데이터베이스·운영 전반의 역량을 검증하는 대표 IT 국가기술자격.',
      ),
      Certification(
        id: 'cert_sqld',
        title: 'SQL 개발자 (SQLD)',
        aliases: const ['SQLD', 'SQL Developer'],
        category: 'IT/데이터',
        relatedJobs: const [
          'Data Analytics',
          'Backend Development',
          'AI / ML Engineering'
        ],
        certType: '공인민간자격',
        grade: '단일등급',
        agency: '한국데이터산업진흥원',
        scheduleType: '정기',
        schedules: [
          CertExamSchedule(
            round: '2027년 1회',
            stage: '단일',
            applyStart: DateTime(2027, 2, 1),
            applyEnd: DateTime(2027, 2, 5),
            examStart: DateTime(2027, 3, 6),
            examEnd: DateTime(2027, 3, 6),
            resultDate: DateTime(2027, 3, 26),
            fee: 50000,
          ),
        ],
        eligibility: '제한 없음',
        hasRestriction: false,
        examFormat: '객관식 50문항 (90분)',
        passCriteria: '총점 60점 이상 (과목별 40% 미만 과락)',
        validityMonths: null,
        officialUrl: 'https://www.dataq.or.kr',
        description: '데이터 모델링 이해 및 SQL 작성·최적화 능력을 평가하는 데이터베이스 실무 자격.',
      ),
      const Certification(
        id: 'cert_toeic',
        title: 'TOEIC',
        aliases: ['토익'],
        category: '어학',
        relatedJobs: [
          'Marketing',
          'HR / Recruiting',
          'Product Management',
          'Sales'
        ],
        certType: '국제자격',
        grade: '점수제 (10~990점)',
        agency: '한국TOEIC위원회 (YBM)',
        scheduleType: '정기',
        schedules: [
          CertExamSchedule(
            round: '정기시험 (월 2회 내외)',
            stage: '단일',
            fee: 52500,
          ),
        ],
        eligibility: '제한 없음',
        hasRestriction: false,
        examFormat: 'LC 100문항 + RC 100문항 (120분)',
        passCriteria: '합불 없음 (점수제)',
        validityMonths: 24,
        officialUrl: 'https://exam.toeic.co.kr',
        description: '비즈니스 영어 듣기·읽기 능력을 평가하는 공인 어학 시험 (성적 유효기간 2년).',
      ),
    ];

    try {
      final snapshot = await Network.run(
            () => _certsCollectionRef.get(const GetOptions(source: Source.server)),
      );

      final existingDocIds = <String>{};
      final deleteRefs = <DocumentReference<Map<String, dynamic>>>[];

      for (final doc in snapshot.docs) {
        if (doc.id == _legacyAllDocId) {
          deleteRefs.add(doc.reference);
          continue;
        }
        existingDocIds.add(doc.id);
      }

      final certsToWrite = overwriteExisting
          ? sampleCerts
          : sampleCerts
          .where((c) => !existingDocIds.contains(_toDocId(c.id)))
          .toList();

      if (certsToWrite.isEmpty && deleteRefs.isEmpty) {
        log('추가할 신규 샘플 자격증이 없습니다. (기존 ${existingDocIds.length}건 유지)');
        return 0;
      }

      final docsToWrite = certsToWrite
          .map(
            (cert) => MapEntry(
          _certsCollectionRef.doc(_toDocId(cert.id)),
          {
            ...cert.toJson(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
        ),
      )
          .toList();

      await _commitBatchOperations(
        deleteRefs: deleteRefs,
        docsToWrite: docsToWrite,
      );

      log('샘플 자격증 ${certsToWrite.length}건 개별 문서 저장 완료 (overwrite=$overwriteExisting)');
      return certsToWrite.length;
    } on FirebaseException catch (e) {
      log('Firestore 샘플 자격증 저장 실패: ${e.code} / ${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }
}
