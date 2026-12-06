import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/community.dart';
import 'package:group_project/data/network.dart';

// 저장된 한국어 카테고리 값을 화면에 보여 줄 영어 이름으로 바꾸는 표
const Map<String, String> kCategoryLabels = {
  '전체': 'All',
  '자유': 'General',
  '면접후기': 'Interviews',
  '질문': 'Q&A',
  '합격후기': 'Offers',
  '내 글': 'My Posts',
};

// 카테고리 이름을 영어로 바꿔 주기 (표에 없으면 그대로)
String categoryLabel(String c) => kCategoryLabels[c] ?? c;
// 커뮤니티 화면 3개: 글 목록(하단 탭), 글 상세(본문, 좋아요, 댓글), 글쓰기/수정
// 상세 화면과 글쓰기 화면은 이 파일 안에서만 쓰므로 private(_)으로 둠

// ---------------- 공통 함수 ----------------

// 작성 시각을 '방금 전', 'n분 전', 'n시간 전', 'n/m' 형식으로 표시
String _timeLabel(DateTime time) {
  final Duration diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inHours < 1) return '${diff.inMinutes}m ago';
  if (diff.inDays < 1) return '${diff.inHours}h ago';
  return DateFormat('MM/dd').format(time);
}

// 화면 아래에 안내 메시지 띄우기
void _showSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}

// 삭제, 신고 전에 확인 창 띄우기 (확인 버튼을 누르면 true)
Future<bool> _confirm(
    BuildContext context, String title, String message, String okLabel) async {
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(okLabel, style: const TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
  return ok == true;
}

// 카테고리를 보여 주는 작은 회색 라벨
Widget _categoryTag(String category) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.grey.shade100,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      categoryLabel(category),
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: Colors.grey.shade700,
      ),
    ),
  );
}

Widget _resultTag(String result) {
  final Color color = switch (result) {
    'Passed' => Colors.green.shade700,
    'Failed' => Colors.red.shade700,
    _ => Colors.grey.shade700,
  };
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      result.isEmpty ? 'Pending' : result,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
    ),
  );
}

Widget _interviewInfo(Post post) {
  final String place = post.position.isEmpty
      ? post.company
      : '${post.company} · ${post.position}';
  return Row(
    children: [
      _resultTag(post.interviewResult),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          place,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      const SizedBox(width: 8),
      Text(
        '★' * post.difficulty + '☆' * (5 - post.difficulty),
        semanticsLabel: 'Difficulty ${post.difficulty} of 5',
        style: const TextStyle(fontSize: 13, color: Colors.amber),
      ),
    ],
  );
}

const int _hotLikeCount = 3;

Widget _hotTag() {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.red.shade50,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      '🔥 HOT',
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: Colors.red.shade700,
      ),
    ),
  );
}

// ---------------- 커뮤니티 메인 (글 목록) ----------------

class CommunityScreen extends StatefulWidget {
  final UserData ud;

  const CommunityScreen({super.key, required this.ud});

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  static const String _allTab = '전체';
  static const String _myTab = '내 글';

  // 상단 탭: 전체 + 카테고리들 + 내 글
  static const List<String> _tabs = [_allTab, ...communityCategories, _myTab];
  int _tabIndex = 0;

  // (아래로 당겨서 새로고침할 때만 새로 만듦)
  Stream<List<Post>> _postsStream = CommunityManager.postsStream();

  final TextEditingController _searchController = TextEditingController();
  bool _searching = false;
  String _query = '';

  static const String _sortLatest = 'Latest';
  static const String _sortLikes = 'Most liked';
  static const String _sortComments = 'Most commented';
  static const List<String> _sortOptions = [
    _sortLatest,
    _sortLikes,
    _sortComments,
  ];
  String _sort = _sortLatest;
  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // 아래로 당겨서 새로고침: 서버에서 다시 받아오고, 시간 표시도 갱신
  Future<void> _refresh() async {
    try {
      await CommunityManager.refreshPosts();
    } on NetworkException catch (e) {
      // 네트워크 예외 시 network.dart의 공통 메시지 표시
      if (!mounted) return;
      _showSnackBar(context, e.message);
      return;
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(
          context, "Couldn't refresh. Please check your internet connection.");
      return;
    }
    if (!mounted) return;
    setState(() =>
        _postsStream = CommunityManager.postsStream(verifyNetwork: false));
  }

  // 선택한 탭에 맞는 글만 남기기 (Firestore 복합 색인 없이 화면에서 필터)
  List<Post> _filter(List<Post> posts) {
    final String tab = _tabs[_tabIndex];
    Iterable<Post> result = posts;
    if (tab == _myTab) {
      result = result.where((p) => p.isMine(widget.ud.id));
    } else if (tab != _allTab) {
      result = result.where((p) => p.category == tab);
    }
    final String query = _query.trim().toLowerCase();
    if (query.isNotEmpty) {
      result = result.where((p) =>
          p.title.toLowerCase().contains(query) ||
          p.content.toLowerCase().contains(query) ||
          p.company.toLowerCase().contains(query) ||
          p.position.toLowerCase().contains(query));
    }
    final List<Post> list = result.toList();
    int newestFirst(Post a, Post b) => b.createdAt.compareTo(a.createdAt);
    if (_sort == _sortLikes) {
      list.sort((a, b) {
        final int byLikes = b.likeCount.compareTo(a.likeCount);
        return byLikes != 0 ? byLikes : newestFirst(a, b);
      });
    } else if (_sort == _sortComments) {
      list.sort((a, b) {
        final int byComments = b.commentCount.compareTo(a.commentCount);
        return byComments != 0 ? byComments : newestFirst(a, b);
      });
    }
    return list;
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) {
        _searchController.clear();
        _query = '';
      }
    });
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      autofocus: true,
      maxLength: 30,
      textInputAction: TextInputAction.search,
      decoration: const InputDecoration(
        hintText: 'Search posts',
        border: InputBorder.none,
        counterText: '',
      ),
      onChanged: (value) => setState(() => _query = value),
    );
  }

  // 글쓰기 화면으로 이동 (카테고리 탭에 있으면 그 카테고리를 기본으로 선택)
  void _openWriteScreen() {
    final String tab = _tabs[_tabIndex];
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _PostWriteScreen(
          ud: widget.ud,
          initialCategory: communityCategories.contains(tab) ? tab : null,
        ),
      ),
    );
  }

  // 글 상세 화면으로 이동
  void _openDetail(Post post) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _PostDetailScreen(ud: widget.ud, postId: post.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: _searching
              ? _buildSearchField()
              : const Text(
                  'Community',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
                ),
          centerTitle: true,
          backgroundColor: Colors.white,
          scrolledUnderElevation: 0,
          actions: [
            IconButton(
              icon: Icon(_searching ? Icons.close : Icons.search),
              tooltip: _searching ? 'Close search' : 'Search',
              onPressed: _toggleSearch,
            ),
          ],
        ),
        body: Column(
          children: [
            _buildTabBar(),
            _buildSortBar(),
            Expanded(
              child: StreamBuilder<List<Post>>(
                stream: _postsStream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    // NetworkException일 경우 e.message 출력
                    final err = snapshot.error;
                    final msg = err is NetworkException
                        ? err.message
                        : "Couldn't load posts.";
                    return _buildMessage(msg);
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final List<Post> posts = _filter(snapshot.data!);
                  if (posts.isEmpty) {
                    if (_query.trim().isNotEmpty) {
                      return _buildMessage(
                          'No posts match "${_query.trim()}".');
                    }
                    return _buildMessage(_tabs[_tabIndex] == _myTab
                        ? "You haven't written any posts yet."
                        : 'No posts yet. Be the first to write one!');
                  }
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    color: Colors.black,
                    child: ListView.separated(
                      // 글이 적어서 화면을 다 채우지 않아도 당길 수 있도록
                      physics: const AlwaysScrollableScrollPhysics(),
                      // 아래 여백: 글쓰기 버튼에 마지막 글이 가리지 않도록
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: posts.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 10),
                      itemBuilder: (context, index) =>
                          _buildPostCard(posts[index]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          shape: const CircleBorder(),
          onPressed: _openWriteScreen,
          child: const Icon(Icons.edit),
        ),
      ),
    );
  }

  Widget _buildSortBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Align(
        alignment: Alignment.centerRight,
        child: PopupMenuButton<String>(
          tooltip: 'Sort',
          initialValue: _sort,
          onSelected: (value) => setState(() => _sort = value),
          itemBuilder: (context) => _sortOptions
              .map((option) =>
                  PopupMenuItem<String>(value: option, child: Text(option)))
              .toList(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.sort, size: 18),
                const SizedBox(width: 4),
                Text(
                  _sort,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 홈 화면과 같은 모양의 둥근 탭바
  Widget _buildTabBar() {
    return Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TabBar(
          isScrollable: true,
          dividerColor: Colors.transparent,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.black,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold),
          splashFactory: NoSplash.splashFactory,
          indicator: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            color: Colors.black,
          ),
          indicatorSize: TabBarIndicatorSize.tab,
          padding: EdgeInsets.zero,
          labelPadding: const EdgeInsets.symmetric(horizontal: 16),
          tabAlignment: TabAlignment.start,
          onTap: (index) => setState(() => _tabIndex = index),
          tabs: _tabs.map((tab) => Tab(text: categoryLabel(tab))).toList(),
        ),
      ),
    );
  }

  Widget _buildMessage(String message) {
    return RefreshIndicator(
      onRefresh: _refresh,
      color: Colors.black,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: constraints.maxHeight,
            child: Center(
              child: Text(message, style: const TextStyle(color: Colors.grey)),
            ),
          ),
        ),
      ),
    );
  }

  // 게시글 카드 1개
  Widget _buildPostCard(Post post) {
    final bool liked = post.isLikedBy(widget.ud.id);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade200, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openDetail(post),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _categoryTag(post.category),
                  if (post.likeCount >= _hotLikeCount) _hotTag(),
                ],
              ),
              if (post.hasInterviewInfo) ...[
                const SizedBox(height: 8),
                _interviewInfo(post),
              ],
              const SizedBox(height: 8),
              Text(
                post.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                post.content,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${post.authorName} · ${_timeLabel(post.createdAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ),
                  Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    size: 16,
                    color: liked ? Colors.red : Colors.grey,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${post.likeCount}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(width: 12),
                  const Icon(Icons.chat_bubble_outline,
                      size: 16, color: Colors.grey),
                  const SizedBox(width: 4),
                  Text(
                    '${post.commentCount}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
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

// ---------------- 글 상세 (본문, 좋아요, 댓글) ----------------

class _PostDetailScreen extends StatefulWidget {
  final UserData ud;
  final String postId;

  const _PostDetailScreen({required this.ud, required this.postId});

  @override
  State<_PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<_PostDetailScreen> {
  final TextEditingController _commentController = TextEditingController();
  bool _sending = false; // 댓글 전송 중 중복 클릭 방지

  // 목록 화면과 같은 이유로 스트림은 한 번만 만든다
  late Stream<Post?> _postStream =
  CommunityManager.postStream(widget.postId);
  late Stream<List<Comment>> _commentsStream =
  CommunityManager.commentsStream(widget.postId);

  void _reload() {
    setState(() {
      _postStream = CommunityManager.postStream(widget.postId);
      _commentsStream = CommunityManager.commentsStream(widget.postId);
    });
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  // 좋아요 누르기 / 취소
  Future<void> _toggleLike(Post post) async {
    try {
      await CommunityManager.toggleLike(post, widget.ud);
    } on NetworkException catch (e) {
      if (!mounted) return;
      _showSnackBar(context, e.message);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(context, "Couldn't update the like.");
    }
  }

  // 글 수정 화면으로 이동 (수정 내용은 스트림으로 자동 반영됨)
  void _editPost(Post post) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _PostWriteScreen(ud: widget.ud, editing: post),
      ),
    );
  }

  // 글 삭제 (댓글까지 함께 삭제한 뒤 목록으로 돌아감)
  Future<void> _deletePost(Post post) async {
    final bool ok = await _confirm(context, 'Delete post',
        'This post and all its comments will be deleted. Continue?', 'Delete');
    if (!ok) return;
    try {
      await CommunityManager.deletePost(post);
      if (!mounted) return;
      Navigator.pop(context);
      _showSnackBar(context, 'Post deleted.');
    } on NetworkException catch (e) {
      if (!mounted) return;
      _showSnackBar(context, e.message);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(context, "Couldn't delete the post. Please try again.");
    }
  }

  // 신고 (신고가 hideReportCount건 쌓이면 목록에서 숨겨짐)
  Future<void> _reportPost(Post post) async {
    if (post.isReportedBy(widget.ud.id)) {
      _showSnackBar(context, "You've already reported this post.");
      return;
    }
    final bool ok = await _confirm(
        context,
        'Report post',
        'Posts are hidden after $hideReportCount reports. Report this post?',
        'Report');
    if (!ok) return;
    try {
      await CommunityManager.report(post, widget.ud);
      if (!mounted) return;
      _showSnackBar(context, 'Post reported.');
    } on NetworkException catch (e) {
      if (!mounted) return;
      _showSnackBar(context, e.message);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(context, "Couldn't report the post. Please try again.");
    }
  }

  // 댓글 등록
  Future<void> _sendComment(Post post) async {
    final String text = _commentController.text.trim();
    if (text.isEmpty) {
      _showSnackBar(context, 'Please enter a comment.');
      return;
    }
    setState(() => _sending = true);
    try {
      await CommunityManager.addComment(post, widget.ud, text);
      if (!mounted) return;
      _commentController.clear();
    } on NetworkException catch (e) {
      if (!mounted) return;
      _showSnackBar(context, e.message);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(context, "Couldn't post the comment. Please try again.");
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  // 내 댓글 삭제
  Future<void> _deleteComment(Post post, Comment comment) async {
    final bool ok = await _confirm(
        context, 'Delete comment', 'Delete this comment?', 'Delete');
    if (!ok) return;
    try {
      await CommunityManager.deleteComment(post, comment);
    } on NetworkException catch (e) {
      if (!mounted) return;
      _showSnackBar(context, e.message);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(context, "Couldn't delete the comment. Please try again.");
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Post?>(
      stream: _postStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          // NetworkException일 경우 e.message 출력
          final err = snapshot.error;
          final msg =
              err is NetworkException ? err.message : "Couldn't load posts.";
          return _buildMessageScaffold(msg, onRetry: _reload);
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final Post? post = snapshot.data;
        if (post == null) {
          return _buildMessageScaffold('This post has been deleted.');
        }
        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'Post',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            centerTitle: true,
            backgroundColor: Colors.white,
            scrolledUnderElevation: 0,
            actions: [_buildMenu(post)],
          ),
          body: Column(
            children: [
              Expanded(
                child: StreamBuilder<List<Comment>>(
                  stream: _commentsStream,
                  builder: (context, commentSnapshot) {
                    // 댓글 불러오기 네트워크/서버 에러 분기 처리
                    if (commentSnapshot.hasError) {
                      final err = commentSnapshot.error;
                      final msg = err is NetworkException
                          ? err.message
                          : "Couldn't load comments.";
                      return ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          _buildPostBody(post),
                          const Divider(height: 32),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              msg,
                              style: const TextStyle(color: Colors.red),
                            ),
                          ),
                        ],
                      );
                    }
                    final List<Comment> comments = commentSnapshot.data ?? [];
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        _buildPostBody(post),
                        const Divider(height: 32),
                        Text(
                          'Comments ${comments.length}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        if (comments.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              'Be the first to comment.',
                              style: TextStyle(color: Colors.grey),
                            ),
                          ),
                        ...comments
                            .map((comment) => _buildCommentTile(post, comment)),
                      ],
                    );
                  },
                ),
              ),
              _buildCommentInput(post),
            ],
          ),
        );
      },
    );
  }

  // 에러이거나 삭제된 글일 때 보여 줄 화면
  Widget _buildMessageScaffold(String message, {VoidCallback? onRetry}) {
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.white, scrolledUnderElevation: 0),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: onRetry,
                  child: const Text('Try again'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // 오른쪽 위 ⋮ 메뉴: 내 글이면 수정/삭제, 남의 글이면 신고
  Widget _buildMenu(Post post) {
    final bool mine = post.isMine(widget.ud.id);
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      onSelected: (value) {
        if (value == 'edit') _editPost(post);
        if (value == 'delete') _deletePost(post);
        if (value == 'report') _reportPost(post);
      },
      itemBuilder: (context) => mine
          ? const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(
                value: 'delete',
                child: Text('Delete', style: TextStyle(color: Colors.red)),
              ),
            ]
          : const [
              PopupMenuItem(value: 'report', child: Text('Report')),
            ],
    );
  }

  // 본문 영역: 카테고리, 제목, 작성자, 내용, 좋아요 버튼
  Widget _buildPostBody(Post post) {
    final bool liked = post.isLikedBy(widget.ud.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _categoryTag(post.category),
        if (post.hasInterviewInfo) ...[
          const SizedBox(height: 10),
          _interviewInfo(post),
        ],
        const SizedBox(height: 10),
        Text(
          post.title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          '${post.authorName} · ${DateFormat('yyyy.MM.dd HH:mm').format(post.createdAt)}',
          style: const TextStyle(fontSize: 13, color: Colors.grey),
        ),
        const SizedBox(height: 20),
        SelectableText(
          post.content,
          style: const TextStyle(fontSize: 15, height: 1.6),
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () => _toggleLike(post),
          icon: Icon(
            liked ? Icons.favorite : Icons.favorite_border,
            color: liked ? Colors.red : Colors.grey,
          ),
          label: Text(
            'Likes ${post.likeCount}',
            style: const TextStyle(color: Colors.black),
          ),
          style: OutlinedButton.styleFrom(
            shape: const StadiumBorder(),
            side: BorderSide(color: Colors.grey.shade300),
          ),
        ),
      ],
    );
  }

  // 댓글 1개 (내 댓글이면 삭제 버튼 표시, 글쓴이 댓글이면 '(작성자)' 표시)
  Widget _buildCommentTile(Post post, Comment comment) {
    final String name = comment.authorId == post.authorId
        ? '${comment.authorName} (Author)'
        : comment.authorName;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$name · ${_timeLabel(comment.createdAt)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 4),
                Text(comment.content, style: const TextStyle(fontSize: 14)),
              ],
            ),
          ),
          if (comment.isMine(widget.ud.id))
            IconButton(
              icon: const Icon(Icons.close, size: 18, color: Colors.grey),
              tooltip: 'Delete comment',
              onPressed: () => _deleteComment(post, comment),
            ),
        ],
      ),
    );
  }

  // 화면 아래 댓글 입력창
  Widget _buildCommentInput(Post post) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Colors.grey.shade200)),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _commentController,
                minLines: 1,
                maxLines: 4,
                maxLength: 500,
                decoration: const InputDecoration(
                  hintText: 'Write a comment',
                  border: InputBorder.none,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.send),
              tooltip: 'Post comment',
              onPressed: _sending ? null : () => _sendComment(post),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- 글쓰기 / 수정 ----------------

class _PostWriteScreen extends StatefulWidget {
  final UserData ud;
  final Post? editing; // 값이 있으면 수정 모드
  final String? initialCategory; // 새 글일 때 처음 선택해 둘 카테고리

  const _PostWriteScreen({
    required this.ud,
    this.editing,
    this.initialCategory,
  });

  @override
  State<_PostWriteScreen> createState() => _PostWriteScreenState();
}

class _PostWriteScreenState extends State<_PostWriteScreen> {
  late final TextEditingController _titleController =
      TextEditingController(text: widget.editing?.title ?? '');
  late final TextEditingController _contentController =
      TextEditingController(text: widget.editing?.content ?? '');
  late String _category = widget.editing?.category ??
      widget.initialCategory ??
      communityCategories.first;
  bool _saving = false;
  String? _newPostId;
  late final TextEditingController _companyController =
      TextEditingController(text: widget.editing?.company ?? '');
  late final TextEditingController _positionController =
      TextEditingController(text: widget.editing?.position ?? '');
  late String _interviewResult = widget.editing?.interviewResult ?? '';
  late int _difficulty = widget.editing?.difficulty ?? 0;

  bool get _isEditing => widget.editing != null;

  bool get _isInterview => _category == interviewCategory;

  bool get _interviewInfoFilled =>
      _companyController.text.trim().isNotEmpty &&
      _interviewResult.isNotEmpty &&
      _difficulty > 0;


  bool get _canSave =>
      !_saving &&
      _titleController.text.trim().isNotEmpty &&
      _contentController.text.trim().isNotEmpty &&
      (!_isInterview || _interviewInfoFilled);

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    _companyController.dispose();
    _positionController.dispose();
    super.dispose();
  }

  // 새 글이면 addPost, 수정이면 updatePost 후 이전 화면으로
  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final Post? editing = widget.editing;
      final String company = _isInterview ? _companyController.text : '';
      final String position = _isInterview ? _positionController.text : '';
      final String result = _isInterview ? _interviewResult : '';
      final int difficulty = _isInterview ? _difficulty : 0;
      if (editing == null) {
        _newPostId ??= CommunityManager.newPostId();
        await CommunityManager.addPost(
          postId: _newPostId,
          author: widget.ud,
          category: _category,
          title: _titleController.text,
          content: _contentController.text,
          company: company,
          position: position,
          interviewResult: result,
          difficulty: difficulty,
        );
      } else {
        await CommunityManager.updatePost(
          editing,
          category: _category,
          title: _titleController.text,
          content: _contentController.text,
          company: company,
          position: position,
          interviewResult: result,
          difficulty: difficulty,
        );
      }
      if (!mounted) return;
      Navigator.pop(context);
    } on NetworkException catch (e) {
      // 네트워크 예외 시 network.dart 공통 메시지 표시
      if (!mounted) return;
      setState(() => _saving = false);
      _showSnackBar(context, e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showSnackBar(context, "Couldn't save. Please try again.");
    }
  }

  bool get _isDirty {
    final Post? editing = widget.editing;
    if (editing == null) {
      return _titleController.text.trim().isNotEmpty ||
          _contentController.text.trim().isNotEmpty ||
          _companyController.text.trim().isNotEmpty;
    }
    return _titleController.text != editing.title ||
        _contentController.text != editing.content ||
        _category != editing.category ||
        _companyController.text != editing.company ||
        _positionController.text != editing.position ||
        _interviewResult != editing.interviewResult ||
        _difficulty != editing.difficulty;
  }

  Widget _buildChip(String label, bool selected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      selectedColor: Colors.black,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(
        color: selected ? Colors.white : Colors.black,
        fontWeight: FontWeight.bold,
      ),
      shape: const StadiumBorder(),
      side: BorderSide(
        color: selected ? Colors.black : Colors.grey.shade300,
      ),
      onSelected: (_) => onTap(),
    );
  }

  List<Widget> _buildInterviewFields() {
    const TextStyle labelStyle =
        TextStyle(fontSize: 14, fontWeight: FontWeight.w700);
    return [
      const SizedBox(height: 24),
      const Text('Company', style: labelStyle),
      const SizedBox(height: 8),
      TextField(
        controller: _companyController,
        maxLength: 30,
        decoration: const InputDecoration(
          hintText: 'e.g. Naver',
          border: OutlineInputBorder(),
          counterText: '',
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 16),
      const Text('Position (optional)', style: labelStyle),
      const SizedBox(height: 8),
      TextField(
        controller: _positionController,
        maxLength: 30,
        decoration: const InputDecoration(
          hintText: 'e.g. Backend developer',
          border: OutlineInputBorder(),
          counterText: '',
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 16),
      const Text('Result', style: labelStyle),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: interviewResults
            .map((result) => _buildChip(
                  result,
                  result == _interviewResult,
                  () => setState(() => _interviewResult = result),
                ))
            .toList(),
      ),
      const SizedBox(height: 16),
      const Text('Difficulty', style: labelStyle),
      Wrap(
        children: List.generate(5, (i) {
          final int level = i + 1;
          return IconButton(
            tooltip: 'Difficulty $level',
            onPressed: () => setState(() => _difficulty = level),
            icon: Icon(
              level <= _difficulty ? Icons.star : Icons.star_border,
              color: Colors.amber,
              size: 32,
            ),
          );
        }),
      ),
    ];
  }

  Future<void> _onPopInvoked(bool didPop, Object? result) async {
    if (didPop) return;
    final bool ok = await _confirm(
      context,
      'Discard changes?',
      'What you have written will be lost.',
      'Discard',
    );
    if (!ok || !mounted) return;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: _onPopInvoked,
      child: _buildScaffold(),
    );
  }

  Widget _buildScaffold() {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing ? 'Edit post' : 'New post',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        centerTitle: true,
        backgroundColor: Colors.white,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Category',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: communityCategories
                    .map((category) => _buildChip(
                          categoryLabel(category),
                          category == _category,
                          () => setState(() => _category = category),
                        ))
                    .toList(),
              ),
              if (_isInterview) ..._buildInterviewFields(),
              const SizedBox(height: 24),
              const Text('Title',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(
                controller: _titleController,
                maxLength: 50,
                decoration: const InputDecoration(
                  hintText: 'Enter a title',
                  border: OutlineInputBorder(),
                  counterText: '', // 글자 수 표시 숨김
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              const Text('Content',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(
                controller: _contentController,
                minLines: 8,
                maxLines: 15,
                maxLength: 3000,
                decoration: const InputDecoration(
                  hintText: 'Content',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Colors.black),
                  onPressed: _canSave ? _save : null,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Text(_isEditing ? 'Save' : 'Post',
                          style: const TextStyle(fontSize: 16)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
