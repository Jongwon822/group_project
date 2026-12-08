import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/screen/settingscreens/chip_editor.dart';
import 'package:group_project/data/job_presets.dart';
import 'package:group_project/data/job_recommendation.dart';
import 'package:group_project/data/certification_recommendation.dart';
import 'package:group_project/data/network.dart';
import 'package:group_project/utils/block_overlay.dart';
import 'dart:developer';

class JobCategoryScreen extends StatefulWidget {
  final ValueChanged<String> login;
  final UserData ud;

  const JobCategoryScreen({super.key, required this.ud, required this.login});

  @override
  State<JobCategoryScreen> createState() => _JobCategoryScreenState();
}

class _JobCategoryScreenState extends State<JobCategoryScreen> {
  // selectionCounter1, selectionCounter2, addCounter 삭제 → 리스트로 대체
  final List<String> _humanitiesJobs = []; // 문과 분야
  final List<String> _scienceJobs = []; // 이과 분야
  final List<String> _companies = []; // 관심 회사
  int pageCounter = 0;
  bool _saving = false;

  //기본 직무명 영어 변환 및 문과·이과 중복 확인 후 관심 직무 추가
  void _addJob(List<String> target, String v) {
    final job = jobDisplayName(v);
    if (job == null) return;

    if (_humanitiesJobs.contains(job) || _scienceJobs.contains(job)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"$job" is already added.')),
      );
      return;
    }

    setState(() => target.add(job));
  }

  @override
  void dispose() {
    clearTouchBlock(context);
    super.dispose();
  }

// 마지막 페이지 '저장하기'
  Future<void> _finish() async {
    if (_saving) return;

    setState(() => _saving = true);
    touchBlock(context, true);

    String? recommendError;
    int? jobCount;
    int? certCount;
    bool saved = false;
    bool isOffline = false;

    try {
      if (!await Network.isOnline()) {
        isOffline = true;
      } else {
        final prevSettings = widget.ud.userSettings;
        final prevAncList = List<Announcement>.from(widget.ud.ancList);
        final prevCertList =
        List<Certification>.from(widget.ud.certList); // [추가] 실패 롤백용 백업

        widget.ud.userSettings = widget.ud.userSettings.copyWith(
          firstSetting: false,
          humanitiesJobs: _humanitiesJobs,
          scienceJobs: _scienceJobs,
          companies: _companies,
        );

        // 최초 설정 완료 시 추천 공고 + 추천 자격증 병렬 AI 갱신
        await Future.wait([
              () async {
            try {
              jobCount = await JobRecommendationService.syncRecommendedJobs(
                widget.ud,
                saveToDb: false,
              );
            } on NetworkException catch (e) {
              log('최초 설정 추천 공고 갱신 네트워크 오류: $e');
              jobCount = null;
              recommendError ??= e.message;
            } catch (e) {
              log('최초 설정 추천 공고 갱신 오류: $e');
              jobCount = null;
            }
          }(),
              () async {
                try {
                  certCount = await CertificationRecommendationService
                      .syncRecommendedCertifications(
                    widget.ud,
                    saveToDb: false,
                  );
                } on NetworkException catch (e) {
                  log('최초 설정 추천 자격증 갱신 네트워크 오류: $e');
                  certCount = null;
                  recommendError ??= e.message;
                } catch (e) {
                  log('최초 설정 추천 자격증 갱신 오류: $e');
                  certCount = null;
                }

                await Future.delayed(const Duration(milliseconds: 500));

                try {
                  jobCount = await JobRecommendationService.syncRecommendedJobs(
                    widget.ud,
                    saveToDb: false,
                  );
                } on NetworkException catch (e) {
                  log('최초 설정 추천 공고 갱신 네트워크 오류: $e');
                  jobCount = null;
                  recommendError ??= e.message;
                } catch (e) {
                  log('최초 설정 추천 공고 갱신 오류: $e');
                  jobCount = null;
                }
          }(),
        ]);
        // --- [수정 끝] ---

        saved = await UserManager.save(widget.ud);

        if (!saved) {
          widget.ud.userSettings = prevSettings;
          widget.ud.ancList = prevAncList;
          widget.ud.certList = prevCertList; // [추가] 저장 실패 시 추천 자격증 롤백
        }
      }
    } finally {
      if (mounted) {
        clearTouchBlock(context);
        setState(() => _saving = false);
      }
    }

    if (!mounted) return;

    if (isOffline) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Network.offline.message)),
      );
      return;
    }

    if (!saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Failed to save settings. Please check your network connection and try again.',
          ),
        ),
      );
      return;
    }

    final String message;
    if (jobCount != null && certCount != null) {
      message =
      'Settings saved, and $jobCount ${jobCount == 1 ? 'job' : 'jobs'} & $certCount ${certCount == 1 ? 'certification' : 'certifications'} have been updated.';
    } else if (jobCount != null) {
      message =
      'Settings saved, and $jobCount personalized ${jobCount == 1 ? 'job has' : 'jobs have'} been updated (certification recommendations failed).';
    } else if (certCount != null) {
      message =
      'Settings saved, and $certCount personalized ${certCount == 1 ? 'certification has' : 'certifications have'} been updated (job recommendations failed).';
    } else {
      message = recommendError ??
          'Settings saved, but an error occurred while updating recommendations.';
    }


    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );

    widget.login(widget.ud.id);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving && pageCounter == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_saving && pageCounter > 0) {
          setState(() {
            pageCounter = pageCounter - 1;
          });
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Before We Start',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
          centerTitle: true,
          backgroundColor: Colors.white,
          scrolledUnderElevation: 0,
        ),

        // 본문 내용 가로 리스트뷰 및 첨삭/피드백 이동 위젯
        body: SingleChildScrollView(
            child: Column(
          children: [
            const Divider(height: 1, thickness: 0.2, color: Colors.grey),
            Container(
              padding: const EdgeInsets.all(12),
              width: double.infinity,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Visibility(
                      visible: pageCounter > 0,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: IconButton(
                          onPressed: _saving
                              ? null
                              : () {
                            if (pageCounter > 0) {
                              setState(() {
                                pageCounter = pageCounter - 1;
                              });
                            }
                          },
                          icon: const Icon(
                            Icons.arrow_back,
                            size: 30,
                          )),
                    ),
                  ),
                  Center(
                      // 시작하기전 단계를 여러 단계로 구분할거면 이거 색깔 바꿔가면서 표시
                      child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.circle,
                        size: 8,
                        color: pageCounter == 0
                            ? const Color(0xFF3B82F6)
                            : Colors.grey.shade200,
                      ),
                      const SizedBox(
                        width: 10,
                      ),
                      Icon(
                        Icons.circle,
                        size: 8,
                        color: pageCounter == 1
                            ? const Color(0xFF3B82F6)
                            : Colors.grey.shade200,
                      ),
                      const SizedBox(
                        width: 10,
                      ),
                      /*Icon(
                        Icons.circle,
                        size: 8,
                        color: pageCounter == 2
                            ? const Color(0xFF3B82F6)
                            : Colors.grey.shade200,
                      ),*/
                    ],
                  )),
                ],
              ),
            ),
            switch (pageCounter) {
              // 0 => _userInformation(), // 사용자 정보 입력란
              0 => _jobCategorySelect(), // 직군 선택란
              _ => _companyCategorySelect() // 나중에 추가
            }
          ],
        )),
        bottomNavigationBar: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RichText(
                text: TextSpan(
                  style: const TextStyle(fontSize: 13, color: Colors.black),
                  children: [
                    if (pageCounter == 0) ...[
                      TextSpan(
                          text:
                              '${_humanitiesJobs.length + _scienceJobs.length}',
                          style: const TextStyle(color: Color(0xFF3B82F6))),
                      const TextSpan(text: ' selected')
                    ]
                  ],
                ),
              ),
              const SizedBox(
                height: 20,
              ),
              SizedBox(
                width: 300,
                height: 45,
                child: ElevatedButton(
                  onPressed: _saving
                      ? null
                      : () {
                          if (pageCounter == 1) {
                            _finish();
                          } else {
                            setState(() {
                              pageCounter = pageCounter + 1;
                            });
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF3B82F6),
                    padding: const EdgeInsets.symmetric(
                        vertical: 10, horizontal: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: pageCounter == 1
                      ? _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Save',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white),
                            )
                      : const Text(
                          'Continue',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.white),
                        ),
                ),
              ),
              const SizedBox(
                height: 30,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _jobCategorySelect() {
    return Column(
      children: [
        Container(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: const Text(
              'Select Target Roles',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
          ),
        ),
        Container(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: const Text(
            "Select roles you're interested in to get personalized job postings and career recommendations. (Multiple selections allowed)",
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.grey, fontSize: 14),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            children: [
              Row(
                children: [
                  const Text(
                    'Business & Humanities',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(
                    width: 8,
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                    decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(16)),
                    child: Text(
                      _humanitiesJobs.length.toString(),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),

              // chip 넣을 공간
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: ChipEditor(
                  items: _humanitiesJobs,
                  options: humanitiesJobPresets,
                  dialogTitle: 'Add Role',
                  onAdd: (v) => _addJob(_humanitiesJobs, v),
                  onRemove: (v) => setState(() => _humanitiesJobs.remove(v)),
                ),
              ),

              Row(
                children: [
                  const Text(
                    'Science & Engineering',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(
                    width: 8,
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                    decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(16)),
                    child: Text(
                      _scienceJobs.length.toString(),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: ChipEditor(
                  items: _scienceJobs,
                  options: scienceJobPresets,
                  dialogTitle: 'Add Role',
                  onAdd: (v) => _addJob(_scienceJobs, v),
                  onRemove: (v) => setState(() => _scienceJobs.remove(v)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _companyCategorySelect() {
    return Column(
      children: [
        Container(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: const Text(
            'Enter a company name',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
          ),
        ),
        Container(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: const Text(
            "Enter companies you're interested in to get personalized job postings and career recommendations. (Multiple selections allowed)",
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.grey, fontSize: 14),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            children: [
              Row(
                children: [
                  const Text(
                    'Target Companies',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(
                    width: 8,
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                    decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(16)),
                    child: Text(
                      _companies.length.toString(),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: ChipEditor(
                  items: _companies,
                  dialogTitle: 'Add Company',
                  onAdd: (v) => setState(() => _companies.add(v)),
                  onRemove: (v) => setState(() => _companies.remove(v)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // to do
  // 사용자 정보 입력란 내용 추가 필요 - 삭제기능
  /*
  Widget _userInformation() {
    return Column(
      children: [
        Container(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: const Text(
            'Set up your profile',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
          ),
        ),
      ],
    );
  }*/
}
