import 'package:flutter/foundation.dart';
import 'package:group_project/utils/block_overlay.dart';
import 'package:material_ui/material_ui.dart';
import 'add_chip_dialog.dart';
import 'package:group_project/data/user_data.dart';
import 'chip_editor.dart';
import 'package:group_project/data/job_presets.dart';
import 'package:group_project/data/job_recommendation.dart';
import 'package:group_project/data/certification_recommendation.dart';
import 'dart:developer';
import 'package:group_project/data/network.dart';

//widget selectedChip, addChip,sectionTitle, style button들로 기존 버튼들을 몇몇 widget으로 뭉쳣습니다.
//
class SettingsEditScreen extends StatefulWidget {
  final UserData ud;

  const SettingsEditScreen({super.key, required this.ud});

  @override
  State<SettingsEditScreen> createState() => _SettingEditScreenState();
}

class _SettingEditScreenState extends State<SettingsEditScreen> {
  static const _blue = Color(0xFF1F5ADD);
  static const _lightGrey = Color(0xFFF2F3F5);
  static const _borderGrey = Color(0xFFE5E7EB); // 색깔코드들 변수들로 통합해부림
  late FeedbackStyle _style;
  bool _saving = false;
  late List<String> _humanitiesJobs; // 문과
  late List<String> _scienceJobs; // 이과
  late List<String> _companies;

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

  Future<void> _addCompany() async {
    final v = await showAddChipDialog(context, 'Add Company');
    if (v == null || !mounted) return; // 취소
    if (_companies.contains(v)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"$v" is already added.')),
      );
      return;
    }
    setState(() => _companies.add(v));
  }

  Future<void> _resetJobs() async {// jabcategory와 연결
    if (_humanitiesJobs.isEmpty && _scienceJobs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No target roles are selected.')),
      );
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text('Reset Target Roles'),
        content: const Text(
            'All selected target roles will be cleared.\nChanges are applied only after you save.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reset', style: TextStyle(color: _blue)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() {
      _humanitiesJobs.clear();
      _scienceJobs.clear();
    });
  }

  // AI 사용 상태변수 추가
  int _saveRequestId = 0;
  bool _isCancelDialogOpen = false;
  bool _settingsSavedInCurrentRun = false;
  BuildContext? _cancelDialogContext;

  bool _isSaveCancelled(int requestId) =>
      !mounted || requestId != _saveRequestId;

  void _dismissCancelDialogIfOpen() {
    final dialogCtx = _cancelDialogContext;
    _cancelDialogContext = null;
    if (dialogCtx != null && dialogCtx.mounted) {
      Navigator.of(dialogCtx).pop(false);
    }
  }

  Future<void> _handleBackPressed() async {
    if (!_saving) {
      Navigator.pop(context);
      return;
    }
    if (_isCancelDialogOpen) return;
    _isCancelDialogOpen = true;

    try {
      final confirmed = await showCancelAiLoadingDialog(
        context,
        onDialogContextChanged: (ctx) => _cancelDialogContext = ctx,
      );
      if (!mounted) return;

      if (confirmed && _saving) {
        _saveRequestId++;
        clearTouchBlock(context);
        final messenger = ScaffoldMessenger.of(context);
        Navigator.pop(context, _settingsSavedInCurrentRun);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('AI recommendation loading was cancelled.'),
            ),
          );
      } else if (_saving) {
        touchBlock(context, true);
      }
    } finally {
      _isCancelDialogOpen = false;
    }
  }



  @override
  void initState() {
    super.initState();
    final s = widget.ud.userSettings;
    _style = s.feedbackStyle;
    _humanitiesJobs = [...s.humanitiesJobs];
    _scienceJobs = [...s.scienceJobs];
    _companies = [...s.companies];
  }

  @override
  void dispose() {
    _saveRequestId++;
    clearTouchBlock(context);
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;

    final requestId = ++_saveRequestId;
    _settingsSavedInCurrentRun = false;

    setState(() {
      _saving = true;
    });
    touchBlock(context, true);

    bool shouldPop = false;
    String? snackMessage;

    try {
      if (!await Network.isOnline()) {
        if (_isSaveCancelled(requestId)) return;
        snackMessage = Network.offline.message;
      } else {
        if (_isSaveCancelled(requestId)) return;

        final oldSettings = widget.ud.userSettings;
        final bool isInitialSetup = oldSettings.firstSetting;

        final newJobs = [..._humanitiesJobs, ..._scienceJobs];
        final bool isJobChanged =
        !setEquals(oldSettings.jobs.toSet(), newJobs.toSet());
        final bool isCompanyChanged =
        !setEquals(oldSettings.companies.toSet(), _companies.toSet());

        final bool shouldRefreshRecommendations =
            isInitialSetup || isJobChanged || isCompanyChanged;

        widget.ud.userSettings = widget.ud.userSettings.copyWith(
          feedbackStyle: _style,
          humanitiesJobs: _humanitiesJobs,
          scienceJobs: _scienceJobs,
          companies: _companies,
        );

        // 1. 설정 Firestore에 저장
        final settingsSaved = await UserManager.save(widget.ud);
        if (_isSaveCancelled(requestId)) {
          if (!settingsSaved) {
            widget.ud.userSettings = oldSettings;
          }
          return;
        }

        if (!settingsSaved) {
          widget.ud.userSettings = oldSettings;
          snackMessage =
          'Could not save your settings. Please check your internet connection.';
        } else {
          _settingsSavedInCurrentRun = true;

          // 2. 직군 또는 관심 기업 변경 시 AI 추천 갱신
          if (shouldRefreshRecommendations) {
            final prevAncList = List<Announcement>.from(widget.ud.ancList);
            final prevCertList = List<Certification>.from(widget.ud.certList);

            int? jobCount;
            int? certCount;
            String? networkError;

            await Future.wait([
                  () async {
                try {
                  jobCount = await JobRecommendationService.syncRecommendedJobs(
                    widget.ud,
                    saveToDb: false,
                  );
                } on NetworkException catch (e) {
                  log('추천 공고 갱신 네트워크 오류: $e');
                  widget.ud.ancList = prevAncList;
                  jobCount = null;
                  networkError ??= e.message;
                } catch (e) {
                  log('추천 공고 갱신 오류: $e');
                  widget.ud.ancList = prevAncList;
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
                  log('추천 자격증 갱신 네트워크 오류: $e');
                  widget.ud.certList = prevCertList;
                  certCount = null;
                  networkError ??= e.message;
                } catch (e) {
                  log('추천 자격증 갱신 오류: $e');
                  widget.ud.certList = prevCertList;
                  certCount = null;
                }
              }(),
            ]);

            if (_isSaveCancelled(requestId)) {
              widget.ud.ancList = prevAncList;
              widget.ud.certList = prevCertList;
              return;
            }

            if (jobCount != null || certCount != null) {
              bool recSaved = false;
              try {
                recSaved = await UserManager.save(widget.ud);
              } catch (e) {
                log('추천 결과 저장 오류: $e');
              }

              if (_isSaveCancelled(requestId)) return;

              if (!recSaved) {
                widget.ud.ancList = prevAncList;
                widget.ud.certList = prevCertList;
                snackMessage =
                'Settings saved, but failed to save updated recommendations. Please check your network connection.';
              } else if (jobCount != null && certCount != null) {
                snackMessage =
                '$jobCount new job recommendations & $certCount certification recommendations available';
              } else if (jobCount != null) {
                snackMessage =
                '$jobCount new job recommendations available, but failed to update certification recommendations.';
              } else {
                snackMessage =
                '$certCount certification recommendations available, but failed to update job recommendations.';
              }
            } else {
              // 둘 다 시간 초과/오류로 실패 시 기존 추천 유지 + 설정값만 저장된 채 화면 이동
              widget.ud.ancList = prevAncList;
              widget.ud.certList = prevCertList;
              snackMessage = networkError != null
                  ? 'Settings saved, but failed to update recommendations ($networkError).'
                  : 'Settings saved, but failed to update recommendations.';
            }
          }

          shouldPop = true;
        }
      }
    } finally {
      if (!_isSaveCancelled(requestId)) {
        _dismissCancelDialogIfOpen();
        if (mounted) {
          clearTouchBlock(context);
          setState(() => _saving = false);
        }
      }
    }

    if (_isSaveCancelled(requestId) || !mounted) return;

    if (snackMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(snackMessage)),
      );
    }

    if (shouldPop) {
      Navigator.pop(context, true);
    }
  }

  Widget _styleButton(FeedbackStyle f) {
    final selected = _style == f;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _style = f),
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? Colors.black : _lightGrey,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            f.label,
            style: TextStyle(
              fontSize: 14,
              color: selected ? Colors.white : Colors.black87,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, {int? count, Widget? trailing}) {
    return Row(
      children: [
        Text(title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        if (count != null) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
                color: _lightGrey, borderRadius: BorderRadius.circular(10)),
            child: Text('$count',
                style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ),
        ],
        const Spacer(),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _addChip(VoidCallback onTap) {
    return ActionChip(
      label: const Text('+ Add'),
      labelStyle: const TextStyle(color: Colors.black54, fontSize: 13),
      backgroundColor: Colors.white,
      side: const BorderSide(color: _borderGrey),
      shape: const StadiumBorder(),
      onPressed: onTap,
    );
  }

  Widget _selectedChip(String text, VoidCallback onRemove) {
    return InputChip(
      avatar: const Icon(Icons.check, size: 16, color: _blue),
      label: Text(text),
      labelStyle: const TextStyle(
          color: _blue, fontSize: 13, fontWeight: FontWeight.w600),
      backgroundColor: Colors.white,
      side: const BorderSide(color: _blue),
      shape: const StadiumBorder(),
      deleteIcon: const Icon(Icons.close, size: 14),
      deleteIconColor: _blue,
      onDeleted: onRemove,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _saving) {
          _handleBackPressed();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.white,
          scrolledUnderElevation: 0,
          centerTitle: true,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios),
            onPressed: _handleBackPressed,
          ),
          title: const Text('Edit Settings',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ),
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            _sectionTitle('Feedback Style'),
            const SizedBox(height: 12),
            Row(children: [
              _styleButton(FeedbackStyle.soft),
              const SizedBox(width: 8),
              _styleButton(FeedbackStyle.normal),
              const SizedBox(width: 8),
              _styleButton(FeedbackStyle.strict),
            ]),
            const SizedBox(height: 32),
            _sectionTitle(
              'Target Roles',
              count: _humanitiesJobs.length + _scienceJobs.length,
              trailing: TextButton(
                onPressed: _resetJobs,
                style: TextButton.styleFrom(foregroundColor: Colors.grey),
                child: const Text('Reset', style: TextStyle(fontSize: 12)),
              ),
            ),
            const SizedBox(height: 8),
            const Text('Business & Humanities',
                style: TextStyle(fontSize: 13, color: Colors.grey)),
            const SizedBox(height: 6),
            ChipEditor(
              items: _humanitiesJobs,
              options: humanitiesJobPresets,
              dialogTitle: 'Add Role',
              onAdd: (v) => _addJob(_humanitiesJobs, v),
              onRemove: (v) => setState(() => _humanitiesJobs.remove(v)),
            ),
            const SizedBox(height: 12),
            const Text('Science & Engineering',
                style: TextStyle(fontSize: 13, color: Colors.grey)),
            const SizedBox(height: 6),
            ChipEditor(
              items: _scienceJobs,
              options: scienceJobPresets,
              dialogTitle: 'Add Role',
              onAdd: (v) => _addJob(_scienceJobs, v),
              onRemove: (v) => setState(() => _scienceJobs.remove(v)),
            ),
            const SizedBox(height: 32),
            _sectionTitle('Target Companies'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in _companies)
                _selectedChip(c, () => setState(() => _companies.remove(c))),
              _addChip(_addCompany),
            ]),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: SizedBox(
              height: 48,
              child: OutlinedButton(
                onPressed: _saving ? null : _save,
                style: OutlinedButton.styleFrom(
                  foregroundColor: _blue,
                  side: const BorderSide(color: _blue),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _blue,
                        ),
                      )
                    : const Text(
                        'Save',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
