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
      Announcement(
        id: 'mock_016',
        title: '[KB Kookmin Bank] Financial Risk Analyst',
        startPeriod: DateTime(2026, 12, 1),
        endPeriod: DateTime(2026, 12, 24),
        target: 'Finance / Risk (Entry-level)',
        company: 'KB Kookmin Bank',
        jobCategory: 'Finance / Risk',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yeongdeungpo-gu, Seoul',
        description:
        'Evaluate credit, market, and operational risk models to maintain financial stability across retail and corporate portfolios.',
        responsibilities: const [
          'Monitor credit risk indicators and perform stress-testing simulations',
          'Prepare regulatory risk reports for internal committees and financial authorities',
          'Assist in validating quantitative risk scoring models',
        ],
        requirements: const [
          'Degree in Economics, Finance, Statistics, or Mathematics',
          'Proficiency in Excel and basic statistical analysis tools',
        ],
        preferredQualifications: const [
          'CFA, FRM, or Credit Analyst certification',
          'Experience with Python, R, or SAS for financial modeling',
        ],
        benefits: const [
          'Employee housing loan support',
          'Annual welfare points & comprehensive medical checkup',
          'Tuition assistance for job-related certifications',
        ],
        techStack: const ['Excel', 'Python', 'SQL', 'SAS', 'Risk Modeling'],
        hiringProcess: const [
          'Document Review',
          'Written Exam (NCS & Finance)',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '00 positions',
        applyMethod: 'KB Kookmin Bank Careers Portal',
        contactInfo: 'KB Recruiting Center (recruit@kbfg.example)',
        companyOverview:
        'One of South Korea’s leading commercial banks providing retail, corporate, and digital financial services.',
        applyUrl: 'https://kbstar.careers.example/jobs/mock_016',
      ),
      Announcement(
        id: 'mock_017',
        title: '[Krafton] Game Business Development Manager',
        startPeriod: DateTime(2026, 12, 2),
        endPeriod: DateTime(2026, 12, 28),
        target: 'Business Development (2+ years experience)',
        company: 'Krafton',
        jobCategory: 'Business Development',
        career: '2+ years',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Identify global publishing opportunities, negotiate IP partnerships, and expand PC/console game distribution worldwide.',
        responsibilities: const [
          'Source and evaluate external game studios for publishing and investment',
          'Negotiate licensing contracts and platform partnership terms',
          'Analyze global gaming market trends and regional monetization strategies',
        ],
        requirements: const [
          '2+ years of experience in gaming BD, publishing, or tech partnerships',
          'Fluent business English for global contract negotiations',
        ],
        preferredQualifications: const [
          'Deep passion for PC/Console and live-service games',
          'Experience working with Steam, PlayStation, or Xbox platform teams',
        ],
        benefits: const [
          'Flexible working hours & lunch allowance',
          'Annual wellness & gaming hardware support',
          'Global conference attendance support',
        ],
        techStack: const ['Market Research', 'Contract Negotiation', 'Excel', 'PowerPoint'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
          'Offer',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Krafton Careers Website',
        contactInfo: 'Krafton Talent Acquisition (ta@krafton.example)',
        companyOverview:
        'Global game developer and publisher behind PUBG: Battlegrounds and diverse creative studios.',
        applyUrl: 'https://krafton.com/careers/mock_017',
      ),
      Announcement(
        id: 'mock_018',
        title: '[Amorepacific] Global PR & Communications Specialist',
        startPeriod: DateTime(2026, 11, 29),
        endPeriod: DateTime(2026, 12, 18),
        target: 'PR / Communications (Entry / Experienced)',
        company: 'Amorepacific',
        jobCategory: 'PR / Communications',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yongsan-gu, Seoul',
        description:
        'Build global brand reputation and manage media relations across North America, Europe, and APAC beauty markets.',
        responsibilities: const [
          'Draft English/Korean press releases, media kits, and executive speeches',
          'Coordinate global influencer seeding campaigns and media press events',
          'Monitor global media coverage and manage brand crisis communications',
        ],
        requirements: const [
          'Excellent writing and storytelling skills in both Korean and English',
          'Strong understanding of global beauty trends and media landscapes',
        ],
        preferredQualifications: const [
          'PR agency or beauty/fashion brand communications experience',
          'Second foreign language proficiency (Japanese, French, or Chinese)',
        ],
        benefits: const [
          'Employee discounts on Amorepacific beauty brands',
          'On-site fitness center, daycare, and rooftop garden',
          'Flexible commuting hours',
        ],
        techStack: const ['Media Relations', 'PR Strategy', 'Social Listening', 'Copywriting'],
        hiringProcess: const [
          'Document Review',
          '1st Competency Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30 (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Amorepacific Careers Portal',
        contactInfo: 'AP Recruiting Team (recruit@amorepacific.example)',
        companyOverview:
        'Leading global K-Beauty company operating iconic skincare and cosmetics brands worldwide.',
        applyUrl: 'https://careers.apgroup.example/jobs/mock_018',
      ),
      Announcement(
        id: 'mock_019',
        title: '[Korean Air] Operations & Logistics Planner',
        startPeriod: DateTime(2026, 11, 25),
        endPeriod: DateTime(2026, 12, 12),
        target: 'Logistics / SCM (Entry-level)',
        company: 'Korean Air',
        jobCategory: 'Logistics / SCM',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "4-year Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangseo-gu, Seoul',
        description:
        'Optimize global air cargo routing, capacity allocation, and supply chain operations across international hubs.',
        responsibilities: const [
          'Plan air cargo load distribution and monitor international freight schedules',
          'Coordinate with overseas airport stations and customs brokers',
          'Analyze route profitability and operational turnaround metrics',
        ],
        requirements: const [
          'Bachelor’s degree expected or completed',
          'Valid English proficiency score (TOEIC 800+ or OPIc IH+)',
        ],
        preferredQualifications: const [
          'CPIM, CSCP, or Logistics Manager (물류관리사) certification',
          'Major in Industrial Engineering, International Trade, or Logistics',
        ],
        benefits: const [
          'Discounted employee and family flight tickets',
          'Medical support & welfare points',
          'Shuttle bus service & on-site cafeteria',
        ],
        techStack: const ['SCM', 'ERP', 'Excel', 'Logistics Optimization'],
        hiringProcess: const [
          'Application',
          '1st Interview',
          '2nd English & Practical Interview',
          '3rd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '00 positions',
        applyMethod: 'Korean Air Recruit Website',
        contactInfo: 'Korean Air HR Team (hr@koreanair.example)',
        companyOverview:
        'Flag carrier of South Korea and one of the world’s top global passenger and cargo airlines.',
        applyUrl: 'https://koreanair.recruiter.example/jobs/mock_019',
      ),
      Announcement(
        id: 'mock_020',
        title: '[Shinhan Card] Corporate Strategy & M&A Associate',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 27),
        target: 'Strategy / Planning (3+ years experience)',
        company: 'Shinhan Card',
        jobCategory: 'Strategy / Planning',
        career: '3+ years',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        description:
        'Formulate mid-to-long-term corporate strategy, evaluate fintech investment targets, and drive new business incubation.',
        responsibilities: const [
          'Conduct financial valuation, due diligence, and market sizing for M&A deals',
          'Prepare executive strategy decks for board meetings and quarterly reviews',
          'Track global payment industry disruptions and digital banking trends',
        ],
        requirements: const [
          '3+ years in strategy consulting, investment banking, or corporate strategy',
          'Strong financial modeling and executive presentation skills',
        ],
        preferredQualifications: const [
          'CPA, CFA, or MBA degree',
          'Experience in fintech, payments, or financial services',
        ],
        benefits: const [
          'Performance-based annual bonus',
          'Comprehensive health checkup & family insurance',
          'Sabbatical leave program',
        ],
        techStack: const ['Financial Modeling', 'Valuation', 'PowerPoint', 'Excel'],
        hiringProcess: const [
          'Document Review',
          'Case Study Interview',
          'Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '1 position',
        applyMethod: 'Shinhan Card Careers Portal',
        companyOverview:
        'Leading credit card and digital payment platform in South Korea with over 30 million customers.',
        applyUrl: 'https://shinhancard.careers.example/jobs/mock_020',
      ),
      Announcement(
        id: 'mock_021',
        title: '[HYBE] IP & Licensing Legal Counsel',
        startPeriod: DateTime(2026, 12, 1),
        endPeriod: DateTime(2026, 12, 30),
        target: 'Legal / Compliance (2+ years experience)',
        company: 'HYBE',
        jobCategory: 'Legal / Compliance',
        career: '2+ years',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yongsan-gu, Seoul',
        description:
        'Manage global intellectual property protection, artist content licensing, and entertainment contract reviews.',
        responsibilities: const [
          'Draft and review global music publishing, merchandising, and IP licensing agreements',
          'Advise business units on copyright, trademark, and platform compliance issues',
          'Coordinate with overseas law firms on international IP enforcement',
        ],
        requirements: const [
          'Licensed attorney (Korea or US Bar) with 2+ years of legal practice',
          'Strong command of English legal drafting and negotiation',
        ],
        preferredQualifications: const [
          'Experience in entertainment, media, or IT intellectual property law',
        ],
        benefits: const [
          'Unlimited annual leave & autonomous working hours',
          'In-house cafeteria, gym, and wellness clinic',
          'Annual self-development allowance',
        ],
        techStack: const ['IP Law', 'Contract Drafting', 'Copyright', 'Global Compliance'],
        hiringProcess: const [
          'Document Review',
          '1st Legal Interview',
          '2nd Culture & Executive Interview',
        ],
        workHours: 'Autonomous working hours',
        recruitmentCount: '2 positions',
        applyMethod: 'HYBE Careers Portal',
        companyOverview:
        'Global entertainment lifestyle platform company innovating music, fandom, and IP experiences.',
        applyUrl: 'https://careers.hybecorp.example/jobs/mock_021',
      ),
      Announcement(
        id: 'mock_022',
        title: '[29CM] Brand Content Designer',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 29),
        target: 'Graphic / Brand Design (1+ year experience)',
        company: '29CM',
        jobCategory: 'Graphic / Brand Design',
        career: '1+ year',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Seongdong-gu, Seoul',
        description:
        'Craft editorial visual storytelling, brand showcase pages, and seasonal campaign graphics for curated lifestyle brands.',
        responsibilities: const [
          'Design brand PT (editorial showcase) layouts, banners, and promotional visuals',
          'Collaborate with copywriters and MDs to define visual direction for campaigns',
          'Maintain consistent brand identity across web, mobile app, and offline pop-ups',
        ],
        requirements: const [
          '1+ year of experience in brand, editorial, or commerce graphic design',
          'Portfolio demonstrating typography, layout sense, and visual storytelling',
        ],
        preferredQualifications: const [
          'Motion graphics skills (After Effects) or 3D visual tools (Blender/C4D)',
          'Experience in fashion, lifestyle, or editorial commerce platforms',
        ],
        benefits: const [
          '29CM shopping credits & birthday gift',
          'Hybrid remote work policy',
          'Flexible working hours',
        ],
        techStack: const ['Figma', 'Photoshop', 'Illustrator', 'After Effects'],
        hiringProcess: const [
          'Portfolio Review',
          '1st Design Interview',
          '2nd Final Interview',
        ],
        workHours: 'Mon-Fri 10:00 ~ 19:00',
        recruitmentCount: '2 positions',
        applyMethod: '29CM Careers Website',
        companyOverview:
        'Curated online select shop known for distinctive brand storytelling and lifestyle commerce.',
        applyUrl: 'https://careers.29cm.example/jobs/mock_022',
      ),
      Announcement(
        id: 'mock_023',
        title: '[Yanolja] B2B Enterprise Account Executive',
        startPeriod: DateTime(2026, 11, 27),
        endPeriod: DateTime(2026, 12, 13),
        target: 'B2B Sales (Entry / Experienced)',
        company: 'Yanolja',
        jobCategory: 'B2B Sales',
        career: 'Entry / Experienced',
        salary: 'Negotiable + Sales Incentive',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Drive SaaS cloud adoption among hotel chains and hospitality enterprises across domestic and global markets.',
        responsibilities: const [
          'Manage full B2B sales cycle from outbound prospecting to contract closing',
          'Deliver tailored product demos of Yanolja Cloud PMS and booking solutions',
          'Build long-term client relationships to drive upsell and renewal revenue',
        ],
        requirements: const [
          'Strong communication, negotiation, and consultative selling skills',
          'Goal-oriented mindset with proven ability to meet quarterly targets',
        ],
        preferredQualifications: const [
          'Experience in B2B SaaS sales or hospitality/travel industry',
          'Familiarity with Salesforce or HubSpot CRM',
        ],
        benefits: const [
          'Uncapped sales commission structure',
          'Annual Yanolja travel & accommodation points',
          'Flexible working hours',
        ],
        techStack: const ['Salesforce', 'B2B SaaS', 'CRM', 'Negotiation'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '3 positions',
        applyMethod: 'Yanolja Careers Portal',
        companyOverview:
        'Global travel tech and hospitality cloud platform powering hotels and leisure businesses.',
        applyUrl: 'https://careers.yanolja.example/jobs/mock_023',
      ),
      Announcement(
        id: 'mock_024',
        title: '[Kurly] Merchandiser (MD) - Fresh Food',
        startPeriod: DateTime(2026, 12, 2),
        endPeriod: DateTime(2026, 12, 21),
        target: 'MD / Merchandising (1+ year experience)',
        company: 'Kurly',
        jobCategory: 'MD / Merchandising',
        career: '1+ year',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Discover premium fresh produce, negotiate with partner farms and suppliers, and manage category revenue growth.',
        responsibilities: const [
          'Source differentiated fresh food products and manage vendor onboarding',
          'Plan seasonal promotions, pricing strategies, and inventory turnover',
          'Analyze daily sales metrics and customer repurchase rates',
        ],
        requirements: const [
          '1+ year of merchandising or retail buying experience in food/e-commerce',
          'Strong data literacy with Excel and category P&L management',
        ],
        preferredQualifications: const [
          'Experience developing Private Brand (PB) food products',
          'Understanding of cold-chain logistics and fresh food QA standards',
        ],
        benefits: const [
          'Kurly Purple Pass & monthly shopping credits',
          'Refresh leave & comprehensive health checkup',
        ],
        techStack: const ['Excel', 'Category Management', 'P&L Analysis', 'Pricing'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:30 ~ 18:30',
        recruitmentCount: '2 positions',
        applyMethod: 'Kurly Careers Website',
        companyOverview:
        'Korea’s pioneering dawn-delivery e-commerce platform specializing in curated food and beauty.',
        applyUrl: 'https://kurly.career.example/jobs/mock_024',
      ),
      Announcement(
        id: 'mock_025',
        title: '[Samil PwC] Management Consulting Associate',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 31),
        target: 'Consulting (Entry-level)',
        company: 'Samil PwC',
        jobCategory: 'Consulting',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yongsan-gu, Seoul',
        description:
        'Advise enterprise clients on digital transformation, operational efficiency, and ESG strategy initiatives.',
        responsibilities: const [
          'Conduct industry benchmarking, stakeholder interviews, and quantitative analysis',
          'Build structured strategic recommendations and client presentation deliverables',
          'Support project managers across multi-disciplinary consulting engagements',
        ],
        requirements: const [
          'Bachelor’s degree or expected graduate with strong logical problem-solving skills',
          'Proficiency in PowerPoint and Excel data modeling',
        ],
        preferredQualifications: const [
          'Prior internship at a strategy consulting firm or financial institution',
          'Business-level English proficiency',
        ],
        benefits: const [
          'Structured global training & mentorship programs',
          'Welfare points & annual health screening',
          'Flexible work arrangements between engagements',
        ],
        techStack: const ['Strategy', 'PowerPoint', 'Excel', 'Data Analysis'],
        hiringProcess: const [
          'Document Review',
          'Online Aptitude Test',
          'Case Interview',
          'Partner Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '00 positions',
        applyMethod: 'Samil PwC Careers Portal',
        companyOverview:
        'Leading global professional services network providing audit, tax, and management consulting.',
        applyUrl: 'https://careers.pwc.example/jobs/mock_025',
      ),

      // --- Additional Engineering / Dev / Security / Bio / Energy / Game (mock_026 ~ mock_035) ---
      Announcement(
        id: 'mock_026',
        title: '[LINE Plus] iOS Mobile Engineer (Swift)',
        startPeriod: DateTime(2026, 12, 1),
        endPeriod: DateTime(2026, 12, 26),
        target: 'Mobile Development (Entry / Experienced)',
        company: 'LINE Plus',
        jobCategory: 'Mobile Development',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Develop high-performance iOS features for the global LINE messenger app serving over 190 million monthly active users.',
        responsibilities: const [
          'Build and maintain scalable iOS UI and networking modules in Swift',
          'Optimize app launch time, memory footprint, and battery consumption',
          'Collaborate with global engineering teams in Japan, Taiwan, and Thailand',
        ],
        requirements: const [
          'Strong proficiency in Swift, UIKit, or SwiftUI',
          'Solid understanding of iOS app lifecycle, concurrency, and REST/gRPC APIs',
        ],
        preferredQualifications: const [
          'Experience with TCA, Combine, or large-scale modular iOS architectures',
          'Contributions to open-source iOS libraries',
        ],
        benefits: const [
          'Hybrid Work (Remote-first options)',
          'Annual technical book & conference budget',
          'Latest MacBook Pro and mobile test devices provided',
        ],
        techStack: const ['Swift', 'SwiftUI', 'UIKit', 'Combine', 'Xcode'],
        hiringProcess: const [
          'Document Review',
          'Online Coding Test',
          '1st Technical Interview',
          '2nd Final Interview',
        ],
        workHours: 'Flexible autonomous work',
        recruitmentCount: '3 positions',
        applyMethod: 'LINE Careers Portal',
        companyOverview:
        'Global tech company developing the LINE messaging platform and digital ecosystem.',
        applyUrl: 'https://careers.linecorp.example/jobs/mock_026',
      ),
      Announcement(
        id: 'mock_027',
        title: '[AhnLab] Information Security & Threat Analyst',
        startPeriod: DateTime(2026, 11, 30),
        endPeriod: DateTime(2026, 12, 20),
        target: 'Information Security (Entry-level)',
        company: 'AhnLab',
        jobCategory: 'Information Security',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Analyze emerging malware, ransomware, and APT attack vectors to strengthen endpoint and cloud security intelligence.',
        responsibilities: const [
          'Perform static and dynamic reverse engineering on suspicious binaries',
          'Author threat intelligence reports and detection signatures (YARA/Snort)',
          'Respond to critical security incidents and zero-day vulnerabilities',
        ],
        requirements: const [
          'Understanding of OS internals (Windows/Linux), networking, and assembly',
          'Proficiency in Python or C/C++ for automating malware analysis',
        ],
        preferredQualifications: const [
          'Information Security Engineer (정보보안기사) or OSCP certification',
          'CTF competition awards or vulnerability research experience (CVE)',
        ],
        benefits: const [
          'Flexible working hours & refreshment leave',
          'Security conference (DEF CON, Black Hat) attendance support',
          'On-site cafeteria and shuttle bus',
        ],
        techStack: const ['Python', 'C', 'IDA Pro', 'YARA', 'Linux', 'Network Security'],
        hiringProcess: const [
          'Document Review',
          'Security Practical Test',
          '1st Tech Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00 (Flexible)',
        recruitmentCount: '0 positions',
        applyMethod: 'AhnLab Careers Website',
        companyOverview:
        'South Korea’s premier cybersecurity company delivering endpoint, network, and cloud security solutions.',
        applyUrl: 'https://ahnlab.recruiter.example/jobs/mock_027',
      ),
      Announcement(
        id: 'mock_028',
        title: '[Nexon] Game Client Programmer (Unreal Engine / C++)',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 29),
        target: 'Game Development (Entry / Experienced)',
        company: 'Nexon Korea',
        jobCategory: 'Game Development',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Implement core combat mechanics, rendering optimizations, and UI systems for a next-generation AAA action RPG.',
        responsibilities: const [
          'Develop character movement, combat, and AI behavior systems in Unreal Engine 5',
          'Profile and optimize CPU/GPU frame times for PC and console targets',
          'Collaborate closely with technical artists and game designers',
        ],
        requirements: const [
          'Strong C++ programming skills and solid computer science fundamentals',
          'Understanding of 3D math, linear algebra, and game loop architecture',
        ],
        preferredQualifications: const [
          'Hands-on project experience with Unreal Engine 5 or DirectX 12',
          'Experience optimizing multi-threaded game engines',
        ],
        benefits: const [
          'Recharging leave (up to 20 days) + travel allowance',
          'Nexon welfare points & on-site fitness center',
          'Free breakfast, lunch, and dinner at campus cafeteria',
        ],
        techStack: const ['C++', 'Unreal Engine 5', 'DirectX', 'HLSL', 'Git'],
        hiringProcess: const [
          'Document & Portfolio Review',
          'Online Coding Test',
          '1st Technical Interview',
          '2nd Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '00 positions',
        applyMethod: 'Nexon Careers Portal',
        companyOverview:
        'Global leader in online and multi-platform interactive entertainment.',
        applyUrl: 'https://career.nexon.example/jobs/mock_028',
      ),
      Announcement(
        id: 'mock_029',
        title: '[Samsung Biologics] Bioprocess Validation Engineer',
        startPeriod: DateTime(2026, 11, 28),
        endPeriod: DateTime(2026, 12, 14),
        target: 'Bio / Pharma (Entry-level)',
        company: 'Samsung Biologics',
        jobCategory: 'Bio / Pharma',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yeonsu-gu, Incheon (Songdo)',
        description:
        'Ensure cGMP compliance and validate large-scale biopharmaceutical manufacturing processes for global CDMO clients.',
        responsibilities: const [
          'Author and execute IQ/OQ/PQ validation protocols for bioreactors and purification lines',
          'Analyze process data to verify batch consistency and regulatory compliance',
          'Support FDA, EMA, and MFDS regulatory inspections',
        ],
        requirements: const [
          'Degree in Biotechnology, Chemical Engineering, Pharmacy, or Life Sciences',
          'Understanding of cGMP guidelines and bioprocess fundamentals',
        ],
        preferredQualifications: const [
          'Experience with statistical process control (Minitab/JMP)',
          'Business-level English communication skills',
        ],
        benefits: const [
          'Songdo dormitory & metropolitan shuttle bus network',
          'OPI / TAI performance incentives',
          'On-site medical clinic and childcare center',
        ],
        techStack: const ['cGMP', 'Bioprocess', 'Minitab', 'Quality Validation'],
        hiringProcess: const [
          'Application',
          'GSAT',
          'Comprehensive Interview',
          'Health Check',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '00 positions',
        applyMethod: 'Samsung Careers Portal',
        companyOverview:
        'World-leading Contract Development and Manufacturing Organization (CDMO) for biopharmaceuticals.',
        applyUrl: 'https://samsungbiologics.careers.example/jobs/mock_029',
      ),
      Announcement(
        id: 'mock_030',
        title: '[LG Energy Solution] Battery Cell R&D Engineer',
        startPeriod: DateTime(2026, 12, 1),
        endPeriod: DateTime(2026, 12, 23),
        target: 'Chemical / Battery (Entry / Master’s)',
        company: 'LG Energy Solution',
        jobCategory: 'Chemical / Battery',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Master's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yuseong-gu, Daejeon',
        description:
        'Research high-energy-density cathode/anode materials and next-generation solid-state EV battery cell designs.',
        responsibilities: const [
          'Design and fabricate prototype lithium-ion and solid-state battery cells',
          'Perform electrochemical characterization (EIS, cycle life, thermal stability)',
          'Collaborate with manufacturing teams to scale up R&D innovations',
        ],
        requirements: const [
          'Master’s or Ph.D. in Chemical Engineering, Materials Science, or Chemistry',
          'Hands-on research experience in electrochemistry or battery materials',
        ],
        preferredQualifications: const [
          'Published papers or patents in secondary battery technology',
          'Experience with COMSOL or Python data analysis',
        ],
        benefits: const [
          'R&D campus housing support & shuttle buses',
          'Performance bonuses & LG affiliate employee discounts',
          'Comprehensive medical checkup for family',
        ],
        techStack: const ['Electrochemistry', 'Battery Cell Design', 'COMSOL', 'Python'],
        hiringProcess: const [
          'Document Review',
          'LG Way Fit Test',
          '1st Technical Presentation',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '00 positions',
        applyMethod: 'LG Careers Website',
        companyOverview:
        'Global leader in advanced lithium-ion battery technology for EVs and energy storage systems.',
        applyUrl: 'https://careers.lg.example/jobs/mock_030',
      ),
      Announcement(
        id: 'mock_031',
        title: '[KakaoBank] Data Engineer (Spark / Airflow)',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 30),
        target: 'Data Engineering (2+ years experience)',
        company: 'KakaoBank',
        jobCategory: 'Data Engineering',
        career: '2+ years',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Build and operate petabyte-scale batch and real-time data pipelines powering financial analytics and fraud detection.',
        responsibilities: const [
          'Architect reliable ETL/ELT pipelines using Apache Spark, Kafka, and Airflow',
          'Manage data lakehouse storage, schema governance, and query performance',
          'Support data scientists and analysts with clean, low-latency datasets',
        ],
        requirements: const [
          '2+ years of experience building distributed data pipelines in Python or Scala',
          'Strong SQL optimization skills and experience with Hadoop/Spark ecosystems',
        ],
        preferredQualifications: const [
          'Experience with Apache Iceberg, Trino, or Kubernetes',
          'Background in fintech or high-security financial data environments',
        ],
        benefits: const [
          'Flexible working hours & 1-month paid sabbatical every 3 years',
          'Annual welfare card & medical insurance for family',
          'Free snacks, coffee, and technical book support',
        ],
        techStack: const ['Python', 'Apache Spark', 'Airflow', 'Kafka', 'SQL'],
        hiringProcess: const [
          'Document Review',
          'Coding Test',
          '1st Technical Interview',
          '2nd Culture Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'KakaoBank Careers Portal',
        companyOverview:
        'South Korea’s leading mobile-first internet bank serving over 23 million customers.',
        applyUrl: 'https://recruit.kakaobank.example/jobs/mock_031',
      ),
      Announcement(
        id: 'mock_032',
        title: '[Dunamu] Blockchain Smart Contract Engineer',
        startPeriod: DateTime(2026, 12, 2),
        endPeriod: DateTime(2026, 12, 25),
        target: 'Blockchain / Web3 (1+ year experience)',
        company: 'Dunamu',
        jobCategory: 'Blockchain / Web3',
        career: '1+ year',
        salary: 'Determined after interview',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Design, audit, and deploy secure smart contracts and Layer-2 blockchain protocols for Web3 financial services.',
        responsibilities: const [
          'Write gas-optimized, secure smart contracts in Solidity and Rust',
          'Develop automated test suites and coordinate external security audits',
          'Integrate on-chain indexing and wallet infrastructure with backend services',
        ],
        requirements: const [
          '1+ year of smart contract development experience (Solidity or Rust)',
          'Deep understanding of EVM architecture, consensus mechanisms, and DeFi security',
        ],
        preferredQualifications: const [
          'Experience with Foundry, Hardhat, or Zero-Knowledge (ZK) proofs',
          'Contributions to open-source Web3 protocols',
        ],
        benefits: const [
          'Industry-leading compensation & welfare points',
          'Full meal support & latest workstation setup',
          'Comprehensive health checkup for employees and family',
        ],
        techStack: const ['Solidity', 'Rust', 'TypeScript', 'Foundry', 'EVM'],
        hiringProcess: const [
          'Document Review',
          'Technical Assignment',
          '1st Tech Interview',
          '2nd Final Interview',
        ],
        workHours: 'Mon-Fri 10:00 ~ 19:00',
        recruitmentCount: '2 positions',
        applyMethod: 'Dunamu Careers Website',
        companyOverview:
        'Fintech and blockchain leader operating Upbit, Korea’s largest digital asset exchange.',
        applyUrl: 'https://dunamu.com/careers/mock_032',
      ),
      Announcement(
        id: 'mock_033',
        title: '[Channel Corp] QA Automation Engineer',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 22),
        target: 'QA / Testing (Entry / Experienced)',
        company: 'Channel Corp',
        jobCategory: 'QA / Testing',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Build end-to-end automated testing frameworks to guarantee rock-solid reliability for Channel Talk’s global B2B SaaS messenger.',
        responsibilities: const [
          'Develop and maintain automated E2E test suites for Web, iOS, and Android',
          'Integrate automated regression tests into GitHub Actions CI/CD pipelines',
          'Collaborate with developers to triage bugs and improve test coverage',
        ],
        requirements: const [
          'Experience writing automated tests using Playwright, Cypress, or Appium',
          'Proficiency in TypeScript or Python',
        ],
        preferredQualifications: const [
          'Experience testing real-time WebSocket or VoIP communication apps',
          'ISTQB certification',
        ],
        benefits: const [
          'Flexible working hours & remote work days',
          'Unlimited book & online course support',
          'Lunch and dinner provided',
        ],
        techStack: const ['Playwright', 'Appium', 'TypeScript', 'Python', 'GitHub Actions'],
        hiringProcess: const [
          'Document Review',
          '1st Technical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Channel Corp Careers Portal',
        companyOverview:
        'All-in-one AI business messenger and CRM platform powering over 160,000 global businesses.',
        applyUrl: 'https://channel.io/careers/mock_033',
      ),
      Announcement(
        id: 'mock_034',
        title: '[POSCO] Smart Factory Automation Engineer',
        startPeriod: DateTime(2026, 11, 26),
        endPeriod: DateTime(2026, 12, 11),
        target: 'Industrial / Mechanical (Entry-level)',
        company: 'POSCO',
        jobCategory: 'Industrial / Mechanical',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Pohang-si, Gyeongsangbuk-do',
        description:
        'Deploy industrial IoT sensors, PLC control systems, and predictive maintenance automation across smart steelworks.',
        responsibilities: const [
          'Design and maintain PLC/SCADA automation control logic for production lines',
          'Integrate real-time equipment sensor data for anomaly detection',
          'Improve manufacturing yield and energy efficiency through process automation',
        ],
        requirements: const [
          'Degree in Mechanical, Electrical, Control, or Industrial Engineering',
          'Understanding of control theory, PLC programming, or industrial robotics',
        ],
        preferredQualifications: const [
          'Electrical Engineer (전기기사) or General Mechanical Engineer (일반기계기사) license',
          'Experience with Python or C# for industrial HMI/IoT systems',
        ],
        benefits: const [
          'Company housing / dormitory support',
          'Children’s tuition & comprehensive medical welfare',
          'Performance bonuses & resort facilities',
        ],
        techStack: const ['PLC', 'SCADA', 'Industrial IoT', 'Python', 'C#'],
        hiringProcess: const [
          'Application',
          'PAT (POSCO Aptitude Test)',
          '1st Practical Interview',
          '2nd Value Fit Interview',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '00 positions',
        applyMethod: 'POSCO Careers Website',
        companyOverview:
        'Global steelmaking and eco-friendly industrial materials leader pioneering smart factory technology.',
        applyUrl: 'https://gorecruit.posco.example/jobs/mock_034',
      ),
      Announcement(
        id: 'mock_035',
        title: '[Sendbird] Solutions Architect (Technical Sales)',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 5),
        target: 'Solutions Architecture (2+ years experience)',
        company: 'Sendbird',
        jobCategory: 'Solutions Architecture',
        career: '2+ years',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul (Hybrid)',
        description:
        'Partner with enterprise engineering teams to architect and integrate Sendbird’s Chat, Voice, and AI Agent APIs.',
        responsibilities: const [
          'Lead technical discovery sessions and build custom PoC demos for enterprise clients',
          'Design scalable API/SDK integration architectures for mobile and web apps',
          'Relay customer technical feedback to internal product and engineering teams',
        ],
        requirements: const [
          '2+ years in software engineering, solutions architecture, or technical pre-sales',
          'Hands-on coding ability in JavaScript/TypeScript, Python, or mobile SDKs',
        ],
        preferredQualifications: const [
          'Strong English presentation skills for global APAC/US enterprise accounts',
          'Experience with AWS/GCP cloud architectures and REST/WebSocket APIs',
        ],
        benefits: const [
          'Hybrid work & global team collaboration',
          'Annual education stipend & home office setup budget',
          'Stock options & comprehensive health insurance',
        ],
        techStack: const ['REST API', 'WebSocket', 'TypeScript', 'Python', 'AWS'],
        hiringProcess: const [
          'Document Review',
          'Technical Demo Assignment',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Hybrid Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Sendbird Careers Portal',
        companyOverview:
        'Global communications API and AI agent platform powering conversations for leading digital apps.',
        applyUrl: 'https://sendbird.com/careers/mock_035',
      ),

      Announcement(
        id: 'mock_036',
        title: '[Hana Bank] Wealth Management & Private Banking Associate',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 26),
        target: 'Finance / Asset Management (Entry-level)',
        company: 'Hana Bank',
        jobCategory: 'Finance / Asset Management',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        description:
        'Support high-net-worth clients with tailored asset allocation, tax-efficient investment portfolios, and retirement planning.',
        responsibilities: const [
          'Assist Private Bankers in preparing client portfolio reviews and market briefings',
          'Analyze domestic/global macro trends, funds, and structured financial products',
          'Manage client onboarding and regulatory suitability documentation',
        ],
        requirements: const [
          'Bachelor’s degree expected or completed in any major',
          'Strong interpersonal communication and client advisory mindset',
        ],
        preferredQualifications: const [
          'CFP, AFPK, or Investment Asset Manager (투자자산운용사) certification',
          'Fluency in English or Chinese for global wealth clients',
        ],
        benefits: const [
          'Employee financial & housing loan benefits',
          'Annual welfare points & comprehensive health checkup',
          'Certification acquisition & study support',
        ],
        techStack: const ['Asset Allocation', 'Financial Analysis', 'Excel', 'CRM'],
        hiringProcess: const [
          'Document Review',
          'Written Exam',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '00 positions',
        applyMethod: 'Hana Bank Careers Portal',
        contactInfo: 'Hana Bank HR Team (recruit@hanabank.example)',
        companyOverview:
        'Leading South Korean commercial bank recognized for global banking and private wealth management.',
        applyUrl: 'https://hanabank.careers.example/jobs/mock_036',
      ),
      Announcement(
        id: 'mock_037',
        title: '[Shinsegae International] Global Luxury Fashion Buyer',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 29),
        target: 'Buying / MD (2+ years experience)',
        company: 'Shinsegae International',
        jobCategory: 'Buying / MD',
        career: '2+ years',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Curate seasonal luxury apparel and lifestyle collections from European and North American fashion houses for the Korean market.',
        responsibilities: const [
          'Attend overseas showrooms (Paris, Milan, New York) to place seasonal buying orders',
          'Forecast open-to-buy (OTB) budgets, sell-through targets, and margin plans',
          'Negotiate exclusivity, pricing, and marketing co-op terms with global brand partners',
        ],
        requirements: const [
          '2+ years of experience in fashion buying, merchandising, or luxury retail',
          'Fluent business English for overseas showroom negotiations',
        ],
        preferredQualifications: const [
          'Experience with luxury designer brands or department store channels',
          'Strong Excel OTB modeling and inventory analytics skills',
        ],
        benefits: const [
          'Shinsegae Group & S.I.VILLAGE employee discounts',
          '35-hour workweek (09:00 ~ 17:00)',
          'Overseas business trip & welfare allowance',
        ],
        techStack: const ['OTB Planning', 'Excel', 'Retail Analytics', 'Negotiation'],
        hiringProcess: const [
          'Document Review',
          '1st Practical & English Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 17:00 (35h/week)',
        recruitmentCount: '2 positions',
        applyMethod: 'Shinsegae Job Portal',
        companyOverview:
        'Premier fashion, beauty, and lifestyle company importing and operating global luxury brands in Korea.',
        applyUrl: 'https://job.shinsegae.example/jobs/mock_037',
      ),
      Announcement(
        id: 'mock_038',
        title: '[Studio Dragon] Global Content Licensing Manager',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 22),
        target: 'Media / Distribution (2+ years experience)',
        company: 'Studio Dragon',
        jobCategory: 'Media / Distribution',
        career: '2+ years',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Mapo-gu, Seoul',
        description:
        'Distribute K-Drama originals and format rights to global OTT platforms and international broadcasters.',
        responsibilities: const [
          'Pitch upcoming drama slates to global streaming platforms and regional networks',
          'Manage licensing contract execution, delivery schedules, and royalty tracking',
          'Identify global remake and co-production opportunities',
        ],
        requirements: const [
          '2+ years in media distribution, content sales, or international business',
          'Native or business-level proficiency in English',
        ],
        preferredQualifications: const [
          'Network with global OTT buyers (Netflix, Disney+, Amazon) or Japanese/US studios',
          'Second foreign language (Japanese or Spanish)',
        ],
        benefits: const [
          'CJ Group 40% affiliate discount',
          'Flexible working hours & bi-weekly Friday half-day',
          'Global content market (MIPCOM, ATF) attendance',
        ],
        techStack: const ['Content Licensing', 'Contract Management', 'Global Sales', 'PowerPoint'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '1 position',
        applyMethod: 'CJ / Studio Dragon Careers',
        companyOverview:
        'Asia’s premier drama production studio creating globally acclaimed K-Drama IP.',
        applyUrl: 'https://studiodragon.careers.example/jobs/mock_038',
      ),
      Announcement(
        id: 'mock_039',
        title: '[BGF Retail] Store Operations & Franchise Consultant (SC)',
        startPeriod: DateTime(2026, 12, 1),
        endPeriod: DateTime(2026, 12, 16),
        target: 'Retail Operations (Entry-level)',
        company: 'BGF Retail (CU)',
        jobCategory: 'Retail Operations',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "4-year Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Nationwide (Seoul / Gyeonggi / Regional)',
        description:
        'Partner with CU convenience store franchisees to optimize store revenue, merchandising displays, and operational efficiency.',
        responsibilities: const [
          'Consult 10~15 assigned franchise stores on sales analysis and inventory ordering',
          'Implement promotional campaigns and new PB product rollouts',
          'Resolve day-to-day store operational issues and train store owners',
        ],
        requirements: const [
          'Bachelor’s degree expected or completed',
          'Valid Class 2 (or higher) driver’s license for field visits',
        ],
        preferredQualifications: const [
          'Retail Distribution Manager (유통관리사) certification',
          'Part-time or internship experience in retail/franchise operations',
        ],
        benefits: const [
          'Company vehicle & fuel allowance for field operations',
          'Welfare points, medical support, and family vacation resorts',
        ],
        techStack: const ['POS Analytics', 'Retail Operations', 'Excel', 'Franchise Consulting'],
        hiringProcess: const [
          'Application',
          'AI Competency Assessment',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '00 positions',
        applyMethod: 'BGF Retail Recruit Website',
        companyOverview:
        'Operator of CU, South Korea’s largest convenience store network.',
        applyUrl: 'https://bgf.recruiter.example/jobs/mock_039',
      ),
      Announcement(
        id: 'mock_040',
        title: '[Nongshim] Global Export & Trade Specialist',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2026, 12, 27),
        target: 'Overseas Sales / Trade (Entry-level)',
        company: 'Nongshim',
        jobCategory: 'Overseas Sales / Trade',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Dongjak-gu, Seoul',
        description:
        'Manage international export documentation, customs clearance, and overseas distributor accounts across Europe and Southeast Asia.',
        responsibilities: const [
          'Handle export shipping documents (B/L, C/O, L/C) and coordinate with freight forwarders',
          'Support overseas buyers with order forecasting and local food regulation compliance',
          'Monitor export revenue targets and regional market expansion KPIs',
        ],
        requirements: const [
          'Bachelor’s degree in International Trade, Business, or related field',
          'Business-level English proficiency',
        ],
        preferredQualifications: const [
          'International Trade Specialist (국제무역사) or Trade English Grade 1',
          'Second foreign language (German, French, or Vietnamese)',
        ],
        benefits: const [
          'Comprehensive health checkup & family medical support',
          'On-site cafeteria & employee snack packs',
          'Global expat rotation opportunities',
        ],
        techStack: const ['Export Logistics', 'SAP ERP', 'Incoterms', 'Excel'],
        hiringProcess: const [
          'Document Review',
          'Written Aptitude Test',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '0 positions',
        applyMethod: 'Nongshim Careers Portal',
        companyOverview:
        'Leading global food & beverage company famous for Shin Ramyun and iconic K-Snacks.',
        applyUrl: 'https://nongshim.recruiter.example/jobs/mock_040',
      ),
      Announcement(
        id: 'mock_041',
        title: '[Mirae Asset Securities] Equity Research Analyst (RA)',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 24),
        target: 'Finance / Research (Entry / Experienced)',
        company: 'Mirae Asset Securities',
        jobCategory: 'Finance / Research',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        description:
        'Conduct in-depth fundamental research on domestic and global semiconductor/AI equities to publish institutional investment reports.',
        responsibilities: const [
          'Build financial earnings models (DCF, P/E, EV/EBITDA) for covered tech companies',
          'Attend corporate earnings calls and draft daily/thematic equity research notes',
          'Assist senior analysts with institutional investor seminars',
        ],
        requirements: const [
          'Strong accounting, corporate finance, and valuation fundamentals',
          'Proficiency in Excel financial modeling and Bloomberg/FnGuide terminals',
        ],
        preferredQualifications: const [
          'CFA Level 1+ or Investment Analyst (금융투자분석사) license',
          'Experience in university investment clubs or equity research internships',
        ],
        benefits: const [
          'Performance-based incentives',
          'Medical insurance, welfare points, and sabbatical leave',
        ],
        techStack: const ['Financial Modeling', 'Bloomberg', 'Excel', 'Python'],
        hiringProcess: const [
          'Document Review',
          'Research Report Assignment',
          '1st Analyst Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 07:30 ~ 16:30',
        recruitmentCount: '2 positions',
        applyMethod: 'Mirae Asset Careers Website',
        companyOverview:
        'Korea’s largest global investment bank and securities firm.',
        applyUrl: 'https://securities.miraeasset.example/careers/mock_041',
      ),
      Announcement(
        id: 'mock_042',
        title: '[Lotte Hotel] Revenue Management Specialist',
        startPeriod: DateTime(2026, 12, 2),
        endPeriod: DateTime(2026, 12, 19),
        target: 'Hospitality / Pricing (1+ year experience)',
        company: 'Lotte Hotel & Resorts',
        jobCategory: 'Hospitality / Pricing',
        career: '1+ year',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        description:
        'Maximize hotel room RevPAR and occupancy rates through dynamic pricing models and OTA channel optimization.',
        responsibilities: const [
          'Analyze daily booking pace, competitor rates, and seasonal demand forecasts',
          'Optimize room inventory and pricing across OTAs (Booking.com, Agoda, Expedia)',
          'Prepare weekly revenue performance reports for property general managers',
        ],
        requirements: const [
          '1+ year in hospitality revenue management, pricing analytics, or OTA operations',
          'Strong analytical skills with Excel and RMS tools',
        ],
        preferredQualifications: const [
          'Experience with Opera PMS or IDeaS Revenue Management System',
          'Business-level English or Japanese proficiency',
        ],
        benefits: const [
          'Discounted stays across global Lotte Hotel & Signiel properties',
          'Lotte Group employee discounts & welfare points',
        ],
        techStack: const ['Revenue Management', 'Opera PMS', 'Excel', 'OTA Analytics'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '2 positions',
        applyMethod: 'Lotte Careers Portal',
        companyOverview:
        'Global luxury hospitality brand operating hotels and resorts worldwide.',
        applyUrl: 'https://recruit.lotte.example/jobs/mock_042',
      ),
      Announcement(
        id: 'mock_043',
        title: '[Class101] Creator Partnership Manager',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 4),
        target: 'Partnership / Operations (Entry / Experienced)',
        company: 'Class101',
        jobCategory: 'Partnership / Operations',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Scout top industry creators, plan high-demand online classes, and support creator growth across our global subscription platform.',
        responsibilities: const [
          'Identify trending topics and recruit creators in AI, design, finance, and hobbies',
          'Guide creators through curriculum planning, filming milestones, and launch marketing',
          'Analyze class completion rates and subscriber retention metrics',
        ],
        requirements: const [
          'Strong communication, persuasion, and project management skills',
          'High sensitivity to social media, YouTube, and creator economy trends',
        ],
        preferredQualifications: const [
          'Experience in MCN, edutech, or creator/influencer management',
        ],
        benefits: const [
          'Free unlimited Class101 subscription',
          'Flexible working hours & remote work options',
          'Lunch support & unlimited snacks',
        ],
        techStack: const ['Notion', 'Slack', 'Google Analytics', 'Creator Management'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Class101 Careers Website',
        companyOverview:
        'Global online class subscription platform connecting learners with top creators.',
        applyUrl: 'https://class101.careers.example/jobs/mock_043',
      ),
      Announcement(
        id: 'mock_044',
        title: '[Cheil Worldwide] Creative Copywriter',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 28),
        target: 'Advertising / Copywriting (Entry / Experienced)',
        company: 'Cheil Worldwide',
        jobCategory: 'Advertising / Copywriting',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yongsan-gu, Seoul',
        description:
        'Conceive bold campaign concepts, brand slogans, and digital film scripts for global tech and consumer brands.',
        responsibilities: const [
          'Develop integrated ATL/BTL and digital campaign concepts with art directors',
          'Write compelling copy for TVCs, social media, OOH, and global product launches',
          'Participate in client pitches and creative production shoots',
        ],
        requirements: const [
          'Creative portfolio showcasing copywriting, campaign ideas, or brand storytelling',
          'Strong cultural insight and collaborative spirit',
        ],
        preferredQualifications: const [
          'Awards at domestic/global ad festivals (Cannes Lions, D&AD, Cheil Idea Festival)',
          'Bilingual copywriting ability (Korean & English)',
        ],
        benefits: const [
          'Autonomous working hours & creative refresh leave',
          'Comprehensive health checkup & welfare points',
        ],
        techStack: const ['Copywriting', 'Brand Storytelling', 'Campaign Strategy', 'Keynote'],
        hiringProcess: const [
          'Document & Portfolio Review',
          'Creative Assignment',
          '1st Creative Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '0 positions',
        applyMethod: 'Cheil Worldwide Careers Portal',
        companyOverview:
        'Global marketing and advertising agency network delivering integrated brand solutions.',
        applyUrl: 'https://cheil.careers.example/jobs/mock_044',
      ),
      Announcement(
        id: 'mock_045',
        title: '[Bucketplace (Ohouse)] Customer Experience (CX) Strategist',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 2),
        target: 'CX / Operations (1+ year experience)',
        company: 'Bucketplace (Ohouse)',
        jobCategory: 'CX / Operations',
        career: '1+ year',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Seocho-gu, Seoul',
        description:
        'Design frictionless post-purchase, furniture delivery, and interior consultation experiences for Ohouse customers.',
        responsibilities: const [
          'Analyze VoC (Voice of Customer) data to identify root causes of customer pain points',
          'Collaborate with product and logistics teams to automate CS workflows and chatbots',
          'Define CX KPIs (CSAT, NPS, first-response time) and drive continuous improvement',
        ],
        requirements: const [
          '1+ year in CX strategy, service operations, or e-commerce CS planning',
          'Data-driven problem solving using SQL, Excel, or Zendesk analytics',
        ],
        preferredQualifications: const [
          'Experience introducing AI chatbot or self-service help center solutions',
        ],
        benefits: const [
          'Annual Ohouse interior shopping points',
          'Flexible working hours & hybrid remote policy',
          'Free snacks & coffee bar',
        ],
        techStack: const ['Zendesk', 'SQL', 'VoC Analysis', 'Process Automation'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Culture Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Bucketplace Careers Portal',
        companyOverview:
        'All-in-one lifestyle and home interior super-app connecting content, community, and commerce.',
        applyUrl: 'https://bucketplace.com/careers/mock_045',
      ),

      // --- Additional Engineering / AI / Hardware / Telecom / Robotics (mock_046 ~ mock_055) ---
      Announcement(
        id: 'mock_046',
        title: '[SK Hynix] DRAM Process Integration Engineer',
        startPeriod: DateTime(2026, 12, 1),
        endPeriod: DateTime(2026, 12, 20),
        target: 'Semiconductor / Process (Entry-level)',
        company: 'SK Hynix',
        jobCategory: 'Semiconductor / Process',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Icheon-si, Gyeonggi-do',
        description:
        'Integrate advanced sub-10nm DRAM and HBM4 fabrication processes to maximize wafer yield and device reliability.',
        responsibilities: const [
          'Optimize unit process integration across lithography, etching, and thin-film deposition',
          'Analyze electrical die sorting (EDS) and failure analysis data to resolve yield issues',
          'Collaborate with design and mass-production fabs on new node ramp-ups',
        ],
        requirements: const [
          'Degree in Electrical Engineering, Materials Science, Physics, or Chemical Engineering',
          'Strong fundamentals in semiconductor device physics and fabrication processes',
        ],
        preferredQualifications: const [
          'Experience with TCAD simulation, JMP, or Python data analysis',
          'Semiconductor fab lab or internship experience',
        ],
        benefits: const [
          'PS / PI performance incentives',
          'Happy Friday (monthly extra day off) & dormitory support',
          'Comprehensive medical welfare & shuttle buses',
        ],
        techStack: const ['Semiconductor Process', 'TCAD', 'JMP', 'Python'],
        hiringProcess: const [
          'Document Review',
          'SKCT (Aptitude Test)',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible monthly hours)',
        recruitmentCount: '00 positions',
        applyMethod: 'SK Hynix Careers Portal',
        companyOverview:
        'Global leader in HBM and cutting-edge memory semiconductor technology.',
        applyUrl: 'https://recruit.skhynix.example/jobs/mock_046',
      ),
      Announcement(
        id: 'mock_047',
        title: '[Upstage] LLM Research Engineer (Solar)',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2027, 1, 5),
        target: 'AI / LLM Research (Entry / Experienced)',
        company: 'Upstage',
        jobCategory: 'AI / LLM Research',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Remote (Korea)',
        description:
        'Advance pre-training, post-training (RLHF/DPO), and quantization techniques for Upstage’s Solar LLM family.',
        responsibilities: const [
          'Design data curation and distributed pre-training pipelines on multi-node GPU clusters',
          'Research alignment, reasoning, and long-context efficiency improvements',
          'Evaluate models on global LLM benchmarks and publish technical reports',
        ],
        requirements: const [
          'Strong Python and PyTorch engineering skills for large-scale model training',
          'Deep understanding of Transformer architectures, DeepSpeed, or Megatron-LM',
        ],
        preferredQualifications: const [
          'Publications at NeurIPS, ICML, ICLR, or ACL',
          'Open-source contributions to Hugging Face, vLLM, or Triton',
        ],
        benefits: const [
          '100% Remote-first work culture',
          'Top-tier GPU compute resources & conference travel support',
          'Home office setup & annual wellness stipend',
        ],
        techStack: const ['Python', 'PyTorch', 'Megatron-LM', 'vLLM', 'CUDA'],
        hiringProcess: const [
          'Document Review',
          'Coding / Research Screening',
          '1st Technical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Autonomous remote schedule',
        recruitmentCount: '3 positions',
        applyMethod: 'Upstage Careers Website',
        companyOverview:
        'Leading generative AI company building enterprise LLMs (Solar) and Document AI solutions.',
        applyUrl: 'https://upstage.ai/careers/mock_047',
      ),
      Announcement(
        id: 'mock_048',
        title: '[Rebellions] AI Accelerator Compiler Engineer (C++ / LLVM)',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2027, 1, 3),
        target: 'System SW / Compiler (Entry / Experienced)',
        company: 'Rebellions',
        jobCategory: 'System SW / Compiler',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Build high-performance graph compilers and kernel optimizers targeting Rebellions’ custom AI NPU silicon.',
        responsibilities: const [
          'Develop MLIR/LLVM-based compiler passes for operator fusion, tiling, and memory planning',
          'Optimize PyTorch/ONNX model compilation latency and NPU hardware utilization',
          'Co-design ISA and runtime interfaces with hardware architecture teams',
        ],
        requirements: const [
          'Strong proficiency in Modern C++ (C++17/20) and Python',
          'Solid background in compiler design, computer architecture, or parallel computing',
        ],
        preferredQualifications: const [
          'Hands-on experience with LLVM, MLIR, TVM, or Triton',
          'Familiarity with NPU/GPU memory hierarchies and SIMD vectorization',
        ],
        benefits: const [
          'Competitive salary + stock options',
          'Flexible working hours & lunch/dinner support',
          'Conference and patent reward programs',
        ],
        techStack: const ['C++', 'LLVM', 'MLIR', 'PyTorch', 'Linux'],
        hiringProcess: const [
          'Document Review',
          'Online Coding Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '3 positions',
        applyMethod: 'Rebellions Careers Portal',
        companyOverview:
        'AI semiconductor startup designing energy-efficient NPUs for data center inference.',
        applyUrl: 'https://rebellions.ai/careers/mock_048',
      ),
      Announcement(
        id: 'mock_049',
        title: '[Riiid] Full-Stack Software Engineer (TypeScript / Node.js)',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 23),
        target: 'Full-Stack Development (2+ years experience)',
        company: 'Riiid',
        jobCategory: 'Full-Stack Development',
        career: '2+ years',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Build adaptive AI learning web applications and scalable backend APIs powering Santa and global edutech products.',
        responsibilities: const [
          'Develop interactive React/Next.js frontends and Node.js/NestJS microservices',
          'Design PostgreSQL schemas and optimize GraphQL/REST API performance',
          'Collaborate with ML engineers to integrate real-time score prediction models',
        ],
        requirements: const [
          '2+ years of full-stack web development with TypeScript, React, and Node.js',
          'Experience deploying and monitoring services on AWS',
        ],
        preferredQualifications: const [
          'Experience with GraphQL, Redis, and Docker/Kubernetes',
          'Interest in AI-powered personalized education',
        ],
        benefits: const [
          'Hybrid remote work & flexible hours',
          'Annual education & equipment budget',
          'Comprehensive health checkup',
        ],
        techStack: const ['TypeScript', 'React', 'Next.js', 'Node.js', 'PostgreSQL', 'AWS'],
        hiringProcess: const [
          'Document Review',
          'Coding Test',
          '1st Technical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Riiid Careers Website',
        companyOverview:
        'Global AI education technology company delivering personalized test-prep solutions.',
        applyUrl: 'https://riiid.com/careers/mock_049',
      ),
      Announcement(
        id: 'mock_050',
        title: '[Kia] EV Powertrain Thermal Engineer',
        startPeriod: DateTime(2026, 12, 2),
        endPeriod: DateTime(2026, 12, 18),
        target: 'Mechanical / Automotive (Entry-level)',
        company: 'Kia Corporation',
        jobCategory: 'Mechanical / Automotive',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Hwaseong-si, Gyeonggi-do',
        description:
        'Design integrated heat-pump and battery thermal management systems to maximize EV driving range in extreme climates.',
        responsibilities: const [
          'Simulate EV battery/motor cooling circuits using 1D/3D CFD thermal modeling',
          'Conduct environmental chamber tests and validate thermal control logic',
          'Optimize energy efficiency of cabin HVAC and battery pre-conditioning systems',
        ],
        requirements: const [
          'Degree in Mechanical, Automotive, or Aerospace Engineering',
          'Strong fundamentals in thermodynamics, heat transfer, and fluid mechanics',
        ],
        preferredQualifications: const [
          'Experience with MATLAB/Simulink, Amesim, or ANSYS Fluent',
          'EV formula student or automotive R&D project experience',
        ],
        benefits: const [
          'Employee vehicle purchase discount',
          'Comprehensive medical support & children’s tuition',
          'Commuter shuttle buses & on-site cafeteria',
        ],
        techStack: const ['MATLAB', 'Simulink', 'ANSYS Fluent', 'Thermal Management'],
        hiringProcess: const [
          'Document Review',
          'Online Aptitude Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '00 positions',
        applyMethod: 'Kia Careers Portal',
        companyOverview:
        'Global mobility brand leading sustainable electric vehicle (EV) and PBV innovation.',
        applyUrl: 'https://career.kia.example/jobs/mock_050',
      ),
      Announcement(
        id: 'mock_051',
        title: '[KT] 5G/6G Network Core Engineer',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 24),
        target: 'Network / Telecom (Entry-level)',
        company: 'KT',
        jobCategory: 'Network / Telecom',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Seocho-gu, Seoul',
        description:
        'Architect and operate cloud-native 5G Standalone (SA) core networks and research next-generation 6G AI-RAN technologies.',
        responsibilities: const [
          'Design and optimize 5G core packet routing, network slicing, and edge cloud nodes',
          'Automate network fault detection and traffic load balancing using Python/Ansible',
          'Evaluate vendor equipment and verify 3GPP standard compliance',
        ],
        requirements: const [
          'Degree in Electronic Engineering, Computer Science, or Information & Communications',
          'Strong understanding of TCP/IP, routing protocols (BGP/OSPF), and Linux networking',
        ],
        preferredQualifications: const [
          'CCNA/CCNP or Information & Communication Engineer (정보통신기사) certification',
          'Experience with Kubernetes (CNF) or software-defined networking (SDN)',
        ],
        benefits: const [
          'Telecom & internet bill support',
          'Flexible working hours & welfare points',
          'Comprehensive family health checkup',
        ],
        techStack: const ['5G Core', 'Linux', 'TCP/IP', 'Kubernetes', 'Python'],
        hiringProcess: const [
          'Document Review',
          'KT Aptitude Test',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '00 positions',
        applyMethod: 'KT Recruit Website',
        companyOverview:
        'Korea’s leading telecommunications and AICT (AI + ICT) digital platform company.',
        applyUrl: 'https://recruit.kt.example/jobs/mock_051',
      ),
      Announcement(
        id: 'mock_052',
        title: '[Hanwha Aerospace] Avionics & Flight Control Software Engineer',
        startPeriod: DateTime(2026, 12, 1),
        endPeriod: DateTime(2026, 12, 21),
        target: 'Aerospace / Embedded (Entry / Experienced)',
        company: 'Hanwha Aerospace',
        jobCategory: 'Aerospace / Embedded',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Changwon-si, Gyeongsangnam-do',
        description:
        'Develop mission-critical real-time embedded flight control software for aircraft engines and space launch vehicles.',
        responsibilities: const [
          'Implement real-time embedded C/C++ control algorithms on RTOS platforms',
          'Perform Hardware-in-the-Loop (HIL) simulation and DO-178C software verification',
          'Analyze flight telemetry data and ensure safety-critical system reliability',
        ],
        requirements: const [
          'Degree in Aerospace, Mechanical, Electrical Engineering, or Computer Science',
          'Proficiency in C/C++ and embedded microcontroller/RTOS development',
        ],
        preferredQualifications: const [
          'Experience with MATLAB/Simulink auto-code generation or VxWorks/FreeRTOS',
          'Knowledge of aerospace software safety standards (DO-178C)',
        ],
        benefits: const [
          'Housing / dormitory support & relocation allowance',
          'Performance bonuses & comprehensive family medical care',
        ],
        techStack: const ['C', 'C++', 'RTOS', 'MATLAB', 'HIL Simulation'],
        hiringProcess: const [
          'Document Review',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '00 positions',
        applyMethod: 'Hanwha In Careers Portal',
        companyOverview:
        'Global aerospace and defense leader advancing aircraft engines, space launch vehicles, and avionics.',
        applyUrl: 'https://hanwhain.example/jobs/mock_052',
      ),
      Announcement(
        id: 'mock_053',
        title: '[Lunit] Medical Imaging AI Engineer',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 6),
        target: 'AI / Computer Vision (Entry / Experienced)',
        company: 'Lunit',
        jobCategory: 'AI / Computer Vision',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: "Master's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Develop deep learning computer vision models for early cancer detection in chest X-rays, mammography, and digital pathology.',
        responsibilities: const [
          'Train and validate high-sensitivity medical image segmentation and detection models',
          'Collaborate with clinical radiologists and pathologists to curate annotated datasets',
          'Optimize model inference pipelines for hospital PACS and cloud deployments',
        ],
        requirements: const [
          'Master’s or Ph.D. in AI, Computer Vision, Biomedical Engineering, or related field',
          'Strong proficiency in Python, PyTorch, and medical imaging formats (DICOM/WSI)',
        ],
        preferredQualifications: const [
          'Publications in CVPR, ICCV, MICCAI, or Nature/Radiology journals',
          'Experience with self-supervised learning or foundation vision models',
        ],
        benefits: const [
          'Flexible working hours & hybrid remote options',
          'Global conference & paper publication incentives',
          'Comprehensive health checkup & meal support',
        ],
        techStack: const ['Python', 'PyTorch', 'Computer Vision', 'OpenCV', 'Docker'],
        hiringProcess: const [
          'Document Review',
          'Coding / ML Test',
          '1st Technical Seminar & Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Lunit Careers Portal',
        companyOverview:
        'Pioneering medical AI company conquering cancer through AI-powered diagnostics and therapeutics.',
        applyUrl: 'https://lunit.io/careers/mock_053',
      ),
      Announcement(
        id: 'mock_054',
        title: '[Doosan Robotics] Collaborative Robot Control Engineer',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 27),
        target: 'Robotics / Control (1+ year experience)',
        company: 'Doosan Robotics',
        jobCategory: 'Robotics / Control',
        career: '1+ year',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Suwon-si, Gyeonggi-do',
        description:
        'Develop kinematics, force-torque control, and collision-avoidance motion planning algorithms for 6-axis collaborative robots.',
        responsibilities: const [
          'Design real-time trajectory generation and impedance/compliance control loops',
          'Integrate vision-guided grasping and ROS2 middleware interfaces',
          'Validate robot safety and repeatability on physical hardware testbeds',
        ],
        requirements: const [
          '1+ year of robotics control or motion planning development in C++',
          'Strong fundamentals in robot kinematics, dynamics, and control theory',
        ],
        preferredQualifications: const [
          'Hands-on experience with ROS2, MoveIt, or EtherCAT real-time control',
          'Master’s degree in Robotics or Mechanical/Electrical Engineering',
        ],
        benefits: const [
          'Flexible working hours & commuter shuttle buses',
          'Annual welfare points & comprehensive medical insurance',
        ],
        techStack: const ['C++', 'ROS2', 'EtherCAT', 'Kinematics', 'Python'],
        hiringProcess: const [
          'Document Review',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30 (Flexible)',
        recruitmentCount: '3 positions',
        applyMethod: 'Doosan Careers Website',
        companyOverview:
        'Global leader in collaborative robotics (cobots) and intelligent automation solutions.',
        applyUrl: 'https://career.doosan.example/jobs/mock_054',
      ),
      Announcement(
        id: 'mock_055',
        title: '[Watcha] Video Streaming Backend Engineer (Go / Kubernetes)',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 7),
        target: 'Backend Development (2+ years experience)',
        company: 'Watcha',
        jobCategory: 'Backend Development',
        career: '2+ years',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Build high-availability video transcoding pipelines, CDN routing, and playback APIs for OTT streaming services.',
        responsibilities: const [
          'Develop low-latency streaming and DRM licensing backend services in Go',
          'Operate containerized microservices on Kubernetes and AWS MediaConvert',
          'Optimize adaptive bitrate (HLS/DASH) delivery and buffering metrics',
        ],
        requirements: const [
          '2+ years of backend engineering experience with Go, Python, or Ruby',
          'Strong understanding of HTTP/CDN caching, RDBMS, and Kubernetes',
        ],
        preferredQualifications: const [
          'Experience with FFmpeg, HLS/DASH streaming protocols, or Widevine/FairPlay DRM',
        ],
        benefits: const [
          'Free Watcha & Watcha Pedia subscriptions',
          'Flexible working hours & remote work policy',
          'Annual book, movie, and cultural allowance',
        ],
        techStack: const ['Go', 'Kubernetes', 'AWS', 'FFmpeg', 'PostgreSQL'],
        hiringProcess: const [
          'Document Review',
          'Coding Test',
          '1st Technical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Watcha Careers Portal',
        companyOverview:
        'Korean OTT streaming and content recommendation platform loved by film enthusiasts.',
        applyUrl: 'https://watcha.team/careers/mock_055',
      ),
      Announcement(
        id: 'mock_056',
        title: '[Woori Bank] Corporate Credit Analyst',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 28),
        target: 'Finance / Credit (Entry-level)',
        company: 'Woori Bank',
        jobCategory: 'Finance / Credit',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        description:
        'Evaluate corporate financial statements, industry risks, and creditworthiness for mid-market and enterprise lending.',
        responsibilities: const [
          'Analyze corporate balance sheets, cash flows, and debt servicing capacity',
          'Draft credit appraisal memos for loan underwriting committees',
          'Monitor macroeconomic shifts affecting corporate borrowers',
        ],
        requirements: const [
          'Bachelor’s degree in Business, Economics, or Accounting',
          'Solid understanding of financial statement analysis',
        ],
        preferredQualifications: const [
          'Credit Analyst (신용분석사) or KICPA/AICPA certification',
          'Experience with financial modeling in Excel',
        ],
        benefits: const [
          'Employee housing loan & welfare points',
          'Comprehensive health checkup & tuition support',
        ],
        techStack: const ['Credit Analysis', 'Financial Statements', 'Excel', 'Risk Assessment'],
        hiringProcess: const [
          'Document Review',
          'Written Exam',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '00 positions',
        applyMethod: 'Woori Bank Careers Portal',
        companyOverview:
        'Major South Korean commercial bank specializing in corporate finance and digital banking.',
        applyUrl: 'https://wooribank.careers.example/jobs/mock_056',
      ),
      Announcement(
        id: 'mock_057',
        title: '[Samsung C&T] Global Construction Project Coordinator',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 22),
        target: 'Project Management (Entry-level)',
        company: 'Samsung C&T',
        jobCategory: 'Project Management',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangdong-gu, Seoul',
        description:
        'Coordinate budgets, procurement schedules, and international partner communications for overseas infrastructure projects.',
        responsibilities: const [
          'Track project milestones, cost forecasts, and vendor contract deliverables',
          'Prepare executive progress reports for Middle East and APAC construction sites',
          'Support risk mitigation and compliance documentation',
        ],
        requirements: const [
          'Bachelor’s degree expected or completed',
          'Business-level English proficiency (OPIc IH+ or TOEIC Speaking AL)',
        ],
        preferredQualifications: const [
          'PMP or CAPM certification',
          'Internship experience in global trading or EPC projects',
        ],
        benefits: const [
          'OPI / TAI performance incentives',
          'Overseas assignment allowances & comprehensive health care',
        ],
        techStack: const ['Project Management', 'SAP', 'Excel', 'Contract Coordination'],
        hiringProcess: const [
          'Application',
          'GSAT',
          'Comprehensive Interview',
          'Health Check',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '00 positions',
        applyMethod: 'Samsung Careers Portal',
        companyOverview:
        'Global engineering, construction, trading, and lifestyle enterprise.',
        applyUrl: 'https://samsungcnt.careers.example/jobs/mock_057',
      ),
      Announcement(
        id: 'mock_058',
        title: '[Hyundai Department Store] CRM & Loyalty Marketing Specialist',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2026, 12, 30),
        target: 'CRM Marketing (1+ year experience)',
        company: 'Hyundai Department Store',
        jobCategory: 'CRM Marketing',
        career: '1+ year',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Design personalized VIP loyalty programs and omnichannel CRM campaigns across The Hyundai Seoul and online malls.',
        responsibilities: const [
          'Segment customer cohorts by purchase frequency, LTV, and category affinity',
          'Execute targeted app push, KakaoTalk, and VIP event invitations',
          'Measure campaign incremental revenue and retention lift',
        ],
        requirements: const [
          '1+ year of CRM marketing or customer analytics experience',
          'Ability to analyze customer datasets using SQL or Excel',
        ],
        preferredQualifications: const [
          'Experience with Braze, Salesforce Marketing Cloud, or retail loyalty programs',
        ],
        benefits: const [
          'Hyundai Department Store group employee discounts',
          'Bi-weekly Friday early-off & welfare points',
        ],
        techStack: const ['Braze', 'SQL', 'CRM', 'Excel', 'GA4'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '2 positions',
        applyMethod: 'Hyundai Department Store Careers',
        companyOverview:
        'Premier Korean retail group operating iconic department stores and lifestyle complexes.',
        applyUrl: 'https://ehyundai.careers.example/jobs/mock_058',
      ),
      Announcement(
        id: 'mock_059',
        title: '[LG Electronics] Global Supply Chain Planner',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 24),
        target: 'SCM / Operations (Entry-level)',
        company: 'LG Electronics',
        jobCategory: 'SCM / Operations',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yeongdeungpo-gu, Seoul',
        description:
        'Balance global demand forecasting, factory production schedules, and regional inventory for home appliance lines.',
        responsibilities: const [
          'Coordinate Sales & Operations Planning (S&OP) with overseas subsidiaries',
          'Monitor global logistics lead times and optimize safety stock levels',
          'Analyze demand forecast accuracy and supply bottleneck KPIs',
        ],
        requirements: const [
          'Degree in Industrial Engineering, Business, or Supply Chain Management',
          'Strong analytical skills and business English proficiency',
        ],
        preferredQualifications: const [
          'CPIM certification or experience with SAP APO/IBP',
        ],
        benefits: const [
          'LG Electronics employee product discounts',
          'Flexible working hours & comprehensive medical checkup',
        ],
        techStack: const ['SAP IBP', 'S&OP', 'Excel', 'Demand Forecasting'],
        hiringProcess: const [
          'Document Review',
          'LG Way Fit Test',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '00 positions',
        applyMethod: 'LG Careers Portal',
        companyOverview:
        'Global innovator in smart home appliances, OLED TVs, and vehicle component solutions.',
        applyUrl: 'https://careers.lge.example/jobs/mock_059',
      ),
      Announcement(
        id: 'mock_060',
        title: '[GS Retail] E-Commerce Growth Marketer',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 5),
        target: 'Growth Marketing (Entry / Experienced)',
        company: 'GS Retail',
        jobCategory: 'Growth Marketing',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Accelerate mobile app user acquisition and quick-commerce order conversion for Wooridongnae GS.',
        responsibilities: const [
          'Manage paid app install and retargeting campaigns across Meta, Google, and Kakao',
          'Analyze cohort retention and optimize in-app promotional funnels',
          'Collaborate with product managers on referral and coupon experiments',
        ],
        requirements: const [
          'Understanding of mobile attribution tools (Airbridge, AppsFlyer, or Adjust)',
          'Data-driven mindset with proficiency in Excel and GA4',
        ],
        preferredQualifications: const [
          'Experience in O2O, quick-commerce, or retail app marketing',
        ],
        benefits: const [
          'GS25 & GS The Fresh employee discounts',
          'Flexible working hours & annual welfare points',
        ],
        techStack: const ['AppsFlyer', 'GA4', 'Meta Ads', 'Google Ads', 'SQL'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '2 positions',
        applyMethod: 'GS Retail Careers Website',
        companyOverview:
        'Leading Korean omnichannel retailer operating GS25, GS The Fresh, and GS Shop.',
        applyUrl: 'https://gsretail.careers.example/jobs/mock_060',
      ),
      Announcement(
        id: 'mock_061',
        title: '[NAVER WEBTOON] Global IP Business Manager',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 8),
        target: 'IP Business / Licensing (2+ years experience)',
        company: 'NAVER WEBTOON',
        jobCategory: 'IP Business / Licensing',
        career: '2+ years',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Expand hit webtoon IPs into global animation, gaming, publishing, and merchandise partnerships.',
        responsibilities: const [
          'Pitch original webtoon IPs to global studios, game publishers, and consumer brands',
          'Manage licensing agreements, royalty structures, and creative approvals',
          'Develop long-term franchise roadmaps for flagship titles',
        ],
        requirements: const [
          '2+ years in IP licensing, entertainment business, or global partnerships',
          'Fluent English or Japanese communication skills',
        ],
        preferredQualifications: const [
          'Deep familiarity with webtoon, manga, anime, and global pop culture',
        ],
        benefits: const [
          'Hybrid / Remote work flexibility',
          'Free webtoon cookies & annual welfare points',
        ],
        techStack: const ['IP Licensing', 'Global Partnerships', 'Contract Negotiation', 'PowerPoint'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Autonomous working hours',
        recruitmentCount: '2 positions',
        applyMethod: 'NAVER WEBTOON Careers',
        companyOverview:
        'World’s largest digital comics platform connecting creators and global fandoms.',
        applyUrl: 'https://webtoon.careers.example/jobs/mock_061',
      ),
      Announcement(
        id: 'mock_062',
        title: '[SM Entertainment] A&R (Artists & Repertoire) Coordinator',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 27),
        target: 'Music / A&R (Entry / Experienced)',
        company: 'SM Entertainment',
        jobCategory: 'Music / A&R',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Seongdong-gu, Seoul',
        description:
        'Coordinate global songwriting camps, demo pitching, and album production workflows for K-Pop artists.',
        responsibilities: const [
          'Communicate with international songwriters, producers, and music publishers',
          'Organize demo libraries, track album recording schedules, and clear sample rights',
          'Research global pop, R&B, and electronic music trends',
        ],
        requirements: const [
          'Fluent English communication for global producer coordination',
          'Strong passion and ear for contemporary pop music production',
        ],
        preferredQualifications: const [
          'Experience in music publishing, record labels, or DAW audio tools (Logic/Ableton)',
        ],
        benefits: const [
          'Flexible working hours & creative refresh leave',
          'In-house cafe & cultural event support',
        ],
        techStack: const ['A&R', 'Music Publishing', 'Logic Pro', 'Project Coordination'],
        hiringProcess: const [
          'Document Review',
          'A&R Assignment',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 10:00 ~ 19:00',
        recruitmentCount: '2 positions',
        applyMethod: 'SM Entertainment Careers Portal',
        companyOverview:
        'Pioneering global entertainment company shaping K-Pop music and artist IP.',
        applyUrl: 'https://smentertainment.careers.example/jobs/mock_062',
      ),
      Announcement(
        id: 'mock_063',
        title: '[CJ Olive Young] Beauty Category MD',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 23),
        target: 'MD / Merchandising (1+ year experience)',
        company: 'CJ Olive Young',
        jobCategory: 'MD / Merchandising',
        career: '1+ year',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yongsan-gu, Seoul',
        description:
        'Discover emerging K-Beauty skincare brands, curate exclusive product bundles, and drive omnichannel category growth.',
        responsibilities: const [
          'Scout trending indie beauty brands and negotiate exclusive Olive Young launches',
          'Plan Olive Young Sale promotions, display strategies, and pricing',
          'Analyze online/offline category sales and customer review trends',
        ],
        requirements: const [
          '1+ year of merchandising or brand management experience in beauty/health',
          'Strong numerical analysis and vendor negotiation skills',
        ],
        preferredQualifications: const [
          'Deep understanding of skincare ingredients and global K-Beauty trends',
        ],
        benefits: const [
          'CJ Group 40% employee discount',
          'Bi-weekly Friday half-day & beauty welfare points',
        ],
        techStack: const ['Merchandising', 'Excel', 'Category P&L', 'Trend Analysis'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '3 positions',
        applyMethod: 'CJ Careers Website',
        companyOverview:
        'South Korea’s No.1 health & beauty omnichannel platform leading global K-Beauty.',
        applyUrl: 'https://oliveyoung.careers.example/jobs/mock_063',
      ),
      Announcement(
        id: 'mock_064',
        title: '[Asiana Airlines] Service Quality Assurance Specialist',
        startPeriod: DateTime(2026, 12, 2),
        endPeriod: DateTime(2026, 12, 19),
        target: 'Aviation / Service Planning (Entry-level)',
        company: 'Asiana Airlines',
        jobCategory: 'Aviation / Service Planning',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangseo-gu, Seoul',
        description:
        'Monitor in-flight and airport passenger service standards to maintain 5-star global airline hospitality.',
        responsibilities: const [
          'Analyze passenger satisfaction surveys (NPS/Skytrax) and VoC feedback',
          'Develop service improvement manuals for airport lounges and cabin crews',
          'Benchmark global airline hospitality and digital check-in innovations',
        ],
        requirements: const [
          'Bachelor’s degree expected or completed',
          'Strong analytical writing and English communication skills',
        ],
        preferredQualifications: const [
          'Experience in hospitality, aviation, or service quality consulting',
        ],
        benefits: const [
          'Discounted employee & family airfare',
          'Medical support & welfare points',
        ],
        techStack: const ['Service QA', 'VoC Analysis', 'Excel', 'PowerPoint'],
        hiringProcess: const [
          'Document Review',
          'Aptitude Test',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '0 positions',
        applyMethod: 'Asiana Airlines Recruit Portal',
        companyOverview:
        'Major international airline recognized for premium passenger service and safety.',
        applyUrl: 'https://flyasiana.careers.example/jobs/mock_064',
      ),
      Announcement(
        id: 'mock_065',
        title: '[Deloitte Anjin] Financial Advisory & Valuation Analyst',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 6),
        target: 'Finance / Advisory (Entry-level)',
        company: 'Deloitte Anjin',
        jobCategory: 'Finance / Advisory',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yeongdeungpo-gu, Seoul',
        description:
        'Perform enterprise valuations, financial due diligence, and transaction modeling for M&A and private equity clients.',
        responsibilities: const [
          'Build DCF, comparable company, and precedent transaction valuation models',
          'Assist in financial due diligence (FDD) data room reviews',
          'Prepare client advisory deliverables and industry benchmarking decks',
        ],
        requirements: const [
          'Strong corporate finance, accounting, and Excel modeling skills',
          'Bachelor’s degree in Business, Economics, Finance, or related field',
        ],
        preferredQualifications: const [
          'KICPA, AICPA, or CFA candidate',
          'Prior internship in accounting, IB, or PE',
        ],
        benefits: const [
          'Structured global learning & CPA exam leave',
          'Welfare points & comprehensive health checkup',
        ],
        techStack: const ['DCF Modeling', 'Valuation', 'Excel', 'PowerPoint'],
        hiringProcess: const [
          'Document Review',
          'Case & Modeling Test',
          '1st Manager Interview',
          '2nd Partner Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '00 positions',
        applyMethod: 'Deloitte Korea Careers',
        companyOverview:
        'Global professional services firm delivering audit, financial advisory, and risk consulting.',
        applyUrl: 'https://deloitte.kr.careers.example/jobs/mock_065',
      ),
      Announcement(
        id: 'mock_066',
        title: '[E-Mart] Private Brand (No Brand) Product Planner',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 21),
        target: 'Product Planning / MD (Entry / Experienced)',
        company: 'E-Mart',
        jobCategory: 'Product Planning / MD',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        description:
        'Develop high-value Private Brand (PB) food and household products from concept ideation to nationwide retail launch.',
        responsibilities: const [
          'Identify consumer value gaps and partner with OEM/ODM manufacturers',
          'Manage product costing, packaging localization, and quality assurance',
          'Track post-launch store velocity and customer feedback',
        ],
        requirements: const [
          'Strong consumer empathy and cost-structure analysis skills',
          'Proficiency in Excel and market research',
        ],
        preferredQualifications: const [
          'Experience in FMCG product development or retail PB merchandising',
        ],
        benefits: const [
          '35-hour workweek (09:00 ~ 17:00)',
          'Shinsegae / E-Mart employee discounts & welfare points',
        ],
        techStack: const ['PB Planning', 'Cost Analysis', 'Excel', 'OEM Sourcing'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 17:00 (35h/week)',
        recruitmentCount: '0 positions',
        applyMethod: 'Shinsegae / E-Mart Careers',
        companyOverview:
        'Korea’s largest hypermarket retailer pioneering value-driven Private Brands.',
        applyUrl: 'https://emart.careers.example/jobs/mock_066',
      ),
      Announcement(
        id: 'mock_067',
        title: '[Orion] Overseas Marketing Specialist (APAC)',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 26),
        target: 'Global Marketing (Entry-level)',
        company: 'Orion',
        jobCategory: 'Global Marketing',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yongsan-gu, Seoul',
        description:
        'Lead localized brand campaigns and new flavor launches for Choco Pie and snacks across Vietnam, China, and India.',
        responsibilities: const [
          'Analyze regional consumer taste preferences and retail channel trends',
          'Coordinate digital ad campaigns and in-store promotions with local subsidiaries',
          'Monitor brand awareness KPIs and competitor product launches',
        ],
        requirements: const [
          'Bachelor’s degree expected or completed',
          'Business-level proficiency in English, Vietnamese, or Chinese',
        ],
        preferredQualifications: const [
          'Overseas living/study experience in APAC markets',
          'Marketing internship in FMCG or F&B',
        ],
        benefits: const [
          'Comprehensive health checkup & welfare points',
          'Overseas career rotation opportunities',
        ],
        techStack: const ['Global Marketing', 'Market Research', 'Brand Strategy', 'Excel'],
        hiringProcess: const [
          'Document Review',
          'Online Aptitude Test',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '0 positions',
        applyMethod: 'Orion Careers Portal',
        companyOverview:
        'Global confectionery and food company loved across Asia and worldwide.',
        applyUrl: 'https://orion.careers.example/jobs/mock_067',
      ),
      Announcement(
        id: 'mock_068',
        title: '[Kakao Mobility] Mobility Policy & Public Affairs Manager',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 4),
        target: 'Public Policy / Strategy (2+ years experience)',
        company: 'Kakao Mobility',
        jobCategory: 'Public Policy / Strategy',
        career: '2+ years',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Shape regulatory frameworks for autonomous driving, UAM, and smart mobility platforms with government stakeholders.',
        responsibilities: const [
          'Monitor transportation legislation and draft policy proposals for new mobility services',
          'Coordinate public-private partnerships with municipal governments and research institutes',
          'Advise internal product teams on regulatory compliance and risk',
        ],
        requirements: const [
          '2+ years in public affairs, policy research, or tech regulatory strategy',
          'Excellent policy writing and stakeholder communication skills',
        ],
        preferredQualifications: const [
          'Background in Law, Public Administration, or Urban Transportation Policy',
        ],
        benefits: const [
          'Flexible working hours & Kakao T mobility points',
          'Comprehensive health checkup & welfare card',
        ],
        techStack: const ['Policy Research', 'Regulatory Strategy', 'Public Affairs', 'Stakeholder Management'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '1 position',
        applyMethod: 'Kakao Mobility Careers',
        companyOverview:
        'Korea’s leading mobility platform connecting taxi, navigation, parking, and autonomous tech.',
        applyUrl: 'https://kakaomobility.careers.example/jobs/mock_068',
      ),
      Announcement(
        id: 'mock_069',
        title: '[Ridi] Digital Publishing & Web Novel Editor',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 25),
        target: 'Content Editing (Entry / Experienced)',
        company: 'Ridi (Ridibooks)',
        jobCategory: 'Content Editing',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Discover breakout web novel authors, guide story pacing, and oversee serialized digital publishing on Ridi.',
        responsibilities: const [
          'Review manuscript submissions and provide editorial feedback on plot and characters',
          'Manage serialization schedules, cover art direction, and launch promotions',
          'Analyze reader retention metrics across genres (fantasy, romance, sci-fi)',
        ],
        requirements: const [
          'Deep knowledge of Korean web novel and digital publishing markets',
          'Strong editorial judgment and empathetic author communication',
        ],
        preferredQualifications: const [
          'Prior experience at a web novel CP, publisher, or content platform',
        ],
        benefits: const [
          'Monthly Ridi Cash & book purchase support',
          'Flexible working hours & annual wellness allowance',
        ],
        techStack: const ['Content Editing', 'IP Planning', 'Notion', 'Reader Analytics'],
        hiringProcess: const [
          'Document Review',
          'Editorial Assignment',
          '1st Practical Interview',
          '2nd Culture Interview',
        ],
        workHours: 'Mon-Fri 10:00 ~ 19:00',
        recruitmentCount: '2 positions',
        applyMethod: 'Ridi Careers Website',
        companyOverview:
        'Connected content platform leading digital books, web novels, and global webcomics.',
        applyUrl: 'https://ridicorp.careers.example/jobs/mock_069',
      ),
      Announcement(
        id: 'mock_070',
        title: '[Ably] Performance & Social Media Designer',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 7),
        target: 'Graphic / Marketing Design (Entry / Experienced)',
        company: 'Ably Corp',
        jobCategory: 'Graphic / Marketing Design',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Seocho-gu, Seoul',
        description:
        'Create high-converting fashion ad creatives, short-form motion reels, and seasonal campaign visuals for Ably.',
        responsibilities: const [
          'Design performance ad banners and short-form videos for Instagram, TikTok, and YouTube',
          'Iterate visual creatives rapidly based on CTR and conversion A/B test data',
          'Collaborate with performance marketers on seasonal fashion festival campaigns',
        ],
        requirements: const [
          'Portfolio demonstrating digital ad creatives and strong visual typography',
          'Proficiency in Figma, Photoshop, Illustrator, and After Effects/Premiere',
        ],
        preferredQualifications: const [
          'Experience designing for fashion, beauty, or mobile commerce apps',
        ],
        benefits: const [
          'Ably shopping points & free meals/snacks',
          'Autonomous working hours & unlimited self-development books',
        ],
        techStack: const ['Figma', 'Photoshop', 'After Effects', 'Illustrator'],
        hiringProcess: const [
          'Portfolio Review',
          '1st Practical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Ably Careers Portal',
        companyOverview:
        'Korea’s No.1 AI-powered style commerce platform connecting fashion, beauty, and lifestyle.',
        applyUrl: 'https://ably.careers.example/jobs/mock_070',
      ),

      // --- Additional Engineering / Cloud / AI / Hardware / Bio / Maritime (mock_071 ~ mock_085) ---
      Announcement(
        id: 'mock_071',
        title: '[Samsung SDS] Enterprise Cloud Architect',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 26),
        target: 'Cloud Architecture (2+ years experience)',
        company: 'Samsung SDS',
        jobCategory: 'Cloud Architecture',
        career: '2+ years',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Songpa-gu, Seoul',
        description:
        'Design secure, multi-cloud enterprise architectures and migrate mission-critical workloads to Samsung Cloud Platform (SCP) and AWS.',
        responsibilities: const [
          'Architect high-availability cloud infrastructure, VPC networking, and disaster recovery',
          'Lead cloud-native modernization (Kubernetes, MSA) for enterprise clients',
          'Define FinOps cost optimization and zero-trust security blueprints',
        ],
        requirements: const [
          '2+ years of experience designing or operating AWS, Azure, GCP, or private clouds',
          'Strong proficiency in Terraform, Kubernetes, and Linux networking',
        ],
        preferredQualifications: const [
          'AWS Solutions Architect Professional or CKA certification',
        ],
        benefits: const [
          'OPI / TAI performance bonuses',
          'Flexible working hours & on-site cafeteria/fitness center',
        ],
        techStack: const ['AWS', 'Kubernetes', 'Terraform', 'Docker', 'Linux'],
        hiringProcess: const [
          'Document Review',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '0 positions',
        applyMethod: 'Samsung Careers Portal',
        companyOverview:
        'Leading IT services and generative AI cloud platform provider.',
        applyUrl: 'https://samsungsds.careers.example/jobs/mock_071',
      ),
      Announcement(
        id: 'mock_072',
        title: '[LG Display] OLED Optical Simulation Engineer',
        startPeriod: DateTime(2026, 12, 2),
        endPeriod: DateTime(2026, 12, 20),
        target: 'Display / Optics (Entry / Master’s)',
        company: 'LG Display',
        jobCategory: 'Display / Optics',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Master's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Paju-si, Gyeonggi-do',
        description:
        'Simulate and optimize light extraction efficiency, color gamut, and viewing angles for next-generation tandem OLED panels.',
        responsibilities: const [
          'Build FDTD and ray-tracing optical models for micro-lens array (MLA) OLED structures',
          'Collaborate with panel process engineers to validate optical performance',
          'Automate optical measurement data analysis using Python/MATLAB',
        ],
        requirements: const [
          'Master’s or Ph.D. in Physics, Optics, Electrical Engineering, or Materials Science',
          'Experience with optical simulation tools (Lumerical, LightTools, or Zemax)',
        ],
        preferredQualifications: const [
          'Research publications in OLED/MicroLED optics or photonics',
        ],
        benefits: const [
          'Paju dormitory & metropolitan commuter shuttle buses',
          'LG employee discounts & comprehensive medical checkup',
        ],
        techStack: const ['Lumerical FDTD', 'LightTools', 'MATLAB', 'Python'],
        hiringProcess: const [
          'Document Review',
          'LG Way Fit Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '0 positions',
        applyMethod: 'LG Careers Website',
        companyOverview:
        'Global leader in innovative OLED and automotive display technologies.',
        applyUrl: 'https://lgdisplay.careers.example/jobs/mock_072',
      ),
      Announcement(
        id: 'mock_073',
        title: '[SK Innovation] Sustainable Aviation Fuel (SAF) Process Engineer',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 27),
        target: 'Chemical / Energy (Entry-level)',
        company: 'SK Innovation',
        jobCategory: 'Chemical / Energy',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yuseong-gu, Daejeon',
        description:
        'Design and scale up catalytic hydroprocessing units for low-carbon Sustainable Aviation Fuel (SAF) and green energy.',
        responsibilities: const [
          'Perform process simulation (Aspen Plus/HYSYS) for biofuel refining units',
          'Evaluate catalyst activity, heat integration, and carbon intensity reduction',
          'Support pilot plant testing and commercial scale-up engineering',
        ],
        requirements: const [
          'Degree in Chemical Engineering, Energy Engineering, or Chemistry',
          'Solid fundamentals in reaction engineering, thermodynamics, and separation processes',
        ],
        preferredQualifications: const [
          'Chemical Engineer (화공기사) license or Aspen HYSYS experience',
        ],
        benefits: const [
          'Flexible working hours & Daejeon campus housing support',
          'Performance bonuses & comprehensive family medical care',
        ],
        techStack: const ['Aspen HYSYS', 'Process Design', 'Chemical Engineering', 'Python'],
        hiringProcess: const [
          'Document Review',
          'SKCT',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '0 positions',
        applyMethod: 'SK Careers Portal',
        companyOverview:
        'Green energy and chemical innovation leader driving carbon-neutral transition.',
        applyUrl: 'https://skinnovation.careers.example/jobs/mock_073',
      ),
      Announcement(
        id: 'mock_074',
        title: '[Hyundai Mobis] Automotive Infotainment Software Engineer',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 22),
        target: 'Embedded / Automotive SW (Entry-level)',
        company: 'Hyundai Mobis',
        jobCategory: 'Embedded / Automotive SW',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yongin-si, Gyeonggi-do',
        description:
        'Develop next-generation Software-Defined Vehicle (SDV) digital cockpit and Android Automotive OS (AAOS) platforms.',
        responsibilities: const [
          'Implement vehicle HMI, navigation, and CAN/Ethernet middleware in C++ and Kotlin',
          'Optimize boot time, graphics rendering, and memory usage on automotive SoCs',
          'Ensure compliance with ASPICE and ISO 26262 automotive software standards',
        ],
        requirements: const [
          'Degree in Computer Science, Software, or Electronic Engineering',
          'Strong C++ or Kotlin/Java programming skills on Linux/Android platforms',
        ],
        preferredQualifications: const [
          'Experience with Android AOSP, QNX, or CAN bus communication',
        ],
        benefits: const [
          'Employee vehicle purchase discount',
          'Commuter shuttle buses & flexible working hours',
        ],
        techStack: const ['C++', 'Kotlin', 'Android Automotive', 'Linux', 'CAN'],
        hiringProcess: const [
          'Document Review',
          'Online Coding Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00 (Flexible)',
        recruitmentCount: '00 positions',
        applyMethod: 'Hyundai Mobis Careers',
        companyOverview:
        'Global top-tier automotive supplier leading electrification, autonomous driving, and SDV.',
        applyUrl: 'https://mobis.careers.example/jobs/mock_074',
      ),
      Announcement(
        id: 'mock_075',
        title: '[Pearl Abyss] Game Server Engineer (C++ / Distributed Systems)',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 5),
        target: 'Game Server Development (Entry / Experienced)',
        company: 'Pearl Abyss',
        jobCategory: 'Game Server Development',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gwacheon-si, Gyeonggi-do',
        description:
        'Architect high-concurrency MMORPG game servers supporting tens of thousands of simultaneous global players.',
        responsibilities: const [
          'Develop multi-threaded C++ game logic, world zoning, and real-time combat sync',
          'Optimize TCP/UDP network packet handling and database transaction throughput',
          'Diagnose live server bottlenecks and ensure 24/7 global service stability',
        ],
        requirements: const [
          'Strong C++ proficiency and deep understanding of OS, multi-threading, and networking',
          'Experience with RDBMS (MSSQL/MySQL) and Redis',
        ],
        preferredQualifications: const [
          'Experience developing or operating live online game servers',
        ],
        benefits: const [
          'Free gourmet cafeteria (breakfast, lunch, dinner) & in-house fitness center',
          'Childcare support, housing loan interest support, and gaming allowance',
        ],
        techStack: const ['C++', 'IOCP/epoll', 'Multi-threading', 'Redis', 'MSSQL'],
        hiringProcess: const [
          'Document Review',
          'Online Coding Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '0 positions',
        applyMethod: 'Pearl Abyss Careers Portal',
        companyOverview:
        'Renowned game developer behind Black Desert and Crimson Desert with proprietary engine tech.',
        applyUrl: 'https://pearlabyss.careers.example/jobs/mock_075',
      ),
      Announcement(
        id: 'mock_076',
        title: '[Netmarble] Technical Artist (3D / Shaders)',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 29),
        target: 'Game Art / TA (1+ year experience)',
        company: 'Netmarble',
        jobCategory: 'Game Art / TA',
        career: '1+ year',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Guro-gu, Seoul',
        description:
        'Bridge art and engineering by authoring stylized shaders, character rigging tools, and GPU optimization pipelines.',
        responsibilities: const [
          'Write custom HLSL/GLSL shaders for stylized rendering in Unreal Engine 5 / Unity',
          'Build Python/MAXScript automation plugins to accelerate 3D artist workflows',
          'Profile draw calls, shader complexity, and mobile GPU memory budgets',
        ],
        requirements: const [
          '1+ year of Technical Artist experience in game development',
          'Portfolio showcasing custom shaders, lighting, or procedural tools',
        ],
        preferredQualifications: const [
          'Proficiency in Houdini, Substance Designer, or Python tool scripting',
        ],
        benefits: const [
          'Flexible working hours & Netmarble G-Tower welfare facilities',
          'Annual welfare points & comprehensive health checkup',
        ],
        techStack: const ['Unreal Engine 5', 'HLSL', 'Python', 'Houdini', 'Maya'],
        hiringProcess: const [
          'Portfolio Review',
          '1st Technical Interview',
          '2nd Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Netmarble Careers Website',
        companyOverview:
        'Global mobile and cross-platform game developer and publisher.',
        applyUrl: 'https://netmarble.careers.example/jobs/mock_076',
      ),
      Announcement(
        id: 'mock_077',
        title: '[FuriosaAI] Deep Learning Inference Runtime Engineer',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 10),
        target: 'AI System SW (Entry / Experienced)',
        company: 'FuriosaAI',
        jobCategory: 'AI System SW',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Build ultra-low-latency Rust/C++ inference runtime engines for RNGD, FuriosaAI’s next-generation data center AI chip.',
        responsibilities: const [
          'Develop asynchronous NPU task scheduling, memory allocators, and device drivers',
          'Integrate Furiosa runtime seamlessly with vLLM, PyTorch, and ONNX Runtime',
          'Benchmark and optimize LLM token-per-second throughput on multi-chip servers',
        ],
        requirements: const [
          'Strong systems programming skills in Rust or Modern C++',
          'Solid understanding of Linux internals, PCIe/DMA, and concurrent programming',
        ],
        preferredQualifications: const [
          'Experience with LLM serving frameworks (vLLM, TensorRT-LLM) or CUDA runtime',
        ],
        benefits: const [
          'Competitive compensation + stock options',
          'Flexible working hours & top-spec hardware support',
        ],
        techStack: const ['Rust', 'C++', 'Python', 'Linux', 'vLLM'],
        hiringProcess: const [
          'Document Review',
          'Coding / Systems Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '3 positions',
        applyMethod: 'FuriosaAI Careers Portal',
        companyOverview:
        'AI semiconductor company building high-efficiency NPUs for enterprise LLM inference.',
        applyUrl: 'https://furiosa.ai/careers/mock_077',
      ),
      Announcement(
        id: 'mock_078',
        title: '[Moloco] Machine Learning Infrastructure Engineer',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 8),
        target: 'MLOps / Infrastructure (2+ years experience)',
        company: 'Moloco',
        jobCategory: 'MLOps / Infrastructure',
        career: '2+ years',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul (Hybrid)',
        description:
        'Scale real-time deep learning training and sub-10ms ad-bidding inference platforms handling millions of QPS globally.',
        responsibilities: const [
          'Build automated model training, feature store, and deployment pipelines on GCP/Kubernetes',
          'Optimize GPU/TPU cluster utilization and distributed TensorFlow/PyTorch training speed',
          'Ensure high reliability and observability for global ML serving clusters',
        ],
        requirements: const [
          '2+ years in ML infrastructure, distributed systems, or backend engineering (Go/Python/C++)',
          'Strong experience with Kubernetes, Docker, and cloud platforms (GCP/AWS)',
        ],
        preferredQualifications: const [
          'Experience with Ray, Kubeflow, or high-QPS real-time bidding (RTB) systems',
        ],
        benefits: const [
          'Global Silicon Valley compensation & RSU grants',
          'Hybrid work & annual learning/wellness stipends',
        ],
        techStack: const ['Go', 'Python', 'Kubernetes', 'GCP', 'TensorFlow'],
        hiringProcess: const [
          'Resume Review',
          'Online Coding Assessment',
          'Technical & System Design Loops',
          'Offer',
        ],
        workHours: 'Mon-Fri (Hybrid Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Moloco Careers Portal',
        companyOverview:
        'Silicon Valley-founded operational machine learning unicorn powering global ad-tech.',
        applyUrl: 'https://moloco.com/careers/mock_078',
      ),
      Announcement(
        id: 'mock_079',
        title: '[Socar] Data Scientist (Demand Forecasting)',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 28),
        target: 'Data Science (Entry / Experienced)',
        company: 'Socar',
        jobCategory: 'Data Science',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Seongdong-gu, Seoul',
        description:
        'Develop spatio-temporal demand forecasting and dynamic pricing algorithms for Korea’s largest car-sharing fleet.',
        responsibilities: const [
          'Build time-series and gradient boosting models to predict zone-level vehicle demand',
          'Optimize fleet relocation and dynamic pricing using operations research / RL',
          'Validate pricing experiments via causal inference and A/B testing',
        ],
        requirements: const [
          'Strong proficiency in Python (Pandas, Scikit-learn, LightGBM/PyTorch) and SQL',
          'Solid foundations in statistics, econometrics, or machine learning',
        ],
        preferredQualifications: const [
          'Experience with geospatial data, dynamic pricing, or BigQuery',
        ],
        benefits: const [
          'Free Socar car-sharing credits & Elecle passes',
          'Hybrid remote work & flexible commuting',
        ],
        techStack: const ['Python', 'SQL', 'LightGBM', 'BigQuery', 'Time-Series'],
        hiringProcess: const [
          'Document Review',
          'Data Modeling Assignment',
          '1st Technical Interview',
          '2nd Culture Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Socar Careers Website',
        companyOverview:
        'Leading mobility platform offering car-sharing, micro-mobility, and parking services.',
        applyUrl: 'https://socar.careers.example/jobs/mock_079',
      ),
      Announcement(
        id: 'mock_080',
        title: '[Zigbang] Frontend Engineer (React / WebGL)',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 31),
        target: 'Frontend Development (2+ years experience)',
        company: 'Zigbang',
        jobCategory: 'Frontend Development',
        career: '2+ years',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Remote (Korea)',
        description:
        'Create interactive 3D apartment complex maps, sunlight simulations, and responsive real-estate web experiences.',
        responsibilities: const [
          'Develop high-FPS 3D map visualizations using React, TypeScript, and Three.js/WebGL',
          'Optimize web bundle size, rendering performance, and cross-browser compatibility',
          'Build reusable UI components in collaboration with product designers',
        ],
        requirements: const [
          '2+ years of frontend engineering with React and TypeScript',
          'Strong understanding of browser rendering, state management, and REST APIs',
        ],
        preferredQualifications: const [
          'Experience with Three.js, WebGL, Mapbox, or Canvas graphics',
        ],
        benefits: const [
          '100% Remote work (Soma virtual office)',
          'Home office equipment & annual welfare support',
        ],
        techStack: const ['React', 'TypeScript', 'Three.js', 'WebGL', 'Next.js'],
        hiringProcess: const [
          'Document Review',
          'Frontend Coding Test',
          '1st Technical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00 (Remote)',
        recruitmentCount: '2 positions',
        applyMethod: 'Zigbang Careers Portal',
        companyOverview:
        'PropTech leader transforming residential real estate and smart home living.',
        applyUrl: 'https://zigbang.careers.example/jobs/mock_080',
      ),
      Announcement(
        id: 'mock_081',
        title: '[Banksalad] Android Software Engineer (Kotlin)',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 6),
        target: 'Mobile Development (Entry / Experienced)',
        company: 'Banksalad',
        jobCategory: 'Mobile Development',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Yeongdeungpo-gu, Seoul',
        description:
        'Build intuitive MyData personal finance, health, and credit management experiences on Android using Jetpack Compose.',
        responsibilities: const [
          'Develop clean, testable Android features using Kotlin, Coroutines, and Jetpack Compose',
          'Improve app startup latency, offline caching, and crash-free stability',
          'Participate in architecture RFCs and automated UI testing',
        ],
        requirements: const [
          'Solid proficiency in Kotlin and modern Android architecture (MVVM/MVI)',
          'Experience with Coroutines, Flow, and Hilt/Dagger',
        ],
        preferredQualifications: const [
          'Production experience migrating XML layouts to Jetpack Compose',
          'Experience with gRPC or financial MyData APIs',
        ],
        benefits: const [
          'Hybrid remote work & flexible working hours',
          'Annual health checkup, genetic testing, and book support',
        ],
        techStack: const ['Kotlin', 'Jetpack Compose', 'Coroutines', 'gRPC', 'Android'],
        hiringProcess: const [
          'Document Review',
          'Coding Test',
          '1st Technical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Banksalad Careers Website',
        companyOverview:
        'Data-driven MyData platform managing personal finance and health assets.',
        applyUrl: 'https://banksalad.careers.example/jobs/mock_081',
      ),
      Announcement(
        id: 'mock_082',
        title: '[Hyperconnect] Real-Time Audio/Video (WebRTC) Engineer',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 29),
        target: 'Media / Network SW (2+ years experience)',
        company: 'Hyperconnect',
        jobCategory: 'Media / Network SW',
        career: '2+ years',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Engineer ultra-low-latency global video streaming and WebRTC communication engines powering Azar and Hakuna.',
        responsibilities: const [
          'Optimize WebRTC congestion control, jitter buffers, and video codecs (VP9/AV1/H.265)',
          'Develop cross-platform C++ media SDKs for Android, iOS, and Web',
          'Integrate on-device AI audio noise suppression and video super-resolution',
        ],
        requirements: const [
          '2+ years of C++ engineering experience in WebRTC, VoIP, or video streaming',
          'Deep understanding of RTP/RTCP, UDP networking, and media codecs',
        ],
        preferredQualifications: const [
          'Experience with on-device ML inference (TFLite/CoreML) for media processing',
        ],
        benefits: const [
          'Match Group global benefits & competitive salary',
          'Flexible working hours, free meals, and annual wellness stipend',
        ],
        techStack: const ['C++', 'WebRTC', 'AV1/H.265', 'RTP/UDP', 'Android/iOS NDK'],
        hiringProcess: const [
          'Document Review',
          'Coding Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Hyperconnect Careers Portal',
        companyOverview:
        'Global video communication and AI tech company behind Azar, part of Match Group.',
        applyUrl: 'https://hyperconnect.careers.example/jobs/mock_082',
      ),
      Announcement(
        id: 'mock_083',
        title: '[Celltrion] Clinical Research Associate (CRA)',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 24),
        target: 'Bio / Clinical Research (Entry / Experienced)',
        company: 'Celltrion',
        jobCategory: 'Bio / Clinical Research',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yeonsu-gu, Incheon (Songdo)',
        description:
        'Monitor global Phase I–III clinical trials for biosimilars and novel antibody therapeutics in compliance with ICH-GCP.',
        responsibilities: const [
          'Conduct site initiation, routine monitoring, and close-out visits at partner hospitals',
          'Verify clinical trial data integrity (SDV) and adverse event reporting',
          'Coordinate regulatory submissions with MFDS, FDA, and EMA teams',
        ],
        requirements: const [
          'Degree in Nursing, Pharmacy, Life Sciences, or Biotechnology',
          'Business-level English proficiency for global clinical documentation',
        ],
        preferredQualifications: const [
          'Completion of CRA training course or prior clinical trial monitoring experience',
        ],
        benefits: const [
          'Songdo dormitory / housing support & shuttle buses',
          'Comprehensive health checkup & performance incentives',
        ],
        techStack: const ['ICH-GCP', 'Clinical Trials', 'EDC Systems', 'Regulatory Affairs'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '0 positions',
        applyMethod: 'Celltrion Careers Portal',
        companyOverview:
        'Global biopharmaceutical leader pioneering antibody biosimilars and innovative biologics.',
        applyUrl: 'https://celltrion.careers.example/jobs/mock_083',
      ),
      Announcement(
        id: 'mock_084',
        title: '[HD Hyundai Heavy Industries] Autonomous Ship Navigation Engineer',
        startPeriod: DateTime(2026, 12, 2),
        endPeriod: DateTime(2026, 12, 23),
        target: 'Maritime / Autonomous SW (Entry / Experienced)',
        company: 'HD Hyundai Heavy Industries',
        jobCategory: 'Maritime / Autonomous SW',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Develop AI-based collision avoidance, optimal weather routing, and autonomous navigation algorithms for ocean-going vessels.',
        responsibilities: const [
          'Design maritime sensor fusion (Radar, AIS, Thermal Camera) target tracking algorithms',
          'Implement COLREGs-compliant path planning and autopilot control software in C++/Python',
          'Validate navigation algorithms in maritime simulators and sea trials',
        ],
        requirements: const [
          'Degree in Naval Architecture, Robotics, Computer Science, or Control Engineering',
          'Strong proficiency in C++ or Python and ROS/ROS2',
        ],
        preferredQualifications: const [
          'Experience with autonomous path planning (A*, RRT, MPC) or marine radar processing',
        ],
        benefits: const [
          'HD Hyundai GRC Pangyo campus cafeteria, gym, and daycare',
          'Performance bonuses & comprehensive family medical support',
        ],
        techStack: const ['C++', 'Python', 'ROS2', 'Sensor Fusion', 'Path Planning'],
        hiringProcess: const [
          'Document Review',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '0 positions',
        applyMethod: 'HD Hyundai Careers Website',
        companyOverview:
        'World’s largest shipbuilding and marine engineering group advancing autonomous vessels.',
        applyUrl: 'https://recruit.hd.example/jobs/mock_084',
      ),
      Announcement(
        id: 'mock_085',
        title: '[NAVER Cloud] Site Reliability Engineer (SRE)',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 9),
        target: 'SRE / Infrastructure (Entry / Experienced)',
        company: 'NAVER Cloud',
        jobCategory: 'SRE / Infrastructure',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Guarantee 99.99% uptime, automated incident recovery, and observability for large-scale cloud and AI data centers.',
        responsibilities: const [
          'Build Prometheus/Grafana monitoring, distributed tracing, and automated alerting systems',
          'Eliminate operational toil through Go/Python automation and Infrastructure as Code',
          'Lead chaos engineering drills, capacity planning, and blameless post-mortems',
        ],
        requirements: const [
          'Strong Linux system administration, networking, and scripting skills (Python/Go/Bash)',
          'Solid understanding of Kubernetes, container orchestration, and CI/CD',
        ],
        preferredQualifications: const [
          'Experience operating large-scale cloud services or database clusters',
        ],
        benefits: const [
          'Connected Work (Hybrid / Remote options)',
          'NAVER 1784 campus facilities & annual welfare points',
        ],
        techStack: const ['Kubernetes', 'Go', 'Python', 'Terraform', 'Prometheus', 'Linux'],
        hiringProcess: const [
          'Document Review',
          'Online Coding Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Flexible autonomous work',
        recruitmentCount: '3 positions',
        applyMethod: 'NAVER Cloud Careers Portal',
        companyOverview:
        'Leading hyperscale cloud provider powering enterprise IT and HyperCLOVA X AI infrastructure.',
        applyUrl: 'https://recruit.navercloudcorp.example/jobs/mock_085',
      ),

      // --- Additional Business / Finance / Media / Retail / HR (mock_086 ~ mock_100) ---
      Announcement(
        id: 'mock_086',
        title: '[NH NongHyup Bank] ESG & Sustainable Finance Specialist',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 29),
        target: 'Finance / ESG (Entry-level)',
        company: 'NH NongHyup Bank',
        jobCategory: 'Finance / ESG',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        description:
        'Structure green loans, sustainability-linked bonds, and ESG risk assessments for corporate and agricultural finance.',
        responsibilities: const [
          'Evaluate corporate ESG ratings and green taxonomy eligibility for lending',
          'Prepare annual sustainability reports and TCFD climate risk disclosures',
          'Research global green finance products and carbon credit markets',
        ],
        requirements: const [
          'Bachelor’s degree in Finance, Economics, Environmental Studies, or Business',
          'Strong analytical writing and Excel modeling skills',
        ],
        preferredQualifications: const [
          'CFA ESG Investing certificate or related sustainability research experience',
        ],
        benefits: const [
          'Employee housing loan & welfare points',
          'Comprehensive family health checkup & tuition support',
        ],
        techStack: const ['ESG Assessment', 'Green Finance', 'Excel', 'TCFD Reporting'],
        hiringProcess: const [
          'Document Review',
          'Written Exam (NCS & Finance)',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '00 positions',
        applyMethod: 'NH NongHyup Bank Careers Portal',
        companyOverview:
        'Major Korean commercial bank leading agricultural, retail, and sustainable ESG finance.',
        applyUrl: 'https://nhbank.careers.example/jobs/mock_086',
      ),
      Announcement(
        id: 'mock_087',
        title: '[Samsung Life Insurance] Actuarial Analyst',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 24),
        target: 'Actuarial / Insurance (Entry-level)',
        company: 'Samsung Life Insurance',
        jobCategory: 'Actuarial / Insurance',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Seocho-gu, Seoul',
        description:
        'Model mortality, morbidity, and IFRS 17 liability valuations to price competitive life and health insurance products.',
        responsibilities: const [
          'Develop actuarial pricing models and reserve projections under IFRS 17 / K-ICS',
          'Analyze policyholder claims experience and demographic risk trends',
          'Support quarterly financial closing and regulatory solvency reporting',
        ],
        requirements: const [
          'Degree in Mathematics, Statistics, Actuarial Science, or Economics',
          'Strong quantitative problem-solving skills in Excel, Python, or R',
        ],
        preferredQualifications: const [
          'Passed Korean Actuary (보험계리사) Part 1 or SOA/CAS exams',
        ],
        benefits: const [
          'Actuarial exam study leave & certification bonuses',
          'OPI / TAI incentives & comprehensive medical welfare',
        ],
        techStack: const ['Actuarial Modeling', 'IFRS 17', 'Python', 'R', 'Excel'],
        hiringProcess: const [
          'Application',
          'GSAT',
          'Comprehensive Interview',
          'Health Check',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '0 positions',
        applyMethod: 'Samsung Careers Portal',
        companyOverview:
        'South Korea’s No.1 life insurance and financial protection provider.',
        applyUrl: 'https://samsunglife.careers.example/jobs/mock_087',
      ),
      Announcement(
        id: 'mock_088',
        title: '[Hyundai Card] Brand Experience & Cultural Marketing Planner',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 5),
        target: 'Brand Marketing (1+ year experience)',
        company: 'Hyundai Card',
        jobCategory: 'Brand Marketing',
        career: '1+ year',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yeongdeungpo-gu, Seoul',
        description:
        'Curate signature cultural events, Super Concerts, and offline library experiences that define Hyundai Card’s brand identity.',
        responsibilities: const [
          'Plan and execute large-scale cultural exhibitions, concerts, and pop-up spaces',
          'Collaborate with global artists, design studios, and brand partners',
          'Measure brand affinity, PR reach, and cardholder engagement metrics',
        ],
        requirements: const [
          '1+ year in brand marketing, cultural event planning, or creative agency',
          'Strong aesthetic sensibility and project execution capability',
        ],
        preferredQualifications: const [
          'Fluent English for coordinating with international artists and curators',
        ],
        benefits: const [
          'Flexible working hours & creative refresh leave',
          'Access to Hyundai Card Libraries & cultural event passes',
        ],
        techStack: const ['Brand Strategy', 'Event Planning', 'PR', 'Keynote'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Hyundai Card Careers Portal',
        companyOverview:
        'Design-driven financial and tech company renowned for iconic branding and PLCC partnerships.',
        applyUrl: 'https://hyundaicard.careers.example/jobs/mock_088',
      ),
      Announcement(
        id: 'mock_089',
        title: '[JYP Entertainment] Global Fan Marketing & Community Manager',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 6),
        target: 'Fan Marketing / SNS (Entry / Experienced)',
        company: 'JYP Entertainment',
        jobCategory: 'Fan Marketing / SNS',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gangdong-gu, Seoul',
        description:
        'Grow global fandom engagement across YouTube, TikTok, and community platforms for JYP artists’ world tours and album comebacks.',
        responsibilities: const [
          'Plan global album comeback promotions, short-form challenges, and fan events',
          'Manage official artist social channels and analyze regional fandom growth',
          'Coordinate with overseas record labels (Republic Records, Sony Music Japan)',
        ],
        requirements: const [
          'Deep understanding of K-Pop fandom culture and global social media trends',
          'Business-level English or Japanese proficiency',
        ],
        preferredQualifications: const [
          'Experience in entertainment marketing, SNS content planning, or community ops',
        ],
        benefits: const [
          'Organic in-house cafeteria (JYP BOB) & fitness center',
          'Flexible working hours & cultural allowance',
        ],
        techStack: const ['Social Media', 'Community Management', 'YouTube Analytics', 'TikTok'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 10:00 ~ 19:00',
        recruitmentCount: '3 positions',
        applyMethod: 'JYP Careers Website',
        companyOverview:
        'Global K-Pop entertainment leader representing world-renowned artists and creative IP.',
        applyUrl: 'https://jype.careers.example/jobs/mock_089',
      ),
      Announcement(
        id: 'mock_090',
        title: '[Lotte Shopping] Omnichannel Retail Strategy Analyst',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 22),
        target: 'Strategy / Retail (Entry / Experienced)',
        company: 'Lotte Shopping',
        jobCategory: 'Strategy / Retail',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        description:
        'Drive online-to-offline (O2O) retail synergy across Lotte Department Store, Mart, and Lotte ON e-commerce.',
        responsibilities: const [
          'Analyze store foot traffic, basket size, and cross-channel shopping behavior',
          'Formulate new store format proposals and retail tech investment cases',
          'Prepare quarterly strategic reviews for senior retail leadership',
        ],
        requirements: const [
          'Strong quantitative analysis skills with Excel, SQL, or Tableau',
          'Bachelor’s degree in Business, Economics, or Industrial Engineering',
        ],
        preferredQualifications: const [
          'Experience in retail strategy, e-commerce planning, or consulting',
        ],
        benefits: const [
          'Lotte Group employee discounts & welfare points',
          'Flexible working hours & comprehensive health checkup',
        ],
        techStack: const ['Retail Strategy', 'SQL', 'Tableau', 'Excel'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '2 positions',
        applyMethod: 'Lotte Careers Portal',
        companyOverview:
        'South Korea’s flagship retail conglomerate operating department stores, marts, and e-commerce.',
        applyUrl: 'https://lotteshopping.careers.example/jobs/mock_090',
      ),
      Announcement(
        id: 'mock_091',
        title: '[KPMG Samjong] ESG Sustainability Consultant',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 30),
        target: 'Consulting / ESG (Entry-level)',
        company: 'KPMG Samjong',
        jobCategory: 'Consulting / ESG',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Advise global manufacturers and financial groups on carbon neutrality roadmaps, Scope 3 accounting, and ISSB disclosures.',
        responsibilities: const [
          'Calculate corporate GHG emissions (Scope 1, 2, 3) and net-zero transition plans',
          'Conduct supply chain ESG due diligence and EU CBAM regulatory assessments',
          'Draft client advisory reports and sustainability assurance documentation',
        ],
        requirements: const [
          'Bachelor’s degree in Environmental Engineering, Business, or Economics',
          'Strong logical structuring, Excel modeling, and PowerPoint skills',
        ],
        preferredQualifications: const [
          'Knowledge of GRI, ISSB, SASB, or ISO 14064 carbon accounting standards',
        ],
        benefits: const [
          'Global KPMG training programs & welfare points',
          'Comprehensive health checkup & flexible work between projects',
        ],
        techStack: const ['ESG Consulting', 'GHG Accounting', 'Excel', 'PowerPoint'],
        hiringProcess: const [
          'Document Review',
          'Case Interview',
          'Partner Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '0 positions',
        applyMethod: 'KPMG Korea Careers',
        companyOverview:
        'Leading global audit, tax, and ESG management advisory firm in South Korea.',
        applyUrl: 'https://kpmg.kr.careers.example/jobs/mock_091',
      ),
      Announcement(
        id: 'mock_092',
        title: '[CJ ENM] Global Variety & Entertainment PD Assistant',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 23),
        target: 'Media / Production (Entry-level)',
        company: 'CJ ENM',
        jobCategory: 'Media / Production',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Mapo-gu, Seoul',
        description:
        'Support concept development, filming logistics, and post-production editing for flagship tvN and Mnet global shows.',
        responsibilities: const [
          'Research show formats, cast talent, and coordinate studio/location shoots',
          'Assist senior PDs with rough cuts, subtitle localization, and teaser trailers',
          'Monitor viewer ratings, YouTube clips, and global OTT audience reactions',
        ],
        requirements: const [
          'Strong storytelling creativity and hands-on video editing skills',
          'High energy and collaborative teamwork in fast-paced production environments',
        ],
        preferredQualifications: const [
          'Portfolio of self-directed short films, YouTube channels, or broadcast projects',
        ],
        benefits: const [
          'CJ Group 40% affiliate discount & creative refresh leave',
          'Production meal/transport support & welfare points',
        ],
        techStack: const ['Premiere Pro', 'Final Cut Pro', 'Content Production', 'Storyboarding'],
        hiringProcess: const [
          'Document & Portfolio Review',
          'Production Practical Test',
          '1st PD Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Flexible production schedule',
        recruitmentCount: '00 positions',
        applyMethod: 'CJ Careers Portal',
        companyOverview:
        'Asia’s premier entertainment and media powerhouse behind tvN, Mnet, and TVING.',
        applyUrl: 'https://cjenm.careers.example/jobs/mock_092',
      ),
      Announcement(
        id: 'mock_093',
        title: '[Pulmuone] Plant-Based Food Brand Manager',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 3),
        target: 'Brand Marketing (2+ years experience)',
        company: 'Pulmuone',
        jobCategory: 'Brand Marketing',
        career: '2+ years',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Lead product positioning, packaging innovation, and omnichannel campaigns for Pulmuone’s sustainable plant-based food lines.',
        responsibilities: const [
          'Manage brand P&L, pricing architecture, and annual marketing budgets',
          'Collaborate with food R&D to launch new plant-based protein products',
          'Execute digital campaigns targeting health-conscious and eco-friendly consumers',
        ],
        requirements: const [
          '2+ years of brand management experience in F&B or FMCG',
          'Strong consumer research and P&L analysis skills',
        ],
        preferredQualifications: const [
          'Experience launching new food categories in retail and e-commerce channels',
        ],
        benefits: const [
          'Pulmuone healthy food employee discounts',
          'Flexible working hours & comprehensive health checkup',
        ],
        techStack: const ['Brand Management', 'P&L Analysis', 'Consumer Research', 'Excel'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '2 positions',
        applyMethod: 'Pulmuone Careers Website',
        companyOverview:
        'LOHAS food company pioneering healthy, plant-based, and sustainable nutrition.',
        applyUrl: 'https://pulmuone.careers.example/jobs/mock_093',
      ),
      Announcement(
        id: 'mock_094',
        title: '[Shinsegae DF] Duty Free Global Buyer (Cosmetics & Perfume)',
        startPeriod: DateTime(2026, 12, 2),
        endPeriod: DateTime(2026, 12, 21),
        target: 'MD / Duty Free Buying (1+ year experience)',
        company: 'Shinsegae Duty Free',
        jobCategory: 'MD / Duty Free Buying',
        career: '1+ year',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        description:
        'Manage global luxury beauty brand portfolios across Incheon Airport and downtown duty-free stores.',
        responsibilities: const [
          'Negotiate travel-retail exclusive sets, margins, and boutique locations with global beauty houses',
          'Analyze inbound traveler nationality trends and duty-free sales velocity',
          'Coordinate seasonal airport pop-ups and VIP promotions',
        ],
        requirements: const [
          '1+ year in beauty merchandising, travel retail, or global buying',
          'Fluent English or Chinese for brand partner negotiations',
        ],
        preferredQualifications: const [
          'Experience working with LVMH, Estée Lauder, or L’Oréal travel retail teams',
        ],
        benefits: const [
          '35-hour workweek (09:00 ~ 17:00)',
          'Shinsegae Group employee discounts & welfare points',
        ],
        techStack: const ['Travel Retail', 'Merchandising', 'Excel', 'Negotiation'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 17:00 (35h/week)',
        recruitmentCount: '2 positions',
        applyMethod: 'Shinsegae Job Portal',
        companyOverview:
        'Premier travel retailer operating flagship duty-free stores in Seoul and Incheon Airport.',
        applyUrl: 'https://shinsegaedf.careers.example/jobs/mock_094',
      ),
      Announcement(
        id: 'mock_095',
        title: '[Korea Investment & Securities] Investment Banking (IPO) Analyst',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 7),
        target: 'Investment Banking (Entry / Experienced)',
        company: 'Korea Investment & Securities',
        jobCategory: 'Investment Banking',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yeongdeungpo-gu, Seoul',
        description:
        'Execute Equity Capital Markets (ECM) transactions, IPO underwriting, and corporate fundraising for high-growth tech firms.',
        responsibilities: const [
          'Prepare IPO pitch books, valuation comps, and KRX listing due diligence filings',
          'Coordinate with corporate CFOs, legal counsel, and institutional bookrunners',
          'Monitor domestic/global IPO market sentiment and pricing multiples',
        ],
        requirements: const [
          'Strong accounting, corporate finance, and Excel valuation skills',
          'High attention to detail and stamina for deal execution timelines',
        ],
        preferredQualifications: const [
          'KICPA, CFA, or Investment Banking internship experience',
        ],
        benefits: const [
          'Deal-linked performance bonuses',
          'Comprehensive medical insurance & welfare points',
        ],
        techStack: const ['IPO / ECM', 'Financial Modeling', 'Valuation', 'PowerPoint'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '3 positions',
        applyMethod: 'Korea Investment Careers Portal',
        companyOverview:
        'Top-tier Korean investment bank leading IPO underwriting, corporate finance, and asset management.',
        applyUrl: 'https://truefriend.careers.example/jobs/mock_095',
      ),
      Announcement(
        id: 'mock_096',
        title: '[SSG.COM] Live Commerce Producer & Strategist',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 28),
        target: 'Live Commerce / Planning (1+ year experience)',
        company: 'SSG.COM',
        jobCategory: 'Live Commerce / Planning',
        career: '1+ year',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Yeongdeungpo-gu, Seoul',
        description:
        'Produce high-converting live shopping broadcasts (SSG.LIVE) for premium fashion, beauty, and grocery brands.',
        responsibilities: const [
          'Plan live broadcast scripts, host casting, and real-time viewer promotions',
          'Direct live studio broadcasts and monitor real-time GMV and chat engagement',
          'Analyze post-broadcast conversion funnels to optimize future show formats',
        ],
        requirements: const [
          '1+ year in live commerce, home shopping PD, or digital video marketing',
          'Strong real-time communication and commercial storytelling sense',
        ],
        preferredQualifications: const [
          'Experience collaborating with luxury or beauty brands on live shopping',
        ],
        benefits: const [
          'SSG.COM & Shinsegae employee discounts',
          'Flexible working hours & lunch support',
        ],
        techStack: const ['Live Commerce', 'Broadcast Planning', 'GA4', 'GMV Analytics'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'SSG.COM Careers Website',
        companyOverview:
        'Shinsegae Group’s integrated online shopping platform for curated groceries and luxury goods.',
        applyUrl: 'https://ssg.careers.example/jobs/mock_096',
      ),
      Announcement(
        id: 'mock_097',
        title: '[K-Bank] Digital Banking Product Planner',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 4),
        target: 'Service Planning / Fintech (Entry / Experienced)',
        company: 'K-Bank',
        jobCategory: 'Service Planning / Fintech',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Jung-gu, Seoul',
        description:
        'Design mobile-first deposit, loan, and crypto-linked banking features for Korea’s first internet-only bank.',
        responsibilities: const [
          'Write detailed product requirement documents (PRDs) and mobile wireframes',
          'Collaborate with engineers, designers, and compliance officers on feature launches',
          'Track user onboarding funnels and iterate UX based on behavioral data',
        ],
        requirements: const [
          'Strong logical problem-solving and mobile UX planning skills',
          'Proficiency with Figma, Notion, and basic SQL/data analysis',
        ],
        preferredQualifications: const [
          'Experience in fintech, internet banking, or B2C mobile app planning',
        ],
        benefits: const [
          'Flexible working hours & annual welfare card',
          'Comprehensive health checkup & meal support',
        ],
        techStack: const ['Figma', 'PRD', 'SQL', 'A/B Testing'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'K-Bank Careers Portal',
        companyOverview:
        'Korea’s first internet-only bank innovating mobile finance, digital loans, and asset partnerships.',
        applyUrl: 'https://kbanknow.careers.example/jobs/mock_097',
      ),
      Announcement(
        id: 'mock_098',
        title: '[YBM Net] Edutech Curriculum & Content Planner',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 24),
        target: 'Education / Content Planning (Entry / Experienced)',
        company: 'YBM Net',
        jobCategory: 'Education / Content Planning',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Design AI-assisted English learning curricula, TOEIC/COS Pro practice modules, and interactive digital textbooks.',
        responsibilities: const [
          'Structure step-by-step online language and IT certification learning paths',
          'Collaborate with instructors and developers to integrate AI speaking/writing feedback',
          'Analyze learner completion rates and test score improvement metrics',
        ],
        requirements: const [
          'High English proficiency (TOEIC 900+ or equivalent)',
          'Strong instructional design and content editing skills',
        ],
        preferredQualifications: const [
          'Degree in English Education, Education Technology, or Linguistics',
        ],
        benefits: const [
          'Free YBM online courses & language exam vouchers',
          'Flexible commuting & welfare points',
        ],
        techStack: const ['Instructional Design', 'Edutech', 'LMS', 'Content Editing'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 09:00 ~ 18:00',
        recruitmentCount: '2 positions',
        applyMethod: 'YBM Net Careers Website',
        companyOverview:
        'Leading Korean digital education company operating TOEIC, online language, and IT certification platforms.',
        applyUrl: 'https://ybmnet.careers.example/jobs/mock_098',
      ),
      Announcement(
        id: 'mock_099',
        title: '[HiteJinro] Global Beverage Sales & Distribution Manager',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 26),
        target: 'Overseas Sales (Entry-level)',
        company: 'HiteJinro',
        jobCategory: 'Overseas Sales',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Expand Jinro Soju and Terra distribution across mainstream retail chains and dining venues in North America and Europe.',
        responsibilities: const [
          'Manage overseas importer accounts, sales targets, and promotional budgets',
          'Coordinate international beverage trade shows and localized tasting events',
          'Monitor export shipment schedules and regional liquor regulations',
        ],
        requirements: const [
          'Bachelor’s degree expected or completed',
          'Fluent English communication and proactive negotiation skills',
        ],
        preferredQualifications: const [
          'Second foreign language (Spanish, Japanese, or Vietnamese)',
          'Internship in F&B export or global sales',
        ],
        benefits: const [
          'Comprehensive medical welfare & housing loan support',
          'Overseas branch assignment opportunities',
        ],
        techStack: const ['Global Sales', 'Distributor Management', 'Excel', 'Export Operations'],
        hiringProcess: const [
          'Document Review',
          'Online Aptitude Test',
          '1st Practical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '0 positions',
        applyMethod: 'HiteJinro Careers Portal',
        companyOverview:
        'Korea’s oldest and largest beverage company exporting the world’s No.1 distilled spirit, Jinro.',
        applyUrl: 'https://hitejinro.careers.example/jobs/mock_099',
      ),
      Announcement(
        id: 'mock_100',
        title: '[Wantedlab] HR Tech & Talent Acquisition Consultant',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 8),
        target: 'HR / Recruiting (1+ year experience)',
        company: 'Wantedlab',
        jobCategory: 'HR / Recruiting',
        career: '1+ year',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Songpa-gu, Seoul',
        description:
        'Partner with fast-growing tech startups to optimize AI-powered hiring funnels and match top IT talent.',
        responsibilities: const [
          'Consult corporate HR clients on job descriptions, employer branding, and hiring analytics',
          'Manage key enterprise accounts to maximize hiring conversion on Wanted',
          'Gather client feedback to improve Wanted’s AI matching and HR SaaS tools',
        ],
        requirements: const [
          '1+ year in B2B account management, recruiting, or HR consulting',
          'Strong understanding of IT/startup job roles and hiring markets',
        ],
        preferredQualifications: const [
          'Experience using ATS platforms or HR analytics dashboards',
        ],
        benefits: const [
          'Hybrid remote work & flexible working hours',
          'Annual self-development & wellness allowance',
        ],
        techStack: const ['ATS', 'HR Analytics', 'B2B Consulting', 'CRM'],
        hiringProcess: const [
          'Document Review',
          '1st Practical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Wantedlab Careers Website',
        companyOverview:
        'AI-based recruitment and HR tech platform connecting millions of professionals with tech companies.',
        applyUrl: 'https://wantedlab.careers.example/jobs/mock_100',
      ),

      // --- Additional Engineering / AI / Hardware / Bio / Aerospace (mock_101 ~ mock_115) ---
      Announcement(
        id: 'mock_101',
        title: '[LG Uplus] AI Contact Center & NLP Engineer',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 27),
        target: 'AI / NLP Engineering (Entry / Experienced)',
        company: 'LG Uplus',
        jobCategory: 'AI / NLP Engineering',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yongsan-gu, Seoul',
        description:
        'Build real-time speech-to-text (STT), call summarization, and RAG voicebot models for enterprise AI Contact Centers.',
        responsibilities: const [
          'Fine-tune Korean LLMs (ixi-GEN) for customer intent classification and summarization',
          'Optimize real-time streaming STT/TTS inference latency on GPU servers',
          'Evaluate dialogue accuracy and hallucination guardrails in production',
        ],
        requirements: const [
          'Strong Python and PyTorch experience in NLP, LLM, or Speech AI',
          'Understanding of RAG pipelines, vector databases, and REST/gRPC serving',
        ],
        preferredQualifications: const [
          'Experience with Whisper, vLLM, or LangChain in production services',
        ],
        benefits: const [
          'Telecom bill support & LG Group employee discounts',
          'Flexible working hours & hybrid remote options',
        ],
        techStack: const ['Python', 'PyTorch', 'LLM', 'RAG', 'vLLM', 'Docker'],
        hiringProcess: const [
          'Document Review',
          'Online Coding Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '3 positions',
        applyMethod: 'LG Careers Portal',
        companyOverview:
        'Leading telecom and AI-transformation (AX) company advancing ixi AI services.',
        applyUrl: 'https://lguplus.careers.example/jobs/mock_101',
      ),
      Announcement(
        id: 'mock_102',
        title: '[Samsung Electro-Mechanics] MLCC Materials & Reliability Engineer',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 21),
        target: 'Materials / Electronics (Entry-level)',
        company: 'Samsung Electro-Mechanics',
        jobCategory: 'Materials / Electronics',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Suwon-si, Gyeonggi-do',
        description:
        'Develop ultra-high-capacitance ceramic dielectric materials for automotive EV and AI server MLCC components.',
        responsibilities: const [
          'Formulate ceramic powder compositions and optimize sintering profiles',
          'Perform accelerated life testing (HALT) and microstructure analysis (SEM/TEM)',
          'Collaborate with manufacturing lines to improve automotive-grade reliability',
        ],
        requirements: const [
          'Degree in Materials Science, Ceramic Engineering, Chemistry, or Physics',
          'Understanding of dielectric properties and material characterization techniques',
        ],
        preferredQualifications: const [
          'Experience with SEM/XRD analysis or DOE statistical tools (Minitab)',
        ],
        benefits: const [
          'OPI / TAI performance incentives',
          'Commuter shuttle buses, on-site meals, and housing support',
        ],
        techStack: const ['Ceramic Materials', 'SEM/TEM', 'Reliability Testing', 'Minitab'],
        hiringProcess: const [
          'Application',
          'GSAT',
          'Comprehensive Interview',
          'Health Check',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '00 positions',
        applyMethod: 'Samsung Careers Portal',
        companyOverview:
        'Global leader in MLCCs, camera modules, and high-density semiconductor package substrates.',
        applyUrl: 'https://semco.careers.example/jobs/mock_102',
      ),
      Announcement(
        id: 'mock_103',
        title: '[NCSoft] AI NPC & Game Behavior Researcher',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 5),
        target: 'AI / Game Research (Entry / Master’s)',
        company: 'NCSoft',
        jobCategory: 'AI / Game Research',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: "Master's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Research reinforcement learning and LLM-driven autonomous NPC agents that interact naturally with players in MMORPG worlds.',
        responsibilities: const [
          'Design multi-agent RL combat behaviors and memory-augmented dialogue NPCs',
          'Optimize lightweight AI inference to run smoothly alongside live game servers',
          'Publish research findings at top AI/Game conferences (NeurIPS, AAAI, CoG)',
        ],
        requirements: const [
          'Master’s or Ph.D. in AI, Computer Science, or Robotics',
          'Strong Python, PyTorch, and C++ implementation skills',
        ],
        preferredQualifications: const [
          'Experience with Unreal Engine AI, Behavior Trees, or Reinforcement Learning',
        ],
        benefits: const [
          'Pangyo R&D center cafeteria, gym, spa, and daycare',
          'Flexible working hours & conference publication rewards',
        ],
        techStack: const ['Python', 'PyTorch', 'Reinforcement Learning', 'C++', 'LLM'],
        hiringProcess: const [
          'Document Review',
          'Coding / Research Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'NCSoft Careers Portal',
        companyOverview:
        'Premier global game developer pioneering AI research and next-gen MMORPG experiences.',
        applyUrl: 'https://ncsoft.careers.example/jobs/mock_103',
      ),
      Announcement(
        id: 'mock_104',
        title: '[Kakao Enterprise] Cloud Database Engineer (MySQL / PostgreSQL)',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 28),
        target: 'Database / Cloud (2+ years experience)',
        company: 'Kakao Enterprise',
        jobCategory: 'Database / Cloud',
        career: '2+ years',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Build and operate managed DBaaS (MySQL, PostgreSQL) clusters with automated failover and high availability on KakaoCloud.',
        responsibilities: const [
          'Develop automated database provisioning, backup, and point-in-time recovery operators',
          'Tune query execution plans, replication lag, and storage I/O performance',
          'Respond to complex enterprise database scaling incidents',
        ],
        requirements: const [
          '2+ years operating MySQL or PostgreSQL at scale in Linux/Cloud environments',
          'Proficiency in SQL tuning, replication internals, and Python/Go scripting',
        ],
        preferredQualifications: const [
          'Experience developing Kubernetes Operators or managed DBaaS platforms',
        ],
        benefits: const [
          'Hybrid remote work & flexible commuting',
          'Annual welfare card & comprehensive medical insurance',
        ],
        techStack: const ['MySQL', 'PostgreSQL', 'Kubernetes', 'Go', 'Linux'],
        hiringProcess: const [
          'Document Review',
          '1st Technical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Kakao Enterprise Careers',
        companyOverview:
        'Enterprise cloud and AI infrastructure provider operating KakaoCloud.',
        applyUrl: 'https://kakaoenterprise.careers.example/jobs/mock_104',
      ),
      Announcement(
        id: 'mock_105',
        title: '[SK C&C] Enterprise Generative AI Application Developer',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 6),
        target: 'AI Application Dev (Entry / Experienced)',
        company: 'SK C&C',
        jobCategory: 'AI Application Dev',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Develop multi-agent enterprise AI workflows, internal knowledge RAG portals, and copilot tools for manufacturing and finance clients.',
        responsibilities: const [
          'Build backend AI agent orchestration services using Python (FastAPI) and LangGraph',
          'Integrate enterprise ERP/CRM data securely with vector search and access controls',
          'Deploy and monitor LLM applications on AWS/Azure cloud environments',
        ],
        requirements: const [
          'Proficiency in Python (FastAPI/Django) or Java (Spring Boot)',
          'Hands-on project experience building LLM/RAG applications',
        ],
        preferredQualifications: const [
          'Experience with Elasticsearch, pgvector, or Azure OpenAI / Bedrock',
        ],
        benefits: const [
          'Flexible working hours & smart work centers',
          'Annual welfare points & comprehensive family health checkup',
        ],
        techStack: const ['Python', 'FastAPI', 'LangGraph', 'RAG', 'Docker', 'AWS'],
        hiringProcess: const [
          'Document Review',
          'Online Coding Test',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '00 positions',
        applyMethod: 'SK Careers Portal',
        companyOverview:
        'Digital ITS and enterprise AI solutions leader driving industry-wide AX.',
        applyUrl: 'https://skcc.careers.example/jobs/mock_105',
      ),
      Announcement(
        id: 'mock_106',
        title: '[Hanwha Qcells] Solar Cell Efficiency R&D Engineer',
        startPeriod: DateTime(2026, 12, 2),
        endPeriod: DateTime(2026, 12, 22),
        target: 'Renewable Energy / R&D (Entry / Master’s)',
        company: 'Hanwha Qcells',
        jobCategory: 'Renewable Energy / R&D',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Master's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Research next-generation Perovskite-Silicon tandem solar cells to break global photovoltaic efficiency records.',
        responsibilities: const [
          'Fabricate and characterize Perovskite-Silicon tandem cell prototypes',
          'Optimize thin-film deposition, passivation layers, and long-term damp-heat stability',
          'Collaborate with German and US R&D centers on commercialization roadmaps',
        ],
        requirements: const [
          'Master’s or Ph.D. in Materials Science, Chemical Engineering, Physics, or Energy',
          'Hands-on lab experience in photovoltaics, semiconductors, or thin-film deposition',
        ],
        preferredQualifications: const [
          'Published research in Perovskite or TOPCon solar cells',
        ],
        benefits: const [
          'Global R&D collaboration & conference support',
          'Comprehensive medical checkup & welfare points',
        ],
        techStack: const ['Photovoltaics', 'Perovskite', 'Thin-Film Process', 'Python'],
        hiringProcess: const [
          'Document Review',
          '1st Technical Presentation',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '0 positions',
        applyMethod: 'Hanwha In Careers Portal',
        companyOverview:
        'Global clean energy leader providing high-efficiency solar modules and energy storage solutions.',
        applyUrl: 'https://qcells.careers.example/jobs/mock_106',
      ),
      Announcement(
        id: 'mock_107',
        title: '[Hyundai Rotem] Railway Signaling & Control System Engineer',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 25),
        target: 'Control / Embedded Systems (Entry-level)',
        company: 'Hyundai Rotem',
        jobCategory: 'Control / Embedded Systems',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Uiwang-si, Gyeonggi-do',
        description:
        'Develop Communication-Based Train Control (CBTC) and high-speed railway automated signaling systems.',
        responsibilities: const [
          'Design embedded train control logic and wayside-to-onboard communication protocols',
          'Perform safety-critical software verification compliant with EN 50128 (SIL-4)',
          'Support on-site commissioning for domestic KTX and global metro projects',
        ],
        requirements: const [
          'Degree in Electrical, Electronic, Control, or Railway Engineering',
          'Proficiency in C/C++ and embedded system architecture',
        ],
        preferredQualifications: const [
          'Experience with safety-critical standards (SIL-4, ISO 26262) or MATLAB/Simulink',
        ],
        benefits: const [
          'Employee vehicle discount (Hyundai Motor Group)',
          'Commuter shuttle buses & comprehensive medical care',
        ],
        techStack: const ['C', 'C++', 'Embedded Systems', 'CBTC', 'MATLAB'],
        hiringProcess: const [
          'Document Review',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '00 positions',
        applyMethod: 'Hyundai Rotem Careers',
        companyOverview:
        'Global heavy industry leader in high-speed trains, hydrogen trams, and defense mobility.',
        applyUrl: 'https://hyundai-rotem.careers.example/jobs/mock_107',
      ),
      Announcement(
        id: 'mock_108',
        title: '[Yuhan Corporation] Pharmaceutical Formulation Researcher',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 23),
        target: 'Bio / Pharma R&D (Entry / Master’s)',
        company: 'Yuhan Corporation',
        jobCategory: 'Bio / Pharma R&D',
        career: 'Entry / Experienced',
        salary: 'In accordance with company policy',
        education: "Master's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Yongin-si, Gyeonggi-do',
        description:
        'Develop novel drug delivery systems (DDS) and stable oral/injectable formulations for innovative oncology pipelines.',
        responsibilities: const [
          'Conduct preformulation studies, excipient screening, and stability testing',
          'Scale up lab-scale drug formulations to GMP clinical trial batches',
          'Author CMC (Chemistry, Manufacturing, and Controls) sections for IND filings',
        ],
        requirements: const [
          'Master’s or Ph.D. in Pharmacy, Pharmaceutical Sciences, or Chemical Engineering',
          'Hands-on experience with HPLC, dissolution testing, and formulation equipment',
        ],
        preferredQualifications: const [
          'Experience with lipid nanoparticles (LNP) or sustained-release DDS',
        ],
        benefits: const [
          'Yongin R&D center commuter shuttles & on-site cafeteria',
          'Comprehensive family health checkup & children’s tuition',
        ],
        techStack: const ['Formulation R&D', 'HPLC', 'GMP', 'Drug Delivery'],
        hiringProcess: const [
          'Document Review',
          '1st Research Presentation Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:30 ~ 17:30',
        recruitmentCount: '0 positions',
        applyMethod: 'Yuhan Careers Portal',
        companyOverview:
        'Korea’s premier pharmaceutical company advancing global oncology and metabolic therapeutics.',
        applyUrl: 'https://yuhan.careers.example/jobs/mock_108',
      ),
      Announcement(
        id: 'mock_109',
        title: '[Twelve Labs] Multimodal Video AI Research Engineer',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 10),
        target: 'AI / Multimodal Research (Entry / Experienced)',
        company: 'Twelve Labs',
        jobCategory: 'AI / Multimodal Research',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul (Hybrid)',
        description:
        'Train foundation video-language models capable of semantic video search, temporal grounding, and video-to-text generation.',
        responsibilities: const [
          'Scale distributed multimodal pre-training across massive video/audio/text datasets',
          'Optimize video decoding, frame sampling, and GPU training throughput',
          'Collaborate with San Francisco and Seoul research teams on next-gen Marengo/Pegasus models',
        ],
        requirements: const [
          'Strong Python, PyTorch, and distributed training (FSDP/DeepSpeed) experience',
          'Solid background in Computer Vision, Multimodal Learning, or Video Understanding',
        ],
        preferredQualifications: const [
          'First-author papers at CVPR, ICCV, NeurIPS, or ICLR',
        ],
        benefits: const [
          'Top-tier global startup compensation + stock options',
          'Flexible hybrid work, free meals, and global conference support',
        ],
        techStack: const ['Python', 'PyTorch', 'Multimodal AI', 'FSDP', 'CUDA'],
        hiringProcess: const [
          'Document Review',
          'Coding / Research Screening',
          'Technical Deep-Dive Loops',
          'Offer',
        ],
        workHours: 'Mon-Fri (Hybrid Flexible)',
        recruitmentCount: '3 positions',
        applyMethod: 'Twelve Labs Careers Portal',
        companyOverview:
        'Global video understanding AI company building multimodal foundation models for video search and analysis.',
        applyUrl: 'https://twelvelabs.io/careers/mock_109',
      ),
      Announcement(
        id: 'mock_110',
        title: '[PortOne] Payment Gateway Backend Engineer (Go / Node.js)',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 7),
        target: 'Backend Development (2+ years experience)',
        company: 'PortOne',
        jobCategory: 'Backend Development',
        career: '2+ years',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Build fault-tolerant payment orchestration APIs processing trillions of KRW in transactions across global PG providers.',
        responsibilities: const [
          'Develop idempotent payment routing, webhook delivery, and settlement engines in Go/TypeScript',
          'Ensure PCI-DSS security compliance and zero-downtime deployments',
          'Optimize high-throughput PostgreSQL and Kafka event streams',
        ],
        requirements: const [
          '2+ years of backend engineering experience in Go, TypeScript (Node.js), or Kotlin',
          'Strong understanding of distributed transactions, idempotency, and RDBMS',
        ],
        preferredQualifications: const [
          'Experience in fintech, payment gateways, or e-commerce billing systems',
        ],
        benefits: const [
          'Flexible working hours & remote work flexibility',
          'Annual equipment/book budget & meal support',
        ],
        techStack: const ['Go', 'TypeScript', 'PostgreSQL', 'Kafka', 'Kubernetes'],
        hiringProcess: const [
          'Document Review',
          'Coding Test',
          '1st Technical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'PortOne Careers Website',
        companyOverview:
        'Unified payment infrastructure platform connecting merchants with domestic and global payment gateways.',
        applyUrl: 'https://portone.io/careers/mock_110',
      ),
      Announcement(
        id: 'mock_111',
        title: '[Wrtn Technologies] Generative AI Frontend Engineer (Next.js)',
        startPeriod: DateTime(2026, 12, 5),
        endPeriod: DateTime(2026, 12, 31),
        target: 'Frontend Development (Entry / Experienced)',
        company: 'Wrtn Technologies',
        jobCategory: 'Frontend Development',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Craft lightning-fast streaming chat interfaces, AI character studios, and interactive web experiences for millions of Wrtn users.',
        responsibilities: const [
          'Build real-time SSE/WebSocket LLM streaming UI components in React and Next.js',
          'Optimize Core Web Vitals, markdown/code rendering performance, and mobile responsiveness',
          'Rapidly ship and A/B test new consumer AI product features',
        ],
        requirements: const [
          'Strong proficiency in React, TypeScript, and Next.js',
          'Experience building interactive, high-traffic consumer web applications',
        ],
        preferredQualifications: const [
          'Experience with streaming AI interfaces, Tailwind CSS, or WebSockets',
        ],
        benefits: const [
          'Flexible working hours & AI tool subscription support',
          'Free meals, snacks, and annual wellness stipend',
        ],
        techStack: const ['React', 'Next.js', 'TypeScript', 'Tailwind CSS', 'WebSocket'],
        hiringProcess: const [
          'Document Review',
          'Frontend Assignment / Test',
          '1st Technical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '3 positions',
        applyMethod: 'Wrtn Careers Portal',
        companyOverview:
        'Korea’s leading consumer generative AI portal serving millions of monthly active users.',
        applyUrl: 'https://wrtn.io/careers/mock_111',
      ),
      Announcement(
        id: 'mock_112',
        title: '[DeepX] Edge AI NPU Hardware Verification Engineer',
        startPeriod: DateTime(2026, 12, 4),
        endPeriod: DateTime(2026, 12, 29),
        target: 'Semiconductor / RTL Verification (Entry / Experienced)',
        company: 'DeepX',
        jobCategory: 'Semiconductor / RTL Verification',
        career: 'Entry / Experienced',
        salary: 'Determined after interview',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Bundang-gu, Seongnam-si, Gyeonggi-do',
        description:
        'Verify ultra-low-power Edge AI NPU architectures designed for robotics, smart cameras, and physical AI devices.',
        responsibilities: const [
          'Build UVM/SystemVerilog testbenches to verify NPU matrix engines and DMA controllers',
          'Run gate-level simulations, power analysis, and FPGA prototyping validation',
          'Collaborate with RTL designers to achieve 100% functional coverage before tape-out',
        ],
        requirements: const [
          'Degree in Electrical Engineering, Computer Engineering, or Semiconductor Engineering',
          'Proficiency in SystemVerilog, Verilog, and UVM verification methodology',
        ],
        preferredQualifications: const [
          'Experience with Synopsys VCS, Cadence Xcelium, or FPGA prototyping',
        ],
        benefits: const [
          'Competitive salary + stock options',
          'Flexible working hours & lunch/dinner support',
        ],
        techStack: const ['SystemVerilog', 'UVM', 'Verilog', 'FPGA', 'Python'],
        hiringProcess: const [
          'Document Review',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '3 positions',
        applyMethod: 'DeepX Careers Website',
        companyOverview:
        'Fabless AI semiconductor startup pioneering ultra-low-power on-device NPU chips.',
        applyUrl: 'https://deepx.ai/careers/mock_112',
      ),
      Announcement(
        id: 'mock_113',
        title: '[Nota AI] On-Device AI Model Compression Engineer',
        startPeriod: DateTime(2026, 12, 6),
        endPeriod: DateTime(2027, 1, 5),
        target: 'AI / Edge Optimization (Entry / Experienced)',
        company: 'Nota AI',
        jobCategory: 'AI / Edge Optimization',
        career: 'Entry / Experienced',
        salary: 'Negotiable',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Gangnam-gu, Seoul',
        description:
        'Research and automate neural network quantization, pruning, and hardware-aware NAS for edge devices on NetsPresso.',
        responsibilities: const [
          'Develop INT8/INT4 quantization and structured pruning algorithms in PyTorch',
          'Benchmark compressed vision/LLM models on NVIDIA Jetson, Qualcomm, and ARM NPUs',
          'Integrate compression pipelines into Nota’s NetsPresso automated optimization platform',
        ],
        requirements: const [
          'Strong Python and PyTorch skills with deep learning optimization knowledge',
          'Understanding of ONNX, TensorRT, or TFLite deployment workflows',
        ],
        preferredQualifications: const [
          'Research or project experience in Quantization-Aware Training (QAT) or Knowledge Distillation',
        ],
        benefits: const [
          'Hybrid remote work & flexible hours',
          'Paper publication incentives & annual education budget',
        ],
        techStack: const ['Python', 'PyTorch', 'ONNX', 'TensorRT', 'Quantization'],
        hiringProcess: const [
          'Document Review',
          'Coding / ML Test',
          '1st Technical Interview',
          '2nd Culture Fit Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Nota AI Careers Portal',
        companyOverview:
        'AI model optimization company partnering with NVIDIA, ARM, and Qualcomm for edge AI deployment.',
        applyUrl: 'https://nota.ai/careers/mock_113',
      ),
      Announcement(
        id: 'mock_114',
        title: '[Shift Up] Console Action Game Graphics Programmer',
        startPeriod: DateTime(2026, 12, 7),
        endPeriod: DateTime(2027, 1, 9),
        target: 'Game Graphics / Engine (2+ years experience)',
        company: 'Shift Up',
        jobCategory: 'Game Graphics / Engine',
        career: '2+ years',
        salary: 'Determined after interview',
        education: 'No education required',
        employmentType: 'Full-time',
        workLocation: 'Seocho-gu, Seoul',
        description:
        'Push next-gen visual fidelity, ray tracing, and 60fps+ rendering pipelines for upcoming AAA console and PC titles.',
        responsibilities: const [
          'Customize Unreal Engine 5 rendering pipelines (Lumen, Nanite, custom post-processing)',
          'Profile GPU shaders, draw calls, and memory bandwidth on PS5 and PC',
          'Collaborate with art directors to implement stylized hair, skin, and lighting shaders',
        ],
        requirements: const [
          '2+ years of graphics programming experience in C++ and HLSL/GLSL',
          'Deep understanding of DirectX 12, Vulkan, and GPU rendering architectures',
        ],
        preferredQualifications: const [
          'Shipped a commercial PC or console title built on Unreal Engine',
        ],
        benefits: const [
          'Industry-leading compensation & project success bonuses',
          'Latest console/PC hardware & flexible working hours',
        ],
        techStack: const ['C++', 'Unreal Engine 5', 'HLSL', 'DirectX 12', 'RenderDoc'],
        hiringProcess: const [
          'Document & Portfolio Review',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri (Flexible)',
        recruitmentCount: '2 positions',
        applyMethod: 'Shift Up Careers Website',
        companyOverview:
        'Acclaimed Korean game studio behind Stellar Blade and Goddess of Victory: NIKKE.',
        applyUrl: 'https://shiftup.co.kr/careers/mock_114',
      ),
      Announcement(
        id: 'mock_115',
        title: '[KAI (Korea Aerospace Industries)] Aircraft Structural Analysis Engineer',
        startPeriod: DateTime(2026, 12, 3),
        endPeriod: DateTime(2026, 12, 24),
        target: 'Aerospace / Mechanical (Entry-level)',
        company: 'Korea Aerospace Industries (KAI)',
        jobCategory: 'Aerospace / Mechanical',
        career: 'Entry-level',
        salary: 'In accordance with company policy',
        education: "Bachelor's degree or higher",
        employmentType: 'Full-time',
        workLocation: 'Sacheon-si, Gyeongsangnam-do',
        description:
        'Perform finite element structural, fatigue, and flutter analysis for KF-21 fighter jets and next-generation urban air mobility.',
        responsibilities: const [
          'Conduct static, fatigue, and damage tolerance FEA simulations on composite airframes',
          'Support full-scale structural load testing and airworthiness certification',
          'Optimize airframe weight while ensuring strict aerospace safety margins',
        ],
        requirements: const [
          'Degree in Aerospace Engineering or Mechanical Engineering',
          'Solid fundamentals in solid mechanics, structural dynamics, and composite materials',
        ],
        preferredQualifications: const [
          'Hands-on experience with NASTRAN, Patran, Abaqus, or CATIA',
        ],
        benefits: const [
          'Company housing / dormitory & relocation support',
          'Comprehensive family medical welfare & children’s tuition',
        ],
        techStack: const ['NASTRAN', 'Abaqus', 'CATIA', 'FEA', 'Composite Structures'],
        hiringProcess: const [
          'Document Review',
          'AI Competency Assessment',
          '1st Technical Interview',
          '2nd Executive Interview',
        ],
        workHours: 'Mon-Fri 08:00 ~ 17:00',
        recruitmentCount: '00 positions',
        applyMethod: 'KAI Careers Portal',
        companyOverview:
        'South Korea’s flagship aerospace manufacturer developing the KF-21, FA-50, and space satellites.',
        applyUrl: 'https://koreaaero.careers.example/jobs/mock_115',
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
