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

  _RawJobPosting({
    required this.id,
    required this.company,
    required this.title,
    required this.jobCategory,
    required this.career,
    required this.startPeriod,
    required this.endPeriod,
  });

  // 서울 열린데이터광장(GetJobInfo) 응답 매핑
  factory _RawJobPosting.fromSeoulJson(Map<String, dynamic> json) {
    final now = DateTime.now();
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
    );
  }

  // 서울시 오류 시 대체용 api
  factory _RawJobPosting.fromRemotiveJson(Map<String, dynamic> json) {
    final now = DateTime.now();
    return _RawJobPosting(
      id: 'remotive_${json['id'] ?? now.millisecondsSinceEpoch}',
      company: json['company_name']?.toString() ?? 'Unknown Company',
      title: json['title']?.toString() ?? 'Untitled',
      jobCategory: json['category']?.toString() ?? 'Any Role',
      career: 'Any Experience',
      startPeriod:
          _parseDate(json['publication_date']?.toString(), fallback: now),
      endPeriod: now.add(const Duration(days: 30)),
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
}

class JobRecommendationService {
  // 발급받은 서울 열린데이터광장 인증키 입력
  static String get _seoulApiKey => dotenv.env['SEOUL_API_KEY'] ?? '';
  static const String _serviceName = 'GetJobInfo';

  // Firestore 전체 공고 저장 문서 (announcements/all)
  static final DocumentReference<Map<String, dynamic>> _allJobsDocRef =
      FirebaseFirestore.instance.collection('announcements').doc('all');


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

    // 기존 DB 공고 불러오기 (없으면 빈 리스트)
    List<Announcement> existingJobs;
    try {
      existingJobs = await fetchAllJobsFromDb();
    } catch (e) {
      log('기존 DB 공고 조회 실패로 빈 목록 기준 진행: $e');
      existingJobs = [];
    }

    final now = DateTime.now();
    final initialCount = existingJobs.length;

    // 기존 공고 중 이미 마감된 공고만 제거
    final activeJobs = existingJobs
        .where((anc) => !_isExpired(anc.endPeriod, referenceDate: now))
        .toList();
    final removedCount = initialCount - activeJobs.length;

    // 남은 공고에 없는 신규 공고만 추가
    final existingIds = activeJobs.map((anc) => anc.id).toSet();
    int addedCount = 0;

    for (final job in fetchedJobs) {
      if (job.id.isNotEmpty &&
          !existingIds.contains(job.id) &&
          !_isExpired(job.endPeriod, referenceDate: now)) {
        activeJobs.add(job);
        existingIds.add(job.id);
        addedCount++;
      }
    }

    log('DB 공고 갱신 요약 -> 기존: $initialCount건, 마감 삭제: $removedCount건, 신규 추가: $addedCount건, 최종: ${activeJobs.length}건');

    // 변화가 있을 때만 Firestore 갱신
    if (removedCount == 0 && addedCount == 0 && existingJobs.isNotEmpty) {
      log('변경된 공고가 없어 Firestore 쓰기를 생략합니다.');
      return activeJobs.length;
    }

    try {
      await Network.run(
            () => _allJobsDocRef.set({
          'items': activeJobs.map((a) => a.toJson()).toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        }),
      );
      log('Firestore announcements/all 증분 갱신 완료: ${activeJobs.length}건');
      return activeJobs.length;
    } on FirebaseException catch (e) {
      log('Firestore 전체 공고 갱신 실패: ${e.code} / ${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }

  // Firestore에 저장된 전체 공고 리스트 조회
  static Future<List<Announcement>> fetchAllJobsFromDb() async {
    try {
      final doc = await Network.run(
        () => _allJobsDocRef.get(const GetOptions(source: Source.server)),
      );

      final data = doc.data();
      if (!doc.exists || data == null || data['items'] == null) {
        return [];
      }

      final rawList = data['items'] as List<dynamic>;
      return rawList
          .whereType()
          .map((e) => Announcement.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } on FirebaseException catch (e) {
      log('Firestore 전체 공고 조회 실패: ${e.code} /${e.message}');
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
          .map((e) =>
          _RawJobPosting.fromRemotiveJson(e as Map<String, dynamic>))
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
  }) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }
    // DB에서 전체공고 가져오기
    final allJobs = await fetchAllJobsFromDb();
    if (allJobs.isEmpty) {
      log('Firestore에 저장된 전체 공고가 없습니다. refreshAllJobsInDb()를 먼저 호출하세요.');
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


  /// [임시 테스트용] 기존 DB 목록에 없는 더미 공고만 추가
  static Future<int> seedMockJobsToDb() async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    final mockJobs = <Announcement>[
      // --- 문과 / 마케팅·기획·디자인·경영 ---
      Announcement(
        id: 'mock_001',
        title: '[넥스트랩] 퍼포먼스 마케터 채용',
        startPeriod: DateTime(2026, 11, 20),
        endPeriod: DateTime(2026, 12, 7), // D-5
        target: '마케팅 (신입/경력)',
      ),
      Announcement(
        id: 'mock_002',
        title: '[Metics Media] Content Creator - YouTube',
        startPeriod: DateTime(2026, 11, 13),
        endPeriod: DateTime(2026, 12, 14), // D-12
        target: 'Marketing (경력 무관)',
      ),
      Announcement(
        id: 'mock_003',
        title: '[Coalition Technologies] Remote Marketing',
        startPeriod: DateTime(2026, 11, 11),
        endPeriod: DateTime(2026, 12, 14), // D-12
        target: 'Marketing (경력 무관)',
      ),
      Announcement(
        id: 'mock_004',
        title: '[토스] 프로덕트 매니저(PM) / 서비스 기획',
        startPeriod: DateTime(2026, 11, 25),
        endPeriod: DateTime(2026, 12, 20),
        target: '서비스 기획 (신입/경력)',
      ),
      Announcement(
        id: 'mock_005',
        title: '[CJ제일제당] 브랜드 마케팅 및 글로벌 영업',
        startPeriod: DateTime(2026, 11, 18),
        endPeriod: DateTime(2026, 12, 5), // D-3
        target: '마케팅/영업 (신입)',
      ),
      Announcement(
        id: 'mock_006',
        title: '[카카오] People & Culture(인사/채용) 담당자',
        startPeriod: DateTime(2026, 11, 22),
        endPeriod: DateTime(2026, 12, 18),
        target: '인사/HR (신입/경력)',
      ),
      Announcement(
        id: 'mock_007',
        title: '[무신사] UX/UI 프로덕트 디자이너',
        startPeriod: DateTime(2026, 11, 28),
        endPeriod: DateTime(2026, 12, 25),
        target: '디자인 (경력 1년 이상)',
      ),

      // --- 이과 / 개발·AI·데이터·엔지니어링 ---
      Announcement(
        id: 'mock_008',
        title: '[네이버] AI / 머신러닝 엔지니어 신입 공채',
        startPeriod: DateTime(2026, 11, 24),
        endPeriod: DateTime(2026, 12, 15),
        target: 'AI/ML 개발 (신입)',
      ),
      Announcement(
        id: 'mock_009',
        title: '[삼성전자] 시스템반도체 설계 및 임베디드 SW 개발',
        startPeriod: DateTime(2026, 11, 15),
        endPeriod: DateTime(2026, 12, 10),
        target: '하드웨어/임베디드 (신입)',
      ),
      Announcement(
        id: 'mock_010',
        title: '[우아한형제들] 모바일 앱 개발자 (Flutter / Android)',
        startPeriod: DateTime(2026, 11, 26),
        endPeriod: DateTime(2026, 12, 22),
        target: '모바일 개발 (신입/경력)',
      ),
      Announcement(
        id: 'mock_011',
        title: '[쿠팡] 백엔드 소프트웨어 엔지니어 (Java/Spring)',
        startPeriod: DateTime(2026, 11, 20),
        endPeriod: DateTime(2026, 12, 2), // D-Day 테스트용
        target: '백엔드 개발 (신입/경력)',
      ),
      Announcement(
        id: 'mock_012',
        title: '[당근] 데이터 분석가 (Data Analyst)',
        startPeriod: DateTime(2026, 11, 27),
        endPeriod: DateTime(2026, 12, 28),
        target: '데이터 분석 (경력 무관)',
      ),
      Announcement(
        id: 'mock_013',
        title: '[현대자동차] 자율주행 인지 알고리즘 연구원',
        startPeriod: DateTime(2026, 11, 19),
        endPeriod: DateTime(2026, 12, 19),
        target: 'AI/로보틱스 (신입/석사)',
      ),
      Announcement(
        id: 'mock_014',
        title: '[LG CNS] 클라우드 인프라 및 DevOps 엔지니어',
        startPeriod: DateTime(2026, 11, 21),
        endPeriod: DateTime(2026, 12, 31),
        target: '클라우드/인프라 (신입)',
      ),

      // --- 마감 공고 필터('마감된 공고 제외') 테스트용 ---
      Announcement(
        id: 'mock_015',
        title: '[SK텔레콤] 프론트엔드 웹 개발자 (마감 테스트)',
        startPeriod: DateTime(2026, 11, 1),
        endPeriod: DateTime(2026, 11, 28), // 마감
        target: '프론트엔드 개발 (신입/경력)',
      ),
    ];

    try {
      // 1. 기존 DB 공고 불러오기 (문서가 없으면 빈 리스트)
      final existingJobs = await fetchAllJobsFromDb();
      final existingIds = existingJobs.map((a) => a.id).toSet();

      // 2. 기존 목록에 없는 ID만 선별하여 추가
      final jobsToAdd =
      mockJobs.where((job) => !existingIds.contains(job.id)).toList();

      if (jobsToAdd.isEmpty) {
        log('추가할 신규 더미 공고가 없습니다. (기존 ${existingJobs.length}건 유지)');
        return 0;
      }

      final mergedJobs = [...existingJobs, ...jobsToAdd];

      await Network.run(
            () => _allJobsDocRef.set({
          'items': mergedJobs.map((a) => a.toJson()).toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        }),
      );
      log('더미 공고 ${jobsToAdd.length}건 추가 완료 (총 ${mergedJobs.length}건)');
      return jobsToAdd.length;
    } on FirebaseException catch (e) {
      log('더미 공고 저장 실패: ${e.code} / ${e.message}');
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw Network.noResponse;
      }
      rethrow;
    }
  }
}
