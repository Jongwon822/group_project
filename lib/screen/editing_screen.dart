import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/open_router.dart';
import 'package:group_project/data/job_presets.dart';

import 'package:group_project/data/resume_database.dart';
import 'package:group_project/data/network.dart';
//복사기능
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
/* 임시로 만든 open_router로 AI사용하게 만들어놨음
디자인 및 세부사항은 수정해줄것 -> 해봄

자소서 입력과 첨삭결과 출력 모두 글씨크기에 비해 칸이 너무 작음
애초에 홈화면처럼 스크롤뷰로 묶거나 입력과 출력의 페이지를 다르게 하는 방식이 필요해 보임 -> 두페이지로 나눔

자소서 첨삭할 때 입력할 프롬프트도 정해놔야할듯 -> 이건나중에

자소서 삭제 기능도 넣어야 할 듯 -> db먼저 구현하고함
위치는 설정?

저장 눌렀을때 자소서 입력창으로 복귀, 내용 자동 초기화 - 이때 저장 전에 입력창에서 내용 수정한 흔적이 있으면 자소서 저장해도 내용 유지

*/

//db관련기능, 직군선택, 창 넘어가는 구조 AI활용

class EditingScreen extends StatefulWidget {
  final UserData ud; // 나중에 AI 답변 출력할 때 프롬프트에 사용할 세팅 값을 ud로 가져오는 방식으로 만들어줘
  const EditingScreen({super.key, required this.ud});

  @override
  State<EditingScreen> createState() => _EditingScreenState();
}

class _EditingScreenState extends State<EditingScreen> {
  final TextEditingController _textController1 = TextEditingController(); // 입력
  late final List<String> _itemList;
  String? _selectedJob;

  final TextEditingController _textController2 = TextEditingController(); // 출력

  bool _isReviewLoading = false; // 첨삭 로딩 상태

  int _resetCount = 0; //첨삭요청 로딩중 초기화 시 결과창 등장 방지

  //임시저장
  @override
  void initState() {
    super.initState();

    final user = widget.ud;
    _itemList = user.userSettings.jobs;
    _selectedJob = _itemList.contains(user.draftJob)
        ? user.draftJob
        : (_itemList.isEmpty ? null : _itemList.first);

    _textController1.addListener(() {
      user.draftEssay = _textController1.text;
    });
    _textController2.addListener(() {
      user.draftResult = _textController2.text;
    });

    if (user.draftEssay.trim().isEmpty) {
      _textController2.text = user.draftResult;
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _askToContinueDraft();
      }
    });
  }

  Future<void> _askToContinueDraft() async {
    final continueDraft = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text(
          '이어서 작성할까요?',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: const Text(
          '이전에 작성하던 자소서가 있어요. No를 누르면 이전 초안이 지워져요.',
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

    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;

    if (continueDraft == null) {
      Navigator.of(context).pop();
      return;
    }

    if (!continueDraft) {
      widget.ud.draftEssay = '';
      widget.ud.draftResult = '';
      resetAll();
      return;
    }

    setState(() {
      _textController1.text = widget.ud.draftEssay;
      _textController2.text = widget.ud.draftResult;
    });
  }

  // 사용이 끝난 컨트롤러는 dispose()
  @override
  void dispose() {
    _textController1.dispose();
    _textController2.dispose();
    super.dispose();
  }

  //전체 초기화
  void resetAll() {
    _resetCount++;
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

  @override
  Widget build(BuildContext context) {
    final isAnyLoading = _isReviewLoading; // loading이 안끝났으면 버튼 작동 X
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        scrolledUnderElevation: 0,
        // 이거 해줘야 스크롤 내렸을 때 앱바 색상 안변함
        leading: IconButton(
            onPressed: () {
              Navigator.pop(context); //되돌아가기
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
              onPressed: isAnyLoading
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
            onPressed: isAnyLoading ? null : _openSavedResumes,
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
                          // 지원 직무 카드 왼쪽에 아이콘을 표시한다.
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
                    onPressed: isAnyLoading ? null : _requestReview,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size(0, 54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    // 로딩 표시도 아이콘 없이 글자로 보여준다.
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isAnyLoading) ...[
                          const Icon(Icons.auto_awesome, size: 20),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          isAnyLoading ? '첨삭 중…' : 'AI 첨삭 시작하기',
                          style: const TextStyle(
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

  // ------ AI 코드 사용 ------
  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // AI 자소서 첨삭 요청, 시스템 프롬프트 변경 필요
  // ------ AI 코드 사용 ------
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
        systemPrompt: '당신은 채용 담당자 출신의 자기소개서 첨삭 전문가입니다. $stylePrompt '
            '지원 직무에 맞춰 문맥, 논리력, 직무 적합성을 분석하고 수정 제안을 제공하세요.',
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

  Future<void> _openSavedResumes() async {
    FocusManager.instance.primaryFocus?.unfocus();
    var isDeleting = false;
    var future = ResumeDatabase.getResumesFromFirestore(
      widget.ud.id,
      includeContent: true,
    );

    final selected = await Navigator.of(context).push<Map<String, Object?>>(
      MaterialPageRoute<Map<String, Object?>>(
        builder: (_) => Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            scrolledUnderElevation: 0,
            centerTitle: true,
            title: const Text(
              '저장한 자소서',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ),
          body: SafeArea(
            child: StatefulBuilder(
              builder: (listContext, setListState) {
                return FutureBuilder<List<Map<String, Object?>>>(
                  future: future,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      final error = snapshot.error;
                      return Center(
                        child: Text(
                          error is NetworkException
                              ? error.message
                              : '저장한 자소서를 불러오지 못했어요.',
                          textAlign: TextAlign.center,
                        ),
                      );
                    }

                    final resumes = snapshot.data;
                    if (resumes == null) {
                      return const Center(
                        child: CircularProgressIndicator(
                          color: Color(0xFF4F46E5),
                        ),
                      );
                    }

                    if (resumes.isEmpty) {
                      return const Center(
                        child: Text('아직 저장한 자소서가 없어요.'),
                      );
                    }

                    return ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: resumes.length,
                      itemBuilder: (context, index) {
                        final resume = resumes[index];
                        final title = resume['title'] as String? ?? '제목 없는 자소서';
                        final job = resume['job'] as String?;

                        final savedAt = resume['created_at'] as int?;

                        final subtitle = [
                          if (job != null && job.trim().isNotEmpty) job,
                          if (savedAt != null)
                            MaterialLocalizations.of(context).formatShortDate(
                              DateTime.fromMillisecondsSinceEpoch(savedAt),
                            ),
                        ].join(' · ');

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
                            leading: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: const BoxDecoration(
                                color: Color(0xFFEEF2FF),
                                borderRadius: BorderRadius.all(Radius.circular(8)),
                              ),
                              child: Icon(
                                resumeJobIcon(job),
                                color: const Color(0xFF4F46E5),
                              ),
                            ),
                            title: Text(
                              title,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: subtitle.isEmpty
                                ? null
                                : Text(
                              subtitle,
                              style: const TextStyle(color: Color(0xFF646B78)),
                            ),
                            trailing: Theme(
                              data: Theme.of(context).copyWith(
                                hoverColor: Colors.transparent,
                                highlightColor: Colors.transparent,
                              ),
                              child: PopupMenuButton<String>(
                                enabled: !isDeleting,
                                tooltip: '자소서 옵션',
                                icon: const Icon(
                                  Icons.more_vert,
                                  color: Color(0xFF646B78),
                                ),
                                color: Colors.white,
                                surfaceTintColor: Colors.transparent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                clipBehavior: Clip.antiAlias,
                                elevation: 3,
                                itemBuilder: (_) => const [
                                  PopupMenuItem<String>(
                                    value: 'delete',
                                    child: Text('삭제'),
                                  ),
                                ],
                              onSelected: (_) async {
                                final confirmed = await _confirmResumeAction(
                                  listContext,
                                  title: '저장한 자소서를 삭제할까요?',
                                  message: '‘$title’ 자소서와 연결된 면접 기록을 함께 삭제해요.',
                                );
                                if (!listContext.mounted || !confirmed || isDeleting) {
                                  return;
                                }

                                final resumeId = resume['id'] as String;
                                setListState(() => isDeleting = true);

                                try {
                                  await ResumeDatabase.deleteResumeFromFirestore(
                                    widget.ud.id,
                                    resumeId,
                                  );
                                  if (!listContext.mounted) return;

                                  future = Future.value(
                                    resumes.where((row) => row['id'] != resumeId).toList(),
                                  );
                                  _showSnackBar('자소서를 삭제했어요.');
                                } on NetworkException catch (e) {
                                  if (listContext.mounted) _showSnackBar(e.message);
                                } catch (_) {
                                  if (listContext.mounted) {
                                    _showSnackBar('자소서를 삭제하지 못했어요.');
                                  }
                                } finally {
                                  if (listContext.mounted) {
                                    setListState(() => isDeleting = false);
                                  }
                                }
                              },
                            ),),
                            onTap: isDeleting
                                ? null
                                : () => Navigator.of(context).pop(resume),
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;

    final original = selected['original_text'] as String?;
    if (original == null || original.trim().isEmpty) {
      _showSnackBar('저장된 원문이 없어요.');
      return;
    }

    final savedJob = selected['job'] as String?;
    final nextJob = _itemList.contains(savedJob) ? savedJob : _selectedJob;

    final savedReview = (selected['edited_text'] as String? ?? '').trim();

    if (_textController1.text == original &&
        _selectedJob == nextJob &&
        _textController2.text == savedReview) {
      return;
    }

    if (_textController1.text.trim().isNotEmpty ||
        _textController2.text.trim().isNotEmpty) {
      final shouldReplace = await _confirmResumeAction(
        context,
        title: '저장한 자소서를 불러올까요?',
        message: savedReview.isEmpty
            ? '작성칸이 저장된 원문으로 바뀌고, 현재 첨삭 결과는 비워져요.'
            : '작성칸과 첨삭 결과를 저장한 자소서의 내용으로 바꿔요.',
      );
      if (!mounted || !shouldReplace) return;
    }

    setState(() {
      _selectedJob = nextJob;
      widget.ud.draftJob = nextJob ?? '';
      widget.ud.draftEssay = original;
      _textController1.text = original;

      widget.ud.draftResultEssay = savedReview.isEmpty ? null : original;
      widget.ud.draftResultJob = savedReview.isEmpty ? null : savedJob;
      _textController2.text = savedReview;
    });
  }

  Future<bool> _confirmResumeAction(
      BuildContext context, {
        required String title,
        required String message,
      }) async {
    final confirmed = await showDialog<bool>(
      context: context,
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

    return confirmed == true;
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
                        minimumSize: const Size(0, 54),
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

  //AI활용
  bool _isSavingResume = false;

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
}
