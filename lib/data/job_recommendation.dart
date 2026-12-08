import 'dart:convert';
import 'dart:developer';
import 'user_data.dart';
import 'open_router.dart';
import 'package:group_project/data/network.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';

// ------- AI 사용 코드 ------
class JobRecommendationService {

  // Firestore 전체 공고 개별 저장 문서
  static final CollectionReference<Map<String, dynamic>> _jobsCollectionRef =
      FirebaseFirestore.instance.collection('announcements');

  static const String _legacyAllDocId = 'all';

  // 공고 ID를 Firestore 문서 ID 규칙에 맞게 안전하게 변환
  static String _toDocId(String rawId) {
    final sanitized = rawId.trim().replaceAll('/', '_');
    if (sanitized.isEmpty ||
        sanitized == '.' ||
        sanitized == '..' ||
        sanitized == _legacyAllDocId) {
      return 'job_${sanitized.hashCode.abs()}';
    }
    return sanitized;
  }

  // 마감 공고 판단
  static bool _isExpired(DateTime endPeriod, {DateTime? referenceDate}) {
    final now = referenceDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final endDay = DateTime(endPeriod.year, endPeriod.month, endPeriod.day);
    return endDay.isBefore(today);
  }

  // Firestore에 저장된 전체 공고 리스트 조회
  // announcements 컬렉션의 모든 개별 문서를 읽어 List<Announcement>로 반환
  static Future<List<Announcement>> fetchAllJobsFromDb() async {
    try {
      final snapshot = await Network.run(
        () => _jobsCollectionRef.get(const GetOptions(source: Source.server)),
      );

      final jobs = <Announcement>[];
      for (final doc in snapshot.docs) {
        // 기존 단일 통합 문서('all')가 아직 DB에 남아있더라도 무시
        if (doc.id == _legacyAllDocId) continue;

        final data = doc.data();
        if (data['title'] == null) continue;

        try {
          jobs.add(Announcement.fromJson(Map<String, dynamic>.from(data)));
        } catch (e) {
          log('개별 공고 문서 파싱 건너뜀 (${doc.id}):$e');
        }
      }
      return jobs;
    } on FirebaseException catch (e) {
      log('Firestore 전체 공고 조회 실패: ${e.code} /${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }

  // 개별 문서 분리 구조의 장점을 살린 공고 단건 조회 메서드
  static Future<Announcement?> fetchJobByIdFromDb(String id) async {
    if (id.trim().isEmpty) return null;
    try {
      final doc = await Network.run(
            () => _jobsCollectionRef
            .doc(_toDocId(id))
            .get(const GetOptions(source: Source.server)),
      );
      final data = doc.data();
      if (!doc.exists || data == null || data['title'] == null) {
        return null;
      }
      return Announcement.fromJson(Map<String, dynamic>.from(data));
    } on FirebaseException catch (e) {
      log('Firestore 공고 단건 조회 실패 ($id): ${e.code} /${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }

  // 입력 토큰 절약을 위한 1줄 포맷 정리 헬퍼
  static String _compactField(Object? value) {
    if (value == null) return '';
    final text = value is Iterable ? value.join(', ') : value.toString();
    return text.replaceAll(RegExp(r'[\r\n|]+'), ' ').trim();
  }

  // 현재 유저의 UserSettings와 보유 자격증(myCertList)을 기반으로 AI가 적합한 공고를 선별해 ancList에 저장
  static Future<int> syncRecommendedJobs(
      UserData ud, {
        bool saveToDb = true,
        List<Announcement>? cachedAllJobs,
      }) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }
    // DB에서 전체공고 가져오기
    final fetchedAllJobs = cachedAllJobs ?? await fetchAllJobsFromDb();
    final now = DateTime.now();
    final allJobs = fetchedAllJobs
        .where((job) => !_isExpired(job.endPeriod, referenceDate: now))
        .toList();

    if (allJobs.isEmpty) {
      log('추천 가능한 활성 공고가 없습니다.');
      if (ud.ancList.isNotEmpty) {
        final prevAncList = List<Announcement>.from(ud.ancList);
        ud.ancList = [];
        if (saveToDb) {
          final saved = await UserManager.save(ud);
          if (!saved) {
            ud.ancList = prevAncList;
            throw Network.noResponse;
          }
        }
      }
      if (ud.activeSessionId != null) {
        _lastPrunedSessionId = ud.activeSessionId;
      }
      return 0;
    }

    final settings = ud.userSettings;
    final targetJobs = settings.jobs;
    final targetCompanies = settings.companies;

    // [추가] 만료되지 않은 보유 자격증(ud.myCertList) 추출 및 중복 제거
    final ownedCertTitles = <String>{};
    for (final myCert in ud.myCertList) {
      if (myCert.isExpired) continue;
      final title = myCert.title.trim();
      if (title.isNotEmpty) {
        ownedCertTitles.add(title);
      }
    }

    // [수정] 보유 자격증 반영 규칙 및 최대 10건 제한 명시
    const systemPrompt = '''
You are a job posting matching assistant.
Select up to 10 job postings that best match the user's target job roles, target companies, and held valid certifications, and return only their "id" values as a JSON array of strings.
Rules:
1. Output strictly a raw JSON array in the format ["id1", "id2"].
2. Do not include Markdown code blocks (```), greetings, explanations, or any extra text.
3. Order IDs from most relevant to least relevant, prioritizing postings where the user's held certifications are relevant or advantageous.
4. Do not exclude well-matching roles or companies solely because the user has no certifications.
5. If no postings match the criteria, return an empty array [].
''';

    // [수정] JSON 객체 반복 키를 제거한 초경량 파이프(|) 포맷으로 입력 토큰 절감
    final compactJobList = allJobs
        .map((a) =>
    '${_compactField(a.id)} | ${_compactField(a.title)} \vert{}${_compactField(a.target)}')
        .join('\n');

    // [수정] 보유 자격증 항목 추가 + 경량 공고 목록 전달
    final userPrompt = '''
[User Profile]
- Target Job Roles: ${targetJobs.isEmpty ? 'No restrictions (Select top 5 key postings across all roles)' : targetJobs.join(', ')}
- Target Companies: ${targetCompanies.isEmpty ? 'Not specified' : targetCompanies.join(', ')}
- Held Valid Certifications: ${ownedCertTitles.isEmpty ? 'None' : ownedCertTitles.join(', ')}

[Job Postings (id | title | target)]
$compactJobList
''';

    // [수정] 출력 한도 + 저추론(low) + 추론 응답 제외 + 낮은 temperature로 응답 경량화
    final aiResponse = await OpenRouterService.sendPrompt(
      prompt: userPrompt,
      systemPrompt: systemPrompt,
      maxTokens: 1024,
      temperature: 0.2,
      reasoningEffort: 'low',
      excludeReasoning: true,
    );

    final selectedIds = _parseIdList(aiResponse);

    // 선택된 ID로 새 추천 목록 구성 (중복 제거)
    final jobMap = {for (final job in allJobs) job.id: job};
    final addedIds = <String>{};
    final newRecommended = <Announcement>[];

    for (final id in selectedIds) {
      if (addedIds.add(id) && jobMap.containsKey(id)) {
        newRecommended.add(jobMap[id]!);
      }
    }

    // 기존 유저 추천 공고에 덮어쓰기 (저장 실패 시 롤백)
    final prevAncList = List<Announcement>.from(ud.ancList);
    ud.ancList = newRecommended;

    if (saveToDb) {
      final saved = await UserManager.save(ud);
      if (!saved) {
        ud.ancList = prevAncList;
        throw Network.noResponse;
      }
    }

    // 최신 전체 공고 기준으로 방금 재추천 완료했으므로 현재 세션 정리 완료 표시
    if (ud.activeSessionId != null) {
      _lastPrunedSessionId = ud.activeSessionId;
    }

    return newRecommended.length;
  }

  /// 무료 LLM 모델이 앞뒤에 마크다운이나 설명을 붙이더라도 안전하게 JSON 배열만 추출
  static List<String> _parseIdList(String rawResponse) {
    try {
      final start = rawResponse.indexOf('[');
      final end = rawResponse.lastIndexOf(']');
      // [수정] JSON 배열 자체가 없을 때 원인 추적 로그 남김
      if (start == -1 || end == -1 || end <= start) {
        log('AI 응답 공고 ID 배열 누락 / 원본: $rawResponse');
        return [];
      }

      final jsonSlice = rawResponse.substring(start, end + 1);
      final List<dynamic> list = jsonDecode(jsonSlice);
      return list
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    } catch (e) {
      log('AI 응답 ID 파싱 실패: $e / 원본: $rawResponse');
      return [];
    }
  }

  // 현재 세션에서 추천 공고 정리 완료 여부 추적 - 로그인 후 HomeScreen 중복 조회 방지
  static String? _lastPrunedSessionId;

  // 로그인/진입 시 ud.ancList가 전체 공고 DB에 살아있는지 확인하고, 사라졌거나 마감된 공고 제거
  static Future<int> pruneStaleRecommendedJobs(
    UserData ud, {
    List<Announcement>? cachedAllJobs,
    bool skipIfPrunedForSession = false,
  }) async {
    if (skipIfPrunedForSession &&
        ud.activeSessionId != null &&
        _lastPrunedSessionId == ud.activeSessionId) {
      return 0;
    }

    if (ud.ancList.isEmpty) {
      if (ud.activeSessionId != null) {
        _lastPrunedSessionId = ud.activeSessionId;
      }
      return 0;
    }

    if (cachedAllJobs == null && !await Network.isOnline()) {
      return 0;
    }

    final allJobs = cachedAllJobs ?? await fetchAllJobsFromDb();
    final now = DateTime.now();

    // 전체 공고 중 마감되지 않은 살아있는 공고 ID 맵 구성
    final activeJobMap = <String, Announcement>{
      for (final job in allJobs)
        if (!_isExpired(job.endPeriod, referenceDate: now)) job.id: job,
    };

    final prevCount = ud.ancList.length;
    final aliveRecommended = <Announcement>[];

    for (final anc in ud.ancList) {
      final latest = activeJobMap[anc.id];
      if (latest != null) {
        // 전체 공고에 살아있는 항목만 유지
        aliveRecommended.add(latest);
      }
    }

    final removedCount = prevCount - aliveRecommended.length;
    ud.ancList = aliveRecommended;

    if (removedCount > 0) {
      final saved = await UserManager.save(ud);
      if (!saved) {
        // 서버 저장 실패 시 다음 진입 때 재시도하도록 _lastPrunedSessionId는 기록하지 않음
        log('사라진 추천 공고 정리 결과 Firestore 저장 실패 (로컬 목록만 반영)');
        return removedCount;
      }
      log('사라진/마감된 추천 공고 $removedCount건 제거 완료 (남은 추천: ${aliveRecommended.length}건)');
    }

    if (ud.activeSessionId != null) {
      _lastPrunedSessionId = ud.activeSessionId;
    }
    return removedCount;
  }


}
