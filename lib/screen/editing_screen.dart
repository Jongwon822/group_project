import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/open_router.dart';
import 'package:group_project/data/job_presets.dart';
import 'package:group_project/data/resume_database.dart';
import 'package:group_project/data/network.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

/*
자소서 첨삭 화면 구조

1. 화면 초기화와 자원 해제

2. 자소서 작성과 AI 첨삭 요청
   _askToContinueDraft() — 초안 이어 쓰기 확인
   resetAll() — 작성칸 및 첨삭 결과 초기화
   _requestReview() — AI첨삭 요청

3. 첨삭 결과 확인과 저장
   _editResult() — 첨삭 리포트, 원문 탭 표시
   _copyReview() — 첨삭 리포트 복사
   _saveResume() — 이름 확인 후 원문 및 첨삭 결과 저장

4. 저장한 자소서 관리
   _openSavedResumes() — 자소서 목록 조회, 불러오기, 삭제

5. 공통으로 사용할 확인창 및 안내
   _confirmResumeAction() — 이어 쓰기, 불러오기, 삭제 확인
   _showSnackBar() — 화면 하단에 성공, 실패 메시지 표시
*/

//DB 처리·직군 선택·화면 이동·초안 이어 쓰기·자소서 조회, 오류 처리 및 전반적인 코드와 세부적인 디자인 AI 활용

class EditingScreen extends StatefulWidget {
  final UserData ud; //로그인한 사용자의 초안과 첨삭 설정
  const EditingScreen({super.key, required this.ud});

  @override
  State<EditingScreen> createState() => _EditingScreenState();
}

class _EditingScreenState extends State<EditingScreen> {

  //자소서 작성칸과 첨삭 결과(입력, 출력)
  final TextEditingController _textController1 = TextEditingController();
  final TextEditingController _textController2 = TextEditingController();

  //지원 직무 선택
  late final List<String> _itemList;
  String? _selectedJob;

  //첨삭 요청, 저장 상태
  bool _isReviewLoading = false;
  bool _isSavingResume = false;

  //첨삭 요청 중 작성칸이 초기화됐는지 확인
  int _resetCount = 0;

  //지원 직무 초기화와 초안 확인
  @override
  void initState() {
    super.initState();

    final user = widget.ud;
    _itemList = user.userSettings.jobs;
    _selectedJob = _itemList.contains(user.draftJob)
        ? user.draftJob
        : (_itemList.isEmpty ? null : _itemList.first);

    //작성 중인 자소서와 첨삭 결과를 앱 실행 중에 임시 보관
    _textController1.addListener(() {
      user.draftEssay = _textController1.text;
    });
    _textController2.addListener(() {
      user.draftResult = _textController2.text;
    });

    //작성 중인 초안이 없으면 이전 첨삭 결과만 복원
    if (user.draftEssay.trim().isEmpty) {
      _textController2.text = user.draftResult;
      return;
    }

    //화면이 처음 그려진 뒤 초안 이어 쓰기 확인창 표시
    WidgetsBinding.instance.addPostFrameCallback((_) {
      //현재 화면이 열려 있을 때만 확인창 표시
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _askToContinueDraft();
      }
    });
  }

  // 사용이 끝난 컨트롤러는 dispose()
  @override
  void dispose() {
    _textController1.dispose();
    _textController2.dispose();
    super.dispose();
  }

  //자소서 작성 화면
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        scrolledUnderElevation: 0,
        leading: IconButton(
            onPressed: () {
              Navigator.pop(context);
            },
            icon: const Icon(
              Icons.arrow_back,
              size: 30,
            )),
        title: const Text(
          "자소서 첨삭",
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        actions: [
          if (_textController2.text.trim().isNotEmpty)
            TextButton(
              onPressed: _isReviewLoading
                  ? null
                  : () {
                FocusManager.instance.primaryFocus?.unfocus();
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(builder: _editResult),
                );
              },
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF646B78),
              ),
              child: const Text('이전 결과 보기'),
            ),
          IconButton(
            onPressed: _isReviewLoading ? null : _openSavedResumes,
            tooltip: '저장한 자소서 목록',
            icon: Transform.translate(
              offset: const Offset(-4, 0),
              child: const Icon(Icons.bookmark_outline),
            ),
            style: IconButton.styleFrom(
              foregroundColor: const Color(0xFF4F46E5),
              backgroundColor: Colors.transparent,
              hoverColor: Colors.transparent,
            ),
          ),
        ],
      ),
      //첨삭 화면 본문 — 지원 직무 선택과 자기소개서 작성
      body: LayoutBuilder(
        //입력칸 높이 자동 조절
        builder: (context, c) {
          return SingleChildScrollView(
            child: SizedBox(
              height: c.maxHeight < 280 ? 280 : c.maxHeight,
              //칸 일정 이상 작아지면 더이상 안작아지고 스크롤
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(
                          color: const Color(0xFFE5E7EE),
                          width: 1,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          //지원 직무 카드 왼쪽에 아이콘을 표시
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              resumeJobIcon(_selectedJob),
                              color: const Color(0xFF4F46E5),
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            "지원 직무",
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: _itemList.isEmpty
                                  ? const Text(
                                '설정에서 관심 직군을 추가해 주세요',
                                textAlign: TextAlign.right,
                                style: TextStyle(color: Colors.grey),
                              )
                                  : PopupMenuButton<String>(
                                tooltip: '지원 직무 선택',
                                color: Colors.white,
                                surfaceTintColor: Colors.transparent,
                                elevation: 3,
                                position: PopupMenuPosition.under,
                                constraints: const BoxConstraints.tightFor(width: 135),
                                offset: const Offset(0, 6),
                                shape: const RoundedRectangleBorder(
                                  borderRadius: BorderRadius.all(Radius.circular(12)),
                                  side: BorderSide(color: Color(0xFFE5E7EE)),
                                ),
                                onSelected: (job) {
                                  setState(() {
                                    _selectedJob = job;
                                  });
                                  widget.ud.draftJob = job;
                                },
                                itemBuilder: (context) => [
                                  for (final job in _itemList)
                                    PopupMenuItem<String>(
                                      value: job,
                                      height: 44,
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              job,
                                              style: TextStyle(
                                                fontSize: 14,
                                                color: job == _selectedJob
                                                    ? const Color(0xFF4F46E5)
                                                    : const Color(0xFF17181C),
                                                fontWeight: job == _selectedJob
                                                    ? FontWeight.w600
                                                    : FontWeight.w400,
                                              ),
                                            ),
                                          ),
                                          if (job == _selectedJob) ...[
                                            const SizedBox(width: 8),
                                            const Icon(Icons.check, color: Color(0xFF4F46E5), size: 16),
                                          ],
                                        ],
                                      ),
                                    ),
                                ],
                                child: Container(
                                  width: 135,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEEF2FF),
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          _selectedJob ?? '직무 선택',
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFF4F46E5),
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.keyboard_arrow_down,
                                        color: Color(0xFF4F46E5),
                                        size: 18,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    //제목, 초기화 버튼, 입력칸을 한 카드에 표시한다.
                    Expanded(
                      child: Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(
                            color: const Color(0xFFE3E7ED),
                            width: 1,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        const Text(
                                          '자기소개서 작성',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        // 현재 입력한 글자 수를 제목 옆에 표시한다.
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF0F1F4),
                                            borderRadius: BorderRadius.circular(20),
                                          ),
                                          child: Text(
                                            '${_textController1.text.characters.length}자',
                                            style: const TextStyle(
                                              color: Color(0xFF646B78),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: resetAll,
                                    icon: const Icon(Icons.refresh, size: 16),
                                    label: const Text('초기화'),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF667085),
                                      textStyle: const TextStyle(fontSize: 14),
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
                            Expanded(
                              child: TextField(
                                controller: _textController1,
                                onChanged: (_) => setState(() {}),
                                maxLength: 5000,
                                maxLines: null,
                                expands: true,
                                keyboardType: TextInputType.multiline,
                                textAlignVertical: TextAlignVertical.top,
                                style: const TextStyle(
                                  color: Color(0xFF17181C),
                                  fontSize: 16,
                                  height: 1.5,
                                  letterSpacing: 0,
                                ),
                                decoration: const InputDecoration(
                                  hintText: '자소서 문항과 내용을 자유롭게 붙여넣어 주세요. (최대 5000자)',
                                  hintStyle: TextStyle(
                                    color: Color(0xFF7D8798),
                                    fontSize: 16,
                                    letterSpacing: 0,
                                  ),
                                  contentPadding: EdgeInsets.all(16),
                                  border: InputBorder.none,
                                  counterText: '',
                                ),
                              ),
                            ),
                            // 입력칸이 비어 있을 때만 안내 박스를 보여준다.
                            if (_textController1.text.isEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                                // 아래 안내 박스 코드는 그대로
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF6F7FA),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(
                                        Icons.lightbulb,
                                        color: Color(0xFF4F46E5),
                                        size: 16,
                                      ),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '문항 제목을 함께 적으면 더 정확한 첨삭을 받을 수 있어요.',
                                          style: TextStyle(
                                            color: Color(0xFF646B78),
                                            fontSize: 12,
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
                  ],
                ),
              ),
            ),
          );
        },
      ),
      //하단 AI첨삭 버튼 — 요청 중 버튼 비활성화, 로딩 표시
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(
            top: BorderSide(color: Color(0xFFE5E7EE)),
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _isReviewLoading ? null : _requestReview,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size(0, 54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isReviewLoading
                        ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF4F46E5),
                        semanticsLabel: 'AI 첨삭 중',
                      ),
                    )
                        : const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome, size: 20),
                        SizedBox(width: 8),
                        Text(
                          'AI 첨삭 시작하기',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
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
    );
  }

  //초안 이어 쓰기 확인
  Future<void> _askToContinueDraft() async {
    final continueDraft = await _confirmResumeAction(
      context,
      title: '이어서 작성할까요?',
      message: '이전에 작성하던 자소서가 있어요. No를 누르면 이전 초안이 지워져요.',
      barrierDismissible: false,
    );

    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

    if (continueDraft == null) {
      Navigator.of(context).pop();
      return;
    }

    if (!continueDraft) {
      resetAll();
      return;
    }

    setState(() {
      _textController1.text = widget.ud.draftEssay;
      _textController2.text = widget.ud.draftResult;
    });
  }

  //작성칸과 첨삭 결과 초기화
  void resetAll() {
    _resetCount++;
    widget.ud.draftEssay = '';
    widget.ud.draftResult = '';
    _textController1.clear();
    _textController2.clear();

    // 첨삭 결과를 비울 때 그 결과에 연결된 원문과 직무도 비운다.
    widget.ud.draftResultEssay = null;
    widget.ud.draftResultJob = null;

    final defaultJob = _itemList.isEmpty ? null : _itemList.first;
    widget.ud.draftJob = defaultJob ?? '';

    setState(() {
      _selectedJob = defaultJob;
    });
  }

  // ------ AI 코드 사용 ------
  //현재 원문과 지원 직무로 AI 첨삭 요청
  Future<void> _requestReview() async {
    final essay = _textController1.text.trim();
    if (essay.isEmpty) {
      _showSnackBar('자소서 내용을 먼저 입력해 주세요.');
      return;
    }

    final job = _selectedJob; //db용
    final resetCount = _resetCount; //로딩과정에서 초기화해 _resetCount 변경시 결과창 안열림

    setState(() => _isReviewLoading = true);

    try {
      final stylePrompt = widget.ud.userSettings.feedbackStyle.promptText;

      final result = await OpenRouterService.sendPrompt(
        systemPrompt: '''
당신은 지원 직무에 맞춰 자기소개서를 검토하는 첨삭 코치입니다.
$stylePrompt

- 문항이 있으면 답변이 문항에 직접 답하는지 먼저 확인해 주세요.
- 지원자의 역할, 구체적인 행동, 결과가 드러나는지 살펴보고 지원 직무와 연결해 주세요.
- 개선할 부분은 원문 문장을 짧게 인용하고, 문제점과 수정 방향을 함께 알려 주세요. 중요한 순서로 최대 3개만 골라 주세요.
- 수정 예시는 원문에서 확인되는 사실만 사용하고, 작성자의 말투와 의도를 최대한 살려 주세요. 없는 경험, 성과, 수치는 만들지 마세요.
- 내용이 너무 짧아 평가하기 어렵다면, 보완에 필요한 정보를 구체적인 질문으로 알려 주세요.

아래 형식으로 한국어 일반 텍스트를 출력해 주세요. 표와 마크다운 기호는 사용하지 마세요.

잘된 점
우선 고칠 부분
수정 예시
''',
        prompt: '지원 직무: ${job ?? '미지정'}\n\n[자기소개서 내용]\n$essay',
      );

      //_resetCount확인
      if (!mounted || resetCount != _resetCount) {
        return;
      }

      // 이전 결과 보기에서 저장할 때도 이 결과에 맞는 원문과 직무를 사용
      widget.ud.draftResultEssay = essay;
      widget.ud.draftResultJob = job;

      _textController2.text = result; // 리스너를 통해 draftResult에도 자동 저장됨

      FocusManager.instance.primaryFocus?.unfocus();
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: _editResult),
      );
    } on NetworkException catch (e) {
      _showSnackBar(e.message);
    } catch (e) {
      _showSnackBar('첨삭 요청 중 오류가 발생했습니다. 다시 시도해 주세요.');
    } finally {
      if (mounted) {
        setState(() => _isReviewLoading = false);
      }
    }
  }

  //첨삭결과화면
  Widget _editResult(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        scrolledUnderElevation: 0,
        title: const Text(
          'AI 첨삭 결과',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      //첨삭결과 화면 본문 — 첨삭 리포트와 작성한 원문 탭 전환
      body: DefaultTabController(
        length: 2,
        animationDuration: const Duration(milliseconds: 150),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFE5E7EE)),
                  ),
                ),
                child: const TabBar(
                  //이펙트없애기
                  overlayColor: WidgetStatePropertyAll<Color?>(Colors.transparent),
                  splashFactory: NoSplash.splashFactory,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  labelColor: Colors.white,
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicator: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.all(Radius.circular(24)),
                  ),
                  tabs: [
                    Tab(text: '첨삭 리포트'),
                    Tab(text: '작성한 원문'),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: Colors.grey.shade200),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: TabBarView(
                      children: [
                        //기존 첨삭 결과를 첫 번째 탭에 표시한다.
                        TextField(
                          controller: _textController2,
                          maxLines: null,
                          expands: true,
                          readOnly: true,
                          textAlignVertical: TextAlignVertical.top,
                          decoration: const InputDecoration(
                            hintText: '결과 출력',
                            border: InputBorder.none,
                            contentPadding: EdgeInsets.all(16),
                          ),
                        ),

                        //이 첨삭 결과를 만들 때 사용한 원문을 보여준다.
                        SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: SelectableText(
                            widget.ud.draftResultEssay ??
                                '이 첨삭 결과에 저장된 원문이 없어요.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      //첨삭결과 화면 하단 — 리포트 복사, 자소서 저장 버튼
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(
            top: BorderSide(color: Colors.grey.shade200), // 본문과 하단 영역의 구분선
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                IconButton(
                  onPressed: _copyReview,
                  tooltip: '첨삭 리포트 복사',
                  icon: const Icon(Icons.copy_outlined),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFEEF2FF),
                    foregroundColor: const Color(0xFF4F46E5),
                    fixedSize: const Size(54, 54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: ElevatedButton.icon(
                      onPressed: () => _saveResume(context),
                      icon: const Icon(Icons.bookmark, size: 18),
                      label: const Text('자소서 저장하기'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        textStyle: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  //AI 첨삭 리포트 전체를 클립보드에 복사
  Future<void> _copyReview() async {
    final report = _textController2.text;
    if (report.trim().isEmpty) return;

    try {
      await Clipboard.setData(ClipboardData(text: report));
      _showSnackBar('첨삭 리포트를 복사했어요.');
    } catch (_) {
      _showSnackBar('첨삭 리포트를 복사하지 못했어요.');
    }
  }

  //저장하기 버튼 눌렀을 시 — 제목 입력, 빈 이름 검사
  Future<void> _saveResume(BuildContext resultContext) async {
    final resultRoute = ModalRoute.of(resultContext);
    if (_isSavingResume || resultRoute?.isCurrent != true) return;

    final report = _textController2.text;
    final content = report.trim();
    if (content.isEmpty) {
      _showSnackBar('저장할 자소서 내용을 먼저 입력해 주세요.');
      return;
    }

    // 저장 창을 띄우기 전에 현재 결과와 짝이 되는 원문과 직무를 읽어 둔다.
    final originalText = widget.ud.draftResultEssay;
    final job = widget.ud.draftResultJob;

    //원문 정보가 없ㅅㅅ으면 첨삭 재요청
    if (originalText == null) {
      _showSnackBar('원문을 함께 저장하려면 첨삭을 다시 요청해 주세요.');
      return;
    }

    String inputName = '';
    String? nameError; // 이름이 비었을 때 입력칸 아래에 보여 줄 안내

    final String? resumeName = await showDialog<String>(
      context: resultContext,
      builder: (dialogContext) {
        // StatefulBuilder: 창 안에서 nameError가 바뀌면 다시 그리기
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Text(
                'Save Cover Letter',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              content: TextField(
                autofocus: true,
                maxLength: 40,
                onChanged: (value) {
                  inputName = value;
                  // 다시 입력하기 시작하면 안내 지우기
                  if (nameError != null) {
                    setDialogState(() => nameError = null);
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Enter a name for this cover letter',
                  hintStyle: const TextStyle(color: Colors.grey, fontSize: 14),
                  errorText: nameError,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFE5E7EE)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(
                      color: Color(0xFF667085),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    final trimmed = inputName.trim();
                    if (trimmed.isEmpty) {
                      setDialogState(() => nameError = 'Please enter a name.');
                      return;
                    }
                    Navigator.pop(dialogContext, trimmed);
                  },
                  child: const Text(
                    'Yes',
                    style: TextStyle(color: Color(0xFF4F46E5)),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text(
                    'No',
                    style: TextStyle(color: Color(0xFF646B78)),
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    // 취소를 눌렀거나 이름을 입력하지 않은 경우 종료
    if (!mounted ||
        !resultContext.mounted ||
        resumeName == null ||
        resumeName.isEmpty) {
      return;
    }

    _isSavingResume = true;

    //Firestore에 자소서 저장 — 성공 시 초안 정리와 화면 닫기, 실패 시 오류 안내
    try {
      final isOverwrite = await ResumeDatabase.saveResumeToFirestore(
        userId: widget.ud.id,
        title: resumeName,
        job: job,
        originalText: originalText,
        editedText: content,
      );
      if (!mounted) return;

      // 저장한 결과가 여전히 현재 결과일 때만 화면에서 정리한다.
      if (_textController2.text == report &&
          widget.ud.draftResultEssay == originalText &&
          widget.ud.draftResultJob == job) {
        setState(() {
          // 이전 결과를 저장하더라도 새로 작성하던 초안은 보존한다.
          if (_textController1.text.trim() == originalText &&
              _selectedJob == job) {
            _textController1.clear();
          }

          _textController2.clear();
          widget.ud.draftResultEssay = null;
          widget.ud.draftResultJob = null;
        });
      }

      // 저장을 시작했던 결과 화면이 아직 열려 있을 때만 닫는다.
      if (resultContext.mounted && resultRoute?.isCurrent == true) {
        Navigator.of(resultContext).pop();
      }

      _showSnackBar(
        isOverwrite
            ? "'$resumeName' 자소서를 덮어썼습니다."
            : "'$resumeName' 자소서가 저장되었습니다.",
      );
    } on NetworkException catch (e) {
      _showSnackBar(e.message);
    } catch (_) {
      _showSnackBar('자소서를 저장하지 못했습니다. 다시 시도해 주세요.');
    } finally {
      _isSavingResume = false;
    }
  }

  //저장한 자소서 불러오기와 여러 건 삭제
  Future<void> _openSavedResumes() async {
    FocusManager.instance.primaryFocus?.unfocus();

    late final future = ResumeDatabase.getResumesFromFirestore(
      widget.ud.id,
      includeContent: true,
    );
    final selectedIds = <String>{};
    final deletedIds = <String>{};
    var isSelecting = false;
    var isDeleting = false;

    final selected = await Navigator.of(context).push<Map<String, Object?>>(
      MaterialPageRoute<Map<String, Object?>>(
        builder: (_) => StatefulBuilder(
          builder: (listContext, setListState) {
            Future<void> deleteSelected() async {
              if (selectedIds.isEmpty || isDeleting) return;

              final ids = selectedIds.toList();
              final confirmed = await _confirmResumeAction(
                listContext,
                title: '선택한 자소서를 삭제할까요?',
                message: '자소서 ${ids.length}개와 연결된 면접 기록을 함께 삭제해요.',
              );
              if (!listContext.mounted || confirmed != true || isDeleting) {
                return;
              }

              setListState(() => isDeleting = true);
              final completedIds = <String>{};
              String? networkError;

              //삭제에 성공한 자소서만 목록과 선택에서 제거
              for (final id in ids) {
                try {
                  await ResumeDatabase.deleteResumeFromFirestore(
                    widget.ud.id,
                    id,
                  );
                  completedIds.add(id);
                } on NetworkException catch (e) {
                  networkError = e.message;
                  break;
                } catch (_) {
                  continue;
                }
              }

              if (!listContext.mounted) return;

              setListState(() {
                deletedIds.addAll(completedIds);
                selectedIds.removeAll(completedIds);
                isDeleting = false;
                isSelecting = selectedIds.isNotEmpty;
              });

              final remaining = ids.length - completedIds.length;
              final message = [
                if (completedIds.isNotEmpty)
                  '자소서 ${completedIds.length}개를 삭제했어요.',
                if (remaining > 0)
                  '선택한 자소서 중 $remaining개를 삭제하지 못했어요.',
                if (networkError != null) networkError,
              ].join(' ');
              _showSnackBar(message);
            }

            return PopScope(
              canPop: !isDeleting,
              child: FutureBuilder<List<Map<String, Object?>>>(
                future: future,
                builder: (context, snapshot) {
                  final visibleResumes = snapshot.data
                      ?.where((resume) => !deletedIds.contains(resume['id']))
                      .toList();

                  final Widget body;
                  if (snapshot.hasError) {
                    final error = snapshot.error;
                    body = Center(
                      child: Text(
                        error is NetworkException
                            ? error.message
                            : '저장한 자소서를 불러오지 못했어요.',
                        textAlign: TextAlign.center,
                      ),
                    );
                  } else if (visibleResumes == null) {
                    body = const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF4F46E5),
                      ),
                    );
                  } else if (visibleResumes.isEmpty) {
                    body = const Center(
                      child: Text('아직 저장한 자소서가 없어요.'),
                    );
                  } else {
                    //저장 자소서 카드 목록
                    body = ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: visibleResumes.length,
                      itemBuilder: (context, index) {
                        final resume = visibleResumes[index];
                        final id = resume['id'] as String;
                        final title =
                            resume['title'] as String? ?? '제목 없는 자소서';
                        final job = resume['job'] as String?;
                        final savedAt = resume['created_at'] as int?;
                        final subtitle = [
                          if (job != null && job.trim().isNotEmpty) job,
                          if (savedAt != null)
                            MaterialLocalizations.of(context).formatShortDate(
                              DateTime.fromMillisecondsSinceEpoch(savedAt),
                            ),
                        ].join(' · ');

                        void toggleSelection() {
                          setListState(() {
                            if (!selectedIds.remove(id)) {
                              selectedIds.add(id);
                            }
                          });
                        }

                        return Card(
                          color: Colors.white,
                          elevation: 0,
                          margin: const EdgeInsets.only(bottom: 8),
                          shape: RoundedRectangleBorder(
                            side: const BorderSide(color: Color(0xFFE5E7EE)),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            leading: isSelecting
                                ? Checkbox(
                              value: selectedIds.contains(id),
                              shape: const CircleBorder(),
                              activeColor: const Color(0xFF4F46E5),
                              semanticLabel: title,
                              onChanged: isDeleting
                                  ? null
                                  : (_) => toggleSelection(),
                            )
                                : Container(
                              padding: const EdgeInsets.all(8),
                              decoration: const BoxDecoration(
                                color: Color(0xFFEEF2FF),
                                borderRadius: BorderRadius.all(
                                  Radius.circular(8),
                                ),
                              ),
                              child: Icon(
                                resumeJobIcon(job),
                                color: const Color(0xFF4F46E5),
                              ),
                            ),
                            title: Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: subtitle.isEmpty
                                ? null
                                : Text(
                              subtitle,
                              style: const TextStyle(
                                color: Color(0xFF646B78),
                              ),
                            ),
                            trailing: isSelecting
                                ? null
                                : const Icon(
                              Icons.chevron_right,
                              color: Color(0xFF646B78),
                            ),
                            onTap: isDeleting
                                ? null
                                : isSelecting
                                ? toggleSelection
                                : () => Navigator.of(context).pop(resume),
                          ),
                        );
                      },
                    );
                  }

                  return Scaffold(
                    backgroundColor: Colors.white,
                    appBar: AppBar(
                      backgroundColor: Colors.white,
                      scrolledUnderElevation: 0,
                      centerTitle: true,
                      title: Text(
                        isSelecting
                            ? '${selectedIds.length}개 선택'
                            : '저장한 자소서',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      actions: [
                        if (isSelecting)
                          TextButton(
                            onPressed: isDeleting
                                ? null
                                : () => setListState(() {
                              selectedIds.clear();
                              isSelecting = false;
                            }),
                            child: const Text('취소'),
                          )
                        else
                          Theme(
                            data: Theme.of(context).copyWith(
                              hoverColor: Colors.transparent,
                              highlightColor: Colors.transparent,
                            ),
                            child: PopupMenuButton<String>(
                              enabled: visibleResumes?.isNotEmpty == true,
                              tooltip: '자소서 옵션',
                              icon: const Icon(
                                Icons.more_vert,
                                color: Color(0xFF646B78),
                              ),
                              color: Colors.white,
                              surfaceTintColor: Colors.transparent,
                              clipBehavior: Clip.antiAlias,
                              elevation: 3,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              itemBuilder: (_) => const [
                                PopupMenuItem<String>(
                                  value: 'delete',
                                  child: Text('삭제'),
                                ),
                              ],
                              onSelected: (_) =>
                                  setListState(() => isSelecting = true),
                            ),
                          ),
                      ],
                    ),
                    body: SafeArea(child: body),
                    bottomNavigationBar: isSelecting
                        ? SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: ElevatedButton(
                            onPressed: selectedIds.isEmpty || isDeleting ? null : deleteSelected,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4F46E5),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: isDeleting
                                ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                color: Color(0xFF4F46E5),
                                strokeWidth: 2,
                                semanticsLabel: '자소서 삭제 중',
                              ),
                            )
                                : Text(
                              '${selectedIds.length}개 삭제',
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
                  );
                },
              ),
            );
          },
        ),
      ),
    );

    if (!mounted || selected == null) return;

    //저장된 원문 확인
    final original = selected['original_text'] as String?;
    if (original == null || original.trim().isEmpty) {
      _showSnackBar('저장된 원문이 없어요.');
      return;
    }

    //저장된 직무와 첨삭 결과 읽기
    final savedJob = selected['job'] as String?;
    final nextJob = _itemList.contains(savedJob) ? savedJob : _selectedJob;
    final savedReview = (selected['edited_text'] as String? ?? '').trim();

    //원문·직무·첨삭 결과가 모두 같으면 종료
    if (_textController1.text == original &&
        _selectedJob == nextJob &&
        _textController2.text == savedReview) {
      return;
    }

    //작성 중인 글이나 첨삭 결과가 있으면 덮어쓰기 확인
    if (_textController1.text.trim().isNotEmpty ||
        _textController2.text.trim().isNotEmpty) {
      final shouldReplace = await _confirmResumeAction(
        context,
        title: '저장한 자소서를 불러올까요?',
        message: savedReview.isEmpty
            ? '작성칸이 저장된 원문으로 바뀌고, 현재 첨삭 결과는 비워져요.'
            : '작성칸과 첨삭 결과를 저장한 자소서의 내용으로 바꿔요.',
      );
      if (!mounted || shouldReplace != true) return;
    }

    setState(() {
      //불러온 원문과 선택 직무를 작성 화면에 반영
      _selectedJob = nextJob;
      widget.ud.draftJob = nextJob ?? '';
      widget.ud.draftEssay = original;
      _textController1.text = original;

      //첨삭 결과와 그 결과에 사용한 원문·직무 연결
      widget.ud.draftResultEssay = savedReview.isEmpty ? null : original;
      widget.ud.draftResultJob = savedReview.isEmpty ? null : savedJob;
      _textController2.text = savedReview;
    });
  }

  //불러오기와 삭제에 사용하는 Yes/No 확인창
  Future<bool?> _confirmResumeAction(
      BuildContext context, {
        required String title,
        required String message,
        bool barrierDismissible = true,
      }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.black,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          message,
          style: const TextStyle(
            color: Colors.black,
            fontSize: 14,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Yes',
              style: TextStyle(color: Color(0xFF4F46E5)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(
              'No',
              style: TextStyle(color: Color(0xFF646B78)),
            ),
          ),
        ],
      ),
    );
  }

  // ------ AI 코드 사용 ------
  //화면 하단에 안내 메시지 표시
  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}
