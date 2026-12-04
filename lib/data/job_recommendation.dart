import 'dart:convert';
import 'dart:developer';
import 'package:http/http.dart' as http;
import 'user_data.dart';
import 'open_router.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:group_project/data/network.dart';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';

// ------- AI 사용 코드 ------
// 공공 API 원본 데이터를 임시로 담는 내부 모델
class _RawJobPosting {
  final String id;
  final String company;
  final String title;
  final String jobCategory;
  final String career;
  final DateTime startPeriod;
  final DateTime endPeriod;
  final String salary;
  final String education;
  final String employmentType;
  final String workLocation;

  final String description;
  final List<String> benefits;
  final List<String> techStack;
  final List<String> hiringProcess;
  final String workHours;
  final String recruitmentCount;
  final String applyMethod;
  final String contactInfo;
  final String companyOverview;
  final String applyUrl;

  _RawJobPosting({
    required this.id,
    required this.company,
    required this.title,
    required this.jobCategory,
    required this.career,
    required this.startPeriod,
    required this.endPeriod,
    required this.salary,
    required this.education,
    required this.employmentType,
    required this.workLocation,
    this.description = '',
    this.benefits = const [],
    this.techStack = const [],
    this.hiringProcess = const [],
    this.workHours = '',
    this.recruitmentCount = '',
    this.applyMethod = '',
    this.contactInfo = '',
    this.companyOverview = '',
    this.applyUrl = '',
  });

  // 서울 열린데이터광장(GetJobInfo) 응답 매핑
  factory _RawJobPosting.fromSeoulJson(Map<String, dynamic> json) {
    final now = DateTime.now();

    // --- [추가] 서울시 API의 상세 필드(근무시간, 복리후생, 전형절차, 문의처 등) 파싱 ---
    final workTimeParts = <String>[
      if ((json['WORK_TIME_NM']?.toString().trim() ?? '').isNotEmpty)
        json['WORK_TIME_NM'].toString().trim(),
      if ((json['WORK_TM_NM']?.toString().trim() ?? '').isNotEmpty)
        json['WORK_TM_NM'].toString().trim(),
      if ((json['HOLIDAY_NM']?.toString().trim() ?? '').isNotEmpty)
        json['HOLIDAY_NM'].toString().trim(),
    ];

    final benefitsList = <String>[
      ..._splitTokens(json['JO_FEINSR_SBSCRB_NM']?.toString()),
      if ((json['RET_GRANTS_NM']?.toString().trim() ?? '').isNotEmpty)
        '퇴직금: ${json['RET_GRANTS_NM'].toString().trim()}',
      if ((json['SUBWAY_NM']?.toString().trim() ?? '').isNotEmpty)
        '인근 지하철: ${json['SUBWAY_NM'].toString().trim()}',
    ];

    final contactParts = <String>[
      if ((json['MNGR_INSTT_NM']?.toString().trim() ?? '').isNotEmpty)
        json['MNGR_INSTT_NM'].toString().trim(),
      if ((json['MNGR_NM']?.toString().trim() ?? '').isNotEmpty)
        json['MNGR_NM'].toString().trim(),
      if ((json['MNGR_PHON_NO']?.toString().trim() ?? '').isNotEmpty)
        json['MNGR_PHON_NO'].toString().trim(),
    ];

    final rawCount = json['RCRIT_NMPR_CO']?.toString().trim() ?? '';
    final recruitmentCount = rawCount.isNotEmpty ? '$rawCount명' : '';

    return _RawJobPosting(
      id: json['JO_REQST_NO']?.toString() ?? '',
      company: json['CMPNY_NM']?.toString() ?? 'Unknown Company',
      title: json['JO_SJ']?.toString() ?? 'Untitled',
      jobCategory: json['HOPE_JSSFC_CMMN_CODE_SE_NM']?.toString() ??
          json['JOBCODE_NM']?.toString() ??
          'Any Role',
      career: json['CAREER_CND_CMMN_CODE_SE_NM']?.toString() ??
          json['CAREER_CND_NM']?.toString() ??
          'Any Experience',
      startPeriod: _parseDate(
        json['JO_REG_DT']?.toString() ?? json['REG_DT']?.toString(),
        fallback: now,
      ),
      // '마감 (2026-12-01)' 또는 '채용시까지' 형태를 안전하게 처리
      endPeriod: _parseDate(
        json['RCEPT_CLOS_NM']?.toString(),
        fallback: now.add(const Duration(days: 30)),
      ),
      salary: json['HOPE_WAGE']?.toString() ?? 'Negotiable',
      education: json['ACDMCR_NM']?.toString() ??
          json['ACDMCR_CMMN_CODE_SE_NM']?.toString() ??
          'No requirement',
      employmentType: json['EMPLYM_STLE_CMMN_MM']?.toString() ??
          json['EMPLYM_STLE_CMMN_CODE_SE_NM']?.toString() ??
          'Not specified',
      workLocation: json['WORK_PARAR_BASS_ADRES_CN']?.toString() ??
          json['BASS_ADRES_CN']?.toString() ??
          'Not specified',

      description: _cleanText(json['DTY_CN']?.toString()),
      benefits: benefitsList,
      hiringProcess: _splitTokens(json['MODEL_MTH_NM']?.toString()),
      workHours: workTimeParts.join(' · '),
      recruitmentCount: recruitmentCount,
      applyMethod: _cleanText(
        json['RCEPT_MTH_NM']?.toString() ??
            json['RCEPT_MTH_IEM_NM']?.toString(),
      ),
      contactInfo: contactParts.join(' / '),
      companyOverview: _cleanText(json['BSNS_SUMRY_CN']?.toString()),
    );
  }

  // 서울시 오류 시 대체용 api
  factory _RawJobPosting.fromRemotiveJson(Map<String, dynamic> json) {
    final now = DateTime.now();

    // Remotive API의 HTML 설명, 태그, 원문 URL 파싱
    final tags = json['tags'] is List
        ? (json['tags'] as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    final cleanDescription = _stripHtml(json['description']?.toString());

    return _RawJobPosting(
      id: 'remotive_${json['id'] ?? now.millisecondsSinceEpoch}',
      company: json['company_name']?.toString() ?? 'Unknown Company',
      title: json['title']?.toString() ?? 'Untitled',
      jobCategory: json['category']?.toString() ?? 'Any Role',
      career: 'Any Experience',
      startPeriod:
          _parseDate(json['publication_date']?.toString(), fallback: now),
      endPeriod: now.add(const Duration(days: 30)),
      salary: json['salary']?.toString() ?? 'Negotiable',
      education: 'No requirement',
      employmentType: json['job_type']?.toString() ?? 'Not specified',
      workLocation:
          'Remote (${json['candidate_required_location']?.toString() ?? 'worldwide'})',
      description: cleanDescription,
      techStack: tags,
      applyMethod: 'Online Application (Official Posting Link)',
      applyUrl: json['url']?.toString().trim() ?? '',
    );
  }

  // OpenRouter에 토큰을 아껴 보내기 위한 경량 Map
  Map<String, String> toSummaryMap() => {
        'id': id,
        'company': company,
        'title': title,
        'job': jobCategory,
        'career': career,
      };

  // user_data.dart의 Announcement 모델로 변환
  Announcement toAnnouncement() {
    return Announcement(
      id: id,
      title: '[$company]$title',
      startPeriod: startPeriod,
      endPeriod: endPeriod,
      target: '$jobCategory ($career)',
      company: company,
      jobCategory: jobCategory,
      career: career,
      salary: salary,
      education: education,
      employmentType: employmentType,
      workLocation: workLocation,
      description: description,
      benefits: benefits,
      techStack: techStack,
      hiringProcess: hiringProcess,
      workHours: workHours,
      recruitmentCount: recruitmentCount,
      applyMethod: applyMethod,
      contactInfo: contactInfo,
      companyOverview: companyOverview,
      applyUrl: applyUrl,
    );
  }

  static DateTime _parseDate(String? raw, {required DateTime fallback}) {
    if (raw == null || raw.isEmpty) return fallback;
    final match = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch(raw);
    if (match != null) {
      return DateTime.tryParse(match.group(0)!) ?? fallback;
    }
    return fallback;
  }

  static String _cleanText(String? raw) {
    if (raw == null) return '';
    return raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static List<String> _splitTokens(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    return raw
        .split(RegExp(r'[,/·|]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  static String _stripHtml(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final withoutTags = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p>|</li>|</div>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"');
    final normalized = withoutTags
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    // 지나치게 긴 원문은 문서 용량 보호를 위해 길이 제한
    if (normalized.length > 1500) {
      return '${normalized.substring(0, 1500)}...';
    }
    return normalized;
  }
}

class JobRecommendationService {
  // 발급받은 서울 열린데이터광장 인증키 입력
  static String get _seoulApiKey => dotenv.env['SEOUL_API_KEY'] ?? '';
  static const String _serviceName = 'GetJobInfo';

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

  // [추가] Firestore WriteBatch 상한(500건)을 넘지 않도록 450건 단위로 분할 커밋
  static Future<void> _commitBatchOperations({
    List<DocumentReference<Map<String, dynamic>>> deleteRefs = const [],
    List<
            MapEntry<DocumentReference<Map<String, dynamic>>,
                Map<String, dynamic>>>
        docsToWrite = const [],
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

  // 마감 공고 판단
  static bool _isExpired(DateTime endPeriod, {DateTime? referenceDate}) {
    final now = referenceDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final endDay = DateTime(endPeriod.year, endPeriod.month, endPeriod.day);
    return endDay.isBefore(today);
  }

  // DB갱신용 함수
  // 최신 공고 받아서 firestore에 저장 - 기존에 없던것만 추가, 기간 지난건 삭제
  static Future<int> refreshAllJobsInDb({int count = 40}) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    final rawJobs = await _fetchPublicJobs(count: count);
    final fetchedJobs = rawJobs.map((j) => j.toAnnouncement()).toList();
    log('수집된 최신 공고 수: ${fetchedJobs.length}건');

    final now = DateTime.now();
    final deleteRefs = <DocumentReference<Map<String, dynamic>>>[];
    final docsToWrite = <MapEntry<DocumentReference<Map<String, dynamic>>,
        Map<String, dynamic>>>[];
    final activeIds = <String>{};

    int initialCount = 0;
    int removedCount = 0;

    // 마감된 문서와 구버전('all') 문서 삭제 대상 수집
    try {
      final snapshot = await Network.run(
            () => _jobsCollectionRef.get(const GetOptions(source: Source.server)),
      );

      for (final doc in snapshot.docs) {
        // 기존 단일 통합 문서(announcements/all)가 남아있으면 함께 제거
        if (doc.id == _legacyAllDocId) {
          deleteRefs.add(doc.reference);
          continue;
        }

        final data = doc.data();
        if (data['title'] == null) {
          deleteRefs.add(doc.reference);
          continue;
        }

        try {
          final anc = Announcement.fromJson(Map<String, dynamic>.from(data));
          initialCount++;

          if (_isExpired(anc.endPeriod, referenceDate: now)) {
            deleteRefs.add(doc.reference);
            removedCount++;
          } else if (anc.id.isNotEmpty) {
            activeIds.add(anc.id);
          }
        } catch (e) {
          log('기존 공고 문서 파싱 실패로 정리 대상 포함 (${doc.id}):$e');
          deleteRefs.add(doc.reference);
        }
      }
    } catch (e) {
      log('기존 DB 공고 조회 실패로 빈 목록 기준 진행: $e');
    }

    // 남은 활성 공고에 없는 신규 공고만 개별 문서 생성 대상에 추가
    int addedCount = 0;
    for (final job in fetchedJobs) {
      if (job.id.isNotEmpty &&
          !activeIds.contains(job.id) &&
          !_isExpired(job.endPeriod, referenceDate: now)) {
        final docRef = _jobsCollectionRef.doc(_toDocId(job.id));
        docsToWrite.add(
          MapEntry(docRef, {
            ...job.toJson(),
            'updatedAt': FieldValue.serverTimestamp(),
          }),
        );
        activeIds.add(job.id);
        addedCount++;
      }
    }

    log('DB 공고 개별 갱신 요약 -> 기존: $initialCount건, 마감 삭제: $removedCount건, 신규 추가: $addedCount건, 최종: ${activeIds.length}건');

    // 삭제/추가할 변경 사항이 없을 때만 Firestore 쓰기 생략
    if (deleteRefs.isEmpty && docsToWrite.isEmpty) {
      log('변경된 공고가 없어 Firestore 쓰기를 생략합니다.');
      return activeIds.length;
    }

    try {
      await _commitBatchOperations(
        deleteRefs: deleteRefs,
        docsToWrite: docsToWrite,
      );
      log('Firestore announcements 개별 문서 증분 갱신 완료: ${activeIds.length}건');
      return activeIds.length;
    } on FirebaseException catch (e) {
      log('Firestore 전체 공고 개별 갱신 실패: ${e.code} /${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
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




  // 서울시 공공 api key로 채용정보 불러오기
  static Future<List<_RawJobPosting>> _fetchPublicJobs({int count = 20}) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    try {
      if (_seoulApiKey.isEmpty || _seoulApiKey.contains('여기에_발급받은')) {
        throw Exception('서울시 API 키 미설정');
      }

      // 반드시 http://...:8088 포트 사용
      final uri = Uri.parse(
        'http://openapi.seoul.go.kr:8088/$_seoulApiKey/json/$_serviceName/1/$count/',
      );

      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      final rawBody = utf8.decode(response.bodyBytes);

      if (response.statusCode == 200) {
        final decoded = jsonDecode(rawBody);
        final serviceData =
            decoded is Map<String, dynamic> ? decoded[_serviceName] : null;

        if (serviceData != null &&
            serviceData['RESULT']?['CODE'] == 'INFO-000') {
          final List<dynamic> rows = serviceData['row'] ?? [];
          final jobs = rows
              .map((e) =>
                  _RawJobPosting.fromSeoulJson(e as Map<String, dynamic>))
              .where((job) => job.id.isNotEmpty)
              .toList();
          if (jobs.isNotEmpty) return jobs;
        }
      }
      log('서울시 API 비정상 응답(백업 API로 전환): $rawBody');
    } on SocketException {
      throw Network.offline;
    } on http.ClientException {
      throw Network.offline;
    } catch (e) {
      log('서울시 API 호출 실패(백업 API로 전환): $e');
    }

    // 서울시 API가 ERROR-500 등으로 실패할 경우 무인증 공개 채용 API로 자동 대체
    return _fetchFallbackJobs(limit: count);
  }

  static Future<List<_RawJobPosting>> _fetchFallbackJobs(
      {int limit = 40}) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    try {
      final uri = Uri.parse(
        'https://remotive.com/api/remote-jobs?limit=$limit',
      );

      final response = await http.get(uri).timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) {
        throw Exception('백업 채용 API 호출 실패 (${response.statusCode})');
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final List<dynamic> jobs = decoded['jobs'] ?? [];
      return jobs
          .map(
              (e) => _RawJobPosting.fromRemotiveJson(e as Map<String, dynamic>))
          .where((job) => job.id.isNotEmpty)
          .toList();
    } on TimeoutException {
      throw Network.noResponse;
    } on SocketException {
      throw Network.offline;
    } on http.ClientException {
      throw Network.offline;
    }
  }

  // 현재 유저의 UserSettings를 기반으로 AI가 적합한 공고를 선별해 ancList에 저장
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

    // (2) OpenRouter 프롬프트 구성
    const systemPrompt = '''
You are a job posting matching assistant.
Select the job postings that match the user's target job roles and target companies, and return only the "id" values of those postings as a JSON array of strings.
Rules:
1. Output strictly a raw JSON array in the format ["id1", "id2"].
2. Do not include Markdown code blocks (```), greetings, or additional explanations under any circumstances.
3. If no postings match the criteria, return an empty array [].
''';

    final summaryList = allJobs
        .map((a) => {
              'id': a.id,
              'title': a.title,
              'target': a.target,
            })
        .toList();

    final userPrompt = '''
[User Preferences]
- Target Job Roles: ${targetJobs.isEmpty ? 'No restrictions (Select top 5 key postings across all roles)' : targetJobs.join(', ')}
- Target Companies: ${targetCompanies.isEmpty ? 'Not specified' : targetCompanies.join(', ')}

[Job Postings List]
${jsonEncode(summaryList)}
''';

    final aiResponse = await OpenRouterService.sendPrompt(
      prompt: userPrompt,
      systemPrompt: systemPrompt,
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
      if (start == -1 || end == -1 || end <= start) return [];

      final jsonSlice = rawResponse.substring(start, end + 1);
      final List<dynamic> list = jsonDecode(jsonSlice);
      return list.map((e) => e.toString()).toList();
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

  /// [임시 테스트용] 기존 DB 목록에 없는 더미 공고만 추가
  static Future<int> seedMockJobsToDb({bool overwriteExisting = false}) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    final mockJobs = <Announcement>[
      // --- Business / Marketing / Product / Design / HR ---
      Announcement(
        id: 'mock_001',
        title: '[NextLab] Performance Marketer',
        startPeriod: DateTime(2026, 11, 20),
        endPeriod: DateTime(2026, 12, 7),
        target: 'Marketing (Entry / Experienced)',
        company: 'NextLab',
        jobCategory: 'Marketing',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Drive user acquisition and ROAS optimization across paid digital channels for NextLab’s B2C SaaS products.',
        responsibilities: const [
          'Plan, execute, and optimize Meta, Google Ads, and Naver SA campaigns',
          'Analyze funnel conversion metrics and run A/B tests on creatives and landing pages',
          'Prepare weekly KPI dashboards and growth reports',
        ],
        requirements: const [
          'Strong analytical skills with Excel/Google Sheets or GA4',
          'Understanding of digital marketing funnels and attribution models',
        ],
        preferredQualifications: const [
          'Experience with SQL, Looker Studio, or Amplitude',
          'Hands-on paid acquisition experience in IT/SaaS startups',
        ],
        benefits: const [
          'Flexible working hours (Core time 10:00~16:00)',
          'Monthly education & book allowance',
          'Lunch support & unlimited snacks',
        ],
        techStack: const ['GA4', 'Meta Ads', 'Google Ads', 'Amplitude', 'SQL'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          'Culture Fit Interview',
          'Final Offer',
        ],
        workHours: 'Mon-Fri 09:30 ~ 18:30 (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Online application via NextLab Careers',
        contactInfo: 'NextLab Recruiting Team (recruit@nextlab.example)',
        companyOverview:
            'Data-driven consumer SaaS startup building productivity and learning platforms.',
        applyUrl:
            '[https://careers.nextlab.example/jobs/mock_001](https://careers.nextlab.example/jobs/mock_001)',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_002',
        title: '[Metics Media] Content Creator - YouTube',
        startPeriod: DateTime(2026, 11, 13),
        endPeriod: DateTime(2026, 12, 14),
        target: 'Marketing (No experience required)',
        company: 'Metics Media',
        jobCategory: 'Marketing / Media',
        career: 'No experience required',
        salary: 'Determined after interview',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Remote',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Produce educational and tech-focused YouTube videos covering digital marketing tools and creator workflows.',
        responsibilities: const [
          'Script, film, and edit 2~3 long-form YouTube videos per week',
          'Optimize video thumbnails, titles, and retention metrics',
        ],
        requirements: const [
          'Portfolio demonstrating video storytelling and editing quality',
          'Comfortable presenting in English on camera or voiceover',
        ],
        preferredQualifications: const [
          'Experience growing a YouTube channel or tech blog',
        ],
        benefits: const [
          '100% Remote work',
          'Equipment & software license support',
        ],
        techStack: const ['Premiere Pro', 'After Effects', 'YouTube Studio'],
        hiringProcess: const [
          'Portfolio Review',
          'Video Assignment',
          'Interview'
        ],
        workHours: 'Flexible remote schedule',
        recruitmentCount: '1 position',
        applyMethod: 'Online portfolio submission',
        applyUrl:
            '[https://meticsmedia.example/careers/mock_002](https://meticsmedia.example/careers/mock_002)',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_003',
        title: '[Coalition Technologies] Remote Marketing Specialist',
        startPeriod: DateTime(2026, 11, 11),
        endPeriod: DateTime(2026, 12, 14),
        target: 'Marketing (No experience required)',
        company: 'Coalition Technologies',
        jobCategory: 'Marketing',
        career: 'No experience required',
        salary: '\$50,000 - \$70,000 / yr',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Remote',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Manage SEO and paid search strategies for global e-commerce clients in a fully remote agency environment.',
        responsibilities: const [
          'Conduct keyword research, on-page SEO audits, and content briefs',
          'Collaborate with account strategists to hit client traffic targets',
        ],
        requirements: const [
          'Strong written communication skills',
          'Basic familiarity with SEO fundamentals and analytics',
        ],
        benefits: const ['100% Remote', 'Paid time off', 'Performance bonuses'],
        techStack: const ['SEO', 'Google Search Console', 'SEMrush', 'Shopify'],
        hiringProcess: const ['Application', 'Skills Test', 'Interview'],
        workHours: 'Mon-Fri (Full-time Remote)',
        applyMethod: 'Online skills assessment & application',
        applyUrl:
            '[https://coalitiontechnologies.example/jobs/mock_003](https://coalitiontechnologies.example/jobs/mock_003)',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_004',
        title: '[Toss] Product Manager (PM) / Service Planning',
        startPeriod: DateTime(2026, 11, 25),
        endPeriod: DateTime(2026, 12, 20),
        target: 'Service Planning (Entry / Experienced)',
        company: 'Viva Republica (Toss)',
        jobCategory: 'Product Management',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Own end-to-end product hypotheses, rapid experimentation, and user experience innovation across Toss financial services.',
        responsibilities: const [
          'Define product metrics and prioritize roadmap initiatives with engineers and designers',
          'Design rapid experiments and validate user value through quantitative & qualitative data',
          'Lead cross-functional product squads from discovery to launch',
        ],
        requirements: const [
          'Proven ability to break down ambiguous customer problems into actionable specs',
          'Data-driven decision-making using SQL or product analytics tools',
        ],
        preferredQualifications: const [
          'Experience launching high-traffic B2C mobile products',
          'Understanding of fintech regulations or payment ecosystems',
        ],
        benefits: const [
          'Unlimited annual leave & Friday Early-Off',
          'Comprehensive health checkup & family insurance',
          'Free meals, coffee bar, and latest workstation provided',
        ],
        techStack: const ['SQL', 'Figma', 'Amplitude', 'A/B Testing'],
        hiringProcess: const [
          'Document Review',
          '1st Job Interview',
          '2nd Culture Fit Interview',
          'Reference Check & Offer',
        ],
        workHours: 'Autonomous working hours',
        recruitmentCount: '0 positions',
        applyMethod: 'Toss Careers official portal',
        companyOverview:
            'Leading South Korean fintech platform innovating personal finance and banking.',
        applyUrl: '[https://toss.im/career](https://toss.im/career)',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_005',
        title: '[CJ CheilJedang] Brand Marketing & Global Sales',
        startPeriod: DateTime(2026, 11, 18),
        endPeriod: DateTime(2026, 12, 5),
        target: 'Marketing / Sales (Entry-level)',
        company: 'CJ CheilJedang',
        jobCategory: 'Marketing / Sales',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "4-year Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Expand K-Food brand presence in global retail channels through integrated brand campaigns and buyer partnerships.',
        responsibilities: const [
          'Assist brand positioning, packaging localization, and campaign execution',
          'Analyze regional market trends and retail channel sell-through data',
        ],
        requirements: const [
          'Bachelor’s degree expected or completed',
          'Business-level English proficiency',
        ],
        preferredQualifications: const [
          'Second foreign language (Japanese, Chinese, or Spanish)',
          'FMCG or global commerce internship experience',
        ],
        benefits: const [
          'CJ Group employee discounts (40%)',
          'Bi-weekly Friday half-day (B.I.Day)',
          'Global mobility & welfare points',
        ],
        hiringProcess: const [
          'Application',
          'CJ CAT Test',
          '1st Interview',
          'Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '00 positions',
        applyMethod: 'CJ Careers Website',
        companyOverview:
            'Global food and bio conglomerate leading K-Food innovation worldwide.',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_006',
        title: '[Kakao] People & Culture (HR / Recruiting) Specialist',
        startPeriod: DateTime(2026, 11, 22),
        endPeriod: DateTime(2026, 12, 18),
        target: 'HR / Recruiting (2+ years experience)',
        company: 'Kakao',
        jobCategory: 'HR / Recruiting',
        career: '2+ years',
        // Default values test (salary, education, employmentType, workLocation & extended details omitted)
      ),
      Announcement(
        id: 'mock_007',
        title: '[Musinsa] UX/UI Product Designer',
        startPeriod: DateTime(2026, 11, 28),
        endPeriod: DateTime(2026, 12, 25),
        target: 'Design (1+ year experience)',
        company: 'Musinsa',
        jobCategory: 'UX/UI Design',
        career: '1+ year',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Seongdong-gu, Seoul',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Design intuitive fashion discovery, recommendation, and checkout experiences for millions of Musinsa shoppers.',
        responsibilities: const [
          'Design end-to-end user flows, wireframes, and high-fidelity UI in Figma',
          'Maintain and evolve the Musinsa Design System across iOS, Android, and Web',
        ],
        requirements: const [
          '1+ year of mobile/web product design experience',
          'Portfolio showing problem definition, iteration, and measurable outcomes',
        ],
        preferredQualifications: const [
          'Experience in e-commerce or fashion platforms',
          'Prototyping skills with Framer or ProtoPie',
        ],
        benefits: const [
          'Musinsa store shopping credits',
          'Hybrid work policy & flexible commuting',
        ],
        techStack: const ['Figma', 'ProtoPie', 'Design System', 'UX Research'],
        hiringProcess: const [
          'Portfolio Screening',
          '1st Design Interview',
          '2nd Final Interview',
        ],
        workHours: 'Mon-Fri 10:00 ~ 19:00',
        recruitmentCount: '2 positions',
        applyMethod: 'Musinsa Careers Portal',
        // --- [추가 끝] ---
      ),

      // --- Engineering / Dev / AI / Data ---
      Announcement(
        id: 'mock_008',
        title: '[NAVER] AI / Machine Learning Engineer (New Grad)',
        startPeriod: DateTime(2026, 11, 24),
        endPeriod: DateTime(2026, 12, 15),
        target: 'AI/ML Engineering (Entry-level)',
        company: 'NAVER',
        jobCategory: 'AI / ML Engineering',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Research, train, and deploy large-scale recommendation and foundation models powering NAVER Search and HyperCLOVA X.',
        responsibilities: const [
          'Develop and optimize deep learning models for search ranking and NLP',
          'Build scalable training and low-latency inference pipelines on GPU clusters',
          'Collaborate with product engineers to deploy models into live services',
        ],
        requirements: const [
          'Strong proficiency in Python and PyTorch (or TensorFlow)',
          'Solid fundamentals in machine learning, linear algebra, and algorithms',
        ],
        preferredQualifications: const [
          'Publications at top-tier AI conferences (NeurIPS, ICML, CVPR, ACL)',
          'Experience with CUDA optimization, distributed training, or Kaggle competitions',
        ],
        benefits: const [
          'Connected Work (Hybrid / Remote options)',
          'NAVER 1784 campus cafeteria, fitness center, and clinic',
          'Annual welfare points & sabbatical leave',
        ],
        techStack: const [
          'Python',
          'PyTorch',
          'CUDA',
          'C++',
          'Linux',
          'Docker'
        ],
        hiringProcess: const [
          'Document Review',
          'Online Coding Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Flexible autonomous work',
        recruitmentCount: '00 positions',
        applyMethod: 'NAVER Careers Online Application',
        contactInfo: 'NAVER Talent Acquisition (recruit@navercorp.example)',
        companyOverview:
            'South Korea’s leading technology platform advancing AI, Search, Cloud, and Robotics.',
        applyUrl:
            '[https://recruit.navercorp.com](https://recruit.navercorp.com)',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_009',
        title:
            '[Samsung Electronics] System Semiconductor Design & Embedded SW',
        startPeriod: DateTime(2026, 11, 15),
        endPeriod: DateTime(2026, 12, 10),
        target: 'Hardware / Embedded (Entry-level)',
        company: 'Samsung Electronics',
        jobCategory: 'Hardware / Embedded',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Hwaseong-si, Gyeonggi-do',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Design next-generation SoC firmware, RTOS drivers, and hardware-accelerated computing modules for DS Division.',
        responsibilities: const [
          'Develop and verify low-level C/C++ firmware and device drivers',
          'Optimize power, performance, and memory efficiency on ARM/RISC-V architectures',
        ],
        requirements: const [
          'Degree in Electrical Engineering, Computer Science, or related field',
          'Strong understanding of Computer Architecture, OS, and C/C++',
        ],
        preferredQualifications: const [
          'Experience with FPGA/Verilog, RTOS, or Linux Kernel',
        ],
        benefits: const [
          'OPI / TAI performance incentives',
          'Shuttle buses, on-site meals, and housing support',
        ],
        techStack: const ['C', 'C++', 'RTOS', 'ARM', 'Linux Kernel'],
        hiringProcess: const [
          'Application',
          'SW Competency Test / GSAT',
          'Comprehensive Interview',
          'Health Check',
        ],
        workHours: 'Mon-Fri (Flexible monthly hours)',
        recruitmentCount: '00 positions',
        applyMethod: 'Samsung Careers Portal',
        companyOverview:
            'Global leader in semiconductor memory, foundry, and System LSI solutions.',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_010',
        title: '[Woowa Brothers] Mobile App Developer (Flutter / Android)',
        startPeriod: DateTime(2026, 11, 26),
        endPeriod: DateTime(2026, 12, 22),
        target: 'Mobile Development (Entry / Experienced)',
        company: 'Woowa Brothers',
        jobCategory: 'Mobile Development',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Songpa-gu, Seoul',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Build high-reliability, smooth mobile features for Baemin merchant and delivery partner applications using Flutter and Kotlin.',
        responsibilities: const [
          'Develop cross-platform UI and state management architecture in Flutter',
          'Improve app startup performance, frame stability, and crash-free rates',
          'Write unit/widget tests and participate in peer code reviews',
        ],
        requirements: const [
          'Experience building and deploying apps with Flutter (Dart) or Android (Kotlin)',
          'Understanding of REST APIs, asynchronous programming, and local storage',
        ],
        preferredQualifications: const [
          'Experience with Firebase, Riverpod/BLoC, and CI/CD pipelines',
          'Published personal or team apps on Play Store / App Store',
        ],
        benefits: const [
          '32-hour workweek (Mon afternoon start)',
          'Annual book & conference support',
          'Baemin points & remote work flexibility',
        ],
        techStack: const ['Flutter', 'Dart', 'Kotlin', 'Firebase', 'Git'],
        hiringProcess: const [
          'Document Review',
          'Coding / Assignment Test',
          '1st Tech Interview',
          '2nd Final Interview',
        ],
        workHours: '32 hours/week (Mon 13:00 start)',
        recruitmentCount: '3 positions',
        applyMethod: 'Woowa Brothers Career Site',
        companyOverview:
            'Operator of Baedal Minjok, Korea’s No.1 food delivery and quick-commerce platform.',
        applyUrl: '[https://career.woowahan.com](https://career.woowahan.com)',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_011',
        title: '[Coupang] Backend Software Engineer (Java / Spring)',
        startPeriod: DateTime(2026, 11, 20),
        endPeriod: DateTime(2026, 12, 3),
        // D-Day test (Dec 3, 2026)
        target: 'Backend Development (3+ years experience)',
        company: 'Coupang',
        jobCategory: 'Backend Development',
        career: '3+ years',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Songpa-gu, Seoul',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Architect high-throughput distributed backend services supporting Rocket Delivery order fulfillment.',
        responsibilities: const [
          'Design and operate microservices handling tens of thousands of TPS',
          'Optimize database indexing, caching, and asynchronous event processing',
        ],
        requirements: const [
          '3+ years of backend development with Java & Spring Boot',
          'Experience with RDBMS (MySQL) and distributed messaging (Kafka)',
        ],
        preferredQualifications: const [
          'Large-scale e-commerce traffic engineering experience',
        ],
        benefits: const [
          'Competitive compensation + RSU stock grants',
          'Medical & dental insurance for family',
        ],
        techStack: const ['Java', 'Spring Boot', 'Kafka', 'MySQL', 'AWS'],
        hiringProcess: const [
          'Resume Review',
          'Phone Screen',
          'Onsite Technical Loops',
          'Offer',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        applyMethod: 'Coupang Jobs Portal',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_012',
        title: '[Karrot] Data Analyst',
        startPeriod: DateTime(2026, 11, 27),
        endPeriod: DateTime(2026, 12, 28),
        target: 'Data Analytics (No experience required)',
        company: 'Karrot',
        jobCategory: 'Data Analytics',
        career: 'No experience required',
        salary: 'Determined after interview',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Seocho-gu, Seoul',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Uncover hyper-local community insights and guide product decisions across Karrot’s marketplace and local business features.',
        responsibilities: const [
          'Define core product KPIs and build self-serve BI dashboards',
          'Design and evaluate randomized A/B experiments statistically',
        ],
        requirements: const [
          'Proficiency in SQL and Python (Pandas, NumPy)',
          'Ability to translate statistical analysis into clear product recommendations',
        ],
        preferredQualifications: const [
          'Experience with BigQuery, dbt, or causal inference methods',
        ],
        benefits: const [
          'Unlimited educational support',
          'Flexible working hours & lunch provided',
        ],
        techStack: const [
          'SQL',
          'Python',
          'BigQuery',
          'Tableau',
          'A/B Testing'
        ],
        hiringProcess: const [
          'Document Review',
          'SQL & Data Case Test',
          '1st Job Interview',
          'Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Karrot Team Careers',
        companyOverview:
            'Hyper-local community and secondhand marketplace connecting neighbors.',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_013',
        title:
            '[Hyundai Motor Company] Autonomous Driving Perception Researcher',
        startPeriod: DateTime(2026, 11, 19),
        endPeriod: DateTime(2026, 12, 19),
        target: 'AI / Robotics (Entry / Master’s)',
        company: 'Hyundai Motor Company',
        jobCategory: 'AI / Robotics',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Master's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Hwaseong-si, Gyeonggi-do (Namyang R&D Center)',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Research multi-sensor fusion (Camera, LiDAR, Radar) 3D object detection and tracking algorithms for Level 3/4 autonomous vehicles.',
        responsibilities: const [
          'Design real-time 3D perception neural networks and sensor fusion pipelines',
          'Validate algorithms in simulation and real-vehicle road tests',
        ],
        requirements: const [
          'Master’s or Ph.D. in AI, Robotics, Computer Vision, or related discipline',
          'Strong C++ and Python implementation skills with PyTorch/TensorRT',
        ],
        preferredQualifications: const [
          'Experience with ROS2, OpenMP/CUDA parallelization, or autonomous datasets',
        ],
        benefits: const [
          'Employee vehicle purchase discount',
          'R&D center dormitory & shuttle bus support',
        ],
        techStack: const [
          'C++',
          'Python',
          'PyTorch',
          'CUDA',
          'ROS2',
          'TensorRT'
        ],
        hiringProcess: const [
          'Document Review',
          '1st Technical Presentation',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '0 positions',
        applyMethod: 'Hyundai Careers Website',
        companyOverview:
            'Global mobility innovator advancing EVs, robotics, and autonomous driving.',
        // --- [추가 끝] ---
      ),
      Announcement(
        id: 'mock_014',
        title: '[LG CNS] Cloud Infrastructure & DevOps Engineer',
        startPeriod: DateTime(2026, 11, 21),
        endPeriod: DateTime(2026, 12, 31),
        target: 'Cloud / Infrastructure (Entry-level)',
        company: 'LG CNS',
        jobCategory: 'Cloud / Infrastructure',
        career: 'Entry-level',
        // Default values test
      ),

      // --- Expired Job Filter Test ---
      Announcement(
        id: 'mock_015',
        title: '[SK Telecom] Frontend Web Developer (Expired Test)',
        startPeriod: DateTime(2026, 11, 1),
        endPeriod: DateTime(2026, 11, 28),
        // Expired
        target: 'Frontend Development (Entry / Experienced)',
        company: 'SK Telecom',
        jobCategory: 'Frontend Development',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        // --- [추가] 확장 상세 필드 ---
        description:
            'Develop responsive web dashboards and AI service interfaces using React and TypeScript.',
        techStack: const ['React', 'TypeScript', 'Next.js'],
        hiringProcess: const ['Document Review', 'Coding Test', 'Interview'],
        // --- [추가 끝] ---
      ),
    ];

    try {
      final snapshot = await Network.run(
            () => _jobsCollectionRef.get(const GetOptions(source: Source.server)),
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

      final jobsToWrite = overwriteExisting
          ? mockJobs
          : mockJobs
          .where((job) => !existingDocIds.contains(_toDocId(job.id)))
          .toList();

      if (jobsToWrite.isEmpty && deleteRefs.isEmpty) {
        log('No new mock jobs to add. (Kept ${existingDocIds.length} existing docs)');
        return 0;
      }

      final docsToWrite = jobsToWrite
          .map(
            (job) => MapEntry(
          _jobsCollectionRef.doc(_toDocId(job.id)),
          {
            ...job.toJson(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
        ),
      )
          .toList();

      await _commitBatchOperations(
        deleteRefs: deleteRefs,
        docsToWrite: docsToWrite,
      );

      log('Saved ${jobsToWrite.length} mock jobs as individual docs (overwrite=$overwriteExisting)');
      return jobsToWrite.length;
    } on FirebaseException catch (e) {
      log('Failed to save mock jobs: ${e.code} / ${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }
}
