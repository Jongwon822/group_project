import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:intl/intl.dart';
import 'package:group_project/data/job_recommendation.dart';
import 'package:group_project/data/network.dart';
import 'package:group_project/utils/block_overlay.dart';

enum _JobTab { all, scraped }

enum _JobSort {
  recommended('Recommended'),
  deadline('Deadline'),
  latest('Latest'),
  title('Title');

  const _JobSort(this.label);

  final String label;
}

class DetailScreen extends StatefulWidget {
  final UserData ud;
  final String type;

  const DetailScreen({super.key, required this.ud, required this.type});

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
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

  // 필터 적용 여부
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
    if (widget.type == 'anc') {
      _loadAllJobs();
    }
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
      // [추가] 전체 공고 조회 시 사라진/마감된 추천 공고도 함께 정리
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
    } catch (e) {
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

      // [추가] 갱신된 전체 공고를 바탕으로 추천 공고 재선별 및 Firestore 저장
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

      // [추가] AI 재추천이 실패했더라도, 전체 공고에서 사라진 기존 추천 공고는 제거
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
    } catch (e) {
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

  // 최근 등록 공고 필터용 - 등록일로부터 경과 일수 계산
  int _daysSincePosted(DateTime startPeriod) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start =
        DateTime(startPeriod.year, startPeriod.month, startPeriod.day);
    return today.difference(start).inDays;
  }

  // 신입, 경력무관 공고 필터용 - target 문자열 키워드 판별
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
          anc.target.toLowerCase().contains(query);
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
                    // 헤더에 Reset 버튼 추가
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
                              foregroundColor: const Color(0xFF1F5ADD),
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
                    // 추천 공고만 보기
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
                    // 신입·경력무관 공고만 보기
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
                    // 마감 임박 공고만 보기 (D-7 이내)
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
                    // 최근 등록 공고만 보기 (7일 이내)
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

  // 북마크
  // DB 및 추천 목록 어디에도 없는 만료/삭제 공고 ID 정리
  void _cleanupGhostBookmarks() {
    // 서버 공고가 비어있는 비정상 상황에서는 기존 스크랩 보호를 위해 생략
    if (_allJobs.isEmpty) return;

    final validIds = _combinedJobs.map((anc) => anc.id).toSet();
    final ghostIds = _bookmarkedIds.difference(validIds);
    if (ghostIds.isEmpty) return;

    setState(() {
      _bookmarkedIds.removeAll(ghostIds);
      widget.ud.scrapedIds = _bookmarkedIds.toList();
    });

    // 백그라운드 정리이므로 실패 시 에러 스낵바는 띄우지 않음
    _persistBookmarks(silent: true);
  }

  // 북마크 토글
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

  @override
  Widget build(BuildContext context) {
    if (widget.type != 'anc') {
      return _buildCertScaffold();
    }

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
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child:
                Divider(height: 1, thickness: 1, color: Colors.grey.shade200),
          ),
        ),
        body: Column(
          children: [
            // 1. 전체 / 스크랩 탭 + 공고 갱신 버튼
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Row(
                children: [
                  _buildTabPill('All', _JobTab.all),
                  const SizedBox(width: 8),
                  _buildTabPill('Scraped', _JobTab.scraped),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _isRefreshingDb ? null : _refreshJobsInDb,
                    icon: _isRefreshingDb
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Color(0xFF374151),
                            ),
                          )
                        : const Icon(
                            Icons.refresh_rounded,
                            size: 16,
                            color: Color(0xFF374151),
                          ),
                    label: Text(
                      _isRefreshingDb ? 'Updating...' : 'Refresh',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF374151),
                      ),
                    ),
                    style: TextButton.styleFrom(
                      backgroundColor: const Color(0xFFF3F4F6),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 2. 검색바 + 필터 아이콘
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                height: 46,
                decoration: BoxDecoration(
                  color: const Color(0xFFF6F7F9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    const Icon(Icons.search,
                        color: Color(0xFF9CA3AF), size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: (value) =>
                            setState(() => _searchQuery = value),
                        style: const TextStyle(fontSize: 14),
                        decoration: const InputDecoration(
                          hintText: 'Search company, title, or role',
                          hintStyle: TextStyle(
                            color: Color(0xFF9CA3AF),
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
                        icon: const Icon(Icons.close,
                            size: 18, color: Color(0xFF9CA3AF)),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      ),
                    IconButton(
                      icon: Icon(
                        Icons.tune,
                        size: 20,
                        color: _hasActiveFilter
                            ? const Color(0xFF1F5ADD)
                            : const Color(0xFF6B7280),
                      ),
                      onPressed: _openFilterSheet,
                    ),
                  ],
                ),
              ),
            ),

            // 3. 총 N건 & 정렬 드롭다운
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${jobs.length} ${jobs.length == 1 ? 'job' : 'jobs'}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF6B7280),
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

            // 4. 공고 리스트 영역
            Expanded(
              child: _buildJobListBody(jobs),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabPill(String label, _JobTab tab) {
    final isSelected = _selectedTab == tab;
    return GestureDetector(
      onTap: () => setState(() => _selectedTab = tab),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected ? Colors.black : Colors.transparent,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: isSelected ? Colors.white : Colors.black,
          ),
        ),
      ),
    );
  }

  Widget _buildJobListBody(List<Announcement> jobs) {
    // 전체 탭에서 최초 로딩 중일 때
    if (_selectedTab == _JobTab.all && _isLoading && _allJobs.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.black),
      );
    }

    // 전체 탭에서 네트워크 등 오류가 발생했고 불러온 데이터가 없을 때
    if (_selectedTab == _JobTab.all &&
        _errorMessage != null &&
        _allJobs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded,
                  size: 44, color: Color(0xFF9CA3AF)),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  color: Color(0xFF6B7280),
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
                    color: Color(0xFF9CA3AF),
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
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) => _buildAncCard(jobs[index]),
      ),
    );
  }

  Widget _buildAncCard(Announcement anc) {
    final isRecommended = _recommendedIds.contains(anc.id);
    final isBookmarked = _bookmarkedIds.contains(anc.id);
    final dDayText = _formatDDay(anc.endPeriod);
    final isExpired = _daysRemaining(anc.endPeriod) < 0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 상단 배지(추천, D-day) + 북마크 아이콘
          Row(
            children: [
              if (isRecommended) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Recommended',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF3B5BDB),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  dDayText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isExpired
                        ? const Color(0xFF9CA3AF)
                        : const Color(0xFF4B5563),
                  ),
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => _toggleBookmark(anc.id),
                child: Icon(
                  isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                  size: 22,
                  color: isBookmarked
                      ? const Color(0xFF1F5ADD)
                      : const Color(0xFF9CA3AF),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // 공고 제목
          Text(
            anc.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF111827),
              height: 1.35,
            ),
          ),

          const SizedBox(height: 8),

          // 접수 기간
          Text(
            '${DateFormat('MM/dd').format(anc.startPeriod)}~${DateFormat('MM/dd').format(anc.endPeriod)}',
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 22,
              letterSpacing: -0.5,
              color: Color(0xFF111827),
            ),
          ),

          const SizedBox(height: 8),

          // 직무 및 경력 조건
          Text(
            anc.target,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF6B7280),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  // 기존 자격증 화면 유지
  Widget _buildCertScaffold() {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text(
          'Recommended Certification',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
        centerTitle: true,
        backgroundColor: Colors.white,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: widget.ud.certList.isEmpty
          ? const Center(
              child: Text(
                'No certifications found',
                style: TextStyle(color: Colors.grey, fontSize: 16),
              ),
            )
          : ListView.builder(
              itemCount: widget.ud.certList.length,
              itemBuilder: (context, index) =>
                  _buildCertTile(widget.ud.certList[index]),
            ),
    );
  }

  Widget _buildCertTile(Certification cert) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            cert.title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Text(
            '뭘 넣을까',
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 24,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 10),
          const Text('자격증 관련 내용', style: TextStyle(fontSize: 14, height: 1.5)),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: () {},
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEEF2FF),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '자격증 전문 확인? 신청하기?',
                    style: TextStyle(
                      color: Color(0xFF4F46E5),
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  SizedBox(width: 6),
                  Icon(
                    Icons.arrow_forward_rounded,
                    color: Color(0xFF4F46E5),
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
