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

  // 입력 토큰 절약을 위한 1줄 포맷 정리 헬퍼
  static String _compactField(Object? value) {
    if (value == null) return '';
    final text = value is Iterable ? value.join(', ') : value.toString();
    return text.replaceAll(RegExp(r'[\r\n|]+'), ' ').trim();
  }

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
Select up to 10 certifications that best match the user's target job roles and target companies, and return only their "id" values as a JSON array of strings.
Rules:
1. Output strictly a raw JSON array in the format ["id1", "id2"].
2. Do not include Markdown code blocks (```), greetings, explanations, or any extra text.
3. Order the IDs from most relevant to least relevant.
4. Do not recommend certifications the user already holds unless explicitly needed.
5. If no certifications match the criteria, return an empty array [].
''';

    final compactCertList = candidates
        .map((c) =>
    '${_compactField(c.id)} | ${_compactField(c.title)} | ${_compactField(c.category)} | ${_compactField(c.relatedJobs)} | ${_compactField(c.certType)} | ${_compactField(c.grade)}')
        .join('\n');

    final userPrompt = '''
[User Preferences]
- Target Job Roles: ${targetJobs.isEmpty ? 'No restrictions (Select top 5 generally useful certifications)' : targetJobs.join(', ')}
- Target Companies: ${targetCompanies.isEmpty ? 'Not specified' : targetCompanies.join(', ')}
- Already Held Valid Certifications: ${ownedTitlesForPrompt.isEmpty ? 'None' : ownedTitlesForPrompt.join(', ')}

[Certifications (id | title | category | relatedJobs | type | grade)]
$compactCertList
''';

    // 4. OpenRouter 호출 및 ID 배열 파싱
    // 출력 한도 + 저추론 + 추론 응답 제외 + 낮은 temperature 적용
    final aiResponse = await OpenRouterService.sendPrompt(
      prompt: userPrompt,
      systemPrompt: systemPrompt,
      maxTokens: 1024,
      temperature: 0.2,
      reasoningEffort: 'low',
      excludeReasoning: true,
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
  // JSON 배열 누락 시 원인 확인용 로그 추가
  static List<String> _parseIdList(String rawResponse) {
    try {
      final start = rawResponse.indexOf('[');
      final end = rawResponse.lastIndexOf(']');
      if (start == -1 || end == -1 || end <= start) {
        log('AI 응답 자격증 ID 배열 누락 / 원본: $rawResponse');
        return [];
      }

      final jsonSlice = rawResponse.substring(start, end + 1);
      final List<dynamic> list = jsonDecode(jsonSlice);
      return list
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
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
}
