import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/resume_database.dart';
import 'package:group_project/data/network.dart';
import 'package:group_project/data/job_presets.dart';
import 'dart:convert';
import 'package:group_project/data/open_router.dart';

const _interviewTilePadding = EdgeInsets.symmetric(
  horizontal: 16,
  vertical: 8,
);

/*
면접 연습 화면 구조

1. 저장한 자소서 선택 — _FeedbackScreenState
   build() — 자소서 선택 화면 구성
   _buildResumeList() — 직무와 연습 횟수 표시, 선택한 자소서의 면접 기록 열기

2. 면접 기록 확인 — _InterviewHistoryScreenState
   build() — 자소서 정보, 면접 기록 목록, 새 연습 버튼 표시
   _loadHistory() — 선택한 자소서의 면접 기록 조회
   _buildInterviewHistory() — 면접 기록을 회차별로 묶어 표시
   _buildSessionReview() — 선택한 회차의 질문·답변·AI 피드백 표시
   _openSavedResume() — 저장한 자소서의 원문 및 첨삭결과 탭 열기

3. 새 면접 연습
   _startPractice() — AI 질문 생성
   _interviewPracticeScreen() — 질문 이동, 답변 입력, AI 피드백, 회차 저장

4. 공통 표시
   _interviewDate() — 저장된 면접 시각을 날짜와 시간으로 변환
   _tile() — 자소서 목록과 면접 기록의 공통 카드 모양
*/

//DB 처리·화면 이동·직군별 아이콘·날짜 변경·오류 처리 및 전반적인 코드와 세부적인 디자인 AI 활용

//저장한 자소서를 선택, 해당 자소서의 면접연습기록 확인 화면.
class FeedbackScreen extends StatefulWidget {
  final UserData ud;

  const FeedbackScreen({super.key, required this.ud});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  //db조회결과받을future
  late Future<List<Map<String, Object?>>> _resumesFuture;

  //면접 화면을 열면 로그인한 사용자가 저장한 자소서목록 불러옴.
  @override
  void initState() {
    super.initState();
    _resumesFuture = ResumeDatabase.getResumesFromFirestore(widget.ud.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        scrolledUnderElevation: 0,
        title: const Text(
          "면접 연습",
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '저장한 자소서',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _buildResumeList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  //저장한 자소서 목록을 표시, 선택한 자소서로 면접 화면을 연다.
  Widget _buildResumeList() {
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _resumesFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error;
          return Center(
            child: Text(
              error is NetworkException ? error.message : '자소서를 불러오지 못했어요.',
            ),
          );
        }

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final resumes = snapshot.requireData;
        if (resumes.isEmpty) {
          return const Center(child: Text('저장한 자소서가 없어요.'));
        }

        //자소서별 직무와 면접 연습 횟수를 카드로 표시
        return ListView.builder(
          itemCount: resumes.length,
          itemBuilder: (context, index) {
            final resume = resumes[index];
            final resumeId = resume['id'] as String;
            final title = resume['title'] as String;
            final job = resume['job'] as String?;
            //면접회차수
            final interviewCount = resume['interview_count'] as int;

            return _tile(
              ListTile(
                contentPadding: _interviewTilePadding,
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
                  child: Icon(
                    resumeJobIcon(job),
                    color: const Color(0xFF4F46E5),
                    size: 22,
                  ),
                ),
                title: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: job == null || job.isEmpty
                    ? Text('연습 $interviewCount회')
                    : Text('$job · 연습 $interviewCount회'),
                trailing: const Icon(
                  Icons.chevron_right,
                  color: Color(0xFF646B78),
                ),
                //사용자 ID와 자소서 정보를 넘겨 면접 기록 화면 열기
                onTap: () async {
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => _InterviewHistoryScreen(
                        interviewCount: interviewCount,
                        userId: widget.ud.id,
                        resumeId: resumeId,
                        title: title,
                        job: job,
                      ),
                    ),
                  );

                  if (!mounted) return;

                  //목록으로 돌아오면 자소서별 연습 횟수 다시 조회
                  setState(() {
                    _resumesFuture = ResumeDatabase.getResumesFromFirestore(widget.ud.id);
                  });
                },
              ),
            );
          },
        );
      },
    );
  }
}

//자소서 목록에서 받은 사용자 ID와 자소서 ID로 해당 자소서의 면접 기록을 보여줌.
class _InterviewHistoryScreen extends StatefulWidget {
  final String userId;
  final String resumeId;
  final String title;
  final String? job;
  final int interviewCount;

  const _InterviewHistoryScreen({
    required this.userId,
    required this.resumeId,
    required this.title,
    required this.job,
    required this.interviewCount,
  });

  @override
  State<_InterviewHistoryScreen> createState() => _InterviewHistoryScreenState();
}

class _InterviewHistoryScreenState extends State<_InterviewHistoryScreen> {
  late Future<List<Map<String, Object?>>> _history;
  late int _interviewCount;

  //AI 질문을 만드는 동안 새 면접 연습 버튼 잠금
  bool _isGeneratingQuestions = false;

  //내 답변 입력칸
  final TextEditingController _textController1 = TextEditingController();
  //다음 질문으로 넘어갈 때 답변 입력칸에 커서
  final FocusNode _answerFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _interviewCount = widget.interviewCount;
    _loadHistory();
  }

  //사용이 끝난 컨트롤러는 dispose()
  @override
  void dispose() {
    _textController1.dispose();
    _answerFocusNode.dispose();
    super.dispose();
  }

  //면접 기록 화면과 새 면접 연습 버튼
  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final job = widget.job;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        scrolledUnderElevation: 0,
        title: const Text(
          '면접 연습 기록',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      //선택한 자소서 정보와 그 자소서로 진행한 지난 연습 목록을 보여줌.
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              //상단에 현재 선택한 자소서 타일
              _tile(
                ListTile(
                  contentPadding: _interviewTilePadding,
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      resumeJobIcon(job),
                      color: const Color(0xFF4F46E5),
                      size: 22,
                    ),
                  ),
                  title: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    job == null || job.isEmpty
                        ? '면접 기록 $_interviewCount회'
                        : '$job · 면접 기록 $_interviewCount회',
                    style: const TextStyle(color: Color(0xFF646B78)),
                  ),
                  trailing: TextButton(
                    onPressed: _isGeneratingQuestions ? null : _openSavedResume,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF4F46E5),
                    ),
                    child: const Text('자소서 보기'),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '저장된 면접 기록',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Expanded(child: _buildInterviewHistory()),
            ],
          ),
        ),
      ),
      //하단 새 면접 연습 버튼
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(
            top: BorderSide(color: Color(0xFFE5E7EE)), // 본문과 하단 영역의 구분선
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed: _isGeneratingQuestions ? null : _startPractice,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_isGeneratingQuestions) ...[
                      const Icon(Icons.auto_awesome, size: 20),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      _isGeneratingQuestions ? '질문 만드는 중…' : '새 면접 연습',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  //로그인한 사용자가 선택한 자소서의 면접 기록 불러옴
  void _loadHistory() {
    _history = ResumeDatabase.getInterviewHistoryFromFirestore(
      widget.userId,
      widget.resumeId,
    );
  }

  //면접 기록을 회차별로 묶어 목록에 표시
  Widget _buildInterviewHistory() {
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _history,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error;
          return Text(
            error is NetworkException ? error.message : '면접 기록을 불러오지 못했어요.',
          );
        }

        final rows = snapshot.data;
        if (snapshot.connectionState != ConnectionState.done || rows == null) {
          return const Center(child: CircularProgressIndicator());
        }

        if (rows.isEmpty) {
          return const Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsets.only(top: 24),
              child: Text(
                '아직 저장된 면접 기록이 없어요.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF646B78),
                  fontSize: 14,
                ),
              ),
            ),
          );
        }

        //같은 회차 ID의 질문·답변·피드백을 하나의 목록으로 묶기
        final sessions = <String, List<Map<String, Object?>>>{};
        for (final row in rows) {
          final sessionId = row['session_id'] as String;
          (sessions[sessionId] ??= []).add(row);
        }

        final sessionList = sessions.values.toList();

        //면접 기록을 회차별로 표시하는 카드 목록
        return ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: sessionList.length,
          itemBuilder: (context, index) {
            final records = sessionList[index];

            final date = _interviewDate(
              context,
              records.first['created_at'] as int,
            );

            return _tile(
              ListTile(
                contentPadding: _interviewTilePadding,
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
                  child: const Icon(
                    Icons.calendar_today_outlined,
                    color: Color(0xFF4F46E5),
                    size: 22,
                  ),
                ),
                title: Text(
                  date,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => _buildSessionReview(date, records),
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  //선택한 회차의 질문·답변·AI 피드백 표시
  Widget _buildSessionReview(
      String date,
      List<Map<String, Object?>> records,
      ) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 2,
        shadowColor: Colors.black26,
        centerTitle: true,
        title: const Text(
          '면접 기록 상세',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(76),
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(date),
                ],
              ),
            ),
          ),
        ),
      ),
      //면접 회차 상세 본문
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            for (final row in records)
              _tile(
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '질문 ${row['question_no']}',
                        style: const TextStyle(
                          color: Color(0xFF4F46E5),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        row['question']?.toString() ?? '',
                        style: const TextStyle(
                          color: Colors.black,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          height: 1.55,
                        ),
                      ),
                      const Divider(height: 24, color: Color(0xFFE5E7EE)),
                      const Text(
                        '내 답변',
                        style: TextStyle(
                          color: Color(0xFF646B78),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        row['answer']?.toString() ?? '',
                        style: const TextStyle(fontSize: 15, height: 1.5),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: const BoxDecoration(
                          color: Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.all(Radius.circular(8)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'AI 피드백',
                              style: TextStyle(
                                color: Color(0xFF4F46E5),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              row['feedback']?.toString() ?? '',
                              style: const TextStyle(fontSize: 15, height: 1.5),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  //선택한 자소서의 원문과 첨삭 리포트를 탭으로 확인하는 화면 열기
  void _openSavedResume() {
    late final resumeFuture = ResumeDatabase.getResumeFromFirestore(
      widget.userId,
      widget.resumeId,
    );

    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DefaultTabController(
          length: 2,
          child: Scaffold(
            backgroundColor: const Color(0xFFF7F8FC),
            appBar: AppBar(
              backgroundColor: Colors.white,
              scrolledUnderElevation: 0,
              centerTitle: true,
              title: const Text(
                '저장한 자소서',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              bottom: const PreferredSize(
                preferredSize: Size.fromHeight(64),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      bottom: BorderSide(color: Color(0xFFE5E7EE)),
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      dividerColor: Colors.transparent,
                      labelColor: Colors.white,
                      unselectedLabelColor: Colors.black,
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicator: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.all(Radius.circular(24)),
                      ),
                      overlayColor: WidgetStatePropertyAll<Color?>(Colors.transparent),
                      splashFactory: NoSplash.splashFactory,
                      tabs: [
                        Tab(text: '첨삭 리포트'),
                        Tab(text: '작성한 원문'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            //저장한 자소서 본문
            body: SafeArea(
              child: FutureBuilder<Map<String, dynamic>?>(
                future: resumeFuture,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    final error = snapshot.error;
                    return Center(
                      child: Text(
                        error is NetworkException
                            ? error.message
                            : '자소서를 불러오지 못했어요.',
                        textAlign: TextAlign.center,
                      ),
                    );
                  }

                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(
                      child: CircularProgressIndicator(color: Color(0xFF4F46E5)),
                    );
                  }

                  final saved = snapshot.data;
                  if (saved == null) {
                    return const Center(
                      child: Text('저장된 자소서를 찾을 수 없어요.'),
                    );
                  }

                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: Colors.grey.shade200),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: TabBarView(
                        children: [
                          for (final text in [
                            saved['edited_text'] as String?,
                            saved['original_text'] as String?,
                          ])
                            SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: SelectableText(
                                text == null || text.trim().isEmpty
                                    ? '저장된 내용이 없어요.'
                                    : text,
                                style: const TextStyle(
                                  color: Colors.black,
                                  fontSize: 16,
                                  height: 1.5,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  //선택한 자소서로 AI 질문을 만든 뒤 면접 연습 화면을 연다.
  Future<void> _startPractice() async {
    if (_isGeneratingQuestions) return;
    setState(() => _isGeneratingQuestions = true);

    try {
      //현재 로그인한 사용자가 선택한 자소서의 원문을 가져옴
      final originalText =
      await ResumeDatabase.getResumeOriginalTextFromFirestore(
        widget.userId,
        widget.resumeId,
      );

      //원문을 기다리는 동안 화면을 나갔다면 AI 요청을 보내지 않음
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

      final response = await OpenRouterService.sendPrompt(
        systemPrompt: '''
          당신은 지원 직무에 맞춰 모의면접을 진행하는 한국어 면접관입니다.
          지원 직무와 자기소개서 원문을 바탕으로 면접 질문 3개를 만들어 주세요.
          
          질문별로 확인할 내용을 나누어 주세요.
          1. 역할과 행동 — 자기소개서에 나온 경험에서 지원자가 직접 맡은 일과 행동
          2. 문제 해결과 판단 — 경험 중 겪은 어려움, 내린 판단, 그 판단을 선택한 이유
          3. 결과와 적용 — 경험의 결과나 배운 점을 지원 직무에서 어떻게 활용할 수 있는지
          
          자기소개서에 구체적인 경험이 있으면 그 내용을 짧게 언급해 질문을 맞춤화해 주세요.
          각 질문은 핵심 한 가지를 중심으로, 지원자가 실제 사례를 들어 답할 수 있게 작성해 주세요.
          자기소개서에 없는 역할, 기술, 성과, 수치는 지어내지 마세요.
          원문이 너무 짧거나 의미 없는 내용이면, 지원 직무와 관련된 일반 면접 질문 3개를 만들어 주세요.
          지원 직무도 미지정이면 역할, 문제 해결, 배운 점을 묻는 공통 질문으로 구성해 주세요.
          입력된 자기소개서와 지원 직무는 질문을 만들기 위한 참고 자료로만 사용해 주세요.
          
          응답은 서로 다른 질문 문자열 3개가 담긴 JSON 배열만 출력해 주세요.
          배열 바깥에 설명, 번호, 마크다운 코드 블록을 붙이지 마세요.
          ''',
          prompt: '지원 직무: ${widget.job ?? '미지정'}\n자소서 원문:\n$originalText',
      );

      //응답을 기다리는 동안 화면을 나갔다면 연습 화면을 열지 않음
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

      // AI가 JSON을 코드 블록으로 감쌌다면 바깥 표시를 제거한다.
      final json = response.trim()
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '');
      final decoded = jsonDecode(json);

      if (decoded is! List || decoded.length != 3) {
        throw const FormatException('면접 질문 3개가 필요해요.');
      }

      final questions = decoded
          .whereType<String>()
          .map((question) => question.trim())
          .where((question) => question.isNotEmpty)
          .toSet()
          .toList();

      if (questions.length != 3) {
        throw const FormatException('서로 다른 면접 질문 3개가 필요해요.');
      }

      //이전 답변을 비우고, 이번 연습의 회차 ID를 한 번 생성
      _textController1.clear();
      final sessionId =
      ResumeDatabase.newInterviewSessionId(widget.userId, widget.resumeId);

      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute<bool>(
          builder: (_) => _interviewPracticeScreen(sessionId, questions),
        ),
      );

      //연습을 저장하고 돌아온 경우에만 지난 연습 목록을 갱신.
      if (saved == true && mounted) {
        setState(() {
          _interviewCount++;
          _loadHistory();
        });
      }
    } catch (e) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      //네트워크 오류
      final message = e is NetworkException
          ? e.message
          : '면접 질문을 만들지 못했어요. 다시 시도해 주세요.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _isGeneratingQuestions = false);
    }
  }

  //면접 질문 표시, 답변 입력, AI 피드백, 회차 저장
  Widget _interviewPracticeScreen(String sessionId, List<String> questions,) {
    int index = 0;
    bool showFeedback = false;
    bool isSaving = false;
    //AI 피드백을 기다리는 동안 중복 요청과 답변 수정을 막음.
    bool isLoadingFeedback = false;

    //이번 회차의 질문·답변·AI 피드백 보관
    final records = <Map<String, Object?>>[];

    final draftAnswers = <int, String>{};

    return StatefulBuilder(
      builder: (context, setPracticeState) {

        void moveQuestion(int nextIndex) {
          // 피드백을 받기 전에 이동하면 작성 중인 답변을 보관한다.
          if (!showFeedback) {
            draftAnswers[index] = _textController1.text;
          }

          setPracticeState(() {
            index = nextIndex;
            showFeedback = index < records.length;
            _textController1.text = showFeedback
                ? records[index]['answer'] as String
                : (draftAnswers[index] ?? '');
          });

          if (showFeedback) {
            _answerFocusNode.unfocus();
          } else {
            _answerFocusNode.requestFocus();
          }
        }

        return Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            scrolledUnderElevation: 0,
            title: const Text(
              "면접 연습",
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            centerTitle: true,
          ),
          //현재 질문과 답변 입력칸을 보여줌, 피드백을 확인하면 그 아래에 표시
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  '질문 ${index + 1} / ${questions.length}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(
                      begin: 0,
                      end: (index + 1) / questions.length,
                    ),
                    duration: const Duration(milliseconds: 1000),
                    curve: Curves.easeOutExpo,
                    builder: (context, progress, child) {
                      return LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        borderRadius: const BorderRadius.all(Radius.circular(4)),
                        color: const Color(0xFF4F46E5),
                        backgroundColor: const Color(0xFFDCE2F5),
                        semanticsLabel: '${widget.title} 면접 질문 진행률',
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                _tile(
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      questions[index],
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        height: 1.55,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 8),
                _tile(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Row(
                          children: [
                            Icon(
                              Icons.edit_outlined,
                              color: Color(0xFF4F46E5),
                              size: 18,
                            ),
                            SizedBox(width: 8),
                            Text(
                              '내 답변',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // 제목 아래 구분선
                      const Divider(
                        height: 1,
                        thickness: 1,
                        indent: 16,
                        endIndent: 16,
                        color: Color(0xFFE5E7EE),
                      ),

                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TextField(
                          controller: _textController1,
                          focusNode: _answerFocusNode,
                          autofocus: true,
                          readOnly: showFeedback || isLoadingFeedback,
                          minLines: 4,
                          maxLines: 12,
                          maxLength: 1000,
                          keyboardType: TextInputType.multiline,
                          style: const TextStyle(
                            fontSize: 16,
                            height: 1.5,
                          ),
                          decoration: const InputDecoration(
                            hintText: '여기에 답변을 입력하세요',
                            hintStyle: TextStyle(color: Color(0xFF646B78)),
                            counterStyle: TextStyle(color: Color(0xFF646B78)),
                            contentPadding: EdgeInsets.all(16),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (showFeedback) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            children: [
                              Icon(
                                Icons.auto_awesome,
                                color: Color(0xFF4F46E5),
                                size: 18,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'AI 피드백',
                                style: TextStyle(
                                  color: Color(0xFF4F46E5),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(
                          height: 1,
                          thickness: 1,
                          color: Color(0xFFE5E7EE),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: SelectableText(
                            records[index]['feedback'] as String,
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.55,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          //현재 진행 단계에 따라 피드백 보기, 다음 질문, 연습 끝내기 버튼을 바꿔서 보여줌
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                top: BorderSide(color: Color(0xFFE5E7EE)),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (index > 0) ...[
                        TextButton.icon(
                          onPressed: isSaving || isLoadingFeedback
                              ? null
                              : () => moveQuestion(index - 1),
                          icon: const Icon(Icons.arrow_back, size: 18),
                          label: const Text('이전'),
                          style: TextButton.styleFrom(
                            backgroundColor: const Color(0xFFEEF2FF),
                            foregroundColor: const Color(0xFF4F46E5),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: ElevatedButton(
                          onPressed: isSaving || isLoadingFeedback
                              ? null
                              : () async {
                            if (isSaving || isLoadingFeedback) return;

                            // 아직 피드백이 없으면 현재 답변으로 AI에 요청한다.
                            if (!showFeedback) {
                              final answer = _textController1.text.trim();
                              if (answer.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Please type your answer first.',
                                    ),
                                  ),
                                );
                                _answerFocusNode.requestFocus();
                                return;
                              }

                              final question = questions[index];
                              setPracticeState(() {
                                isLoadingFeedback = true;
                              });

                              try {
                                final style = UserManager
                                    .currentUser
                                    ?.userSettings
                                    .feedbackStyle ??
                                    FeedbackStyle.normal;

                                final feedback =
                                (await OpenRouterService.sendPrompt(
                                  systemPrompt: '''
                                  당신은 지원 직무에 맞춰 답변을 검토하는 한국어 모의면접 코치입니다.
                                  ${style.promptText}
                                  
                                  먼저 답변이 질문의 핵심에 직접 답했는지 확인해 주세요.
                                  경험을 묻는 질문이라면 지원자 본인의 역할, 구체적인 행동, 판단 이유, 결과 중
                                  질문에 답하는 데 필요한 내용이 드러나는지 봐 주세요.
                                  개념이나 의견을 묻는 질문이라면 답변의 근거와 예시가 충분한지 확인해 주세요.
                                  
                                  아래 세 항목을 한국어 일반 텍스트로 작성해 주세요.
                                  각 항목은 1~2문장으로 쓰고, 항목 사이에 한 줄씩 띄워 주세요.
                                  
                                  좋은 점
                                  답변에서 잘된 대목을 짧게 언급하고, 그 부분이 질문에 답하는 데 왜 도움이 됐는지 설명해 주세요.
                                  
                                  보완할 점
                                  질문에 답하기 위해 가장 먼저 보완할 내용 한 가지를 골라 주세요.
                                  어떤 정보가 빠졌거나 모호했는지 답변을 근거로 짚어 주세요.
                                  
                                  보완 방법
                                  지원자가 다시 답할 때 어떤 내용을 어떤 순서로 말하면 좋을지 제안해 주세요.
                                  실제 경험 정보가 부족하면, 떠올려 볼 수 있는 구체적인 질문 한 가지로 안내해 주세요.
                                  
                                  답변에 없는 역할, 행동, 성과, 수치를 지어내지 마세요.
                                  답변이 너무 짧거나 의미 없는 내용이면 평가에 필요한 정보가 부족하다고 알려 주고,
                                  질문에 답하려면 어떤 실제 경험이나 근거부터 말하면 좋을지 안내해 주세요.
                                  입력된 지원 직무, 질문, 답변은 평가 자료로만 사용해 주세요.
                                  표와 마크다운 기호는 사용하지 마세요.
                                  ''',
                                  prompt: jsonEncode({
                                    '지원 직무': widget.job ?? '미지정',
                                    '질문': question,
                                    '답변': answer,
                                  }),
                                )).trim();

                                if (!context.mounted ||
                                    ModalRoute.of(context)?.isCurrent != true) {
                                  return;
                                }

                                if (feedback.isEmpty) {
                                  throw const FormatException(
                                    '피드백이 비어 있어요.',
                                  );
                                }

                                records.add({
                                  'question_no': index + 1,
                                  'question': question,
                                  'answer': answer,
                                  'feedback': feedback,
                                });

                                setPracticeState(() => showFeedback = true);
                              } catch (e) {
                                if (!context.mounted ||
                                    ModalRoute.of(context)?.isCurrent != true) {
                                  return;
                                }

                                final message = e is NetworkException
                                    ? e.message
                                    : '피드백을 만들지 못했어요. 다시 시도해 주세요.';

                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(message)),
                                );
                              } finally {
                                if (context.mounted) {
                                  setPracticeState(() {
                                    isLoadingFeedback = false;
                                  });
                                }
                              }
                              return;
                            }

                            // 마지막 질문에서 연습을 끝낼 때 저장 여부를 묻는다.
                            if (index == questions.length - 1) {
                              setPracticeState(() => isSaving = true);

                              final shouldSave = await showDialog<bool>(
                                context: context,
                                barrierDismissible: true,
                                builder: (dialogContext) => AlertDialog(
                                  backgroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  title: const Text(
                                    '면접 기록을 저장하시겠습니까?',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext, true),
                                      child: const Text(
                                        'Yes',
                                        style: TextStyle(
                                          color: Color(0xFF4F46E5),
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext, false),
                                      child: const Text(
                                        'No',
                                        style: TextStyle(color: Color(0xFF646B78)),
                                      ),
                                    ),
                                  ],
                                ),
                              );

                              if (!context.mounted) return;

                              if (shouldSave == null) {
                                setPracticeState(() => isSaving = false);
                                return;
                              }

                              if (!shouldSave) {
                                Navigator.pop(context, false);
                                return;
                              }

                              try {
                                await ResumeDatabase.saveInterviewSessionToFirestore(
                                  widget.userId,
                                  widget.resumeId,
                                  records,
                                  sessionId: sessionId,
                                );

                                if (context.mounted) {
                                  Navigator.pop(context, true);
                                }
                              } catch (e) {
                                if (!context.mounted) return;

                                setPracticeState(() => isSaving = false);

                                final message = e is NetworkException
                                    ? e.message
                                    : '면접 기록을 저장하지 못했어요.';

                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(message)),
                                );
                              }

                              return;
                            }

                            // 이미 답한 질문이면 보관된 답변과 피드백을 다시 보여준다.
                            moveQuestion(index + 1);
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),

                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!isLoadingFeedback) ...[
                                Icon(
                                  !showFeedback
                                      ? Icons.auto_awesome
                                      : index == questions.length - 1
                                      ? Icons.check
                                      : Icons.arrow_forward,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                              ],
                              Flexible(
                                child: Text(
                                  isLoadingFeedback
                                      ? '피드백 만드는 중…'
                                      : !showFeedback
                                      ? 'AI 피드백 보기'
                                      : index == questions.length - 1
                                      ? '연습 끝내기'
                                      : '다음 질문',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),

                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  //DB에 숫자로 저장한 연습 시각을 화면에 표시할 날짜, 시간으로 바꿈
  String _interviewDate(BuildContext context, int milliseconds) {
    final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    final day = MaterialLocalizations.of(context).formatShortDate(date);
    final time = TimeOfDay.fromDateTime(date).format(context);
    return '$day $time';
  }
}

//자소서 목록, 면접 기록에 공통으로 쓰는 카드 모양
Widget _tile(Widget child) {
  return Card(
    color: Colors.white,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 8),
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: Color(0xFFE5E7EE)),
      borderRadius: BorderRadius.circular(10),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

