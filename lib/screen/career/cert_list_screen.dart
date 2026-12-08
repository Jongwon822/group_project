import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/certification_recommendation.dart';
import 'package:group_project/data/network.dart';
import 'package:group_project/utils/block_overlay.dart';
import 'package:group_project/data/schedule.dart';
import 'package:group_project/screen/add_schedule_screen.dart'
    show kColorPalette;

// AI 사용 UI 디자인 제작
const Color _kIndigo = Color(0xFF4F46E5);
const Color _kSoftLavender = Color(0xFFEEF2FF);
const Color _kUrgentRed = Color(0xFFDC2626);
const Color _kTextPrimary = Color(0xFF111827);
const Color _kTextSecondary = Color(0xFF6B7280);
const Color _kTextMuted = Color(0xFF9CA3AF);
const Color _kBorderGray = Color(0xFFE5E7EB);
const Color _kSurfaceGray = Color(0xFFF6F7F9);
const Color _kTrackGray = Color(0xFFF3F4F6);

enum _CertTab { all, scraped, myCerts }

enum _CertSort {
  recommended('Recommended'),
  upcoming('Upcoming'),
  title('Title');

  const _CertSort(this.label);

  final String label;
}

class CertListScreen extends StatefulWidget {
  final UserData ud;
  final Certification? initialCert;

  const CertListScreen({super.key, required this.ud, this.initialCert,});

  @override
  State<CertListScreen> createState() => _CertListScreenState();
}

class _CertListScreenState extends State<CertListScreen> {
  final TextEditingController _certSearchController = TextEditingController();

  List<Certification> _allCerts = [];
  bool _isCertLoading = false;
  bool _isMutatingMyCert = false;
  String? _deletingCertId;
  String? _certErrorMessage;
  bool _isFetchingCerts = false;
  bool _isReRecommending = false;

  Certification? _pendingInitialCert;

  _CertTab _selectedCertTab = _CertTab.all;
  _CertSort _certSort = _CertSort.recommended;
  String _certSearchQuery = '';

  bool _certOnlyRecommended = false;
  bool _certNoRestrictionOnly = false;
  bool _certPermanentOnly = false;

  bool get _hasActiveCertFilter =>
      _certOnlyRecommended || _certNoRestrictionOnly || _certPermanentOnly;

  // 자격증 스크랩 토글 및 저장
  late final Set<String> _bookmarkedCertIds =
      Set<String>.from(widget.ud.scrapedCertIds);
  late Set<String> _lastSavedBookmarkedCertIds =
      Set<String>.from(widget.ud.scrapedCertIds);
  bool _isSavingBookmark = false;
  bool _hasPendingBookmarkSave = false;
  bool _shouldNotifySaveError = false;

  // 나의 자격증 탭에서 펼쳐진 카드 ID 집합
  final Set<String> _expandedMyCertIds = {};

  // 로딩 총괄 변수
  bool get _isBusy =>
      _isCertLoading ||
          _isMutatingMyCert ||
          _isSavingBookmark ||
          _isReRecommending;

  Set<String> get _recommendedCertIds =>
      widget.ud.certList.map((e) => e.id).toSet();

  // 전체 자격증 DB와 유저 추천 자격증을 합쳐 ID 기준 중복 없이 반환
  List<Certification> get _combinedCerts {
    final map = <String, Certification>{};
    for (final cert in _allCerts) {
      map[cert.id] = cert;
    }
    for (final cert in widget.ud.certList) {
      map.putIfAbsent(cert.id, () => cert);
    }
    return map.values.toList();
  }

  // 로딩 중 뒤로가기 다이어그램 허용을 위한 변수 및 헬퍼
  // AI 사용 추가
  int _reRecommendRequestId = 0;
  bool _isCancelDialogOpen = false;
  BuildContext? _cancelDialogContext;

  bool _isReRecommendCancelled(int requestId) =>
      !mounted || requestId != _reRecommendRequestId;

  void _dismissCancelDialogIfOpen() {
    final dialogCtx = _cancelDialogContext;
    _cancelDialogContext = null;
    if (dialogCtx != null && dialogCtx.mounted) {
      Navigator.of(dialogCtx).pop(false);
    }
  }

  Future<void> _handleBackPressed() async {
    if (!_isReRecommending) {
      if (!_isBusy) Navigator.pop(context);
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

      if (confirmed && _isReRecommending) {
        _reRecommendRequestId++;
        clearTouchBlock(context);
        final messenger = ScaffoldMessenger.of(context);
        Navigator.pop(context);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('AI recommendation loading was cancelled.'),
            ),
          );
      } else if (_isReRecommending) {
        touchBlock(context, true);
      }
    } finally {
      _isCancelDialogOpen = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _pendingInitialCert = widget.initialCert;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadAllCertifications(showSnackBarOnError: _pendingInitialCert != null);
    });
  }

  @override
  void dispose() {
    _reRecommendRequestId++;
    clearTouchBlock(context);
    _certSearchController.dispose();
    super.dispose();
  }

  // AI 사용 코드
  Future<void> _openCertDetail(Certification cert) async {
    final isRecommended = _recommendedCertIds.contains(cert.id);
    final isBookmarked = _bookmarkedCertIds.contains(cert.id);

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CertificationDetailPage(
          ud: widget.ud,
          // 달력에 바로 추가하기 위한 ud정보 필요
          cert: cert,
          isRecommended: isRecommended,
          initialIsBookmarked: isBookmarked,
          onToggleBookmark: () => _toggleBookmark(cert.id),
          onCertUpdated: (updatedCert) {
            if (!mounted) return;
            setState(() {
              final idx = _allCerts.indexWhere((c) => c.id == updatedCert.id);
              if (idx != -1) {
                _allCerts[idx] = updatedCert;
              }
            });
          },
          onRegisterToMyCerts: () {
            Navigator.pop(context);
            setState(() => _selectedCertTab = _CertTab.myCerts);
            _openMyCertFormSheet(prefillFromMaster: cert);
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _loadAllCertifications(
      {bool showSnackBarOnError = false}) async {
    if (_isFetchingCerts || _isReRecommending) return;
    _isFetchingCerts = true;

    if (mounted) {
      setState(() {
        _isCertLoading = true;
        _certErrorMessage = null;
      });
    }
    touchBlock(context, true);

    Certification? certToAutoOpen;
    bool missingInitialCert = false;

    try {
      final certs = await CertificationRecommendationService
          .fetchAllCertificationsFromDb();
      // 전체 자격증 목록 기준으로 사라진 추천 자격증 정리
      try {
        await CertificationRecommendationService
            .pruneStaleRecommendedCertifications(
          widget.ud,
          cachedAllCerts: certs,
        );
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _allCerts = certs;
        _isCertLoading = false;
      });
      // DB에서 사라진 유령 스크랩 ID 정리
      _cleanupGhostBookmarks();

      // 홈에서 선택한 추천 자격증이 있으면 최신 전체 목록에서 매칭해 상세 페이지로 자동 연결
      if (_pendingInitialCert != null) {
        final targetId = _pendingInitialCert!.id;
        _pendingInitialCert = null;

        for (final cert in certs) {
          if (cert.id == targetId) {
            certToAutoOpen = cert;
            break;
          }
        }
        if (certToAutoOpen == null) {
          missingInitialCert = true;
        }
      }
    } on NetworkException catch (e) {
      if (!mounted) return;
      setState(() {
        _certErrorMessage = e.message;
        _isCertLoading = false;
      });
      if (showSnackBarOnError || _pendingInitialCert != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (!mounted) return;
      const msg =
          'An error occurred while loading certifications. Please try again later.';
      setState(() {
        _certErrorMessage = msg;
        _isCertLoading = false;
      });
      if (showSnackBarOnError || _pendingInitialCert != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(msg)));
      }
    } finally {
      clearTouchBlock(context);
      _isFetchingCerts = false;
      if (mounted && _isCertLoading) {
        setState(() => _isCertLoading = false);
      }
    }

    if (!mounted) return;
    if (certToAutoOpen != null) {
      await _openCertDetail(certToAutoOpen);
    } else if (missingInitialCert) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This certification is no longer available.'),
        ),
      );
    }
  }

  // AI 사용 코드
  Future<void> _confirmAndReRecommendCertifications() async {
    if (_isBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            'Re-recommend Certs',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
          content: const Text(
            'Update your AI-recommended certifications based on your current preferences and held certifications?',
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: Colors.black87,
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text(
                'Cancel',
                style: TextStyle(
                  color: Colors.grey,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text(
                'Update',
                style: TextStyle(
                  color: _kIndigo,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;
    await _reRecommendCertifications();
  }

  // 취소 후 백그라운드 응답 차단 적용
  Future<void> _reRecommendCertifications() async {
    if (_isBusy) return;

    final requestId = ++_reRecommendRequestId;
    final prevCertList = List<Certification>.from(widget.ud.certList);

    setState(() {
      _isReRecommending = true;
      _certErrorMessage = null;
    });
    touchBlock(context, true);

    try {
      if (!await Network.isOnline()) {
        throw Network.offline;
      }
      if (_isReRecommendCancelled(requestId)) return;

      final latestCerts = await CertificationRecommendationService
          .fetchAllCertificationsFromDb();
      if (_isReRecommendCancelled(requestId)) return;

      final count = await CertificationRecommendationService
          .syncRecommendedCertifications(
        widget.ud,
        saveToDb: false,
        cachedAllCerts: latestCerts,
      );
      if (_isReRecommendCancelled(requestId)) {
        widget.ud.certList = prevCertList;
        return;
      }

      final saved = await UserManager.save(widget.ud);
      if (!saved) {
        widget.ud.certList = prevCertList;
        throw Network.noResponse;
      }
      if (_isReRecommendCancelled(requestId)) return;

      _dismissCancelDialogIfOpen();
      setState(() {
        _allCerts = latestCerts;
        _pendingInitialCert = null;
      });
      _cleanupGhostBookmarks();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count > 0
                ? 'Updated recommendations: $count ${count == 1 ? 'certification' : 'certifications'} matched.'
                : 'No matching certifications found for your current preferences.',
          ),
        ),
      );
    } on NetworkException catch (e) {
      widget.ud.certList = prevCertList;
      if (_isReRecommendCancelled(requestId)) return;
      _dismissCancelDialogIfOpen();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      widget.ud.certList = prevCertList;
      if (_isReRecommendCancelled(requestId)) return;
      _dismissCancelDialogIfOpen();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Failed to update certification recommendations. Please try again.'),
        ),
      );
    } finally {
      if (!_isReRecommendCancelled(requestId)) {
        _dismissCancelDialogIfOpen();
        clearTouchBlock(context);
        if (mounted) {
          setState(() => _isReRecommending = false);
        }
      }
    }
  }

  Future<void> _reloadMyCertifications() async {
    if (_isBusy) return;

    setState(() => _isMutatingMyCert = true);
    touchBlock(context, true);

    try {
      final freshUser =
      await CertificationRecommendationService.reloadUserCertifications(
        widget.ud.id,
      );
      if (freshUser != null && mounted) {
        setState(() {
          widget.ud.myCertList = freshUser.myCertList;
          widget.ud.certList = freshUser.certList;
        });
      }
    } on NetworkException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to refresh your certifications.')),
      );
    } finally {
      if (mounted) {
        clearTouchBlock(context);
        setState(() => _isMutatingMyCert = false);
      }
    }
  }

  // 공고 코드 기반 AI 생성
  // 자격증 스크랩 정리
  void _cleanupGhostBookmarks() {
    if (_allCerts.isEmpty) return;

    final validIds = _combinedCerts.map((c) => c.id).toSet();
    final ghostIds = _bookmarkedCertIds.difference(validIds);
    if (ghostIds.isEmpty) return;

    setState(() {
      _bookmarkedCertIds.removeAll(ghostIds);
      widget.ud.scrapedCertIds = _bookmarkedCertIds.toList();
    });

    _persistBookmarks(silent: true);
  }

  Future<bool> _toggleBookmark(String id) async {
    setState(() {
      if (_bookmarkedCertIds.contains(id)) {
        _bookmarkedCertIds.remove(id);
      } else {
        _bookmarkedCertIds.add(id);
      }
      widget.ud.scrapedCertIds = _bookmarkedCertIds.toList();
    });

    await _persistBookmarks();
    return _bookmarkedCertIds.contains(id);
  }

  Future<void> _persistBookmarks({bool silent = false}) async {
    if (!silent) {
      _shouldNotifySaveError = true;
    }

    if (_isSavingBookmark) {
      _hasPendingBookmarkSave = true;
      return;
    }

    if (mounted) {
      setState(() => _isSavingBookmark = true);
    } else {
      _isSavingBookmark = true;
    }

    try {
      do {
        _hasPendingBookmarkSave = false;
        final snapshot = Set<String>.from(_bookmarkedCertIds);
        widget.ud.scrapedCertIds = snapshot.toList();

        final saved = await UserManager.save(widget.ud);
        if (saved) {
          _lastSavedBookmarkedCertIds = snapshot;
        } else {
          if (mounted) {
            setState(() {
              _bookmarkedCertIds
                ..clear()
                ..addAll(_lastSavedBookmarkedCertIds);
              widget.ud.scrapedCertIds = _bookmarkedCertIds.toList();
            });
            if (_shouldNotifySaveError) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                      "Couldn't save. Please check your internet connection."),
                ),
              );
            }
          }
          break;
        }
      } while (_hasPendingBookmarkSave);
    } finally {
      _shouldNotifySaveError = false;
      if (mounted) {
        setState(() => _isSavingBookmark = false);
      } else {
        _isSavingBookmark = false;
      }
    }
  }

  int _daysRemaining(DateTime targetDate) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = DateTime(targetDate.year, targetDate.month, targetDate.day);
    return end.difference(today).inDays;
  }

  String _formatDDay(DateTime targetDate) {
    final diff = _daysRemaining(targetDate);
    if (diff > 0) return 'D-$diff';
    if (diff == 0) return 'D-Day';
    return 'Closed';
  }

  CertExamSchedule? _nextSchedule(Certification cert) {
    if (cert.schedules.isEmpty) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    CertExamSchedule? nearest;
    DateTime? nearestAnchor;

    for (final s in cert.schedules) {
      final anchor = s.applyEnd ?? s.examStart ?? s.examEnd;
      if (anchor == null) continue;
      final anchorDay = DateTime(anchor.year, anchor.month, anchor.day);
      if (!anchorDay.isBefore(today)) {
        if (nearestAnchor == null || anchorDay.isBefore(nearestAnchor)) {
          nearest = s;
          nearestAnchor = anchorDay;
        }
      }
    }
    return nearest ?? cert.schedules.first;
  }

  DateTime? _nextUpcomingDate(Certification cert) {
    final s = _nextSchedule(cert);
    if (s == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (s.applyEnd != null) {
      final d = DateTime(s.applyEnd!.year, s.applyEnd!.month, s.applyEnd!.day);
      if (!d.isBefore(today)) return s.applyEnd;
    }
    if (s.examStart != null) {
      final d =
          DateTime(s.examStart!.year, s.examStart!.month, s.examStart!.day);
      if (!d.isBefore(today)) return s.examStart;
    }
    return null;
  }

  String _formatCertScheduleHeadline(Certification cert) {
    final s = _nextSchedule(cert);
    if (s == null) return cert.scheduleType;

    final fmt = DateFormat('MM/dd');
    if (s.applyStart != null && s.applyEnd != null) {
      final stageLabel =
          (s.stage.isNotEmpty && s.stage != '단일') ? ' (${s.stage})' : '';
      return '${fmt.format(s.applyStart!)}~${fmt.format(s.applyEnd!)}$stageLabel';
    }
    if (s.examStart != null) {
      final endPart = s.examEnd != null && s.examEnd != s.examStart
          ? '~${fmt.format(s.examEnd!)}'
          : '';
      return '${fmt.format(s.examStart!)}$endPart';
    }
    return s.round.isNotEmpty ? s.round : cert.scheduleType;
  }

  // all / scraped 필터 공통 적용
  List<Certification> get _filteredCerts {
    final recSet = _recommendedCertIds;
    final source = _selectedCertTab == _CertTab.scraped
        ? _combinedCerts
            .where((cert) => _bookmarkedCertIds.contains(cert.id))
            .toList()
        : _allCerts;
    final query = _certSearchQuery.trim().toLowerCase();

    final list = source.where((cert) {
      if (_certOnlyRecommended && !recSet.contains(cert.id)) return false;
      if (_certNoRestrictionOnly && cert.hasRestriction) return false;
      if (_certPermanentOnly && cert.validityMonths != null) return false;

      if (query.isEmpty) return true;
      return cert.title.toLowerCase().contains(query) ||
          cert.agency.toLowerCase().contains(query) ||
          cert.category.toLowerCase().contains(query) ||
          cert.aliases.any((a) => a.toLowerCase().contains(query));
    }).toList();

    list.sort((a, b) {
      switch (_certSort) {
        case _CertSort.recommended:
          final recA = recSet.contains(a.id) ? 0 : 1;
          final recB = recSet.contains(b.id) ? 0 : 1;
          if (recA != recB) return recA.compareTo(recB);
          return a.title.compareTo(b.title);
        case _CertSort.upcoming:
          final dateA = _nextUpcomingDate(a);
          final dateB = _nextUpcomingDate(b);
          if (dateA == null && dateB == null) {
            return a.title.compareTo(b.title);
          }
          if (dateA == null) return 1;
          if (dateB == null) return -1;
          return dateA.compareTo(dateB);
        case _CertSort.title:
          return a.title.compareTo(b.title);
      }
    });

    return list;
  }

  void _openCertFilterSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Filter Settings',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (_hasActiveCertFilter)
                          TextButton(
                            onPressed: () {
                              setModalState(() {
                                _certOnlyRecommended = false;
                                _certNoRestrictionOnly = false;
                                _certPermanentOnly = false;
                              });
                              setState(() {
                                _certOnlyRecommended = false;
                                _certNoRestrictionOnly = false;
                                _certPermanentOnly = false;
                              });
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: _kIndigo,
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Reset',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Recommended only'),
                      value: _certOnlyRecommended,
                      activeThumbColor: Colors.black,
                      onChanged: (value) {
                        setModalState(() => _certOnlyRecommended = value);
                        setState(() => _certOnlyRecommended = value);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('No eligibility restrictions'),
                      value: _certNoRestrictionOnly,
                      activeThumbColor: Colors.black,
                      onChanged: (value) {
                        setModalState(() => _certNoRestrictionOnly = value);
                        setState(() => _certNoRestrictionOnly = value);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Permanent validity only'),
                      value: _certPermanentOnly,
                      activeThumbColor: Colors.black,
                      onChanged: (value) {
                        setModalState(() => _certPermanentOnly = value);
                        setState(() => _certPermanentOnly = value);
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openMyCertFormSheet({
    UserCertification? editingCert,
    Certification? prefillFromMaster,
  }) async {
    final result = await showModalBottomSheet<UserCertification>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _MyCertFormSheet(
        allCerts: _allCerts,
        editingCert: editingCert,
        prefillFromMaster: prefillFromMaster,
      ),
    );

    if (result == null || !mounted) return;
    await _saveMyCertification(result, isEdit: editingCert != null);
  }

  Future<void> _saveMyCertification(
      UserCertification myCert, {
        required bool isEdit,
      }) async {
    if (_isMutatingMyCert) return;
    setState(() => _isMutatingMyCert = true);
    touchBlock(context, true);

    try {
      await CertificationRecommendationService.upsertMyCertification(
        widget.ud,
        myCert,
        saveToDb: true,
      );
      if (!mounted) return;
      setState(() {
        _expandedMyCertIds.add(myCert.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEdit
                ? 'Certification updated.'
                : 'Certification added to My Certs.',
          ),
        ),
      );
    } on NetworkException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to save certification. Please try again.'),
        ),
      );
    } finally {
      clearTouchBlock(context);
      if (mounted) setState(() => _isMutatingMyCert = false);
    }
  }

  Future<void> _confirmDeleteMyCert(UserCertification myCert) async {
    if (_isMutatingMyCert) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            'Delete Certification',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
          content: Text(
            'Are you sure you want to remove "${myCert.title}" from your certifications?',
            style: const TextStyle(
              fontSize: 14,
              height: 1.5,
              color: Colors.black87,
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text(
                'Cancel',
                style: TextStyle(
                  color: Colors.grey,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text(
                'Delete',
                style: TextStyle(
                  color: _kUrgentRed,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isMutatingMyCert = true;
      _deletingCertId = myCert.id;
    });
    touchBlock(context, true);

    try {
      await CertificationRecommendationService.removeMyCertification(
        widget.ud,
        myCert.id,
        saveToDb: true,
      );
      if (!mounted) return;
      setState(() {
        _expandedMyCertIds.remove(myCert.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Certification deleted.')),
      );
    } on NetworkException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to delete certification. Please try again.'),
        ),
      );
    } finally {
      clearTouchBlock(context);
      if (mounted) {
        setState(() {
          _isMutatingMyCert = false;
          _deletingCertId = null;
        });
      }
    }
  }

  Widget _buildSegmentedTabBar() {
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _kTrackGray,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _selectedCertTab = _CertTab.all),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _selectedCertTab == _CertTab.all
                      ? Colors.black
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'All',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: _selectedCertTab == _CertTab.all
                        ? Colors.white
                        : _kTextSecondary,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _selectedCertTab = _CertTab.scraped),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _selectedCertTab == _CertTab.scraped
                      ? Colors.black
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Saved',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: _selectedCertTab == _CertTab.scraped
                        ? Colors.white
                        : _kTextSecondary,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _selectedCertTab = _CertTab.myCerts),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _selectedCertTab == _CertTab.myCerts
                      ? Colors.black
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'My Certs',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: _selectedCertTab == _CertTab.myCerts
                        ? Colors.white
                        : _kTextSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReRecommendOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0x55000000),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 36),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: _kIndigo),
                SizedBox(height: 16),
                Text(
                  'Updating certification recommendations...',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: _kTextPrimary,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Please wait a moment.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: _kTextSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isBusy,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isReRecommending) {
          _handleBackPressed();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text(
            'Certifications',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 18,
              color: Colors.black,
            ),
          ),
          centerTitle: true,
          backgroundColor: Colors.white,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.black),
            onPressed: _isReRecommending
                ? _handleBackPressed
                : (_isBusy ? null : () => Navigator.pop(context)),
          ),
          actions: [
            IconButton(
              tooltip: 'Re-recommend Certifications',
              onPressed: _isBusy ? null : _confirmAndReRecommendCertifications,
              icon: _isReRecommending
                  ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  color: _kIndigo,
                  strokeWidth: 2,
                ),
              )
                  : const Icon(
                Icons.auto_awesome_rounded,
                color: _kIndigo,
                size: 22,
              ),
            ),
            const SizedBox(width: 4),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(
              height: 1,
              thickness: 1,
              color: Colors.grey.shade200,
            ),
          ),
        ),
        body: Stack(
          children: [
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  child: _buildSegmentedTabBar(),
                ),
                Expanded(
                  child: _selectedCertTab == _CertTab.myCerts
                      ? _buildMyCertsTab()
                      : _buildCertCatalogTab(),
                ),
              ],
            ),
            if (_isReRecommending) _buildReRecommendOverlay(),
          ],
        ),
      ),
    );
  }

  // ---------------- 전체 탭 ----------------

  Widget _buildCertCatalogTab() {
    final certs = _filteredCerts;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              color: _kSurfaceGray,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _kBorderGray),
            ),
            child: Row(
              children: [
                const SizedBox(width: 14),
                const Icon(Icons.search, color: _kTextMuted, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _certSearchController,
                    onChanged: (value) =>
                        setState(() => _certSearchQuery = value),
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: 'Search certification, agency, or category',
                      hintStyle: TextStyle(
                        color: _kTextMuted,
                        fontSize: 14,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                if (_certSearchQuery.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.close, size: 18, color: _kTextMuted),
                    onPressed: () {
                      _certSearchController.clear();
                      setState(() => _certSearchQuery = '');
                    },
                  ),
                IconButton(
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        Icons.tune,
                        size: 20,
                        color:
                        _hasActiveCertFilter ? _kIndigo : _kTextSecondary,
                      ),
                      if (_hasActiveCertFilter) ...{
                        Positioned(
                          right: -2,
                          top: -2,
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: _kIndigo,
                              shape: BoxShape.circle,
                            ),
                          ),
                        )
                      }
                    ],
                  ),
                  onPressed: _openCertFilterSheet,
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${certs.length} ${certs.length == 1 ? 'cert' : 'certs'}',
                style: const TextStyle(
                  fontSize: 13,
                  color: _kTextSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              PopupMenuButton<_CertSort>(
                color: Colors.white,
                initialValue: _certSort,
                onSelected: (value) => setState(() => _certSort = value),
                itemBuilder: (context) => _CertSort.values
                    .map(
                      (s) => PopupMenuItem<_CertSort>(
                    value: s,
                    child: Text(
                      s.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: _certSort == s
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                )
                    .toList(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _certSort.label,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF374151),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.keyboard_arrow_down,
                      size: 18,
                      color: Color(0xFF374151),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _buildAllCertsListBody(certs)),
      ],
    );
  }

  Widget _buildAllCertsListBody(List<Certification> certs) {
    if (_selectedCertTab == _CertTab.all &&
        _isCertLoading &&
        _allCerts.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.black),
            if (_pendingInitialCert != null) ...[
              const SizedBox(height: 14),
              const Text(
                'Loading certification details...',
                style: TextStyle(fontSize: 14, color: _kTextSecondary),
              ),
            ],
          ],
        ),
      );
    }

    if (_selectedCertTab == _CertTab.all &&
        _certErrorMessage != null &&
        _allCerts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded, size: 44, color: _kTextMuted),
              const SizedBox(height: 12),
              Text(
                _certErrorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  color: _kTextSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () =>
                    _loadAllCertifications(showSnackBarOnError: true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.black,
                  side: const BorderSide(color: Color(0xFFD1D5DB)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (certs.isEmpty) {
      return RefreshIndicator(
        color: Colors.black,
        onRefresh: () => _loadAllCertifications(showSnackBarOnError: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.45,
              child: Center(
                child: Text(
                  (_certSearchQuery.isNotEmpty || _hasActiveCertFilter)
                      ? 'No search results found.'
                      : (_selectedCertTab == _CertTab.scraped
                      ? 'No saved certifications.'
                      : 'No certifications available.'),
                  style: const TextStyle(
                    color: _kTextMuted,
                    fontSize: 15,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: Colors.black,
      onRefresh: () => _loadAllCertifications(showSnackBarOnError: true),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: certs.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) => _buildCertListCard(certs[index]),
      ),
    );
  }

  Widget _buildCertListCard(Certification cert) {
    final isRecommended = _recommendedCertIds.contains(cert.id);
    final isBookmarked = _bookmarkedCertIds.contains(cert.id);
    final upcomingDate = _nextUpcomingDate(cert);
    final String secondaryBadge =
    upcomingDate != null ? _formatDDay(upcomingDate) : cert.certType;
    final String scheduleHeadline = _formatCertScheduleHeadline(cert);
    final String agencyAndCategory = cert.agency.isNotEmpty
        ? '${cert.agency} · ${cert.category}'
        : cert.category;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openCertDetail(cert),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _kBorderGray, width: 1),
          ),
          // 구조 통일
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (isRecommended)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _kSoftLavender,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'Recommended',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _kIndigo,
                              ),
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _kTrackGray,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            secondaryBadge,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4B5563),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _toggleBookmark(cert.id),
                    child: Padding(
                      padding:
                      const EdgeInsets.only(left: 12, top: 2, bottom: 2),
                      child: Icon(
                        isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                        size: 21,
                        color: isBookmarked ? _kIndigo : _kTextMuted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cert.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: _kTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          scheduleHeadline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: _kTextPrimary,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          agencyAndCategory,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: _kTextSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: _kTextMuted,
                    size: 22,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------- 나의 자격증 탭 ----------------

  Widget _buildMyCertsTab() {
    final myCerts = widget.ud.myCertList;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 14),
          child: SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _isBusy ? null : () => _openMyCertFormSheet(),
              style: ElevatedButton.styleFrom(
                backgroundColor: _kSoftLavender,
                disabledBackgroundColor: _kSoftLavender,
                elevation: 0,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: (_isMutatingMyCert && _deletingCertId == null)
                  ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  color: _kIndigo,
                  strokeWidth: 2,
                ),
              )
                  : const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, color: _kIndigo, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Add My Certification',
                    style: TextStyle(
                      color: _kIndigo,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: myCerts.isEmpty
              ? RefreshIndicator(
            color: Colors.black,
            onRefresh: _reloadMyCertifications,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.42,
                  child: const Center(
                    child: Text(
                      'No certifications added yet.',
                      style: TextStyle(
                        color: _kTextMuted,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          )
              : RefreshIndicator(
            color: Colors.black,
            onRefresh: _reloadMyCertifications,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              itemCount: myCerts.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) =>
                  _buildMyCertAccordionCard(myCerts[index]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMyCertAccordionCard(UserCertification myCert) {
    final isExpanded = _expandedMyCertIds.contains(myCert.id);
    final dateFmt = DateFormat('yyyy.MM.dd');

    final summaryParts = <String>[
      if (myCert.agency.isNotEmpty) myCert.agency,
      if (myCert.acquiredDate != null)
        'Acquired ${dateFmt.format(myCert.acquiredDate!)}',
      if (myCert.agency.isEmpty &&
          myCert.acquiredDate == null &&
          myCert.gradeOrScore.isNotEmpty)
        myCert.gradeOrScore,
    ];
    final summaryText =
    summaryParts.isNotEmpty ? summaryParts.join(' · ') : myCert.category;

    final String expiryText;
    if (myCert.expiryDate == null) {
      expiryText = 'Permanent';
    } else {
      final formatted = dateFmt.format(myCert.expiryDate!);
      expiryText = myCert.isExpired ? '$formatted (Expired)' : formatted;
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isExpanded ? const Color(0xFFD1D5DB) : _kBorderGray,
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () {
                  setState(() {
                    if (isExpanded) {
                      _expandedMyCertIds.remove(myCert.id);
                    } else {
                      _expandedMyCertIds.add(myCert.id);
                    }
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    myCert.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: _kTextPrimary,
                                    ),
                                  ),
                                ),
                                if (myCert.isExpired) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFEF2F2),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Text(
                                      'Expired',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: _kUrgentRed,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (!isExpanded) ...[
                              const SizedBox(height: 5),
                              Text(
                                summaryText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: _kTextSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        isExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: const Color(0xFF374151),
                        size: 22,
                      ),
                    ],
                  ),
                ),
              ),
              if (isExpanded) ...[
                const Divider(
                  height: 1,
                  thickness: 1,
                  indent: 18,
                  endIndent: 18,
                  color: Color(0xFFF0F0F0),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 8),
                  child: Column(
                    children: [
                      _buildKeyValueRow('Category', myCert.category),
                      _buildKeyValueRow(
                        'Issuing Agency',
                        myCert.agency.isNotEmpty ? myCert.agency : '-',
                        showTopBorder: true,
                      ),
                      _buildKeyValueRow(
                        'Grade / Score',
                        myCert.gradeOrScore.isNotEmpty
                            ? myCert.gradeOrScore
                            : '-',
                        showTopBorder: true,
                      ),
                      _buildKeyValueRow(
                        'Acquired Date',
                        myCert.acquiredDate != null
                            ? dateFmt.format(myCert.acquiredDate!)
                            : '-',
                        showTopBorder: true,
                      ),
                      _buildKeyValueRow(
                        'Expiry Date',
                        expiryText,
                        showTopBorder: true,
                        valueColor: myCert.isExpired ? _kUrgentRed : null,
                      ),
                      _buildKeyValueRow(
                        'License No.',
                        myCert.licenseNumber.isNotEmpty
                            ? myCert.licenseNumber
                            : '-',
                        showTopBorder: true,
                      ),
                      if (myCert.memo.isNotEmpty)
                        _buildKeyValueRow(
                          'Memo',
                          myCert.memo,
                          showTopBorder: true,
                          multiline: true,
                        ),
                      const Divider(
                        height: 16,
                        thickness: 1,
                        color: Color(0xFFF0F0F0),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: _isBusy
                                ? null
                                : () =>
                                _openMyCertFormSheet(editingCert: myCert),
                            style: TextButton.styleFrom(
                              foregroundColor: _kTextSecondary,
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Edit',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 12,
                            color: _kBorderGray,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                          ),
                          TextButton(
                            onPressed: _isBusy
                                ? null
                                : () => _confirmDeleteMyCert(myCert),
                            style: TextButton.styleFrom(
                              foregroundColor: _kUrgentRed,
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: _deletingCertId == myCert.id
                                ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                color: _kUrgentRed,
                                strokeWidth: 2,
                              ),
                            )
                                : const Text(
                              'Delete',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKeyValueRow(
      String label,
      String value, {
        bool showTopBorder = false,
        bool multiline = false,
        Color? valueColor,
      }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: showTopBorder
          ? const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFF0F0F0))),
      )
          : null,
      child: Row(
        crossAxisAlignment:
        multiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13.5, color: _kTextSecondary),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: multiline ? null : 2,
              overflow:
              multiline ? TextOverflow.visible : TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: valueColor ?? _kTextPrimary,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
// 전체 탭에서 자격증 박스 선택 시 이동하는 자격증 상세 페이지
// ===========================================================================

// AI 생성 코드 - 달력 자동 추가 및 장애복구 시스템 구현
// 자격증 상세페이지 달력 추가 바텀시트용 선택 항목 모델
class _CertCalendarOption {
  final String title;
  final String subtitle;
  final String badge;
  final DateTime date;

  const _CertCalendarOption({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.date,
  });
}

class CertificationDetailPage extends StatefulWidget {
  final UserData ud;
  final Certification cert;
  final bool isRecommended;
  final VoidCallback? onRegisterToMyCerts;
  final bool initialIsBookmarked;
  final Future<bool> Function()? onToggleBookmark;
  final ValueChanged<Certification>? onCertUpdated;

  const CertificationDetailPage({
    super.key,
    required this.ud,
    required this.cert,
    this.isRecommended = false,
    this.onRegisterToMyCerts,
    this.initialIsBookmarked = false,
    this.onToggleBookmark,
    this.onCertUpdated,
  });

  @override
  State<CertificationDetailPage> createState() =>
      _CertificationDetailPageState();
}

class _CertificationDetailPageState extends State<CertificationDetailPage> {
  // 만료 시험일정 정리 상태 및 현재 표시 중인 자격증 상태
  late Certification _cert;
  bool _isCheckingSchedules = false;
  String? _scheduleSyncError;

  // 달력 추가 저장 중 상태
  bool _isAddingToCalendar = false;

  late bool _isBookmarked;
  bool _isTogglingBookmark = false;

  // 로딩 중 뒤로가기 및 화면 잠금 판단 플래그
  bool get _isBusy =>
      _isCheckingSchedules || _isAddingToCalendar || _isTogglingBookmark;

  @override
  void initState() {
    super.initState();
    _cert = widget.cert;
    _isBookmarked = widget.initialIsBookmarked;

    // 상세 내용을 보여주기 전 이미 지난 시험일자가 있는지 확인
    if (CertificationRecommendationService.hasExpiredSchedules(_cert)) {
      _isCheckingSchedules = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _pruneExpiredSchedulesIfNeeded();
        }
      });
    }
  }

  @override
  void dispose() {
    // 페이지 종료 시 화면 잠금 안전 해제
    clearTouchBlock(context);
    super.dispose();
  }

  // 만료 시험일정 DB/메모리 삭제 + 화면잠금 + 장애 발생 시 복구
  Future<void> _pruneExpiredSchedulesIfNeeded() async {
    setState(() {
      _isCheckingSchedules = true;
      _scheduleSyncError = null;
    });
    touchBlock(context, true);

    final prevCert = _cert;
    final prevUserCertList = List<Certification>.from(widget.ud.certList);

    try {
      final result =
          await CertificationRecommendationService.pruneExpiredSchedulesForCert(
        _cert,
        ud: widget.ud,
      );
      if (!mounted) return;

      setState(() {
        _cert = result.cert;
        _isCheckingSchedules = false;
        _scheduleSyncError = null;
      });
      widget.onCertUpdated?.call(result.cert);

      if (result.removedCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Removed ${result.removedCount} past exam schedule(s).',
            ),
          ),
        );
      }
    } on NetworkException catch (e) {
      // 장애 복구: 메모리 원복
      widget.ud.certList = prevUserCertList;
      widget.onCertUpdated?.call(prevCert);
      if (!mounted) return;
      setState(() {
        _cert = prevCert;
        _isCheckingSchedules = false;
        _scheduleSyncError = e.message;
      });
    } catch (_) {
      // 장애 복구: 메모리 원복
      widget.ud.certList = prevUserCertList;
      widget.onCertUpdated?.call(prevCert);
      if (!mounted) return;
      setState(() {
        _cert = prevCert;
        _isCheckingSchedules = false;
        _scheduleSyncError =
            'Failed to clean up past exam schedules. Please try again.';
      });
    } finally {
      clearTouchBlock(context);
    }
  }

  Future<void> _handleBookmarkTap() async {
    if (_isTogglingBookmark || widget.onToggleBookmark == null) return;

    setState(() {
      _isTogglingBookmark = true;
      _isBookmarked = !_isBookmarked;
    });

    try {
      final syncedState = await widget.onToggleBookmark!();
      if (mounted) {
        setState(() => _isBookmarked = syncedState);
      }
    } finally {
      if (mounted) {
        setState(() => _isTogglingBookmark = false);
      }
    }
  }

  // 날짜 비교 및 D-Day 계산 유틸
  bool _isSameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  int _daysRemaining(DateTime targetDate) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(targetDate.year, targetDate.month, targetDate.day);
    return target.difference(today).inDays;
  }

  String _formatDDay(DateTime targetDate) {
    final diff = _daysRemaining(targetDate);
    if (diff > 0) return 'D-$diff';
    if (diff == 0) return 'D-Day';
    return 'Closed';
  }

  // 시험 일정 정렬 기준일 추출 및 날짜순 오름차순 정렬
  DateTime? _scheduleSortAnchor(CertExamSchedule s) {
    return s.examStart ??
        s.examEnd ??
        s.applyStart ??
        s.applyEnd ??
        s.resultDate;
  }

  List<CertExamSchedule> _getSortedSchedules(List<CertExamSchedule> raw) {
    final list = List<CertExamSchedule>.from(raw);
    list.sort((a, b) {
      final dateA = _scheduleSortAnchor(a);
      final dateB = _scheduleSortAnchor(b);
      if (dateA == null && dateB == null) {
        return a.round.compareTo(b.round);
      }
      if (dateA == null) return 1; // 날짜 없는 상시/문구형 일정은 뒤로 배치
      if (dateB == null) return -1;

      final cmp = dateA.compareTo(dateB);
      if (cmp != 0) return cmp;

      final applyA = a.applyStart;
      final applyB = b.applyStart;
      if (applyA != null && applyB != null) {
        final applyCmp = applyA.compareTo(applyB);
        if (applyCmp != 0) return applyCmp;
      }
      return a.stage.compareTo(b.stage);
    });
    return list;
  }

  // 자격증 시험 일정에서 달력에 추가 가능한 날짜 목록 생성
  List<_CertCalendarOption> _buildCalendarOptions(Certification cert) {
    final sorted = _getSortedSchedules(cert.schedules);
    final options = <_CertCalendarOption>[];

    for (final s in sorted) {
      final stageLabel =
          (s.stage.isNotEmpty && s.stage != '단일') ? ' (${s.stage})' : '';
      final prefix = '${s.round}$stageLabel'.trim();
      final prefixWithSpace = prefix.isNotEmpty ? '$prefix ' : '';

      if (s.applyStart != null) {
        options.add(
          _CertCalendarOption(
            title: '${cert.title} ($prefixWithSpace Apply Start)'
                .replaceAll('  ', ' '),
            subtitle: prefix.isNotEmpty
                ? '$prefix · Application Start'
                : 'Application Start',
            badge: 'Apply Start',
            date: s.applyStart!,
          ),
        );
      }
      if (s.applyEnd != null &&
          (s.applyStart == null || !_isSameDate(s.applyStart!, s.applyEnd!))) {
        options.add(
          _CertCalendarOption(
            title: '${cert.title} ($prefixWithSpace Apply Deadline)'
                .replaceAll('  ', ' '),
            subtitle: prefix.isNotEmpty
                ? '$prefix · Application Deadline'
                : 'Application Deadline',
            badge: 'Deadline',
            date: s.applyEnd!,
          ),
        );
      }
      if (s.examStart != null) {
        final hasSeparateEnd =
            s.examEnd != null && !_isSameDate(s.examStart!, s.examEnd!);
        options.add(
          _CertCalendarOption(
            title:
                '${cert.title} ($prefixWithSpace ${hasSeparateEnd ? 'Exam Start' : 'Exam'})'
                    .replaceAll('  ', ' '),
            subtitle: prefix.isNotEmpty
                ? '$prefix · ${hasSeparateEnd ? 'Exam Start' : 'Exam Date'}'
                : (hasSeparateEnd ? 'Exam Start' : 'Exam Date'),
            badge: hasSeparateEnd ? 'Exam Start' : 'Exam',
            date: s.examStart!,
          ),
        );
      }
      if (s.examEnd != null &&
          (s.examStart == null || !_isSameDate(s.examStart!, s.examEnd!))) {
        options.add(
          _CertCalendarOption(
            title: '${cert.title} ($prefixWithSpace Exam End)'
                .replaceAll('  ', ' '),
            subtitle: prefix.isNotEmpty ? '$prefix · Exam End' : 'Exam End',
            badge: 'Exam End',
            date: s.examEnd!,
          ),
        );
      }
      if (s.resultDate != null) {
        options.add(
          _CertCalendarOption(
            title:
                '${cert.title} ($prefixWithSpace Result)'.replaceAll('  ', ' '),
            subtitle:
                prefix.isNotEmpty ? '$prefix · Result Date' : 'Result Date',
            badge: 'Result',
            date: s.resultDate!,
          ),
        );
      }
    }

    options.sort((a, b) => a.date.compareTo(b.date));
    return options;
  }

  // 기존 달력 기업 색상 맵에서 대소문자 무시 일치 키 조회
  String _resolveCompanyKey(String rawName) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty) return '';
    final lower = trimmed.toLowerCase();
    for (final existing in widget.ud.companyColors.keys) {
      if (existing.toLowerCase() == lower) return existing;
    }
    return trimmed;
  }

  // 동일 일정이 달력에 이미 등록되어 있는지 확인
  bool _isOptionAlreadyAdded(_CertCalendarOption opt, String companyKey) {
    return widget.ud.scheduleList.any(
      (item) =>
          item.title == opt.title &&
          item.company == companyKey &&
          _isSameDate(item.date, opt.date),
    );
  }

  // 달력에 추가할 시험 일정 선택 바텀시트 열기
  Future<void> _openAddToCalendarSheet() async {
    if (_isBusy) return;

    final options = _buildCalendarOptions(_cert);
    if (options.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No specific exam dates available to add to Calendar.'),
        ),
      );
      return;
    }

    final companyKey = _resolveCompanyKey(_cert.title);
    final dateFmt = DateFormat('yyyy.MM.dd (E)');

    final selected = await showModalBottomSheet<_CertCalendarOption>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.65,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Add Exam Schedule to Calendar',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: _kTextPrimary,
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close, color: _kTextSecondary),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Select a schedule below to add it directly to your calendar.',
                    style: TextStyle(fontSize: 13, color: _kTextSecondary),
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: options.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final opt = options[index];
                        final alreadyAdded =
                            _isOptionAlreadyAdded(opt, companyKey);
                        final dDay = _formatDDay(opt.date);
                        final daysLeft = _daysRemaining(opt.date);
                        final isUrgent = daysLeft >= 0 && daysLeft <= 7;

                        return Material(
                          color: alreadyAdded ? _kSurfaceGray : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => Navigator.pop(sheetContext, opt),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: alreadyAdded
                                      ? _kBorderGray
                                      : const Color(0xFFD1D5DB),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            _pillBadge(
                                              opt.badge,
                                              _kSoftLavender,
                                              _kIndigo,
                                            ),
                                            const SizedBox(width: 6),
                                            _pillBadge(
                                              dDay,
                                              isUrgent
                                                  ? const Color(0xFFFEF2F2)
                                                  : _kTrackGray,
                                              isUrgent
                                                  ? _kUrgentRed
                                                  : const Color(0xFF4B5563),
                                            ),
                                            if (alreadyAdded) ...[
                                              const SizedBox(width: 6),
                                              _pillBadge(
                                                'Added',
                                                const Color(0xFFECFDF5),
                                                const Color(0xFF059669),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          opt.subtitle,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: _kTextPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          dateFmt.format(opt.date),
                                          style: const TextStyle(
                                            fontSize: 13,
                                            color: _kTextSecondary,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    alreadyAdded
                                        ? Icons.check_circle_rounded
                                        : Icons.add_circle_outline_rounded,
                                    color: alreadyAdded
                                        ? const Color(0xFF059669)
                                        : _kIndigo,
                                    size: 22,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (selected == null || !mounted) return;
    if (_isOptionAlreadyAdded(selected, companyKey)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This schedule is already in your calendar.'),
        ),
      );
      return;
    }

    await _addScheduleToCalendar(selected, companyKey);
  }

  // 선택한 일정을 달력에 저장 + 화면잠금 + 장애 발생 시 원복
  Future<void> _addScheduleToCalendar(
    _CertCalendarOption opt,
    String companyKey,
  ) async {
    if (_isAddingToCalendar) return;

    setState(() => _isAddingToCalendar = true);
    touchBlock(context, true);

    // 장애 복구용 스냅샷 저장
    final prevSchedules = List<ScheduleItem>.from(widget.ud.scheduleList);
    final prevCompanyColors = Map<String, int>.from(widget.ud.companyColors);

    try {
      if (!await Network.isOnline()) {
        throw Network.offline;
      }

      if (companyKey.isNotEmpty &&
          !widget.ud.companyColors.containsKey(companyKey)) {
        widget.ud.companyColors[companyKey] = kColorPalette[
            widget.ud.companyColors.length % kColorPalette.length];
      }

      final newItem = ScheduleItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        title: opt.title,
        company: companyKey,
        date: DateTime(opt.date.year, opt.date.month, opt.date.day),
      );
      widget.ud.scheduleList.add(newItem);

      final saved = await UserManager.save(widget.ud);
      if (!saved) {
        throw Network.noResponse;
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Added to Calendar: ${opt.subtitle} (${DateFormat('yyyy.MM.dd').format(opt.date)})',
          ),
        ),
      );
    } on NetworkException catch (e) {
      // 장애 복구: 일정 목록 및 색상 맵 롤백
      widget.ud.scheduleList
        ..clear()
        ..addAll(prevSchedules);
      widget.ud.companyColors
        ..clear()
        ..addAll(prevCompanyColors);

      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      // 장애 복구: 일정 목록 및 색상 맵 롤백
      widget.ud.scheduleList
        ..clear()
        ..addAll(prevSchedules);
      widget.ud.companyColors
        ..clear()
        ..addAll(prevCompanyColors);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Failed to add schedule to Calendar. Please try again.'),
        ),
      );
    } finally {
      clearTouchBlock(context);
      if (mounted) {
        setState(() => _isAddingToCalendar = false);
      }
    }
  }

  String _formatDateRange(DateTime? start, DateTime? end) {
    final fmt = DateFormat('yyyy.MM.dd');
    if (start != null && end != null) {
      if (_isSameDate(start, end)) return fmt.format(start);
      return '${fmt.format(start)} ~ ${fmt.format(end)}';
    }
    if (start != null) return fmt.format(start);
    if (end != null) return '~ ${fmt.format(end)}';
    return '-';
  }

  Widget _sectionCard(IconData icon, String title, List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorderGray, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _kSoftLavender,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: _kIndigo, size: 18),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: _kTextPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value, {bool showTopBorder = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: showTopBorder
          ? const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFF0F0F0))),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 108,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13.5, color: _kTextSecondary),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: _kTextPrimary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 시험 일정 개별 항목 렌더링 (첫 번째 가장 가까운 일정 강조 처리)
  Widget _buildScheduleItemCard(
    CertExamSchedule s,
    int idx, {
    required bool isHighlightedNearest,
    required NumberFormat feeFmt,
    required DateFormat dateFmt,
  }) {
    final anchorDate = s.examStart ?? s.applyEnd ?? s.applyStart ?? s.examEnd;
    final dDayText = anchorDate != null ? _formatDDay(anchorDate) : null;
    final daysLeft = anchorDate != null ? _daysRemaining(anchorDate) : null;
    final isUrgent = daysLeft != null && daysLeft >= 0 && daysLeft <= 7;

    if (isHighlightedNearest) {
      return Container(
        margin: const EdgeInsets.only(top: 2, bottom: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _kSoftLavender,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _kIndigo, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _pillBadge('Next Exam', _kIndigo, Colors.white),
                if (dDayText != null)
                  _pillBadge(
                    dDayText,
                    isUrgent ? const Color(0xFFFEF2F2) : Colors.white,
                    isUrgent ? _kUrgentRed : _kIndigo,
                  ),
                if (s.stage.isNotEmpty && s.stage != '단일')
                  _pillBadge(s.stage, Colors.white, _kIndigo),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              s.round.isNotEmpty ? s.round : 'Upcoming Schedule',
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: _kIndigo,
              ),
            ),
            const SizedBox(height: 8),
            if (s.applyStart != null || s.applyEnd != null)
              _scheduleMetaRow(
                'Application',
                _formatDateRange(s.applyStart, s.applyEnd),
                highlightValue: true,
              ),
            if (s.examStart != null || s.examEnd != null)
              _scheduleMetaRow(
                'Exam Date',
                _formatDateRange(s.examStart, s.examEnd),
                highlightValue: true,
              ),
            if (s.resultDate != null)
              _scheduleMetaRow(
                'Result Date',
                dateFmt.format(s.resultDate!),
                highlightValue: true,
              ),
            if (s.fee > 0)
              _scheduleMetaRow(
                'Exam Fee',
                '${feeFmt.format(s.fee)} KRW',
                highlightValue: true,
              ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: idx > 0
          ? const BoxDecoration(
              border: Border(
                top: BorderSide(color: Color(0xFFF0F0F0)),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  s.round.isNotEmpty ? s.round : 'Schedule ${idx + 1}',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: _kTextPrimary,
                  ),
                ),
              ),
              if (s.stage.isNotEmpty && s.stage != '단일') ...[
                const SizedBox(width: 8),
                _pillBadge(s.stage, _kSoftLavender, _kIndigo),
              ],
              if (dDayText != null) ...[
                const SizedBox(width: 6),
                _pillBadge(dDayText, _kTrackGray, const Color(0xFF4B5563)),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (s.applyStart != null || s.applyEnd != null)
            _scheduleMetaRow(
              'Application',
              _formatDateRange(s.applyStart, s.applyEnd),
            ),
          if (s.examStart != null || s.examEnd != null)
            _scheduleMetaRow(
              'Exam Date',
              _formatDateRange(s.examStart, s.examEnd),
            ),
          if (s.resultDate != null)
            _scheduleMetaRow(
              'Result Date',
              dateFmt.format(s.resultDate!),
            ),
          if (s.fee > 0)
            _scheduleMetaRow(
              'Exam Fee',
              '${feeFmt.format(s.fee)} KRW',
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cert = _cert;
    final feeFmt = NumberFormat('#,###');
    final dateFmt = DateFormat('yyyy.MM.dd');
    // [수정 - 3번] 시험 일정 날짜 오름차순 정렬
    final sortedSchedules = _getSortedSchedules(cert.schedules);

    return PopScope(
      // 로딩 중 뒤로가기 차단
      canPop: !_isBusy,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text(
            'Certification Details',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 18,
              color: Colors.black,
            ),
          ),
          centerTitle: true,
          backgroundColor: Colors.white,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.black),
            onPressed: _isBusy ? null : () => Navigator.pop(context),
          ),
          actions: [
            if (widget.onToggleBookmark != null &&
                !_isCheckingSchedules &&
                _scheduleSyncError == null)
              IconButton(
                tooltip:
                    _isBookmarked ? 'Remove from Saved' : 'Save Certification',
                onPressed: _isBusy ? null : _handleBookmarkTap,
                icon: Icon(
                  _isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                  color: _isBookmarked ? _kIndigo : Colors.black,
                  size: 22,
                ),
              ),
            const SizedBox(width: 4),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child:
                Divider(height: 1, thickness: 1, color: Colors.grey.shade200),
          ),
        ),
        // 만료 일정 정리 중이면 로딩 표시 / 장애 시 복구 재시도 화면 표시
        body: _isCheckingSchedules
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.black),
                    SizedBox(height: 14),
                    Text(
                      'Checking and updating exam schedules...',
                      style: TextStyle(fontSize: 14, color: _kTextSecondary),
                    ),
                  ],
                ),
              )
            : _scheduleSyncError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.wifi_off_rounded,
                            size: 44,
                            color: _kTextMuted,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _scheduleSyncError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 14,
                              color: _kTextSecondary,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 16),
                          OutlinedButton(
                            onPressed: _pruneExpiredSchedulesIfNeeded,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.black,
                              side: const BorderSide(color: Color(0xFFD1D5DB)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _kBorderGray),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (widget.isRecommended)
                                  _pillBadge(
                                      'Recommended', _kSoftLavender, _kIndigo),
                                _pillBadge(cert.certType, _kTrackGray,
                                    const Color(0xFF4B5563)),
                                _pillBadge(cert.category, _kTrackGray,
                                    const Color(0xFF4B5563)),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              cert.title,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: _kTextPrimary,
                              ),
                            ),
                            if (cert.aliases.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                cert.aliases.join(' · '),
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: _kTextMuted,
                                ),
                              ),
                            ],
                            if (cert.agency.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                cert.agency,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: _kTextSecondary,
                                ),
                              ),
                            ],
                            if (cert.description.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                cert.description,
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: Color(0xFF374151),
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _sectionCard(Icons.info_outline_rounded, 'Overview', [
                        _infoRow('Grade', cert.grade),
                        _infoRow('Schedule Type', cert.scheduleType,
                            showTopBorder: true),
                        _infoRow('Eligibility', cert.eligibility,
                            showTopBorder: true),
                        _infoRow('Exam Format', cert.examFormat,
                            showTopBorder: true),
                        _infoRow('Pass Criteria', cert.passCriteria,
                            showTopBorder: true),
                        _infoRow(
                          'Validity',
                          cert.validityMonths == null
                              ? 'Permanent'
                              : '${cert.validityMonths} months',
                          showTopBorder: true,
                        ),
                        if (cert.relatedJobs.isNotEmpty)
                          _infoRow(
                            'Related Jobs',
                            cert.relatedJobs.join(', '),
                            showTopBorder: true,
                          ),
                        if (cert.officialUrl.isNotEmpty)
                          _infoRow('Official Site', cert.officialUrl,
                              showTopBorder: true),
                      ]),
                      // 날짜순 정렬 + 가장 가까운 첫번째 일정 강조 표시
                      if (sortedSchedules.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _sectionCard(
                          Icons.calendar_today_rounded,
                          'Exam Schedules',
                          sortedSchedules.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final s = entry.value;
                            final isNearest =
                                idx == 0 && _scheduleSortAnchor(s) != null;
                            return _buildScheduleItemCard(
                              s,
                              idx,
                              isHighlightedNearest: isNearest,
                              feeFmt: feeFmt,
                              dateFmt: dateFmt,
                            );
                          }).toList(),
                        ),
                      ],
                      // 하단 달력 바로 추가 버튼 (기존 북마크 버튼과 동일한 크기: full width, height 48)
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: _isBusy ? null : _openAddToCalendarSheet,
                          icon: _isAddingToCalendar
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    color: _kIndigo,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.calendar_month_outlined,
                                  color: _kIndigo,
                                  size: 20,
                                ),
                          label: const Text(
                            'Add to Calendar',
                            style: TextStyle(
                              color: _kIndigo,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            side: const BorderSide(
                              color: _kIndigo,
                              width: 1.2,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      // 기존 북마크 토글 버튼
                      if (widget.onToggleBookmark != null) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: OutlinedButton.icon(
                            onPressed: _isBusy ? null : _handleBookmarkTap,
                            icon: Icon(
                              _isBookmarked
                                  ? Icons.bookmark
                                  : Icons.bookmark_border,
                              color: _isBookmarked ? _kIndigo : _kTextPrimary,
                              size: 20,
                            ),
                            label: Text(
                              _isBookmarked
                                  ? 'Saved'
                                  : 'Save Certification',
                              style: TextStyle(
                                color: _isBookmarked ? _kIndigo : _kTextPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: Colors.white,
                              side: BorderSide(
                                color: _isBookmarked ? _kIndigo : _kBorderGray,
                                width: 1.2,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (widget.onRegisterToMyCerts != null) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton.icon(
                            onPressed:
                                _isBusy ? null : widget.onRegisterToMyCerts,
                            icon: const Icon(Icons.add_rounded,
                                color: _kIndigo, size: 20),
                            label: const Text(
                              'Add to My Certs',
                              style: TextStyle(
                                color: _kIndigo,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _kSoftLavender,
                              elevation: 0,
                              shadowColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
      ),
    );
  }

  Widget _pillBadge(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  Widget _scheduleMetaRow(
    String label,
    String value, {
    bool highlightValue = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: highlightValue ? const Color(0xFF4338CA) : _kTextSecondary,
              fontWeight: highlightValue ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: highlightValue ? FontWeight.w700 : FontWeight.w600,
              color: _kTextPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
// 나의 자격증 등록 / 수정 바텀시트
// ===========================================================================

class _MyCertFormSheet extends StatefulWidget {
  final List<Certification> allCerts;
  final UserCertification? editingCert;
  final Certification? prefillFromMaster;

  const _MyCertFormSheet({
    required this.allCerts,
    this.editingCert,
    this.prefillFromMaster,
  });

  @override
  State<_MyCertFormSheet> createState() => _MyCertFormSheetState();
}

class _MyCertFormSheetState extends State<_MyCertFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleController;
  late final TextEditingController _categoryController;
  late final TextEditingController _agencyController;
  late final TextEditingController _gradeController;
  late final TextEditingController _licenseNoController;
  late final TextEditingController _memoController;

  String? _linkedCertId;
  int? _linkedValidityMonths;
  DateTime? _acquiredDate;
  DateTime? _expiryDate;
  bool _isPermanent = true;
  bool _triedSubmit = false;

  bool get _isEditing => widget.editingCert != null;

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  Certification? get _selectedMasterCert {
    if (_linkedCertId == null) return null;
    for (final c in widget.allCerts) {
      if (c.id == _linkedCertId) return c;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final edit = widget.editingCert;
    final master = widget.prefillFromMaster;

    _linkedCertId = edit?.certId ?? master?.id;
    _linkedValidityMonths = master?.validityMonths;

    _titleController =
        TextEditingController(text: edit?.title ?? master?.title ?? '');
    _categoryController =
        TextEditingController(text: edit?.category ?? master?.category ?? '');
    _agencyController =
        TextEditingController(text: edit?.agency ?? master?.agency ?? '');
    _gradeController = TextEditingController(
      text: edit?.gradeOrScore ?? master?.grade ?? '',
    );
    _licenseNoController =
        TextEditingController(text: edit?.licenseNumber ?? '');
    _memoController = TextEditingController(text: edit?.memo ?? '');

    _acquiredDate =
    edit?.acquiredDate != null ? _dateOnly(edit!.acquiredDate!) : null;
    _expiryDate =
    edit?.expiryDate != null ? _dateOnly(edit!.expiryDate!) : null;
    _isPermanent = edit != null
        ? edit.expiryDate == null
        : (master?.validityMonths == null);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _categoryController.dispose();
    _agencyController.dispose();
    _gradeController.dispose();
    _licenseNoController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  Future<void> _openMasterCertPicker() async {
    FocusScope.of(context).unfocus();
    final selected = await showModalBottomSheet<Certification>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _MasterCertSearchSheet(
        allCerts: widget.allCerts,
        selectedCertId: _linkedCertId,
      ),
    );
    if (selected != null && mounted) {
      _applyMasterCert(selected);
    }
  }

  void _applyMasterCert(Certification? cert) {
    if (cert == null) return;
    setState(() {
      _linkedCertId = cert.id;
      _linkedValidityMonths = cert.validityMonths;
      _titleController.text = cert.title;
      _categoryController.text = cert.category;
      _agencyController.text = cert.agency;
      _gradeController.text = cert.grade;

      if (cert.validityMonths == null) {
        _isPermanent = true;
        _expiryDate = null;
      } else {
        _isPermanent = false;
        if (_acquiredDate != null) {
          _expiryDate = DateTime(
            _acquiredDate!.year,
            _acquiredDate!.month + cert.validityMonths!,
            _acquiredDate!.day,
          );
        }
      }
    });
  }

  Future<void> _pickDate({required bool isAcquired}) async {
    final today = _dateOnly(DateTime.now());
    final acquiredDay =
    _acquiredDate != null ? _dateOnly(_acquiredDate!) : null;
    final expiryDay = _expiryDate != null ? _dateOnly(_expiryDate!) : null;

    // 만료일 선택 시 취득일 이전 날짜는 달력에서 아예 선택 불가 처리
    final firstDate =
    isAcquired ? DateTime(1990) : (acquiredDay ?? DateTime(1990));
    final lastDate = isAcquired ? today : DateTime(2100);

    var initial = isAcquired
        ? (acquiredDay ?? today)
        : (expiryDay ?? (acquiredDay ?? today).add(const Duration(days: 365)));
    if (initial.isBefore(firstDate)) initial = firstDate;
    if (initial.isAfter(lastDate)) initial = lastDate;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      selectableDayPredicate: isAcquired
          ? null
          : (day) {
        if (acquiredDay == null) return true;
        return !_dateOnly(day).isBefore(acquiredDay);
      },
    );

    if (picked == null) return;
    final pickedDay = _dateOnly(picked);

    setState(() {
      if (isAcquired) {
        _acquiredDate = pickedDay;
        if (!_isPermanent) {
          // 취득일을 기존 만료일보다 뒤로 변경한 경우 자동 보정
          if (_expiryDate != null &&
              _dateOnly(_expiryDate!).isBefore(pickedDay)) {
            if (_linkedValidityMonths != null) {
              _expiryDate = DateTime(
                pickedDay.year,
                pickedDay.month + _linkedValidityMonths!,
                pickedDay.day,
              );
            } else {
              _expiryDate = null;
            }
          } else if (_linkedValidityMonths != null && _expiryDate == null) {
            _expiryDate = DateTime(
              pickedDay.year,
              pickedDay.month + _linkedValidityMonths!,
              pickedDay.day,
            );
          }
        }
      } else {
        if (acquiredDay != null && pickedDay.isBefore(acquiredDay)) return;
        _expiryDate = pickedDay;
      }
    });
  }

  String? _validateExpiry() {
    if (_isPermanent) return null;
    if (_expiryDate == null) return 'Select an expiry date.';
    if (_acquiredDate != null &&
        _dateOnly(_expiryDate!).isBefore(_dateOnly(_acquiredDate!))) {
      return "Can't be before acquired date.";
    }
    return null;
  }

  void _submit() {
    setState(() => _triedSubmit = true);
    final formValid = _formKey.currentState?.validate() ?? false;
    if (!formValid || _validateExpiry() != null) return;

    final id = widget.editingCert?.id ??
        'mycert_${DateTime.now().microsecondsSinceEpoch}';

    final myCert = UserCertification(
      id: id,
      certId: _linkedCertId,
      title: _titleController.text.trim(),
      category: _categoryController.text.trim().isEmpty
          ? 'Other'
          : _categoryController.text.trim(),
      agency: _agencyController.text.trim(),
      gradeOrScore: _gradeController.text.trim(),
      acquiredDate: _acquiredDate,
      expiryDate: _isPermanent ? null : _expiryDate,
      licenseNumber: _licenseNoController.text.trim(),
      memo: _memoController.text.trim(),
    );

    Navigator.pop(context, myCert);
  }

  InputDecoration _inputDecoration(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: const TextStyle(fontSize: 13.5, color: _kTextSecondary),
      hintStyle: const TextStyle(fontSize: 13.5, color: _kTextMuted),
      filled: true,
      fillColor: _kSurfaceGray,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _kBorderGray),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _kBorderGray),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _kIndigo, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final dateFmt = DateFormat('yyyy.MM.dd');
    final selectedMaster = _selectedMasterCert;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        _isEditing
                            ? 'Edit My Certification'
                            : 'Add My Certification',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: _kTextPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: _kTextSecondary),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (!_isEditing && widget.allCerts.isNotEmpty) ...[
                  InkWell(
                    onTap: _openMasterCertPicker,
                    borderRadius: BorderRadius.circular(12),
                    child: InputDecorator(
                      decoration: _inputDecoration('Select from DB (Optional)'),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.search,
                            size: 18,
                            color: _kTextMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              selectedMaster?.title ??
                                  'Search certification from DB',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                color: selectedMaster != null
                                    ? _kTextPrimary
                                    : _kTextMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 20,
                            color: _kTextSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: _titleController,
                  maxLength: 60,
                  decoration: _inputDecoration(
                    'Certification Name *',
                    hint: 'e.g. SQLD, TOEIC, OPIc',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Please enter a certification name.'
                      : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _categoryController,
                        maxLength: 30,
                        decoration: _inputDecoration(
                          'Category',
                          hint: 'e.g. IT/Software',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _gradeController,
                        maxLength: 20,
                        decoration: _inputDecoration(
                          'Grade / Score',
                          hint: 'e.g. Level 1, 920',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _agencyController,
                  maxLength: 50,
                  decoration: _inputDecoration(
                    'Issuing Agency',
                    hint: 'e.g. HRD Korea',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => _pickDate(isAcquired: true),
                        borderRadius: BorderRadius.circular(12),
                        child: InputDecorator(
                          decoration: _inputDecoration('Acquired Date'),
                          child: Text(
                            _acquiredDate != null
                                ? dateFmt.format(_acquiredDate!)
                                : 'Select date',
                            style: TextStyle(
                              fontSize: 14,
                              color: _acquiredDate != null
                                  ? _kTextPrimary
                                  : _kTextMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: _isPermanent
                            ? null
                            : () => _pickDate(isAcquired: false),
                        borderRadius: BorderRadius.circular(12),
                        child: InputDecorator(
                          decoration: _inputDecoration('Expiry Date').copyWith(
                            errorText: _triedSubmit ? _validateExpiry() : null,
                            errorMaxLines: 4,
                          ),
                          child: Text(
                            _isPermanent
                                ? 'Permanent'
                                : (_expiryDate != null
                                ? dateFmt.format(_expiryDate!)
                                : 'Select date'),
                            style: TextStyle(
                              fontSize: 14,
                              color: _isPermanent || _expiryDate == null
                                  ? _kTextMuted
                                  : _kTextPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Permanent validity (no expiry date)',
                    style: TextStyle(fontSize: 13.5, color: _kTextPrimary),
                  ),
                  value: _isPermanent,
                  activeThumbColor: Colors.black,
                  onChanged: (value) {
                    setState(() {
                      _isPermanent = value;
                      if (value) {
                        _expiryDate = null;
                      } else if (_acquiredDate != null &&
                          _linkedValidityMonths != null) {
                        _expiryDate = DateTime(
                          _acquiredDate!.year,
                          _acquiredDate!.month + _linkedValidityMonths!,
                          _acquiredDate!.day,
                        );
                      }
                    });
                  },
                ),
                TextFormField(
                  controller: _licenseNoController,
                  maxLength: 30,
                  decoration: _inputDecoration(
                    'License Number (Optional)',
                    hint: 'e.g. SQLD-0541234',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _memoController,
                  maxLines: 2,
                  maxLength: 200,
                  decoration: _inputDecoration(
                    'Memo (Optional)',
                    hint: 'Additional notes',
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      _isEditing ? 'Save Changes' : 'Add',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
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
}

// DB에 있는 자격증 추가할 때
class _MasterCertSearchSheet extends StatefulWidget {
  final List<Certification> allCerts;
  final String? selectedCertId;

  const _MasterCertSearchSheet({
    required this.allCerts,
    this.selectedCertId,
  });

  @override
  State<_MasterCertSearchSheet> createState() => _MasterCertSearchSheetState();
}

class _MasterCertSearchSheetState extends State<_MasterCertSearchSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Certification> get _filteredCerts {
    final q = _query.trim().toLowerCase();
    final list = q.isEmpty
        ? List<Certification>.from(widget.allCerts)
        : widget.allCerts.where((cert) {
      return cert.title.toLowerCase().contains(q) ||
          cert.agency.toLowerCase().contains(q) ||
          cert.category.toLowerCase().contains(q) ||
          cert.aliases.any((a) => a.toLowerCase().contains(q));
    }).toList();

    list.sort((a, b) => a.title.compareTo(b.title));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final filtered = _filteredCerts;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.72,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 12, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Select Certification from DB',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: _kTextPrimary,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: _kTextSecondary),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: _kSurfaceGray,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _kBorderGray),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      const Icon(Icons.search, color: _kTextMuted, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: (value) => setState(() => _query = value),
                          style: const TextStyle(fontSize: 14),
                          decoration: const InputDecoration(
                            hintText: 'Search name, agency, or category',
                            hintStyle: TextStyle(
                              color: _kTextMuted,
                              fontSize: 14,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                      if (_query.isNotEmpty)
                        IconButton(
                          icon: const Icon(
                            Icons.close,
                            size: 18,
                            color: _kTextMuted,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                child: Text(
                  '${filtered.length} ${filtered.length == 1 ? 'cert' : 'certs'}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: _kTextSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const Divider(height: 1, thickness: 1, color: _kBorderGray),
              Expanded(
                child: filtered.isEmpty
                    ? const Center(
                  child: Text(
                    'No matching certifications found.',
                    style: TextStyle(color: _kTextMuted, fontSize: 14),
                  ),
                )
                    : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const Divider(
                    height: 1,
                    indent: 20,
                    endIndent: 20,
                    color: Color(0xFFF3F4F6),
                  ),
                  itemBuilder: (context, index) {
                    final cert = filtered[index];
                    final isSelected = cert.id == widget.selectedCertId;
                    final meta = cert.agency.isNotEmpty
                        ? '${cert.agency} · ${cert.category}'
                        : cert.category;

                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 2,
                      ),
                      onTap: () => Navigator.pop(context, cert),
                      title: Text(
                        cert.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: isSelected ? _kIndigo : _kTextPrimary,
                        ),
                      ),
                      subtitle: meta.isNotEmpty
                          ? Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: _kTextSecondary,
                        ),
                      )
                          : null,
                      trailing: isSelected
                          ? const Icon(
                        Icons.check_rounded,
                        color: _kIndigo,
                        size: 20,
                      )
                          : null,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
