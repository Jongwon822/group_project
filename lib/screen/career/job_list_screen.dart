import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/job_recommendation.dart';
import 'package:group_project/data/network.dart';
import 'package:group_project/utils/block_overlay.dart';

// AI 사용 UI 디자인
const Color _kIndigo = Color(0xFF4F46E5);
const Color _kUrgentRed = Color(0xFFDC2626);
const Color _kTextPrimary = Color(0xFF111827);
const Color _kTextSecondary = Color(0xFF6B7280);
const Color _kTextMuted = Color(0xFF9CA3AF);
const Color _kSurfaceGray = Color(0xFFF6F7F9);
const Color _kTrackGray = Color(0xFFF3F4F6);
const Color _kBorderGray = Color(0xFFE5E7EB);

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

  const JobListScreen({super.key, required this.ud});

  @override
  State<JobListScreen> createState() => _JobListScreenState();
}

class _JobListScreenState extends State<JobListScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<Announcement> _allJobs = [];
  bool _isLoading = false;
  bool _isRefreshingDb = false;
  String? _errorMessage;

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

  @override
  void initState() {
    super.initState();
    _loadAllJobs();
  }

  @override
  void dispose() {
    clearTouchBlock(context);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAllJobs({bool showSnackBarOnError = false}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final jobs = await JobRecommendationService.fetchAllJobsFromDb();
      try {
        await JobRecommendationService.pruneStaleRecommendedJobs(
          widget.ud,
          cachedAllJobs: jobs,
        );
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _allJobs = jobs;
        _isLoading = false;
      });
      _cleanupGhostBookmarks();
    } on NetworkException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
      if (showSnackBarOnError) {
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
      if (showSnackBarOnError) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text(msg)));
      }
    }
  }

  Future<void> _refreshJobsInDb() async {
    if (_isRefreshingDb) return;
    setState(() => _isRefreshingDb = true);

    touchBlock(context, true);

    try {
      final totalCount = await JobRecommendationService.refreshAllJobsInDb();
      final freshJobs = await JobRecommendationService.fetchAllJobsFromDb();

      int? recommendedCount;
      String? recommendError;

      try {
        recommendedCount = await JobRecommendationService.syncRecommendedJobs(
          widget.ud,
          saveToDb: true,
          cachedAllJobs: freshJobs,
        );
      } on NetworkException catch (e) {
        recommendError = e.message;
      } catch (_) {
        recommendError =
        'Job postings updated ($totalCount total), but failed to update recommendations.';
      }

      if (recommendedCount == null) {
        try {
          await JobRecommendationService.pruneStaleRecommendedJobs(
            widget.ud,
            cachedAllJobs: freshJobs,
          );
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _allJobs = freshJobs;
        _errorMessage = null;
        _isLoading = false;
      });
      _cleanupGhostBookmarks();

      final snackText = recommendedCount != null
          ? 'Job postings updated. ($totalCount total, $recommendedCount recommended)'
          : (recommendError ??
          'Job postings updated ($totalCount total), but failed to update recommendations.');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(snackText)),
      );
    } on NetworkException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('An error occurred while updating job postings.')),
      );
    } finally {
      clearTouchBlock(context);
      if (mounted) {
        setState(() => _isRefreshingDb = false);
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
          anc.company.toLowerCase().contains(query);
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

  Future<void> _toggleBookmark(String id) async {
    setState(() {
      if (_bookmarkedIds.contains(id)) {
        _bookmarkedIds.remove(id);
      } else {
        _bookmarkedIds.add(id);
      }
      widget.ud.scrapedIds = _bookmarkedIds.toList();
    });

    await _persistBookmarks();
  }

  Future<void> _persistBookmarks({bool silent = false}) async {
    if (!silent) {
      _shouldNotifySaveError = true;
    }

    if (_isSavingBookmark) {
      _hasPendingBookmarkSave = true;
      return;
    }

    _isSavingBookmark = true;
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
                      'Failed to save bookmark. Please check your network connection.'),
                ),
              );
            }
          }
          break;
        }
      } while (_hasPendingBookmarkSave);
    } finally {
      _isSavingBookmark = false;
      _shouldNotifySaveError = false;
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
                  'Scraped',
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

  @override
  Widget build(BuildContext context) {
    final jobs = _filteredJobs;

    return PopScope(
      canPop: !_isRefreshingDb,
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
            onPressed: () => Navigator.pop(context),
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh jobs',
              onPressed: _isRefreshingDb ? null : _refreshJobsInDb,
              icon: _isRefreshingDb
                  ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.black,
                ),
              )
                  : const Icon(
                Icons.refresh_rounded,
                color: Colors.black,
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
        body: Column(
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
      ),
    );
  }

  Widget _buildJobListBody(List<Announcement> jobs) {
    if (_selectedTab == _JobTab.all && _isLoading && _allJobs.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.black),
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
                onPressed: _loadAllJobs,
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
        separatorBuilder: (_, __) => const SizedBox(height: 12,),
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

    final Color dDayColor = isExpired
        ? _kTextMuted
        : (isUrgent ? _kUrgentRed : _kTextSecondary);

    final String deadlineText = isExpired
        ? 'Closed'
        : '~${DateFormat('MM/dd').format(anc.endPeriod)}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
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
                  padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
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
    );
  }
}