import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/job_recommendation.dart';
import 'package:group_project/data/network.dart';
import 'package:group_project/utils/block_overlay.dart';
import 'package:group_project/data/schedule.dart';
import 'package:group_project/screen/add_schedule_screen.dart' show kColorPalette;

// AI 사용 UI 디자인
const Color _kIndigo = Color(0xFF4F46E5);
const Color _kUrgentRed = Color(0xFFDC2626);
const Color _kTextPrimary = Color(0xFF111827);
const Color _kTextSecondary = Color(0xFF6B7280);
const Color _kTextMuted = Color(0xFF9CA3AF);
const Color _kSurfaceGray = Color(0xFFF6F7F9);
const Color _kTrackGray = Color(0xFFF3F4F6);
const Color _kBorderGray = Color(0xFFE5E7EB);

const Color _kSoftLavender = Color(0xFFEEF2FF);
const Color _kUrgentRedBg = Color(0xFFFEF2F2);

enum _JobTab { all, scraped }

enum _JobSort {
  recommended('Recommended'),
  deadline('Deadline'),
  latest('Latest'),
  title('Title');

  const _JobSort(this.label);

  final String label;
}

class JobListScreen extends StatefulWidget {
  final UserData ud;
  final Announcement? initialJob;

  const JobListScreen({super.key, required this.ud, this.initialJob});

  @override
  State<JobListScreen> createState() => _JobListScreenState();
}

// AI 사용 코드
class _JobListScreenState extends State<JobListScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<Announcement> _allJobs = [];
  bool _isLoading = false;
  String? _errorMessage;
  bool _isMutatingJobs = false;
  bool _isFetchingJobs = false;
  bool _isReRecommending = false;

  Announcement? _pendingInitialJob;

  _JobTab _selectedTab = _JobTab.all;
  _JobSort _sort = _JobSort.recommended;
  String _searchQuery = '';

  bool _onlyRecommended = false; // 추천 공고만 보기
  bool _entryLevelOnly = false; // 신입·경력무관 공고만 보기
  bool _closingSoonOnly = false; // 마감 임박(D-7 이내) 공고만 보기
  bool _recentOnly = false; // 최근 등록(7일 이내) 공고만 보기

  bool get _hasActiveFilter =>
      _onlyRecommended || _entryLevelOnly || _closingSoonOnly || _recentOnly;

  // 북마크 토글용
  late final Set<String> _bookmarkedIds =
      Set<String>.from(widget.ud.scrapedIds);
  late Set<String> _lastSavedBookmarkedIds =
      Set<String>.from(widget.ud.scrapedIds);
  bool _isSavingBookmark = false;
  bool _hasPendingBookmarkSave = false;
  bool _shouldNotifySaveError = false;

  // 변경 작업 총괄
  bool get _isBusy => _isMutatingJobs || _isSavingBookmark || _isReRecommending;

  Set<String> get _recommendedIds => widget.ud.ancList.map((e) => e.id).toSet();

  // 전체 공고와 유저 추천 공고를 합쳐 ID 기준 중복 없이 반환
  List<Announcement> get _combinedJobs {
    final map = <String, Announcement>{};
    for (final anc in _allJobs) {
      map[anc.id] = anc;
    }
    for (final anc in widget.ud.ancList) {
      map.putIfAbsent(anc.id, () => anc);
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
    _pendingInitialJob = widget.initialJob;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadAllJobs(showSnackBarOnError: _pendingInitialJob != null);
    });
  }

  @override
  void dispose() {
    _reRecommendRequestId++;
    clearTouchBlock(context);
    _searchController.dispose();
    super.dispose();
  }


  Future<void> _openJobDetail(Announcement anc) async {
    final isRecommended = _recommendedIds.contains(anc.id);
    final isBookmarked = _bookmarkedIds.contains(anc.id);

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => JobDetailPage(
          ud: widget.ud,
          anc: anc,
          isRecommended: isRecommended,
          initialIsBookmarked: isBookmarked,
          onToggleBookmark: () => _toggleBookmark(anc.id),
        ),
      ),
    );
    if (mounted) setState(() {});
  }


  Future<void> _loadAllJobs({bool showSnackBarOnError = false}) async {

    if (_isFetchingJobs || _isReRecommending) return;
    _isFetchingJobs = true;

    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    touchBlock(context, true);

    Announcement? jobToAutoOpen;
    bool missingInitialJob = false;

    try {
      final jobs = await JobRecommendationService.fetchAllJobsFromDb();

      if (mounted) {
        setState(() => _isMutatingJobs = true);
      } else {
        _isMutatingJobs = true;
      }
      try {
        await JobRecommendationService.pruneStaleRecommendedJobs(
          widget.ud,
          cachedAllJobs: jobs,
        );
      } catch (_) {
      } finally {
        if (mounted) {
          setState(() => _isMutatingJobs = false);
        } else {
          _isMutatingJobs = false;
        }
      }

      if (!mounted) return;
      setState(() {
        _allJobs = jobs;
        _isLoading = false;
      });
      _cleanupGhostBookmarks();

      // 홈에서 선택한 추천 공고가 있으면 최신 전체 목록에서 매칭해 상세 페이지로 자동 연결
      if (_pendingInitialJob != null) {
        final targetId = _pendingInitialJob!.id;
        _pendingInitialJob = null;

        for (final job in jobs) {
          if (job.id == targetId) {
            jobToAutoOpen = job;
            break;
          }
        }
        if (jobToAutoOpen == null) {
          missingInitialJob = true;
        }
      }
    } on NetworkException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
      if (showSnackBarOnError || _pendingInitialJob != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (!mounted) return;
      const msg =
          'An error occurred while loading job postings. Please try again later.';
      setState(() {
        _errorMessage = msg;
        _isLoading = false;
      });
      if (showSnackBarOnError || _pendingInitialJob != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(msg)));
      }
    } finally {
      clearTouchBlock(context);
      _isFetchingJobs = false;
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
    }

    if (!mounted) return;
    if (jobToAutoOpen != null) {
      await _openJobDetail(jobToAutoOpen);
    } else if (missingInitialJob) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This job posting is no longer available.'),
        ),
      );
    }
  }

  // AI 사용 코드
  Future<void> _confirmAndReRecommendJobs() async {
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
            'Re-recommend Jobs',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
          content: const Text(
            'Update your AI-recommended jobs based on your current target roles and companies?',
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
    await _reRecommendJobs();
  }

  // AI 사용 코드
  Future<void> _reRecommendJobs() async {
    if (_isBusy) return;

    final requestId = ++_reRecommendRequestId;
    final prevAncList = List<Announcement>.from(widget.ud.ancList);

    setState(() {
      _isReRecommending = true;
      _errorMessage = null;
    });
    touchBlock(context, true);

    try {
      if (!await Network.isOnline()) {
        throw Network.offline;
      }
      if (_isReRecommendCancelled(requestId)) return;

      final latestJobs = await JobRecommendationService.fetchAllJobsFromDb();
      if (_isReRecommendCancelled(requestId)) return;

      final count = await JobRecommendationService.syncRecommendedJobs(
        widget.ud,
        saveToDb: false,
        cachedAllJobs: latestJobs,
      );
      if (_isReRecommendCancelled(requestId)) {
        widget.ud.ancList = prevAncList;
        return;
      }

      final saved = await UserManager.save(widget.ud);
      if (!saved) {
        widget.ud.ancList = prevAncList;
        throw Network.noResponse;
      }
      if (_isReRecommendCancelled(requestId)) return;

      _dismissCancelDialogIfOpen();
      setState(() {
        _allJobs = latestJobs;
        _pendingInitialJob = null;
      });
      _cleanupGhostBookmarks();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count > 0
                ? 'Updated recommendations: $count ${count == 1 ? 'job' : 'jobs'} matched.'
                : 'No matching jobs found for your current preferences.',
          ),
        ),
      );
    } on NetworkException catch (e) {
      widget.ud.ancList = prevAncList;
      if (_isReRecommendCancelled(requestId)) return;
      _dismissCancelDialogIfOpen();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      widget.ud.ancList = prevAncList;
      if (_isReRecommendCancelled(requestId)) return;
      _dismissCancelDialogIfOpen();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
          Text('Failed to update job recommendations. Please try again.'),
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

  int _daysRemaining(DateTime endPeriod) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = DateTime(endPeriod.year, endPeriod.month, endPeriod.day);
    return end.difference(today).inDays;
  }

  int _daysSincePosted(DateTime startPeriod) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start =
        DateTime(startPeriod.year, startPeriod.month, startPeriod.day);
    return today.difference(start).inDays;
  }

  bool _isEntryLevel(String target) {
    final lower = target.toLowerCase();
    return lower.contains('신입') ||
        lower.contains('무관') ||
        lower.contains('관계없음') ||
        lower.contains('any experience') ||
        lower.contains('no experience') ||
        lower.contains('entry') ||
        lower.contains('intern');
  }

  String _formatDDay(DateTime endPeriod) {
    final diff = _daysRemaining(endPeriod);
    if (diff > 0) return 'D-$diff';
    if (diff == 0) return 'D-Day';
    return 'Closed';
  }

  int _compareByDeadline(Announcement a, Announcement b) {
    final diffA = _daysRemaining(a.endPeriod);
    final diffB = _daysRemaining(b.endPeriod);
    final expiredA = diffA < 0;
    final expiredB = diffB < 0;
    if (expiredA != expiredB) return expiredA ? 1 : -1;
    return a.endPeriod.compareTo(b.endPeriod);
  }

  List<Announcement> get _filteredJobs {
    final recommendedSet = _recommendedIds;
    final source = _selectedTab == _JobTab.all
        ? _allJobs
        : _combinedJobs
            .where((anc) => _bookmarkedIds.contains(anc.id))
            .toList();
    final query = _searchQuery.trim().toLowerCase();

    final list = source.where((anc) {
      if (_onlyRecommended && !recommendedSet.contains(anc.id)) {
        return false;
      }
      if (_entryLevelOnly && !_isEntryLevel(anc.target)) {
        return false;
      }
      if (_closingSoonOnly) {
        final daysLeft = _daysRemaining(anc.endPeriod);
        if (daysLeft < 0 || daysLeft > 7) return false;
      }
      if (_recentOnly) {
        final daysSince = _daysSincePosted(anc.startPeriod);
        if (daysSince < 0 || daysSince > 7) return false;
      }
      if (query.isEmpty) return true;
      return anc.title.toLowerCase().contains(query) ||
          anc.target.toLowerCase().contains(query) ||
          anc.company.toLowerCase().contains(query) ||
          anc.jobCategory.toLowerCase().contains(query) ||
          anc.workLocation.toLowerCase().contains(query) ||
          anc.techStack.any((t) => t.toLowerCase().contains(query));
    }).toList();

    list.sort((a, b) {
      switch (_sort) {
        case _JobSort.recommended:
          final recA = recommendedSet.contains(a.id) ? 0 : 1;
          final recB = recommendedSet.contains(b.id) ? 0 : 1;
          if (recA != recB) return recA.compareTo(recB);
          return _compareByDeadline(a, b);
        case _JobSort.deadline:
          return _compareByDeadline(a, b);
        case _JobSort.latest:
          return b.startPeriod.compareTo(a.startPeriod);
        case _JobSort.title:
          return a.title.compareTo(b.title);
      }
    });

    return list;
  }

  void _openFilterSheet() {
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
                        if (_hasActiveFilter)
                          TextButton(
                            onPressed: () {
                              setModalState(() {
                                _onlyRecommended = false;
                                _entryLevelOnly = false;
                                _closingSoonOnly = false;
                                _recentOnly = false;
                              });
                              setState(() {
                                _onlyRecommended = false;
                                _entryLevelOnly = false;
                                _closingSoonOnly = false;
                                _recentOnly = false;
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
                      value: _onlyRecommended,
                      activeThumbColor: Colors.black,
                      onChanged: (value) {
                        setModalState(() => _onlyRecommended = value);
                        setState(() => _onlyRecommended = value);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Entry-level / Any experience'),
                      value: _entryLevelOnly,
                      activeThumbColor: Colors.black,
                      onChanged: (value) {
                        setModalState(() => _entryLevelOnly = value);
                        setState(() => _entryLevelOnly = value);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Closing soon (within 7 days)'),
                      value: _closingSoonOnly,
                      activeThumbColor: Colors.black,
                      onChanged: (value) {
                        setModalState(() => _closingSoonOnly = value);
                        setState(() => _closingSoonOnly = value);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Recently posted (within 7 days)'),
                      value: _recentOnly,
                      activeThumbColor: Colors.black,
                      onChanged: (value) {
                        setModalState(() => _recentOnly = value);
                        setState(() => _recentOnly = value);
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

  void _cleanupGhostBookmarks() {
    if (_allJobs.isEmpty) return;

    final validIds = _combinedJobs.map((anc) => anc.id).toSet();
    final ghostIds = _bookmarkedIds.difference(validIds);
    if (ghostIds.isEmpty) return;

    setState(() {
      _bookmarkedIds.removeAll(ghostIds);
      widget.ud.scrapedIds = _bookmarkedIds.toList();
    });

    _persistBookmarks(silent: true);
  }

  Future<bool> _toggleBookmark(String id) async {
    setState(() {
      if (_bookmarkedIds.contains(id)) {
        _bookmarkedIds.remove(id);
      } else {
        _bookmarkedIds.add(id);
      }
      widget.ud.scrapedIds = _bookmarkedIds.toList();
    });

    await _persistBookmarks();
    return _bookmarkedIds.contains(id);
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
        final snapshot = Set<String>.from(_bookmarkedIds);
        widget.ud.scrapedIds = snapshot.toList();

        final saved = await UserManager.save(widget.ud);
        if (saved) {
          _lastSavedBookmarkedIds = snapshot;
        } else {
          if (mounted) {
            setState(() {
              _bookmarkedIds
                ..clear()
                ..addAll(_lastSavedBookmarkedIds);
              widget.ud.scrapedIds = _bookmarkedIds.toList();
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

  Widget _buildSegmentedTabBar() {
    final isAllSelected = _selectedTab == _JobTab.all;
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
              onTap: () => setState(() => _selectedTab = _JobTab.all),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isAllSelected ? Colors.black : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'All',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isAllSelected ? Colors.white : _kTextSecondary,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _selectedTab = _JobTab.scraped),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: !isAllSelected ? Colors.black : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Saved',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: !isAllSelected ? Colors.white : _kTextSecondary,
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
                  'Updating job recommendations...',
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
    final jobs = _filteredJobs;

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
            'Job Postings',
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
              tooltip: 'Re-recommend Jobs',
              onPressed: _isBusy ? null : _confirmAndReRecommendJobs,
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
                // 전체 / 스크랩 세그먼트 탭
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  child: _buildSegmentedTabBar(),
                ),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: _kSurfaceGray,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(width: 14),
                        const Icon(Icons.search, color: _kTextMuted, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            onChanged: (value) =>
                                setState(() => _searchQuery = value),
                            style: const TextStyle(fontSize: 14),
                            decoration: const InputDecoration(
                              hintText: 'Search jobs, companies, or roles',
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
                        if (_searchQuery.isNotEmpty)
                          IconButton(
                            icon: const Icon(
                              Icons.close,
                              size: 18,
                              color: _kTextMuted,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          ),
                        IconButton(
                          onPressed: _openFilterSheet,
                          icon: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(
                                Icons.tune,
                                size: 20,
                                color: _hasActiveFilter
                                    ? _kIndigo
                                    : _kTextSecondary,
                              ),
                              if (_hasActiveFilter)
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
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // 건수 & 정렬 드롭다운
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${jobs.length} ${jobs.length == 1 ? 'job' : 'jobs'}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: _kTextSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      PopupMenuButton<_JobSort>(
                        color: Colors.white,
                        initialValue: _sort,
                        onSelected: (value) => setState(() => _sort = value),
                        itemBuilder: (context) => _JobSort.values
                            .map(
                              (s) => PopupMenuItem<_JobSort>(
                            value: s,
                            child: Text(
                              s.label,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: _sort == s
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
                              _sort.label,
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

                // 리스트 출력
                Expanded(
                  child: _buildJobListBody(jobs),
                ),
              ],
            ),
            if (_isReRecommending) _buildReRecommendOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildJobListBody(List<Announcement> jobs) {
    if (_selectedTab == _JobTab.all && _isLoading && _allJobs.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.black),
            if (_pendingInitialJob != null) ...[
              const SizedBox(height: 14),
              const Text(
                'Loading job details...',
                style: TextStyle(fontSize: 14, color: _kTextSecondary),
              ),
            ],
          ],
        ),
      );
    }

    if (_selectedTab == _JobTab.all &&
        _errorMessage != null &&
        _allJobs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded, size: 44, color: _kTextMuted),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  color: _kTextSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => _loadAllJobs(showSnackBarOnError: true),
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

    if (jobs.isEmpty) {
      return RefreshIndicator(
        color: Colors.black,
        onRefresh: () => _loadAllJobs(showSnackBarOnError: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.of(context).size.height * 0.45,
              child: Center(
                child: Text(
                  (_searchQuery.isNotEmpty || _hasActiveFilter)
                      ? 'No search results found.'
                      : (_selectedTab == _JobTab.scraped
                      ? 'No saved job postings.'
                      : 'No job postings available.'),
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
      onRefresh: () => _loadAllJobs(showSnackBarOnError: true),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: jobs.length,
        separatorBuilder: (_, __) => const SizedBox(
          height: 12,
        ),
        itemBuilder: (context, index) => _buildJobItem(jobs[index]),
      ),
    );
  }

  Widget _buildJobItem(Announcement anc) {
    final isRecommended = _recommendedIds.contains(anc.id);
    final isBookmarked = _bookmarkedIds.contains(anc.id);
    final daysLeft = _daysRemaining(anc.endPeriod);
    final dDayText = _formatDDay(anc.endPeriod);
    final isExpired = daysLeft < 0;
    final isUrgent = !isExpired && daysLeft <= 3;

    final Color dDayColor =
    isExpired ? _kTextMuted : (isUrgent ? _kUrgentRed : _kTextSecondary);

    final String deadlineText =
    isExpired ? 'Closed' : '~${DateFormat('MM/dd').format(anc.endPeriod)}';

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openJobDetail(anc),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _kBorderGray, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          if (isRecommended) ...[
                            const TextSpan(
                              text: 'Recommended',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: _kIndigo,
                              ),
                            ),
                            const TextSpan(
                              text: ' · ',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: _kTextMuted,
                              ),
                            ),
                          ],
                          TextSpan(
                            text: dDayText,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight:
                              isUrgent ? FontWeight.w700 : FontWeight.w600,
                              color: dDayColor,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _toggleBookmark(anc.id),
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
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          anc.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: isExpired ? _kTextMuted : _kTextPrimary,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${anc.target} · $deadlineText',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: _kTextSecondary,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(
                    width: 8,
                  ),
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
}

// 공고 카드 선택 시 이동하는 공고 상세 페이지 (CertificationDetailPage UI 패턴 동일 적용)
// AI를 통한 UI 코드 생성
// 공고 상세페이지 달력 추가 바텀시트용 선택 항목 모델
class _JobCalendarOption {
  final String title;
  final String subtitle;
  final String badge;
  final DateTime date;

  const _JobCalendarOption({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.date,
  });
}

// 공고 카드 선택 시 이동하는 공고 상세 페이지 (CertificationDetailPage UI 패턴 동일 적용)
class JobDetailPage extends StatefulWidget {
  final UserData ud;
  final Announcement anc;
  final bool isRecommended;
  final bool initialIsBookmarked;
  final Future<bool> Function()? onToggleBookmark;

  const JobDetailPage({
    super.key,
    required this.ud,
    required this.anc,
    this.isRecommended = false,
    this.initialIsBookmarked = false,
    this.onToggleBookmark,
  });

  @override
  State<JobDetailPage> createState() => _JobDetailPageState();
}

class _JobDetailPageState extends State<JobDetailPage> {
  late bool _isBookmarked;
  bool _isTogglingBookmark = false;
  bool _isAddingToCalendar = false;
  bool _isOpeningCalendarSheet = false;

  bool get _isBusy => _isAddingToCalendar || _isTogglingBookmark;

  @override
  void initState() {
    super.initState();
    _isBookmarked = widget.initialIsBookmarked;
  }

  @override
  void dispose() {
    clearTouchBlock(context);
    super.dispose();
  }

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

  // 공고 일정(지원 시작일 / 마감일)에서 달력 추가 옵션 생성
  List<_JobCalendarOption> _buildCalendarOptions(Announcement anc) {
    final options = <_JobCalendarOption>[
      _JobCalendarOption(
        title: '${anc.title} (Apply Start)',
        subtitle: 'Application Start',
        badge: 'Apply Start',
        date: anc.startPeriod,
      ),
    ];

    if (!_isSameDate(anc.startPeriod, anc.endPeriod)) {
      options.add(
        _JobCalendarOption(
          title: '${anc.title} (Deadline)',
          subtitle: 'Application Deadline',
          badge: 'Deadline',
          date: anc.endPeriod,
        ),
      );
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
  bool _isOptionAlreadyAdded(_JobCalendarOption opt, String companyKey) {
    return widget.ud.scheduleList.any(
          (item) =>
      item.title == opt.title &&
          item.company == companyKey &&
          _isSameDate(item.date, opt.date),
    );
  }

  // 달력에 추가할 공고 일정 선택 바텀시트 열기
  Future<void> _openAddToCalendarSheet() async {
    if (_isBusy || _isOpeningCalendarSheet) return;
    _isOpeningCalendarSheet = true;

    try {
      final anc = widget.anc;
      final options = _buildCalendarOptions(anc);
      if (options.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No specific dates available to add to Calendar.'),
          ),
        );
        return;
      }

      final companyKey = _resolveCompanyKey(
        anc.company.isNotEmpty ? anc.company : anc.title,
      );
      final dateFmt = DateFormat('yyyy.MM.dd (E)');

      final selected = await showModalBottomSheet<_JobCalendarOption>(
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
                maxHeight: MediaQuery.of(sheetContext).size.height * 0.55,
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
                          'Add Job Schedule to Calendar',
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
                      'Select a date below to add it directly to your calendar.',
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
                                                    ? _kUrgentRedBg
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
    } finally {
      _isOpeningCalendarSheet = false;
    }
  }

  // 선택한 일정을 달력에 저장 + 화면잠금 + 장애 발생 시 원복
  Future<void> _addScheduleToCalendar(
      _JobCalendarOption opt,
      String companyKey,
      ) async {
    if (_isAddingToCalendar) return;

    setState(() => _isAddingToCalendar = true);
    touchBlock(context, true);

    final prevSchedules = List<ScheduleItem>.from(widget.ud.scheduleList);
    final prevCompanyColors = Map<String, int>.from(widget.ud.companyColors);

    try {
      if (!await Network.isOnline()) {
        throw Network.offline;
      }

      if (companyKey.isNotEmpty &&
          !widget.ud.companyColors.containsKey(companyKey)) {
        widget.ud.companyColors[companyKey] =
        kColorPalette[widget.ud.companyColors.length % kColorPalette.length];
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
      widget.ud.scheduleList
        ..clear()
        ..addAll(prevSchedules);
      widget.ud.companyColors
        ..clear()
        ..addAll(prevCompanyColors);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to add schedule to Calendar. Please try again.'),
        ),
      );
    } finally {
      clearTouchBlock(context);
      if (mounted) {
        setState(() => _isAddingToCalendar = false);
      }
    }
  }

  Future<void> _handleBookmarkTap() async {
    if (_isBusy || widget.onToggleBookmark == null) return;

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
            width: 112,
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

  Widget _bulletSubSection(
      String subTitle,
      List<String> items, {
        bool showTopBorder = false,
      }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: showTopBorder
          ? const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFF0F0F0))),
      )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            subTitle,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: _kTextPrimary,
            ),
          ),
          const SizedBox(height: 8),
          ...items.map(
                (item) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 6, right: 8),
                    child: Icon(Icons.circle, size: 5, color: _kIndigo),
                  ),
                  Expanded(
                    child: Text(
                      item,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Color(0xFF374151),
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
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

  @override
  Widget build(BuildContext context) {
    final anc = widget.anc;
    final dateFmt = DateFormat('yyyy.MM.dd');
    final daysLeft = _daysRemaining(anc.endPeriod);
    final dDayText = _formatDDay(anc.endPeriod);
    final isExpired = daysLeft < 0;
    final isUrgent = !isExpired && daysLeft <= 3;

    final Color dDayBg = isUrgent ? _kUrgentRedBg : _kTrackGray;
    final Color dDayFg = isExpired
        ? _kTextMuted
        : (isUrgent ? _kUrgentRed : const Color(0xFF4B5563));

    final hasRoleDetails = anc.responsibilities.isNotEmpty ||
        anc.requirements.isNotEmpty ||
        anc.preferredQualifications.isNotEmpty ||
        anc.techStack.isNotEmpty;

    final hasProcessOrBenefits =
        anc.hiringProcess.isNotEmpty || anc.benefits.isNotEmpty;

    final hasApplicationInfo = anc.companyOverview.isNotEmpty ||
        anc.applyMethod.isNotEmpty ||
        anc.contactInfo.isNotEmpty ||
        anc.applyUrl.isNotEmpty;

    return PopScope(
      canPop: !_isBusy,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text(
            'Job Details',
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
            if (widget.onToggleBookmark != null)
              IconButton(
                tooltip:
                _isBookmarked ? 'Remove from Saved' : 'Save Job Posting',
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
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            // 상단 요약 카드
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
                        _pillBadge('Recommended', _kSoftLavender, _kIndigo),
                      _pillBadge(dDayText, dDayBg, dDayFg),
                      if (anc.employmentType.isNotEmpty &&
                          anc.employmentType != 'Not specified')
                        _pillBadge(
                          anc.employmentType,
                          _kTrackGray,
                          const Color(0xFF4B5563),
                        ),
                      if (anc.jobCategory.isNotEmpty)
                        _pillBadge(
                          anc.jobCategory,
                          _kTrackGray,
                          const Color(0xFF4B5563),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    anc.title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: _kTextPrimary,
                      height: 1.3,
                    ),
                  ),
                  if (anc.company.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      anc.company,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: _kTextSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    '${dateFmt.format(anc.startPeriod)} ~ ${dateFmt.format(anc.endPeriod)}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: _kTextMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (anc.description.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      anc.description,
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

            // 기본 정보 섹션
            _sectionCard(Icons.info_outline_rounded, 'Overview', [
              _infoRow(
                'Company',
                anc.company.isNotEmpty ? anc.company : '-',
              ),
              _infoRow(
                'Job Category',
                anc.jobCategory.isNotEmpty ? anc.jobCategory : anc.target,
                showTopBorder: true,
              ),
              _infoRow(
                'Experience',
                anc.career.isNotEmpty ? anc.career : anc.target,
                showTopBorder: true,
              ),
              _infoRow('Education', anc.education, showTopBorder: true),
              _infoRow('Employment', anc.employmentType, showTopBorder: true),
              _infoRow('Salary', anc.salary, showTopBorder: true),
              _infoRow('Location', anc.workLocation, showTopBorder: true),
              if (anc.workHours.isNotEmpty)
                _infoRow('Work Hours', anc.workHours, showTopBorder: true),
              if (anc.recruitmentCount.isNotEmpty)
                _infoRow('Headcount', anc.recruitmentCount,
                    showTopBorder: true),
              _infoRow(
                'Period',
                '${dateFmt.format(anc.startPeriod)} ~ ${dateFmt.format(anc.endPeriod)}',
                showTopBorder: true,
              ),
            ]),

            // 직무 상세 / 자격요건 / 우대사항 / 기술스택 섹션
            if (hasRoleDetails) ...[
              const SizedBox(height: 14),
              _sectionCard(
                  Icons.description_outlined, 'Role & Qualifications', [
                if (anc.responsibilities.isNotEmpty)
                  _bulletSubSection('Responsibilities', anc.responsibilities),
                if (anc.requirements.isNotEmpty)
                  _bulletSubSection(
                    'Requirements',
                    anc.requirements,
                    showTopBorder: anc.responsibilities.isNotEmpty,
                  ),
                if (anc.preferredQualifications.isNotEmpty)
                  _bulletSubSection(
                    'Preferred Qualifications',
                    anc.preferredQualifications,
                    showTopBorder: anc.responsibilities.isNotEmpty ||
                        anc.requirements.isNotEmpty,
                  ),
                if (anc.techStack.isNotEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: (anc.responsibilities.isNotEmpty ||
                        anc.requirements.isNotEmpty ||
                        anc.preferredQualifications.isNotEmpty)
                        ? const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: Color(0xFFF0F0F0)),
                      ),
                    )
                        : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Skills & Tech Stack',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: _kTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: anc.techStack
                              .map((tag) =>
                              _pillBadge(tag, _kSoftLavender, _kIndigo))
                              .toList(),
                        ),
                      ],
                    ),
                  ),
              ]),
            ],

            // 채용 절차 & 복리후생 섹션
            if (hasProcessOrBenefits) ...[
              const SizedBox(height: 14),
              _sectionCard(
                Icons.fact_check_outlined,
                'Hiring Process & Benefits',
                [
                  if (anc.hiringProcess.isNotEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Hiring Process',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: _kTextPrimary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              for (int i = 0;
                              i < anc.hiringProcess.length;
                              i++) ...[
                                _pillBadge(
                                  '${i + 1}. ${anc.hiringProcess[i]}',
                                  _kTrackGray,
                                  _kTextPrimary,
                                ),
                                if (i < anc.hiringProcess.length - 1)
                                  const Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 14,
                                    color: _kTextMuted,
                                  ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  if (anc.benefits.isNotEmpty)
                    _bulletSubSection(
                      'Benefits & Perks',
                      anc.benefits,
                      showTopBorder: anc.hiringProcess.isNotEmpty,
                    ),
                ],
              ),
            ],

            // 지원 안내 & 기업 정보 섹션
            if (hasApplicationInfo) ...[
              const SizedBox(height: 14),
              _sectionCard(Icons.business_outlined, 'Application & Company', [
                if (anc.companyOverview.isNotEmpty)
                  _infoRow('Company Info', anc.companyOverview),
                if (anc.applyMethod.isNotEmpty)
                  _infoRow(
                    'How to Apply',
                    anc.applyMethod,
                    showTopBorder: anc.companyOverview.isNotEmpty,
                  ),
                if (anc.contactInfo.isNotEmpty)
                  _infoRow(
                    'Contact',
                    anc.contactInfo,
                    showTopBorder: anc.companyOverview.isNotEmpty ||
                        anc.applyMethod.isNotEmpty,
                  ),
                if (anc.applyUrl.isNotEmpty)
                  _infoRow(
                    'Posting Link',
                    anc.applyUrl,
                    showTopBorder: anc.companyOverview.isNotEmpty ||
                        anc.applyMethod.isNotEmpty ||
                        anc.contactInfo.isNotEmpty,
                  ),
              ]),
            ],

            // 하단 달력 바로 추가 버튼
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

            // 하단 스크랩(북마크) 토글 버튼
            if (widget.onToggleBookmark != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _isBusy ? null : _handleBookmarkTap,
                  icon: Icon(
                    _isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                    color: _kIndigo,
                    size: 20,
                  ),
                  label: Text(
                    _isBookmarked ? 'Saved' : 'Save Job Posting',
                    style: const TextStyle(
                      color: _kIndigo,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kSoftLavender,
                    disabledBackgroundColor: _kSoftLavender,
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
}