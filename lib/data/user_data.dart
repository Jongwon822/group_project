import 'dart:developer';
import 'package:group_project/data/schedule.dart';
import 'dart:math' hide log;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:group_project/data/network.dart';
import 'package:group_project/data/job_presets.dart';

enum FeedbackStyle {
  soft('Supportive', 'Use an encouraging tone and highlight strengths first.'),
  normal('Balanced', 'Give balanced feedback on strengths and areas for improvement.'),
  strict('Detailed', 'Point out specific weaknesses and suggest practical ways to improve.');

  const FeedbackStyle(this.label, this.promptText);

  final String label;

  final String promptText; // AI 프롬프트에 그대로 붙임
}

// 공고 전용 class
class Announcement {
  final String id;
  final String title;
  final DateTime startPeriod;
  final DateTime endPeriod;
  final String target; // jobCategory + career
  // 세부 정보 추가
  final String company;
  final String career;
  final String jobCategory;
  final String salary;
  final String education;
  final String employmentType;
  final String workLocation;

  final String description; // 공고/직무 상세 소개
  final List<String> responsibilities; // 주요 업무
  final List<String> requirements; // 자격 요건
  final List<String> preferredQualifications; // 우대 사항
  final List<String> benefits; // 복리후생 및 근무 혜택
  final List<String> techStack; // 기술 스택 / 관련 키워드
  final List<String> hiringProcess; // 채용 절차 (예: 서류 -> 면접 -> 최종합격)
  final String workHours; // 근무 시간 / 근무 형태
  final String recruitmentCount; // 모집 인원
  final String applyMethod; // 지원 / 접수 방법
  final String contactInfo; // 담당자 / 문의처 정보
  final String companyOverview; // 기업 개요 / 사업 내용
  final String applyUrl; // 공고 원문 / 지원 링크

  Announcement({
    required this.id,
    required this.title,
    required this.startPeriod,
    required this.endPeriod,
    required this.target,
    this.company = '',
    this.jobCategory = '',
    this.career = '',
    this.salary = 'Negotiable',
    this.education = 'No requirement',
    this.employmentType = 'Not specified',
    this.workLocation = 'Not specified',
    this.description = '',
    this.responsibilities = const [],
    this.requirements = const [],
    this.preferredQualifications = const [],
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

  Announcement copyWith({
    String? id,
    String? title,
    DateTime? startPeriod,
    DateTime? endPeriod,
    String? target,
    String? company,
    String? jobCategory,
    String? career,
    String? salary,
    String? education,
    String? employmentType,
    String? workLocation,
    String? description,
    List<String>? responsibilities,
    List<String>? requirements,
    List<String>? preferredQualifications,
    List<String>? benefits,
    List<String>? techStack,
    List<String>? hiringProcess,
    String? workHours,
    String? recruitmentCount,
    String? applyMethod,
    String? contactInfo,
    String? companyOverview,
    String? applyUrl,
  }) {
    return Announcement(
      id: id ?? this.id,
      title: title ?? this.title,
      startPeriod: startPeriod ?? this.startPeriod,
      endPeriod: endPeriod ?? this.endPeriod,
      target: target ?? this.target,
      company: company ?? this.company,
      jobCategory: jobCategory ?? this.jobCategory,
      career: career ?? this.career,
      salary: salary ?? this.salary,
      education: education ?? this.education,
      employmentType: employmentType ?? this.employmentType,
      workLocation: workLocation ?? this.workLocation,
      description: description ?? this.description,
      responsibilities: responsibilities ?? this.responsibilities,
      requirements: requirements ?? this.requirements,
      preferredQualifications:
          preferredQualifications ?? this.preferredQualifications,
      benefits: benefits ?? this.benefits,
      techStack: techStack ?? this.techStack,
      hiringProcess: hiringProcess ?? this.hiringProcess,
      workHours: workHours ?? this.workHours,
      recruitmentCount: recruitmentCount ?? this.recruitmentCount,
      applyMethod: applyMethod ?? this.applyMethod,
      contactInfo: contactInfo ?? this.contactInfo,
      companyOverview: companyOverview ?? this.companyOverview,
      applyUrl: applyUrl ?? this.applyUrl,
    );
  }

  // JSON 배열을 안전하게 List<String>으로 변환
  static List<String> _parseStringList(dynamic value) {
    if (value is! List) return const [];
    return value
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  // Map으로 변환
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'startPeriod': startPeriod.toIso8601String(),
        'endPeriod': endPeriod.toIso8601String(),
        'target': target,
        'company': company,
        'jobCategory': jobCategory,
        'career': career,
        'salary': salary,
        'education': education,
        'employmentType': employmentType,
        'workLocation': workLocation,
        'description': description,
        'responsibilities': responsibilities,
        'requirements': requirements,
        'preferredQualifications': preferredQualifications,
        'benefits': benefits,
        'techStack': techStack,
        'hiringProcess': hiringProcess,
        'workHours': workHours,
        'recruitmentCount': recruitmentCount,
        'applyMethod': applyMethod,
        'contactInfo': contactInfo,
        'companyOverview': companyOverview,
        'applyUrl': applyUrl,
      };

  // Announcement로 변환
  factory Announcement.fromJson(Map<String, dynamic> json) {
    return Announcement(
      id: json['id'],
      title: json['title'],
      startPeriod: DateTime.parse(json['startPeriod']),
      endPeriod: DateTime.parse(json['endPeriod']),
      target: json['target'],
      career: json['career']?.toString() ?? '',
      company: json['company']?.toString() ?? '',
      jobCategory: json['jobCategory']?.toString() ?? '',
      salary: json['salary']?.toString() ?? 'Negotiable',
      education: json['education']?.toString() ?? 'No requirement',
      employmentType: json['employmentType']?.toString() ?? 'Not specified',
      workLocation: json['workLocation']?.toString() ?? 'Not specified',
      description: json['description']?.toString() ?? '',
      responsibilities: _parseStringList(json['responsibilities']),
      requirements: _parseStringList(json['requirements']),
      preferredQualifications:
          _parseStringList(json['preferredQualifications']),
      benefits: _parseStringList(json['benefits']),
      techStack: _parseStringList(json['techStack']),
      hiringProcess: _parseStringList(json['hiringProcess']),
      workHours: json['workHours']?.toString() ?? '',
      recruitmentCount: json['recruitmentCount']?.toString() ?? '',
      applyMethod: json['applyMethod']?.toString() ?? '',
      contactInfo: json['contactInfo']?.toString() ?? '',
      companyOverview: json['companyOverview']?.toString() ?? '',
      applyUrl: json['applyUrl']?.toString() ?? '',
    );
  }
}

// 설정 화면에서 쓰는 값 (피드백 스타일, 관심 직군, 관심 기업)
class UserSettings {
  final bool firstSetting;
  final FeedbackStyle feedbackStyle;
  final List<String> humanitiesJobs; // 문과 직군
  final List<String> scienceJobs; // 이과 직군
  final List<String> companies;

  // 문과 + 이과를 합친 목록 (읽기 전용)
  List<String> get jobs => [...humanitiesJobs, ...scienceJobs];

  const UserSettings({
    this.firstSetting = true,
    this.feedbackStyle = FeedbackStyle.soft,
    this.humanitiesJobs = const [],
    this.scienceJobs = const [],
    this.companies = const [],
  });

  UserSettings copyWith({
    bool? firstSetting,
    FeedbackStyle? feedbackStyle,
    List<String>? humanitiesJobs,
    List<String>? scienceJobs,
    List<String>? companies,
  }) =>
      UserSettings(
        firstSetting: firstSetting ?? this.firstSetting,
        feedbackStyle: feedbackStyle ?? this.feedbackStyle,
        humanitiesJobs: humanitiesJobs ?? this.humanitiesJobs,
        scienceJobs: scienceJobs ?? this.scienceJobs,
        companies: companies ?? this.companies,
      );

  // Map으로 변환
  Map<String, dynamic> toJson() => {
        'firstSetting': firstSetting,
        'feedbackStyle': feedbackStyle.name,
        'humanitiesJobs': humanitiesJobs,
        'scienceJobs': scienceJobs,
        'companies': companies,
      };

  // UserSettings로 변환
  //기존 직무명을 영어로 변환하고 중복 제거
  factory UserSettings.fromJson(Map<String, dynamic> json) {
    final humanities = List<String>.from(json['humanitiesJobs'] ?? [])
        .map(jobDisplayName)
        .whereType<String>()
        .toSet();

    final science = List<String>.from(json['scienceJobs'] ?? [])
        .map(jobDisplayName)
        .whereType<String>()
        .toSet()
        .difference(humanities);

    return UserSettings(
      firstSetting: json['firstSetting'] as bool? ?? false,
      feedbackStyle: FeedbackStyle.values.firstWhere(
            (e) => e.name == json['feedbackStyle'],
        orElse: () => FeedbackStyle.soft,
      ),
      humanitiesJobs: humanities.toList(),
      scienceJobs: science.toList(),
      companies: List<String>.from(json['companies'] ?? []),
    );
  }
}

// 통합 유저 데이터
class UserData {
  final String id;
  final String password;
  final String name;
  List<Certification> certList; // 추천 자격증 목록
  List<UserCertification> myCertList; // 보유 자격증 목록
  List<Announcement> ancList; // 추천 공고 목록
  List<ScheduleItem> scheduleList; // 달력 스케줄 목록
  Map<String, int> companyColors; // 기업 이름별 일정 색
  UserSettings userSettings; // 사용자 설정 정보
  Map<String, String> resumeList; // 저장된 자소서 목록
  String? activeSessionId; // 현재 로그인중인 세션 아이디
  List<String> scrapedIds; // 스크랩 공고 목록
  List<String> scrapedCertIds; // 스크랩 자격증 목록

  //임시저장(앱 껐다키면 초기화 / 껐다켜도 유지되게 ?)
  // 아직 load, save에 반영되지 않은 사항임, 코드 추가 필요
  String draftJob = 'Marketing';
  String draftEssay = '';
  String draftResult = '';

  //---------------------------------------------------------------------------
  String? draftResultEssay; // 현재 첨삭 결과를 만들 때 쓴 원문
  String? draftResultJob; // 현재 첨삭 결과를 만들 때 선택한 직무
  //-------------------------------------------------------------------------

  UserData(
      {required this.id,
      required this.password,
      required this.name,
      List<Certification>? certList,
      List<UserCertification>? myCertList,
      List<Announcement>? ancList,
      Map<String, String>? resumeList,
      List<ScheduleItem>? scheduleList,
      Map<String, int>? companyColors,
      this.userSettings = const UserSettings(),
      this.activeSessionId,
      List<String>? scrapedIds,
      List<String>? scrapedCertIds})
      : ancList = ancList ?? [],
        certList = certList ?? [],
        myCertList = myCertList ?? [],
        resumeList = resumeList ?? {},
        scheduleList = scheduleList ?? [],
        companyColors = companyColors ?? {},
        scrapedIds = scrapedIds ?? [],
        scrapedCertIds = scrapedCertIds ?? [];

  // Map으로 변환
  Map<String, dynamic> toJson() => {
        'id': id,
        'password': password,
        'name': name,
        'ancList': ancList.map((e) => e.toJson()).toList(),
        'certList': certList.map((e) => e.toJson()).toList(),
        'myCertList': myCertList.map((e) => e.toJson()).toList(),
        'resumeList': resumeList,
        'scheduleList': scheduleList.map((e) => e.toJson()).toList(),
        'companyColors': companyColors,
        'userSettings': userSettings.toJson(),
        'activeSessionId': activeSessionId,
        'scrapedIds': scrapedIds,
        'scrapedCertIds': scrapedCertIds,
      };

  // UserData로 변환
  factory UserData.fromJson(Map<String, dynamic> json) {
    return UserData(
      id: json['id'],
      password: json['password'],
      name: json['name'] ?? '',
      ancList: json['ancList'] != null
          ? (json['ancList'] as List)
              .map((e) => Announcement.fromJson(e as Map<String, dynamic>))
              .toList()
          : [],
      certList: json['certList'] != null
          ? (json['certList'] as List)
              .map((e) => Certification.fromJson(e as Map<String, dynamic>))
              .toList()
          : [],
      myCertList: json['myCertList'] != null
          ? (json['myCertList'] as List)
              .whereType()
              .map((e) =>
                  UserCertification.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : [],
      resumeList: json['resumeList'] != null
          ? Map<String, String>.from(json['resumeList'] as Map)
          : {},
      // ---- AI 사용 코드 ----
      scheduleList: json['scheduleList'] != null
          ? (json['scheduleList'] as List)
              .map((e) => ScheduleItem.fromJson(e as Map<String, dynamic>))
              .toList()
          : [],
      // --------------------
      companyColors: (json['companyColors'] as Map<String, dynamic>?)
          ?.map((key, value) => MapEntry(key, value as int)),
      userSettings: json['userSettings'] != null
          ? UserSettings.fromJson(json['userSettings'])
          : const UserSettings(),
      // json에 값이 없어도 기본값으로
      activeSessionId: json['activeSessionId'] as String?,
      scrapedIds: json['scrapedIds'] != null
          ? List<String>.from(json['scrapedIds'] as List)
          : [],
      scrapedCertIds: json['scrapedCertIds'] != null
          ? List<String>.from(json['scrapedCertIds'] as List)
          : [],
    );
  }
}

// ---- AI 사용 코드 ----

class UserManager {
  //전체 유저 데이터 리스트
  static List<UserData> uds = [];

  static UserData? currentUser;

  // [동시로그인-후속우선] 현재 기기에 발급된 세션 ID 및 중복 로그인 감지 콜백
  static String? currentSessionId;
  static const String _sessionPrefKey = 'active_session_id';
  static void Function()? onSessionExpired;

  static final CollectionReference _usersRef =
      FirebaseFirestore.instance.collection('users');

  // 네트워크 장기 단절 감지용 상태 및 콜백
  static int _verifyFailCount = 0;
  static bool _isNetworkWarningShown = false;
  static bool _isVerifyingSession = false;
  static void Function(bool isOffline)? onNetworkStatusChanged;

  // 로그인/로그아웃 시 네트워크 경고 상태 초기화
  static void resetNetworkStatus() {
    _verifyFailCount = 0;
    _isNetworkWarningShown = false;
  }

  // [동시로그인-후속우선] 새 고유 세션 ID 생성 및 로컬 저장
  static String generateSessionId() {
    final randomPart = Random.secure().nextInt(1 << 32).toRadixString(16);
    return '${DateTime.now().microsecondsSinceEpoch}_$randomPart';
  }

  static Future<void> saveLocalSessionId(String sessionId) async {
    currentSessionId = sessionId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionPrefKey, sessionId);
  }

  // [동시로그인-후속우선] 로컬에 저장된 세션 ID 불러오기 (앱 재시작 / 자동로그인용)
  static Future<String?> loadSavedSessionId() async {
    if (currentSessionId != null) return currentSessionId;
    final prefs = await SharedPreferences.getInstance();
    currentSessionId = prefs.getString(_sessionPrefKey);
    return currentSessionId;
  }

  // [동시로그인-후속우선] 로그아웃 시 로컬 세션 ID 제거
  static Future<void> clearSavedSessionId() async {
    currentSessionId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionPrefKey);
  }

  // [동시로그인-후속우선] Firestore의 activeSessionId와 내 세션 ID 비교
  // 반환값: true = 세션 유효, false = 다른 기기에서 후속 로그인하여 내 세션이 무효화됨
  static Future<bool> verifySession() async {
    if (_isVerifyingSession) return true; // 타이머와 앱 복귀 호출 중복 방지

    final user = currentUser;
    if (user == null) return false;

    final localSessionId = await loadSavedSessionId();
    if (localSessionId == null || localSessionId.isEmpty) {
      onSessionExpired?.call();
      return false;
    }
    _isVerifyingSession = true;

    try {
      final doc = await Network.run(() =>
          _usersRef.doc(user.id).get(const GetOptions(source: Source.server)));

      // 통신 성공 시 실패 카운터 초기화 및 오프라인 배너 해제
      _verifyFailCount = 0;
      if (_isNetworkWarningShown) {
        _isNetworkWarningShown = false;
        onNetworkStatusChanged?.call(false);
      }
      final rawData = doc.data();
      if (!doc.exists || rawData == null) {
        log('사용자 문서 누락(${user.id}): 세션 만료 처리');
        onSessionExpired?.call();
        return false;
      }

      final data = Map<String, dynamic>.from(rawData as Map);
      final remoteSessionId = data['activeSessionId'] as String?;
      final isValid = remoteSessionId == localSessionId;

      if (!isValid) {
        log('다른 기기에서 후속 로그인 감지: 기존 세션(${user.id}) 만료 처리');
        onSessionExpired?.call();
      }
      return isValid;
    } on FirebaseException catch (e) {
      // 인증 오류는 오프라인으로 오인하지 않고 즉시 만료 처리
      if (e.code == 'permission-denied' || e.code == 'unauthenticated') {
        log('세션 검증 권한/인증 오류(${e.code}): 세션 만료 처리');
        onSessionExpired?.call();
        return false;
      }

      // 일시적 서버/네트워크 오류만 허용
      _handleTransientNetworkError(e);
      return true;
    } catch (e) {
      _handleTransientNetworkError(e);
      return true;
    } finally {
      _isVerifyingSession = false;
    }
  }

  static void _handleTransientNetworkError(Object e) {
    log('세션 검증 중 일시적 네트워크/서버 오류: $e');
    _verifyFailCount++;

    if (_verifyFailCount >= 3 && !_isNetworkWarningShown) {
      _isNetworkWarningShown = true;
      onNetworkStatusChanged?.call(true);
    }
  }

  // [동시로그인-후속우선] 로그인 성공 시 새 세션 발급 + Firestore 문서에 activeSessionId 저장
  static Future<bool> activateSessionForUser(UserData user) async {
    final newSessionId = generateSessionId();

    try {
      // 4. 전체 문서 덮어쓰기 대신 activeSessionId 필드만 부분 업데이트
      await Network.run(() => _usersRef.doc(user.id).set(
            {'activeSessionId': newSessionId},
            SetOptions(merge: true),
          ));

      // 서버 반영 성공 시에만 로컬 상태 및 SharedPreferences 갱신
      await saveLocalSessionId(newSessionId);
      user.activeSessionId = newSessionId;
      currentUser = user;
      return true;
    } catch (e) {
      log('세션 활성화 서버 저장 실패: $e');
      return false;
    }
  }
  static Future<void> releaseSession(String userId, String sessionId) async {
    final ref = _usersRef.doc(userId);
    try {
      await Network.run(
            () => FirebaseFirestore.instance.runTransaction((tx) async {
          final snap = await tx.get(ref);
          final data = snap.data() as Map<String, dynamic>?;
          if (data != null && data['activeSessionId'] == sessionId) {
            tx.update(ref, {'activeSessionId': null});
          }
        }),
      );
    } catch (e) {
      log('세션 해제 실패: $e');
    }
  }

  // 로그인용: 내 문서 1건만 서버에서 읽기 (없으면 null, 네트워크 문제면 NetworkException)
  static Future<UserData?> fetchUser(String id) async {
    final doc = await Network.run(
        () => _usersRef.doc(id).get(const GetOptions(source: Source.server)));
    final rawData = doc.data();
    if (!doc.exists || rawData == null) return null;
    final ud = UserData.fromJson(Map<String, dynamic>.from(rawData as Map));
    uds.removeWhere((u) => u.id == ud.id);
    uds.add(ud);
    return ud;
  }

  static Future<UserData?> findByNameAndPassword(
      String name, String password) async {
    final snapshot = await Network.run(() => _usersRef
        .where('name', isEqualTo: name)
        .where('password', isEqualTo: password)
        .limit(1)
        .get(const GetOptions(source: Source.server)));
    if (snapshot.docs.isEmpty) return null;
    final rawData = snapshot.docs.first.data();
    if (rawData == null) return null;
    return UserData.fromJson(Map<String, dynamic>.from(rawData as Map));
  }

  // Firebase에서 전체 유저 문서를 불러와 uds에 저장 (로그인 시도 / 계정 찾기 시 호출)
  static Future<void> load() async {
    try {
      final snapshot = await Network.run(
          () => _usersRef.get(const GetOptions(source: Source.server)));
      uds = snapshot.docs
          .where((doc) => doc.data() != null)
          .map((doc) => UserData.fromJson(
                Map<String, dynamic>.from(doc.data()! as Map),
              ))
          .toList();
    } catch (e) {
      log('Firebase load 실패 또는 타임아웃, $e');
      rethrow; // 호출한 화면에서 네트워크 에러 안내를 띄울 수 있도록 전달
    }
  }

  // 자동 로그인용: 전체 uds를 읽지 않고 특정 id의 문서 1건만 조회
  static Future<UserData?> loadUser(String id) async {
    try {
      final doc = await Network.run(() => _usersRef.doc(id.trim()).get());
      final rawData = doc.data();
      if (!doc.exists || rawData == null) {
        return null;
      }
      final data = Map<String, dynamic>.from(rawData as Map);
      final ud = UserData.fromJson(data);

      // uds 캐시에도 해당 유저를 반영
      uds.removeWhere((u) => u.id == ud.id);
      uds.add(ud);
      return ud;
    } catch (e) {
      log('Firebase loadUser 실패 또는 타임아웃, $e');
      return null;
    }
  }

  // uds 내용으로 json 파일 덮어쓰기
  static Future<bool> save([UserData? target]) async {
    final UserData? userToSave = target ?? currentUser;
    if (userToSave == null) {
      log('save 건너뜀: 저장할 대상 UserData(target 또는 currentUser)가 없습니다.');
      return false;
    }

    final data = userToSave.toJson()..remove('activeSessionId');

    try {
      await Network.run(() => _usersRef.doc(userToSave.id).update(data));
      return true;
    } catch (e) {
      log('Firebase save 실패 또는 타임아웃, $e');
      return false;
    }
  }

  // 회원가입 시 중복 이메일 체크 후 개별 ud 문서로 Firebase에 저장 (성공 시 true, 중복 시 false)
  static Future<bool> add(UserData ud) async {
    try {
      final docRef = _usersRef.doc(ud.id);

      // get과 set을 트랜잭션으로 묶어 동시 가입 시 덮어쓰기 방지
      // firebase 트랜잭션으로 처리해 동시가입 오류 방지
      final added = await Network.run(
        () => FirebaseFirestore.instance.runTransaction<bool>((tx) async {
          final existing = await tx.get(docRef);
          if (existing.exists) {
            return false;
          }
          tx.set(docRef, ud.toJson());
          return true;
        }),
      );

      if (!added) return false;

      uds.removeWhere((u) => u.id == ud.id);
      uds.add(ud);
      return true;
    } catch (e) {
      log('Firebase add 실패 또는 타임아웃, $e');
      rethrow;
    }
  }

  // Firebase에서 해당 id의 개별 문서 삭제 및 캐시 제거
  static Future<bool> delete(String id) async {
    try {
      await Network.run(() => _usersRef.doc(id).delete());
      uds.removeWhere((ud) => ud.id == id);
      if (currentUser?.id == id) {
        currentUser = null;
      }
      return true;
    } catch (e) {
      log('Firebase delete 실패 또는 타임아웃, $e');
      return false;
    }
  }
}

// 자격증 관련 DB 코드

// 날짜 변환 함수
DateTime? _parseNullableDate(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is String && value.isNotEmpty) return DateTime.tryParse(value);
  return null;
}

// 자격증 회차/단계별 시험 일정 모델
class CertExamSchedule {
  final String round;
  final String stage;
  final DateTime? applyStart;
  final DateTime? applyEnd;
  final DateTime? examStart;
  final DateTime? examEnd;
  final DateTime? resultDate;
  final int fee;

  const CertExamSchedule({
    required this.round,
    this.stage = '단일',
    this.applyStart,
    this.applyEnd,
    this.examStart,
    this.examEnd,
    this.resultDate,
    this.fee = 0,
  });

  CertExamSchedule copyWith({
    String? round,
    String? stage,
    DateTime? applyStart,
    DateTime? applyEnd,
    DateTime? examStart,
    DateTime? examEnd,
    DateTime? resultDate,
    int? fee,
  }) {
    return CertExamSchedule(
      round: round ?? this.round,
      stage: stage ?? this.stage,
      applyStart: applyStart ?? this.applyStart,
      applyEnd: applyEnd ?? this.applyEnd,
      examStart: examStart ?? this.examStart,
      examEnd: examEnd ?? this.examEnd,
      resultDate: resultDate ?? this.resultDate,
      fee: fee ?? this.fee,
    );
  }

  Map<String, dynamic> toJson() => {
        'round': round,
        'stage': stage,
        'applyStart': applyStart?.toIso8601String(),
        'applyEnd': applyEnd?.toIso8601String(),
        'examStart': examStart?.toIso8601String(),
        'examEnd': examEnd?.toIso8601String(),
        'resultDate': resultDate?.toIso8601String(),
        'fee': fee,
      };

  factory CertExamSchedule.fromJson(Map<String, dynamic> json) {
    return CertExamSchedule(
      round: json['round']?.toString() ?? '',
      stage: json['stage']?.toString() ?? '단일',
      applyStart: _parseNullableDate(json['applyStart']),
      applyEnd: _parseNullableDate(json['applyEnd']),
      examStart: _parseNullableDate(json['examStart']),
      examEnd: _parseNullableDate(json['examEnd']),
      resultDate: _parseNullableDate(json['resultDate']),
      fee: (json['fee'] as num?)?.toInt() ?? 0,
    );
  }
}

// 전체 자격증 DB 및 추천 자격증(UserData.certList)용 마스터 모델
class Certification {
  final String id;
  final String title;
  final List<String> aliases;
  final String category;
  final List<String> relatedJobs;
  final String certType;
  final String grade;
  final String agency;
  final String scheduleType;
  final List<CertExamSchedule> schedules;
  final String eligibility;
  final bool hasRestriction;
  final String examFormat;
  final String passCriteria;
  final int? validityMonths;
  final String officialUrl;
  final String description;

  const Certification({
    required this.id,
    required this.title,
    this.aliases = const [],
    this.category = '기타',
    this.relatedJobs = const [],
    this.certType = '국가기술자격',
    this.grade = '단일등급',
    this.agency = '',
    this.scheduleType = '정기',
    this.schedules = const [],
    this.eligibility = '제한 없음',
    this.hasRestriction = false,
    this.examFormat = '',
    this.passCriteria = '',
    this.validityMonths,
    this.officialUrl = '',
    this.description = '',
  });

  Certification copyWith({
    String? id,
    String? title,
    List<String>? aliases,
    String? category,
    List<String>? relatedJobs,
    String? certType,
    String? grade,
    String? agency,
    String? scheduleType,
    List<CertExamSchedule>? schedules,
    String? eligibility,
    bool? hasRestriction,
    String? examFormat,
    String? passCriteria,
    int? validityMonths,
    String? officialUrl,
    String? description,
  }) {
    return Certification(
      id: id ?? this.id,
      title: title ?? this.title,
      aliases: aliases ?? this.aliases,
      category: category ?? this.category,
      relatedJobs: relatedJobs ?? this.relatedJobs,
      certType: certType ?? this.certType,
      grade: grade ?? this.grade,
      agency: agency ?? this.agency,
      scheduleType: scheduleType ?? this.scheduleType,
      schedules: schedules ?? this.schedules,
      eligibility: eligibility ?? this.eligibility,
      hasRestriction: hasRestriction ?? this.hasRestriction,
      examFormat: examFormat ?? this.examFormat,
      passCriteria: passCriteria ?? this.passCriteria,
      validityMonths: validityMonths ?? this.validityMonths,
      officialUrl: officialUrl ?? this.officialUrl,
      description: description ?? this.description,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'aliases': aliases,
        'category': category,
        'relatedJobs': relatedJobs,
        'certType': certType,
        'grade': grade,
        'agency': agency,
        'scheduleType': scheduleType,
        'schedules': schedules.map((s) => s.toJson()).toList(),
        'eligibility': eligibility,
        'hasRestriction': hasRestriction,
        'examFormat': examFormat,
        'passCriteria': passCriteria,
        'validityMonths': validityMonths,
        'officialUrl': officialUrl,
        'description': description,
      };

  factory Certification.fromJson(Map<String, dynamic> json) {
    return Certification(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      aliases: json['aliases'] != null
          ? List<String>.from(json['aliases'] as List)
          : const [],
      category: json['category']?.toString() ?? '기타',
      relatedJobs: json['relatedJobs'] != null
          ? List<String>.from(json['relatedJobs'] as List)
          : const [],
      certType: json['certType']?.toString() ?? '국가기술자격',
      grade: json['grade']?.toString() ?? '단일등급',
      agency: json['agency']?.toString() ?? '',
      scheduleType: json['scheduleType']?.toString() ?? '정기',
      schedules: json['schedules'] != null
          ? (json['schedules'] as List)
              .whereType()
              .map((e) =>
                  CertExamSchedule.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      eligibility: json['eligibility']?.toString() ?? '제한 없음',
      hasRestriction: json['hasRestriction'] as bool? ?? false,
      examFormat: json['examFormat']?.toString() ?? '',
      passCriteria: json['passCriteria']?.toString() ?? '',
      validityMonths: (json['validityMonths'] as num?)?.toInt(),
      officialUrl: json['officialUrl']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
    );
  }
}

// 개별 사용자가 실제로 취득·보유한 '나의 자격증' 모델 (UserData.myCertList)
class UserCertification {
  final String id; // 내 자격증 항목 고유 ID (예: mycert_1733...)
  final String? certId; // 전체 DB(Certification.id) 연결 ID (직접 입력 시 null)
  final String title; // 자격증명
  final String category; // 분야 (예: IT/소프트웨어, 어학)
  final String agency; // 발급 기관
  final String gradeOrScore; // 등급 또는 점수 (예: '기사', '1급', '920점', 'IH')
  final DateTime? acquiredDate; // 취득일
  final DateTime? expiryDate; // 만료일 (영구 유효면 null)
  final String licenseNumber; // 자격증 번호/등록번호 (선택)
  final String memo; // 개인 메모 (선택)

  const UserCertification({
    required this.id,
    this.certId,
    required this.title,
    this.category = '기타',
    this.agency = '',
    this.gradeOrScore = '',
    this.acquiredDate,
    this.expiryDate,
    this.licenseNumber = '',
    this.memo = '',
  });

  // 만료 여부 확인 (만료일이 없으면 영구 유효 -> false)
  bool get isExpired {
    if (expiryDate == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expDay =
        DateTime(expiryDate!.year, expiryDate!.month, expiryDate!.day);
    return expDay.isBefore(today);
  }

  // 전체 자격증 DB의 Certification으로부터 바로 '나의 자격증' 생성
  factory UserCertification.fromCertification(
    Certification cert, {
    String? id,
    String? gradeOrScore,
    DateTime? acquiredDate,
    DateTime? expiryDate,
    String licenseNumber = '',
    String memo = '',
  }) {
    // 만료일을 직접 지정하지 않았고 취득일 + 유효기간이 있으면 자동 계산
    DateTime? calculatedExpiry = expiryDate;
    if (calculatedExpiry == null &&
        acquiredDate != null &&
        cert.validityMonths != null) {
      calculatedExpiry = DateTime(
        acquiredDate.year,
        acquiredDate.month + cert.validityMonths!,
        acquiredDate.day,
      );
    }

    return UserCertification(
      id: id ?? 'mycert_${DateTime.now().microsecondsSinceEpoch}',
      certId: cert.id,
      title: cert.title,
      category: cert.category,
      agency: cert.agency,
      gradeOrScore: gradeOrScore ?? cert.grade,
      acquiredDate: acquiredDate,
      expiryDate: calculatedExpiry,
      licenseNumber: licenseNumber,
      memo: memo,
    );
  }

  UserCertification copyWith({
    String? id,
    String? certId,
    String? title,
    String? category,
    String? agency,
    String? gradeOrScore,
    DateTime? acquiredDate,
    DateTime? expiryDate,
    String? licenseNumber,
    String? memo,
  }) {
    return UserCertification(
      id: id ?? this.id,
      certId: certId ?? this.certId,
      title: title ?? this.title,
      category: category ?? this.category,
      agency: agency ?? this.agency,
      gradeOrScore: gradeOrScore ?? this.gradeOrScore,
      acquiredDate: acquiredDate ?? this.acquiredDate,
      expiryDate: expiryDate ?? this.expiryDate,
      licenseNumber: licenseNumber ?? this.licenseNumber,
      memo: memo ?? this.memo,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'certId': certId,
        'title': title,
        'category': category,
        'agency': agency,
        'gradeOrScore': gradeOrScore,
        'acquiredDate': acquiredDate?.toIso8601String(),
        'expiryDate': expiryDate?.toIso8601String(),
        'licenseNumber': licenseNumber,
        'memo': memo,
      };

  factory UserCertification.fromJson(Map<String, dynamic> json) {
    return UserCertification(
      id: json['id']?.toString() ?? '',
      certId: json['certId']?.toString(),
      title: json['title']?.toString() ?? '',
      category: json['category']?.toString() ?? '기타',
      agency: json['agency']?.toString() ?? '',
      gradeOrScore: json['gradeOrScore']?.toString() ?? '',
      acquiredDate: _parseNullableDate(json['acquiredDate']),
      expiryDate: _parseNullableDate(json['expiryDate']),
      licenseNumber: json['licenseNumber']?.toString() ?? '',
      memo: json['memo']?.toString() ?? '',
    );
  }
}
