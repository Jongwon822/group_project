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

1. 저장한 자소서 선택 및 삭제 — _FeedbackScreenState
   build() — 자소서 목록 화면, 전체선택, 하단 삭제 버튼
   _buildResumeList() — 직무와 연습횟수 표시, 자소서 선택 및 기록 열기
      _reloadResumes() — 목록조회 재시도 및 면접기록 화면에서 돌아온 뒤 새로고침
   _toggleResumeSelection() / _cancelResumeSelection() — 개별 선택 전환, 선택모드 종료
   _deleteSelectedResumes() — 선택한 자소서와 연결된 면접기록 삭제

2. 면접 기록 확인 및 삭제 — _InterviewHistoryScreenState
   build() — 자소서 정보, 회차 목록, 새 연습 및 삭제 버튼
   _getVaildOwnedCertifications() - 만료되지 않은 보유 자격증 목록 추출
   _loadHistory() — 선택한 자소서의 면접기록 조회
   _buildInterviewHistory() — 회차별 기록 묶기, 카드선택 및 상세화면 열기
   _buildSessionReview() — 질문·답변·AI 피드백 표시, 현재 회차 삭제 메뉴
   _openSavedResume() — 저장한 자소서의 원문 및 첨삭결과 탭 열기
   _toggleSessionSelection() / _cancelSessionSelection() — 연습 회차 선택 전환, 선택모드 종료
   _deleteSelectedSessions() — 목록에서 선택한 회차 또는 현재 상세 회차 삭제, 연습횟수 갱신

3. 새 면접 연습 — _InterviewHistoryScreenState
   _startPractice() — AI 면접 질문 생성 및 연습 화면 열기
   _interviewPracticeScreen() — 질문 이동, 답변 입력, AI 피드백, 회차 저장
      _confirmLeavePractice() — 답변이나 피드백이 남아 있을 때 연습 종료 확인

4. 공통 표시
   _interviewDate() — 면접 시각의 날짜·시간 표시
   _tile() — 자소서 목록과 면접 기록의 공통 카드 모양
*/

//DB 처리·화면 이동·직군별 아이콘·날짜 변경·오류 처리·자소서 삭제 및 전반적인 코드와 세부적인 디자인 AI 활용

//저장한 자소서를 선택, 해당 자소서의 면접연습기록 확인 화면.
class FeedbackScreen extends StatefulWidget {
  final UserData ud;

  const FeedbackScreen({super.key, required this.ud});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  late Future<List<Map<String, Object?>>> _resumesFuture;
  bool _isSelectingResumes = false;
  final _selectedResumeIds = <String>{};
  bool _isDeletingResumes = false;

  //면접 화면을 열면 로그인한 사용자가 저장한 자소서목록 불러옴.
  @override
  void initState() {
    super.initState();
    _resumesFuture = ResumeDatabase.getResumesFromFirestore(widget.ud.id);
  }

  void _toggleResumeSelection(String resumeId) {
    if (_isDeletingResumes) return;
    setState(() {
      if (!_selectedResumeIds.remove(resumeId)) {
        _selectedResumeIds.add(resumeId);
      }
    });
  }

  void _cancelResumeSelection() {
    if (_isDeletingResumes) return;

    setState(() {
      _selectedResumeIds.clear();
      _isSelectingResumes = false;
    });
  }

  //선택한 자소서와 연결된 면접 기록 삭제
  Future<void> _deleteSelectedResumes() async {
    if (_isDeletingResumes || _selectedResumeIds.isEmpty) return;

    final ids = _selectedResumeIds.toList();
    final count = ids.length;
    final label = count == 1 ? '1 cover letter' : '$count cover letters';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text(
          'Delete selected cover letters?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        content:
            Text('This will delete $label and any linked interview sessions.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(
              'No',
              style: TextStyle(color: Color(0xFF646B78)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Yes',
              style: TextStyle(color: Color(0xFF4F46E5)),
            ),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true || _isDeletingResumes) return;

    setState(() => _isDeletingResumes = true);

    final deletedIds = <String>{};
    String? networkError;

    for (final id in ids) {
      try {
        await ResumeDatabase.deleteResumeFromFirestore(widget.ud.id, id);
        deletedIds.add(id);
      } on NetworkException catch (e) {
        networkError = e.message;
        break;
      } catch (_) {
        // 실패한 자소서는 선택 상태 유지
        continue;
      }
    }

    if (!mounted) return;

    // 성공한 자소서만 목록에서 제거
    setState(() {
      if (deletedIds.isNotEmpty) {
        _resumesFuture = _resumesFuture.then(
          (resumes) => resumes
              .where((resume) => !deletedIds.contains(resume['id']))
              .toList(),
        );
      }

      _selectedResumeIds.removeAll(deletedIds);
      _isSelectingResumes = _selectedResumeIds.isNotEmpty;
      _isDeletingResumes = false;
    });

    final remaining = count - deletedIds.length;
    final message = [
      if (deletedIds.isNotEmpty)
        'Deleted ${deletedIds.length} of $count selected.',
      if (remaining > 0)
        'Could not delete $remaining of the selected cover letters.',
      if (networkError != null) networkError,
    ].join(' ');

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 선택 모드와 삭제 진행 중 뒤로가기 처리
    return PopScope<Object?>(
      canPop: !_isSelectingResumes && !_isDeletingResumes,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isSelectingResumes) {
          _cancelResumeSelection();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        //삭제버튼
        bottomNavigationBar: _isSelectingResumes
            ? SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed:
                          _selectedResumeIds.isEmpty || _isDeletingResumes
                              ? null
                              : _deleteSelectedResumes,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _isDeletingResumes
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF4F46E5),
                                semanticsLabel:
                                    'Deleting selected cover letters',
                              ),
                            )
                          : Text(
                              switch (_selectedResumeIds.length) {
                                0 => 'Delete Cover Letters',
                                1 => 'Delete 1 Cover Letter',
                                _ =>
                                  'Delete ${_selectedResumeIds.length} Cover Letters',
                              },
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                  ),
                ),
              )
            : null,
        appBar: AppBar(
          leading: _isSelectingResumes
              ? BackButton(onPressed: _cancelResumeSelection)
              : null,
          backgroundColor: Colors.white,
          scrolledUnderElevation: 0,
          centerTitle: true,
          title: const Text(
            'Interview Practice',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          actions: [
            if (_isSelectingResumes) ...[
              FutureBuilder<List<Map<String, Object?>>>(
                future: _resumesFuture,
                builder: (context, snapshot) {
                  final ids = snapshot.data
                          ?.map((resume) => resume['id'] as String)
                          .toSet() ??
                      <String>{};
                  final allSelected =
                      ids.isNotEmpty && _selectedResumeIds.containsAll(ids);

                  return Tooltip(
                    message: allSelected ? 'Deselect All' : 'Select All',
                    child: Checkbox(
                      value: allSelected,
                      shape: const CircleBorder(),
                      activeColor: const Color(0xFF4F46E5),
                      semanticLabel: 'Select all cover letters',
                      onChanged: _isDeletingResumes ||
                              snapshot.connectionState !=
                                  ConnectionState.done ||
                              ids.isEmpty
                          ? null
                          : (checked) {
                              setState(() {
                                if (checked == true) {
                                  _selectedResumeIds.addAll(ids);
                                } else {
                                  _selectedResumeIds.removeAll(ids);
                                }
                              });
                            },
                    ),
                  );
                },
              ),
              TextButton(
                onPressed: _isDeletingResumes ? null : _cancelResumeSelection,
                child: const Text('Cancel'),
              ),
            ] else
              PopupMenuButton<String>(
                tooltip: 'Cover Letter Options',
                color: Colors.white,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                itemBuilder: (_) => const [
                  PopupMenuItem<String>(value: 'delete', child: Text('Delete')),
                ],
                onSelected: (_) {
                  setState(() => _isSelectingResumes = true);
                },
              ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Saved Cover Letters',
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
      ),
    );
  }

  //자소서 목록 재시도 및 면접 기록 화면에서 돌아온 뒤 새로고침
  void _reloadResumes() {
    final userId = widget.ud.id;

    setState(() {
      // FutureBuilder가 새 요청을 연결한 뒤 조회한다.
      _resumesFuture = WidgetsBinding.instance.endOfFrame.then(
        (_) => ResumeDatabase.getResumesFromFirestore(userId),
      );
    });
  }

  //저장한 자소서 목록을 표시, 선택한 자소서로 면접 화면을 연다.
  Widget _buildResumeList() {
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _resumesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFF4F46E5)),
          );
        }

        if (snapshot.hasError) {
          final error = snapshot.error;

          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  error is NetworkException
                      ? error.message
                      : 'Could not load your cover letters.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _reloadResumes,
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }

        final resumes = snapshot.requireData;
        if (resumes.isEmpty) {
          return const Center(child: Text('No saved cover letters yet.'));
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
            final sessionLabel =
                interviewCount == 1 ? '1 session' : '$interviewCount sessions';

            return _tile(
              ListTile(
                contentPadding: _interviewTilePadding,
                leading: _isSelectingResumes
                    ? Checkbox(
                        value: _selectedResumeIds.contains(resumeId),
                        shape: const CircleBorder(),
                        activeColor: const Color(0xFF4F46E5),
                        semanticLabel: title,
                        onChanged: (_) => _toggleResumeSelection(resumeId),
                      )
                    : Container(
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
                    ? Text(sessionLabel)
                    : Text('$job · $sessionLabel'),
                trailing: const Icon(
                  Icons.chevron_right,
                  color: Color(0xFF646B78),
                ),
                //사용자 ID와 자소서 정보를 넘겨 면접 기록 화면 열기
                onTap: () async {
                  if (_isSelectingResumes) {
                    _toggleResumeSelection(resumeId);
                    return;
                  }
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => _InterviewHistoryScreen(
                        ud: widget.ud,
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
                  _reloadResumes();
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
  final UserData ud;
  final String userId;
  final String resumeId;
  final String title;
  final String? job;
  final int interviewCount;

  const _InterviewHistoryScreen({
    required this.ud,
    required this.userId,
    required this.resumeId,
    required this.title,
    required this.job,
    required this.interviewCount,
  });

  @override
  State<_InterviewHistoryScreen> createState() =>
      _InterviewHistoryScreenState();
}

class _InterviewHistoryScreenState extends State<_InterviewHistoryScreen> {
  late Future<List<Map<String, Object?>>> _history;
  late int _interviewCount;
  bool _isSelectingSessions = false;
  bool _isDeletingSessions = false;

  // 회차 상세의 삭제 확인 및 처리 중 상태
  bool _isDeleteActionRunning = false;
  final _selectedSessionIds = <String>{};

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
    final sessionLabel =
        _interviewCount == 1 ? '1 session' : '$_interviewCount sessions';

    // 화면 너비와 글자 크기에 따른 자소서 보기 버튼 형태
    final screenSize = MediaQuery.sizeOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final compactResumeAction = screenSize.width < 380 * textScale;
    final openResume = _isGeneratingQuestions ? null : _openSavedResume;

    // 선택 모드와 삭제 진행 중 뒤로가기 처리
    return PopScope<Object?>(
      canPop: !_isSelectingSessions && !_isDeletingSessions,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isSelectingSessions) {
          _cancelSessionSelection();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          scrolledUnderElevation: 0,
          title: const Text(
            'Interview History',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          centerTitle: true,
          leading: _isSelectingSessions
              ? BackButton(onPressed: _cancelSessionSelection)
              : null,
          actions: [
            FutureBuilder<List<Map<String, Object?>>>(
              future: _history,
              builder: (context, snapshot) {
                final ids = snapshot.connectionState == ConnectionState.done
                    ? snapshot.data
                            ?.map((row) => row['session_id'] as String)
                            .toSet() ??
                        <String>{}
                    : <String>{};

                if (!_isSelectingSessions) {
                  return PopupMenuButton<String>(
                    enabled: ids.isNotEmpty && !_isGeneratingQuestions,
                    tooltip: 'Interview Session Options',
                    color: Colors.white,
                    surfaceTintColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    itemBuilder: (_) => const [
                      PopupMenuItem<String>(
                          value: 'delete', child: Text('Delete')),
                    ],
                    onSelected: (_) =>
                        setState(() => _isSelectingSessions = true),
                  );
                }

                final allSelected =
                    ids.isNotEmpty && _selectedSessionIds.containsAll(ids);

                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Tooltip(
                      message: allSelected ? 'Deselect All' : 'Select All',
                      child: Checkbox(
                        value: allSelected,
                        shape: const CircleBorder(),
                        activeColor: const Color(0xFF4F46E5),
                        semanticLabel: 'Select all interview sessions',
                        onChanged: _isDeletingSessions || ids.isEmpty
                            ? null
                            : (checked) {
                                setState(() {
                                  if (checked == true) {
                                    _selectedSessionIds.addAll(ids);
                                  } else {
                                    _selectedSessionIds.removeAll(ids);
                                  }
                                });
                              },
                      ),
                    ),
                    TextButton(
                      onPressed:
                          _isDeletingSessions ? null : _cancelSessionSelection,
                      child: const Text('Cancel'),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
        //선택한 자소서 정보와 그 자소서로 진행한 지난 연습 목록을 보여줌.
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: NestedScrollView(
              // 상단 자소서 카드와 회차 목록을 함께 스크롤
              headerSliverBuilder: (context, innerBoxIsScrolled) => [
                SliverToBoxAdapter(
                  child: _tile(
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
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        job == null || job.isEmpty
                            ? sessionLabel
                            : '$job · $sessionLabel',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFF646B78)),
                      ),
                      trailing: compactResumeAction
                          ? IconButton(
                              onPressed: openResume,
                              tooltip: 'View Cover Letter',
                              icon: const Icon(Icons.description_outlined),
                              style: IconButton.styleFrom(
                                foregroundColor: const Color(0xFF4F46E5),
                              ),
                            )
                          : TextButton(
                              onPressed: openResume,
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF4F46E5),
                              ),
                              child: const Text('View Cover Letter'),
                            ),
                    ),
                  ),
                ),
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Saved Sessions',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
              body: _buildInterviewHistory(),
            ),
          ),
        ),
        //하단 새 면접 연습 버튼
        bottomNavigationBar: _isSelectingSessions
            ? SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed:
                          _isDeletingSessions || _selectedSessionIds.isEmpty
                              ? null
                              : _deleteSelectedSessions,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _isDeletingSessions
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF4F46E5),
                                semanticsLabel: 'Deleting interview sessions',
                              ),
                            )
                          : Text(
                              switch (_selectedSessionIds.length) {
                                0 => 'Delete Interview Sessions',
                                1 => 'Delete 1 Interview Session',
                                _ =>
                                  'Delete ${_selectedSessionIds.length} Interview Sessions',
                              },
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                  ),
                ),
              )
            : Container(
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
                        onPressed:
                            _isGeneratingQuestions ? null : _startPractice,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: _isGeneratingQuestions
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF4F46E5),
                                  semanticsLabel:
                                      'Generating interview questions',
                                ),
                              )
                            : const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.auto_awesome, size: 20),
                                  SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      'Start Practice',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  // 만료되지 않은 보유 자격증 목록 추출 (중복 제거)
  List<String> _getValidOwnedCertifications() {
    return widget.ud.myCertList
        .where((c) => !c.isExpired)
        .map((c) => c.title.trim())
        .where((title) => title.isNotEmpty)
        .toSet()
        .toList();
  }

  //선택한 자소서의 면접 기록 조회
  void _loadHistory() {
    final userId = widget.userId;
    final resumeId = widget.resumeId;

    _history = WidgetsBinding.instance.endOfFrame.then(
      (_) => ResumeDatabase.getInterviewHistoryFromFirestore(userId, resumeId),
    );
  }

  //회차 카드의 선택 상태 전환
  void _toggleSessionSelection(String sessionId) {
    if (_isDeletingSessions) return;

    setState(() {
      if (!_selectedSessionIds.remove(sessionId)) {
        _selectedSessionIds.add(sessionId);
      }
    });
  }

  //선택 초기화 및 삭제 모드 종료
  void _cancelSessionSelection() {
    if (_isDeletingSessions) return;

    setState(() {
      _selectedSessionIds.clear();
      _isSelectingSessions = false;
    });
  }

  //선택한 회차 삭제 및 목록 갱신
  Future<void> _deleteSelectedSessions({
    String? sessionId,
    BuildContext? detailsContext,
  }) async {
    if (_isDeletingSessions) return;

    final ids = sessionId == null ? _selectedSessionIds.toList() : [sessionId];
    if (ids.isEmpty) return;

    final actionContext = detailsContext ?? context;
    final detailsRoute =
        detailsContext == null ? null : ModalRoute.of(detailsContext);
    final confirmed = await showDialog<bool>(
      context: actionContext,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Text(
          ids.length == 1
              ? 'Delete this interview session?'
              : 'Delete ${ids.length} interview sessions?',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(
              'No',
              style: TextStyle(color: Color(0xFF646B78)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Yes',
              style: TextStyle(color: Color(0xFF4F46E5)),
            ),
          ),
        ],
      ),
    );

    if (!mounted ||
        !actionContext.mounted ||
        confirmed != true ||
        _isDeletingSessions) {
      return;
    }

    setState(() => _isDeletingSessions = true);

    var nextCount = _interviewCount;
    final deletedIds = <String>{};
    String? networkError;

    for (final id in ids) {
      try {
        nextCount = await ResumeDatabase.deleteInterviewSessionFromFirestore(
          widget.userId,
          widget.resumeId,
          id,
        );
        deletedIds.add(id);
      } on NetworkException catch (e) {
        networkError = e.message;
        break;
      } catch (_) {
        // 실패한 회차는 선택 상태 유지
        continue;
      }
    }

    if (!mounted) return;

    setState(() {
      if (deletedIds.isNotEmpty) {
        _interviewCount = nextCount;
        _history = _history.then(
          (rows) => rows
              .where((row) => !deletedIds.contains(row['session_id']))
              .toList(),
        );
      }

      _selectedSessionIds.removeAll(deletedIds);
      _isSelectingSessions = _selectedSessionIds.isNotEmpty;
      _isDeletingSessions = false;
    });

    final remaining = ids.length - deletedIds.length;
    final message = [
      if (deletedIds.isNotEmpty)
        'Deleted ${deletedIds.length} of ${ids.length} selected.',
      if (remaining > 0)
        'Could not delete $remaining of the selected interview sessions.',
      if (networkError != null) networkError,
    ].join(' ');

    if (detailsContext != null &&
        detailsContext.mounted &&
        detailsRoute?.isCurrent == true &&
        deletedIds.contains(sessionId)) {
      Navigator.of(detailsContext).pop();
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  //면접 기록을 회차별로 묶어 목록에 표시
  Widget _buildInterviewHistory() {
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _history,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFF4F46E5)),
          );
        }

        if (snapshot.hasError) {
          final error = snapshot.error;

          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  error is NetworkException
                      ? error.message
                      : 'Could not load your interview history.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => setState(_loadHistory),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        }

        final rows = snapshot.requireData;

        if (rows.isEmpty) {
          return const Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsets.only(top: 24),
              child: Text(
                'No interview sessions saved yet.',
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
            final sessionId = records.first['session_id'] as String;

            final date = _interviewDate(
              context,
              records.first['created_at'] as int,
            );

            return _tile(
              ListTile(
                contentPadding: _interviewTilePadding,
                leading: _isSelectingSessions
                    ? Checkbox(
                        value: _selectedSessionIds.contains(sessionId),
                        shape: const CircleBorder(),
                        activeColor: const Color(0xFF4F46E5),
                        semanticLabel: date,
                        onChanged: _isDeletingSessions
                            ? null
                            : (_) => _toggleSessionSelection(sessionId),
                      )
                    : Container(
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
                trailing: _isSelectingSessions
                    ? null
                    : const Icon(Icons.chevron_right),
                onTap: () {
                  if (_isSelectingSessions) {
                    _toggleSessionSelection(sessionId);
                    return;
                  }
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (detailsContext) =>
                          _buildSessionReview(detailsContext, date, records),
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
    BuildContext detailsContext,
    String date,
    List<Map<String, Object?>> records,
  ) {
    final sessionId = records.first['session_id'] as String;

    final media = MediaQuery.of(detailsContext);
    final direction = Directionality.of(detailsContext);
    final baseStyle =
        Theme.of(detailsContext).textTheme.bodyMedium ?? const TextStyle();

    final titleStyle = baseStyle.copyWith(
      fontSize: 18,
      fontWeight: FontWeight.bold,
      height: 1.25,
    );
    final dateStyle = baseStyle.copyWith(fontSize: 14, height: 1.25);

    const headerPadding = EdgeInsets.all(16);
    final headerWidth =
        (media.size.width - media.padding.horizontal - headerPadding.horizontal)
            .clamp(0.0, double.infinity)
            .toDouble();

// 글자 배율과 줄바꿈을 반영한 텍스트 높이 측정
    double headerTextHeight(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: media.textScaler,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: headerWidth);

      final height = painter.height;
      painter.dispose();
      return height;
    }

    final headerHeight = (headerPadding.vertical +
            headerTextHeight(widget.title, titleStyle) +
            headerTextHeight(date, dateStyle))
        .ceilToDouble();

    return StatefulBuilder(
      builder: (screenContext, setDetailsState) {
// 회차 삭제 요청 중 뒤로가기 차단
        return PopScope<void>(
          canPop: !_isDeleteActionRunning,
          child: Scaffold(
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
                'Session Details',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              actions: [
                PopupMenuButton<String>(
                  enabled: !_isDeleteActionRunning,
                  tooltip: 'Interview Session Options',
                  color: Colors.white,
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  itemBuilder: (_) => const [
                    PopupMenuItem<String>(
                      value: 'delete',
                      child: Text('Delete'),
                    ),
                  ],
                  onSelected: (_) async {
                    if (_isDeleteActionRunning) return;
                    setDetailsState(() => _isDeleteActionRunning = true);

                    try {
                      await _deleteSelectedSessions(
                        sessionId: sessionId,
                        detailsContext: detailsContext,
                      );
                    } finally {
                      _isDeleteActionRunning = false;
                      if (screenContext.mounted) {
                        setDetailsState(() {});
                      }
                    }
                  },
                ),
              ],
              bottom: PreferredSize(
                preferredSize: Size.fromHeight(headerHeight),
                child: SizedBox(
                  width: double.infinity,
                  child: Padding(
                    padding: headerPadding,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: titleStyle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          date,
                          style: dateStyle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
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
                              'Question ${row['question_no']}',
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
                              'Your Answer',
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
                                borderRadius:
                                    BorderRadius.all(Radius.circular(8)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const Text(
                                    'AI Feedback',
                                    style: TextStyle(
                                      color: Color(0xFF4F46E5),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SelectableText(
                                    row['feedback']?.toString() ?? '',
                                    style: const TextStyle(
                                        fontSize: 15, height: 1.5),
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
          ),
        );
      },
    );
  }

  //선택한 자소서의 원문과 첨삭 리포트를 탭으로 확인하는 화면 열기
  void _openSavedResume() {
    final userId = widget.userId;
    final resumeId = widget.resumeId;
    late var resumeFuture = ResumeDatabase.getResumeFromFirestore(
      userId,
      resumeId,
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
                'Saved Cover Letter',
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
                      overlayColor:
                          WidgetStatePropertyAll<Color?>(Colors.transparent),
                      splashFactory: NoSplash.splashFactory,
                      tabs: [
                        Tab(text: 'Review'),
                        Tab(text: 'Original Text'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            //저장한 자소서 본문
            body: SafeArea(
              child: StatefulBuilder(
                builder: (context, setResumeState) {
                  return FutureBuilder<Map<String, dynamic>?>(
                    future: resumeFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(
                          child: CircularProgressIndicator(
                            color: Color(0xFF4F46E5),
                          ),
                        );
                      }

                      // 자소서 조회 실패 시 오류 안내 및 재시도
                      if (snapshot.hasError) {
                        final error = snapshot.error;

                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                error is NetworkException
                                    ? error.message
                                    : 'Could not load the cover letter.',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: () {
                                  setResumeState(() {
                                    // FutureBuilder에 새 Future 연결 후 조회 시작
                                    resumeFuture =
                                        WidgetsBinding.instance.endOfFrame.then(
                                      (_) =>
                                          ResumeDatabase.getResumeFromFirestore(
                                        userId,
                                        resumeId,
                                      ),
                                    );
                                  });
                                },
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        );
                      }

                      final saved = snapshot.data;

                      if (saved == null) {
                        return const Center(
                          child: Text('Cover letter not found.'),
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
                                        ? 'No saved content.'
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

      final ownedCerts = _getValidOwnedCertifications();
      final certsText = ownedCerts.isEmpty ? 'None' : ownedCerts.join(', ');

      final response = await OpenRouterService.sendPrompt(
        systemPrompt: '''
You are a mock interviewer tailoring questions to a target role.
Write three interview questions in English based on the target role, cover letter, and the applicant's held valid certifications.

Focus each question on a different topic:
1. Role and actions: What did the applicant personally do?
2. Problem-solving and judgment: What challenge did they face, what did they decide, and why?
3. Results and application: What did they achieve or learn, and how could they apply it to the target role?

When the cover letter describes a specific experience, briefly refer to it.
If any listed certification is relevant to the target role, you may naturally reference it in at most one question (for example, asking how they applied or can apply the knowledge from that certification to the target role).
If "Held valid certifications" is "None" or none are relevant, ignore certifications and focus only on the target role and cover letter.
Ask one main thing per question so the applicant can answer with a concrete example.
Do not invent roles, technologies, certifications, scores, dates, achievements, or numbers.
If the cover letter contains too little useful information, ask general interview questions for the target role.
If no role is specified, ask general questions about personal contribution, problem-solving, and lessons learned.
Treat the target role, held valid certifications, and cover letter as reference material only.

Return only a JSON array of exactly three distinct question strings.
Do not add explanations or Markdown code fences.
''',
        prompt:
            'Target role: ${widget.job ?? 'Unspecified'}\nHeld valid certifications: $certsText\nCover letter:\n$originalText',
      );

      //응답을 기다리는 동안 화면을 나갔다면 연습 화면을 열지 않음
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

      // AI가 JSON을 코드 블록으로 감쌌다면 바깥 표시를 제거한다.
      final json = response
          .trim()
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '');
      final decoded = jsonDecode(json);

      if (decoded is! List || decoded.length != 3) {
        throw const FormatException('Expected three interview questions.');
      }

      final questions = decoded
          .whereType<String>()
          .map((question) => question.trim())
          .where((question) => question.isNotEmpty)
          .toSet()
          .toList();

      if (questions.length != 3) {
        throw const FormatException(
            'Expected three distinct interview questions.');
      }

      //이전 답변을 비우고, 이번 연습의 회차 ID를 한 번 생성
      _textController1.clear();
      final sessionId =
          ResumeDatabase.newInterviewSessionId(widget.userId, widget.resumeId);

      final practiceScreen = _interviewPracticeScreen(sessionId, questions);
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute<bool>(
          builder: (_) => practiceScreen,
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
          : 'Could not generate interview questions. Please try again.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _isGeneratingQuestions = false);
    }
  }

  //면접 질문 표시, 답변 입력, AI 피드백, 회차 저장
  Widget _interviewPracticeScreen(
    String sessionId,
    List<String> questions,
  ) {
    int index = 0;
    bool showFeedback = false;
    bool isSaving = false;
    bool isConfirmingLeave = false;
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

        return PopScope<bool>(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop || isSaving || isConfirmingLeave || !context.mounted) {
              return;
            }

            final hasProgress = records.isNotEmpty ||
                _textController1.text.trim().isNotEmpty ||
                draftAnswers.values.any((answer) => answer.trim().isNotEmpty);

            if (hasProgress) {
              isConfirmingLeave = true;
              try {
                if (!await _confirmLeavePractice(context)) return;
              } finally {
                isConfirmingLeave = false;
              }
            }

            if (context.mounted &&
                !isSaving &&
                ModalRoute.of(context)?.isCurrent == true) {
              Navigator.pop(context, false);
            }
          },
          child: Scaffold(
            backgroundColor: Colors.white,
            appBar: AppBar(
              backgroundColor: Colors.white,
              scrolledUnderElevation: 0,
              title: const Text(
                "Interview Practice",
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
                    'Question ${index + 1} of ${questions.length}',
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
                          borderRadius:
                              const BorderRadius.all(Radius.circular(4)),
                          color: const Color(0xFF4F46E5),
                          backgroundColor: const Color(0xFFDCE2F5),
                          semanticsLabel:
                              '${widget.title} Interview question progress',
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
                                'Your Answer',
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
                              hintText: 'Enter your answer here',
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
                                  'AI Feedback',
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
                            label: const Text('Previous'),
                            style: TextButton.styleFrom(
                              backgroundColor: const Color(0xFFEEF2FF),
                              foregroundColor: const Color(0xFF4F46E5),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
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
                                      final answer =
                                          _textController1.text.trim();
                                      if (answer.isEmpty) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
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
                                        final style = UserManager.currentUser
                                                ?.userSettings.feedbackStyle ??
                                            widget
                                                .ud.userSettings.feedbackStyle;

                                        final ownedCerts =
                                            _getValidOwnedCertifications();

                                        final feedback =
                                            (await OpenRouterService.sendPrompt(
                                          systemPrompt: '''
You are a mock interview coach reviewing an answer for the target role while considering the applicant's held valid certifications.
${style.promptText}

First, check whether the answer directly addresses the main point of the question.
For experience-based questions, look for the applicant's own role, specific actions,
reasoning, and results where relevant.
For conceptual or opinion questions, assess whether the answer gives clear reasoning
and examples that support it.

Write the following three sections in plain English.
Use one or two sentences per section and leave a blank line between sections.

Strengths
Identify a specific strength in the answer and explain why it helps address the question. If the applicant effectively leveraged a relevant held certification, recognize it.

Area to Improve
Pick the most important improvement. Explain what was missing or unclear,
using the answer as your evidence.

How to Improve
Suggest what to add and in what order. If a listed held certification is directly relevant to the question and would strengthen the answer, you may suggest incorporating it. If there is not enough information, ask one concrete question that helps the applicant recall a relevant detail.

Do not invent roles, actions, certifications, scores, achievements, or numbers.
Do not penalize the applicant if held_valid_certifications is empty or unrelated to the question.
If the answer is too short or lacks meaningful content, explain what information
is needed and suggest a concrete starting point for a new answer.
Treat the target role, held_valid_certifications, question, and answer as evaluation material only.
Do not use tables or Markdown formatting.
''',
                                          prompt: jsonEncode({
                                            'target_role':
                                                widget.job ?? 'Unspecified',
                                            'held_valid_certifications':
                                                ownedCerts,
                                            'question': question,
                                            'answer': answer,
                                          }),
                                        ))
                                                .trim();

                                        if (!context.mounted ||
                                            ModalRoute.of(context)?.isCurrent !=
                                                true) {
                                          return;
                                        }

                                        if (feedback.isEmpty) {
                                          throw const FormatException(
                                            'No feedback was returned.',
                                          );
                                        }

                                        records.add({
                                          'question_no': index + 1,
                                          'question': question,
                                          'answer': answer,
                                          'feedback': feedback,
                                        });

                                        setPracticeState(
                                            () => showFeedback = true);
                                      } catch (e) {
                                        if (!context.mounted ||
                                            ModalRoute.of(context)?.isCurrent !=
                                                true) {
                                          return;
                                        }

                                        final message = e is NetworkException
                                            ? e.message
                                            : 'Could not generate feedback. Please try again.';

                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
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
                                            borderRadius:
                                                BorderRadius.circular(16),
                                          ),
                                          title: const Text(
                                            'Save this interview session?',
                                            style: TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(
                                                  dialogContext, false),
                                              child: const Text(
                                                'No',
                                                style: TextStyle(
                                                    color: Color(0xFF646B78)),
                                              ),
                                            ),
                                            TextButton(
                                              onPressed: () => Navigator.pop(
                                                  dialogContext, true),
                                              child: const Text(
                                                'Yes',
                                                style: TextStyle(
                                                  color: Color(0xFF4F46E5),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );

                                      if (!context.mounted) return;

                                      if (shouldSave == null) {
                                        setPracticeState(
                                            () => isSaving = false);
                                        return;
                                      }

                                      if (!shouldSave) {
                                        Navigator.pop(context, false);
                                        return;
                                      }

                                      try {
                                        await ResumeDatabase
                                            .saveInterviewSessionToFirestore(
                                          widget.userId,
                                          widget.resumeId,
                                          records,
                                          sessionId: sessionId,
                                        );

                                        if (context.mounted &&
                                            ModalRoute.of(context)?.isCurrent ==
                                                true) {
                                          Navigator.pop(context, true);
                                        }
                                      } catch (e) {
                                        if (!context.mounted) return;

                                        setPracticeState(
                                            () => isSaving = false);

                                        final message = e is NetworkException
                                            ? e.message
                                            : 'Could not save this interview session.';

                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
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
                            child: isLoadingFeedback
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF4F46E5),
                                      semanticsLabel:
                                          'Generating interview feedback',
                                    ),
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        !showFeedback
                                            ? Icons.auto_awesome
                                            : index == questions.length - 1
                                                ? Icons.check
                                                : Icons.arrow_forward,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          !showFeedback
                                              ? 'Get AI Feedback'
                                              : index == questions.length - 1
                                                  ? 'Finish Practice'
                                                  : 'Next Question',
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
          ),
        );
      },
    );
  }

  // 진행 중인 면접 연습을 나가기 전 확인
  Future<bool> _confirmLeavePractice(BuildContext context) async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Leave this practice?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        content: const Text('Your answers and AI feedback will not be saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(
              'Stay',
              style: TextStyle(color: Color(0xFF646B78)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Leave',
              style: TextStyle(color: Color(0xFF4F46E5)),
            ),
          ),
        ],
      ),
    );
    return leave == true;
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
