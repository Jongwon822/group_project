import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/screen/editing_screen.dart';
import 'package:group_project/screen/feedback_screen.dart';
import 'package:intl/intl.dart';
import 'package:group_project/screen/career/job_list_screen.dart';
import 'package:group_project/screen/career/cert_list_screen.dart';
import 'package:group_project/data/job_recommendation.dart';
import 'package:group_project/data/certification_recommendation.dart';

// 이거 높이 조정할 일 있으면 주의해서 바꿔줘
// 위젯안에 위젯을 child로 계속 담다보니까 하나 고치면 나머지도 다 고쳐야됨!!

class HomeScreen extends StatefulWidget {
  final UserData ud;

  const HomeScreen({super.key, required this.ud});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isNavigating = false;

  @override
  void initState() {
    super.initState();
    _syncAliveRecommendationsOnEntry();
  }

  // 현재 세션에서 아직 체크하지 않았다면 전체 공고와 대조해 사라진 추천 공고 제거 후 UI 갱신
  Future<void> _syncAliveRecommendationsOnEntry() async {
    bool needsRefresh = false;

    try {
      final removed = await JobRecommendationService.pruneStaleRecommendedJobs(
        widget.ud,
        skipIfPrunedForSession: true,
      );
      if (removed > 0) needsRefresh = true;
    } catch (_) {
      // 일시적 네트워크 오류는 무시
    }

    try {
      final removedCerts = await CertificationRecommendationService
          .pruneStaleRecommendedCertifications(
        widget.ud,
        skipIfPrunedForSession: true,
      );
      if (removedCerts > 0) needsRefresh = true;
    } catch (_) {
      // 일시적 네트워크 오류는 무시
    }

    if (needsRefresh && mounted) {
      setState(() {});
    }
  }

  Future<void> _openJobList({Announcement? initialJob}) async {
    if (_isNavigating) return;
    _isNavigating = true;

    try {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => JobListScreen(
            ud: widget.ud,
            initialJob: initialJob,
          ),
        ),
      );
      if (mounted) setState(() {});
    } finally {
      _isNavigating = false;
    }
  }

  Future<void> _openCertList({Certification? initialCert}) async {
    if (_isNavigating) return;
    _isNavigating = true;

    try {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CertListScreen(
            ud: widget.ud,
            initialCert: initialCert,
          ),
        ),
      );
      if (mounted) setState(() {});
    } finally {
      _isNavigating = false;
    }
  }

  // AI 생성 사용
  String _formatCertRelatedJobs(Certification cert) {
    if (cert.relatedJobs.isNotEmpty) {
      return cert.relatedJobs.join(', ');
    }
    if (cert.category.isNotEmpty) {
      return cert.category;
    }
    return '-';
  }

  String _formatCertCardSubtext(Certification cert) {
    if (cert.agency.isNotEmpty && cert.category.isNotEmpty) {
      return '${cert.agency} · ${cert.category}';
    }
    return cert.agency.isNotEmpty ? cert.agency : cert.category;
  }

  @override
  Widget build(BuildContext context) {
    // 홈 화면 내부에서만 상단 탭을 제어하도록 DefaultTabController로 감싸줌
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        // 상단 AppBar
        appBar: AppBar(
          title: const Text(
            'Prepi',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
          centerTitle: true,
          // 앱바 색상 변함 방지
          backgroundColor: Colors.white,
          scrolledUnderElevation: 0,
        ),

        // 본문 내용 가로 리스트뷰 및 첨삭/피드백 이동 위젯
        body: SingleChildScrollView(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 16, bottom: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TabBar(
                    // 선택한 탭바는 검정 바탕에 흰 글씨, 선택되지 않은 탭바는 그 반대
                    isScrollable: true,
                    dividerColor: Colors.transparent,
                    labelColor: Colors.white,
                    unselectedLabelColor: Colors.black,
                    labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                    splashFactory: NoSplash.splashFactory,
                    //뒤에 네모 지우기
                    overlayColor: const WidgetStatePropertyAll<Color?>(
                        Colors.transparent),

                    // 배경을 둥근 모양으로
                    indicator: BoxDecoration(
                      borderRadius: BorderRadius.circular(30),
                      color: Colors.black,
                    ),
                    indicatorSize: TabBarIndicatorSize.tab,

                    // 탭바 사이 여백
                    padding: EdgeInsets.zero,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 20),
                    tabAlignment: TabAlignment.start,

                    // 탭바 이름
                    tabs: const [
                      Tab(text: 'Jobs'),
                      Tab(text: 'Certs'),
                    ],
                  ),
                ),
              ),
              Builder(
                builder: (context) {
                  final tabController = DefaultTabController.of(context);
                  return ListenableBuilder(
                    listenable: tabController,
                    builder: (context, _) => tabController.index == 0
                        ? _buildAnnouncementTab(widget.ud.ancList, context)
                        : _buildCertificationTab(widget.ud.certList, context),
                  );
                },
              ),

              const SizedBox(height: 20),

              // 첨삭지원 페이지 이동 박스
              _buildContentTile(
                  Icons.description_outlined,
                  'Cover Letter Review',
                  'Get instant AI feedback to tailor your cover letter for your target role.',
                  'Start Review', () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    requestFocus: false,
                    builder: (context) => EditingScreen(
                      ud: widget.ud,
                    ),
                  ),
                );
              }),

              // 면접지원 페이지 이동 박스.
              _buildContentTile(
                Icons.help_outline,
                'Interview Practice',
                'Practice with interview questions tailored to your cover letter and get AI feedback on each answer.',
                'Start Practice',
                () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => FeedbackScreen(ud: widget.ud),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 추천 공고 탭 전체 레이아웃
  Widget _buildAnnouncementTab(
      List<Announcement> ancList, BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 상단 타이틀 영역 (추천 취업 공고 / 자세히 보기)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Recommended Jobs',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              TextButton(
                onPressed: () => _openJobList(),
                style: TextButton.styleFrom(
                  minimumSize: Size.zero,
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize
                      .shrinkWrap, // 모바일 최소 터치영역(48px) 때문에 높이 넘치는 것 방지
                ),
                child: const Text(
                  'view all',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
              ),
            ],
          ),
        ),

        // 가로 스크롤로 넘기는 리스트뷰 영역
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(left: 16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: ancList.isEmpty
                  ? [
                      Container(
                        width: MediaQuery.of(context).size.width - 32,
                        height: 155,
                        alignment: Alignment.center,
                        child: const Text('No recommended jobs yet.',
                            style: TextStyle(color: Colors.grey)),
                      ),
                    ]
                  : [for (final anc in ancList) _buildAncDetailBox(anc)],
            ),
          ),
        ),
      ],
    );
  }

  // 추천공고가 들어갈 박스 위젯 만드는 함수
  Widget _buildAncDetailBox(Announcement anc) {
    return Padding(
      padding: const EdgeInsets.only(right: 14, bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openJobList(initialJob: anc),
          child: Container(
            // 전체 박스 모양 잡기
            width: 270,
            constraints: const BoxConstraints(minHeight: 147),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade200, width: 1.5),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Column(
              // 박스 안에 세로로 내용 배치
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  anc.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: Colors.black,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${DateFormat('MM/dd').format(anc.startPeriod)}~${DateFormat('MM/dd').format(anc.endPeriod)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 24,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  anc.target,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 추천 자격증 탭 전체 레이아웃
  Widget _buildCertificationTab(
      List<Certification> certList, BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 상단 타이틀 영역 (추천 자격증 / 자세히 보기)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Recommended Certs',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              TextButton(
                onPressed: () => _openCertList(),
                style: TextButton.styleFrom(
                  minimumSize: Size.zero,
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize
                      .shrinkWrap, // 모바일 최소 터치영역(48px) 때문에 높이 넘치는 것 방지
                ),
                child: const Text(
                  'view all',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
              ),
            ],
          ),
        ),

        // 가로 스크롤로 넘기는 리스트뷰 영역
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(left: 16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: certList.isEmpty
                  ? [
                      Container(
                        width: MediaQuery.of(context).size.width - 32,
                        height: 155,
                        alignment: Alignment.center,
                        child: const Text('No recommended certifications yet.',
                            style: TextStyle(color: Colors.grey)),
                      ),
                    ]
                  : [for (final cert in certList) _buildCertDetailBox(cert)],
            ),
          ),
        ),
      ],
    );
  }

  // 추천 자격증이 들어갈 박스 위젯 만드는 함수
  Widget _buildCertDetailBox(Certification cert) {
    final relatedJobsText = _formatCertRelatedJobs(cert);
    final subtext = _formatCertCardSubtext(cert);

    return Padding(
      padding: const EdgeInsets.only(right: 14, bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openCertList(initialCert: cert),
          child: Container(
            // 전체 박스 모양 잡기
            width: 270,
            constraints: const BoxConstraints(minHeight: 147),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade200, width: 1.5),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Column(
              // 박스 안에 세로로 내용 배치
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  cert.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: Colors.black,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  relatedJobsText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    height: 1.3,
                    color: Color(0xFF374151),
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtext,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 첨삭하기랑 피드백하기 전용 위젯 만드는 함수
  Widget _buildContentTile(
    IconData icon,
    String title,
    String content,
    String buttonText,
    VoidCallback onPressed, //AI
  ) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEEF2FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: const Color(0xFF4F46E5), size: 24),
              ),
              const SizedBox(width: 16),
              // 남은 폭 안에서만 그리기 (좁은 폰·큰 글씨에서 넘침 방지)
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(content, style: const TextStyle(fontSize: 14, height: 1.5)),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: onPressed,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEEF2FF),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    buttonText,
                    style: const TextStyle(
                      color: Color(0xFF4F46E5),
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    color: Color(0xFF4F46E5),
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
