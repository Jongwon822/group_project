import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/resume_database.dart';
import 'package:group_project/data/network.dart';

//임시데이터 넣어둠.
//세부적인 디자인은 나중에 함
//버튼모양같은것들 형식이 다 동일해서 만약 디자인 이걸로 고정하게되면 공통 함수로 뺌
//자소서 별 피드백 횟수도 따로 카운트해서 화면에 표시할까 고민중

//디자인은 firestore 연결하고 마지막에 바꿈


//저장한 자소서를 선택, 해당 자소서의 면접연습기록 확인 화면.
class FeedbackScreen extends StatefulWidget {
  final UserData ud;

  const FeedbackScreen({super.key, required this.ud});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

//AI활용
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
      backgroundColor: Colors.grey.shade100,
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
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('저장한 자소서'),
              const SizedBox(height: 8),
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
                title: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: job == null || job.isEmpty
                    ? Text('연습 $interviewCount회')
                    : Text('$job · 연습 $interviewCount회'),
                trailing: Icon(
                  Icons.chevron_right,
                  color: Colors.grey.shade500,
                ),
                //선택한 자소서의 ID, 로그인한 사용자 ID를 면접기록화면에 넘김.
                onTap: () async {
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => _InterviewHistoryScreen(
                        userId: widget.ud.id,
                        resumeId: resumeId,
                        title: title,
                        job: job,
                      ),
                    ),
                  );

                  if (!mounted) return;

                  // 자소서 목록으로 돌아오면 새로 저장한 연습 횟수를 불러온다.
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

  const _InterviewHistoryScreen({
    required this.userId,
    required this.resumeId,
    required this.title,
    required this.job,
  });

  @override
  State<_InterviewHistoryScreen> createState() => _InterviewHistoryScreenState();
}

class _InterviewHistoryScreenState extends State<_InterviewHistoryScreen> {
  late Future<List<Map<String, Object?>>> _history;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  //로그인한 사용자가 선택한 자소서의 면접 기록 불러옴
  void _loadHistory() {
    _history = ResumeDatabase.getInterviewHistoryFromFirestore(
      widget.userId,
      widget.resumeId,
    );
  }

  //새 면접을 저장하고 돌아오면 기록 목록을 갱신.
  Future<void> _startPractice() async {
    _textController1.clear();

    final sessionId =
    ResumeDatabase.newInterviewSessionId(widget.userId, widget.resumeId);

    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => _interviewPracticeScreen(
          widget.resumeId,
          widget.title,
          sessionId,
        ),
      ),
    );

    //연습 화면에서 저장 성공을 알려 주면 지난 연습 목록을 다시 불러옴
    if (saved == true && mounted) {
      setState(_loadHistory);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final job = widget.job;

    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        backgroundColor: Colors.white,
        scrolledUnderElevation: 0,
        title: const Text(
          "면접 연습 기록",
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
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
                  title: Text(title),
                  subtitle: job == null || job.isEmpty ? null : Text(job),
                ),
              ),
              const SizedBox(height: 8),
              const Text('지난 연습'),
              const SizedBox(height: 8),
              Expanded(child: _buildInterviewHistory()),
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
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed: _startPractice,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  '새 면접 연습',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  //임시
  static const _questions = [
    '팀 프로젝트에서 맡은 역할은 무엇이었나요?',
    '프로젝트 결과가 잘 나왔는지 어떻게 확인했나요?',
    '팀원과 의견이 달랐을 때 어떻게 해결했나요?',
  ];

  static const _feedbacks = [
    '맡은 역할이 명확해요. 어떤 기준으로 데이터를 정리했는지와 그 결과를 한 문장씩 덧붙여 보세요.',
    '비교했다는 점은 좋아요. 사용한 지표와 두 방법의 차이를 설명해 보세요.',
    '의견을 비교한 과정이 드러나요. 팀이 어떤 결정을 내렸는지도 말해 보세요.',
  ];

  final TextEditingController _textController1 = TextEditingController();//내 답변 입력칸
  //다음 질문으로 넘어갈 때 답변 입력칸에 커서
  final FocusNode _answerFocusNode = FocusNode();

  //사용이 끝난 컨트롤러는 dispose()
  @override
  void dispose() {
    _textController1.dispose();
    _answerFocusNode.dispose();
    super.dispose();
  }

  //같은 회차의 질문과 답변을 한 카드에 모아 보여줌.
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
          return const Text('아직 저장된 면접 기록이 없어요.');
        }

        //DB에서 질문별로 가져온 기록을 회차 ID로 묶어, 연습 한 번당 기록카드 하나를 만ㄷ
        final sessions = <String, List<Map<String, Object?>>>{};
        for (final row in rows) {
          final sessionId = row['session_id'] as String;
          (sessions[sessionId] ??= []).add(row);
        }

        return ListView(
          children: [
            for (final records in sessions.values)
              _tile(
                ExpansionTile(
                  title: Text(
                    _interviewDate(context, records.first['created_at'] as int),
                  ),
                  children: [
                    for (final row in records)
                      ListTile(
                        title: Text('${row['question_no']}. ${row['question']}'),
                        subtitle: Text(
                          '내 답변\n${row['answer']}\n\n'
                              '예시 피드백\n${row['feedback']}',
                        ),
                      ),
                  ],
                ),
              ),
          ],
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

  //예시 질문 하나씩 보여 주고, 마지막 질문까지 마치면 이번 회차를 저장.
  Widget _interviewPracticeScreen(String resumeId, String title, String sessionId,) {
    int index = 0;
    bool showFeedback = false;
    bool isSaving = false;
    //이번 연습의 질문, 답변, 예시 피드백을 모아두고 연습을 끝낼 때 저장.
    final records = <Map<String, Object?>>[];

    return StatefulBuilder(
      builder: (context, setPracticeState) {
        return Scaffold(
          backgroundColor: Colors.grey.shade100,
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
          //현재 질문과 답변 입력칸을 보여줌, 피드백을 확인하면 그 아래에 표시.
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.bold),),
                const SizedBox(height: 8),
                //현재질문번호 / 전체질문개수
                _tile(ListTile(title: Text('질문 ${index + 1} / ${_questions.length}'), subtitle: Text(_questions[index]),),),
                const SizedBox(height: 8),
                const Text('내 답변', style: TextStyle(fontWeight: FontWeight.bold),),
                const SizedBox(height: 8),
                TextField(
                  controller: _textController1,
                  focusNode: _answerFocusNode,
                  autofocus: true,
                  //피드백 오면 더이상 답변 입력 x
                  readOnly: showFeedback,
                  minLines: 6,
                  maxLines: 12,
                  keyboardType: TextInputType.multiline,
                  decoration: InputDecoration(
                    hintText: '여기에 답변을 입력하세요',
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.all(14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                //피드백 들어오면 하단에 표시
                if (showFeedback)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '예시 피드백',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(_feedbacks[index]),
                    ],
                  ),
              ],
            ),
          ),
          //현재 진행 단계에 따라 피드백 보기, 다음 질문, 연습 끝내기 버튼을 바꿔서 보여줌
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(
                top: BorderSide(color: Colors.grey.shade200),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton(
                      onPressed: isSaving ? null : () async {
                        if (isSaving) return;

                        // 피드백을 볼 때 현재 질문과 입력한 답변을 모아 둔다.
                        if (!showFeedback) {
                          final answer = _textController1.text.trim();
                          if (answer.isEmpty) return;

                          records.add({
                            'question_no': index + 1,
                            'question': _questions[index],
                            'answer': answer,
                            'feedback': _feedbacks[index],
                          });

                          setPracticeState(() => showFeedback = true);
                          return;
                        }

                        // 마지막 질문에서 연습을 끝낼 때 기록을 저장할지 확인한다.
                        if (index == _questions.length - 1) {
                          setPracticeState(() => isSaving = true);

                          // 연습을 끝내기 전에 면접 기록을 저장할지 묻는다.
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
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialogContext, true),
                                  child: const Text('Yes', style: TextStyle(color: Color(0xFF4F46E5)),),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(dialogContext, false),
                                  child: const Text('No', style: TextStyle(color: Colors.grey)),
                                ),
                              ],
                            ),
                          );

                          if (!context.mounted) return;

                          // 팝업 바깥을 누르면 현재 질문과 피드백 화면에 그대로 머문다.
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
                              resumeId,
                              records,
                              sessionId: sessionId,
                            );

                            // 저장에 성공하면 지난 연습 화면에 목록을 갱신하라고 알린다.
                            if (context.mounted) Navigator.pop(context, true);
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

                        _textController1.clear();
                        setPracticeState(() {
                          index++;
                          showFeedback = false;
                        });

                        //다음 질문의 답변 입력칸에 커서
                        FocusScope.of(context).requestFocus(_answerFocusNode);
                      },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      !showFeedback ? '예시 피드백 보기' : (index == _questions.length - 1 ? '연습 끝내기' : '다음 질문'),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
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
}

//자소서 목록, 면접 기록에 공통으로 쓰는 카드 모양
Widget _tile(Widget child) {
  return Card(
    color: Colors.white,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 8),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: Colors.grey.shade200),
      borderRadius: BorderRadius.circular(10),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

