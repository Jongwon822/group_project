import 'dart:developer';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:group_project/data/network.dart';
import 'user_data.dart';
// import 'open_router.dart'; 나중에 추천 자격증 기능 추가해줘야함

class CertificationRecommendationService {
  // Firestore 전체 자격증 저장 문서 (certifications/all)
  static final DocumentReference<Map<String, dynamic>> _allCertsDocRef =
      FirebaseFirestore.instance.collection('certifications').doc('all');

  // Firestore에 저장된 전체 자격증 목록 불러오기
  static Future<List<Certification>> fetchAllCertificationsFromDb() async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    try {
      final doc = await Network.run(
        () => _allCertsDocRef.get(const GetOptions(source: Source.server)),
      );

      final data = doc.data();
      if (!doc.exists || data == null || data['items'] == null) {
        return [];
      }

      final rawList = data['items'] as List<dynamic>;
      return rawList
          .whereType()
          .map((e) => Certification.fromJson(Map<String, dynamic>.from(e)))
          .where((cert) => cert.id.isNotEmpty)
          .toList();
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
    final allCerts = cachedCerts ?? await fetchAllCertificationsFromDb();
    for (final cert in allCerts) {
      if (cert.id == id) return cert;
    }
    return null;
  }

  // 전체 자격증 목록을 Firestore에 덮어쓰기 저장
  static Future<int> saveAllCertificationsToDb(
    List<Certification> certs,
  ) async {
    if (!await Network.isOnline()) {
      throw Network.offline;
    }

    // 중복 ID 제거 (뒤에 들어온 항목 우선) 및 빈 ID 제외
    final dedupedMap = <String, Certification>{};
    for (final cert in certs) {
      if (cert.id.isNotEmpty) {
        dedupedMap[cert.id] = cert;
      }
    }
    final sanitizedList = dedupedMap.values.toList();

    try {
      await Network.run(
        () => _allCertsDocRef.set({
          'items': sanitizedList.map((c) => c.toJson()).toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        }),
      );
      log('Firestore certifications/all 전체 저장 완료: ${sanitizedList.length}건');
      return sanitizedList.length;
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

    final existingCerts = await fetchAllCertificationsFromDb();
    final certMap = <String, Certification>{
      for (final cert in existingCerts) cert.id: cert,
    };

    int addedCount = 0;
    int updatedCount = 0;

    for (final cert in targetCerts) {
      if (cert.id.isEmpty) continue;
      if (certMap.containsKey(cert.id)) {
        updatedCount++;
      } else {
        addedCount++;
      }
      certMap[cert.id] = cert;
    }

    if (addedCount == 0 && updatedCount == 0) {
      log('추가하거나 갱신할 유효한 자격증이 없어 Firestore 쓰기를 생략합니다.');
      return existingCerts.length;
    }

    final totalCount = await saveAllCertificationsToDb(certMap.values.toList());
    log('자격증 DB Upsert 요약 -> 신규: $addedCount건, 갱신: $updatedCount건, 총합: $totalCount건');
    return totalCount;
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

    final existingCerts = await fetchAllCertificationsFromDb();
    final filtered = existingCerts.where((c) => c.id != id).toList();

    if (filtered.length == existingCerts.length) {
      log('삭제할 자격증($id)이 DB에 존재하지 않습니다.');
      return false;
    }

    await saveAllCertificationsToDb(filtered);
    log('자격증($id) 삭제 완료 (남은 자격증: ${filtered.length}건)');
    return true;
  }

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

  /// [테스트/초기 세팅용] 기존 DB에 없는 샘플 자격증만 추가
  static Future<int> seedInitialCertificationsToDb() async {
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

    final existingCerts = await fetchAllCertificationsFromDb();
    final existingIds = existingCerts.map((c) => c.id).toSet();

    final certsToAdd =
        sampleCerts.where((c) => !existingIds.contains(c.id)).toList();

    if (certsToAdd.isEmpty) {
      log('추가할 신규 샘플 자격증이 없습니다. (기존 ${existingCerts.length}건 유지)');
      return 0;
    }

    await saveAllCertificationsToDb([...existingCerts, ...certsToAdd]);
    log('샘플 자격증 ${certsToAdd.length}건 추가 완료');
    return certsToAdd.length;
  }
}
