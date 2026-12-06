import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/network.dart';

// 커뮤니티 데이터(게시글, 댓글)와 Firestore 연동
//
// Firestore 구조
//   posts/{postId}                       게시글
//   posts/{postId}/comments/{commentId}  댓글
//
// 실패하면 Firestore 예외가 그대로 전달되므로, 화면에서 try/catch로 감싸 SnackBar 등으로 안내할 것

// 게시판 카테고리 (화면의 TabBar에 그대로 사용)
const List<String> communityCategories = ['자유', '면접후기', '질문', '합격후기'];

// 신고가 이 수 이상 쌓인 글은 목록에서 숨김
const int hideReportCount = 3;

const String interviewCategory = '면접후기';
const List<String> interviewResults = ['Passed', 'Failed', 'Pending'];

// 게시글 1개
class Post {
  final String id;
  final String authorId; // 작성자 UserData.id(이메일). 내 글 판별용이므로 화면에 표시하지 말 것
  final String authorName; // 화면에 표시할 작성자 이름
  final String category;
  final String title;
  final String content;
  final DateTime createdAt;
  final List<String> likes; // 좋아요 누른 유저 id 목록
  final int commentCount;
  final List<String> reports; // 신고한 유저 id 목록
  final String company;
  final String position;
  final String interviewResult;
  final int difficulty;

  const Post({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.category,
    required this.title,
    required this.content,
    required this.createdAt,
    this.likes = const [],
    this.commentCount = 0,
    this.reports = const [],
    this.company = '',
    this.position = '',
    this.interviewResult = '',
    this.difficulty = 0,
  });

  int get likeCount => likes.length;

  bool get hasInterviewInfo =>
      category == interviewCategory && company.isNotEmpty;

  bool get isHidden => reports.length >= hideReportCount;

  bool isLikedBy(String userId) => likes.contains(userId);

  bool isReportedBy(String userId) => reports.contains(userId);

  bool isMine(String userId) => authorId == userId;

  // Map으로 변환
  Map<String, dynamic> toJson() => {
        'id': id,
        'authorId': authorId,
        'authorName': authorName,
        'category': category,
        'title': title,
        'content': content,
        'createdAt': Timestamp.fromDate(createdAt),
        // 최신순 정렬을 위해 Firestore 시간 타입으로 저장
        'likes': likes,
        'commentCount': commentCount,
        'reports': reports,
        'company': company,
        'position': position,
        'interviewResult': interviewResult,
        'difficulty': difficulty,
      };

  // Post로 변환 (콘솔에서 직접 넣은 데이터처럼 필드가 빠져 있어도 기본값으로)
  factory Post.fromJson(Map<String, dynamic> json) {
    return Post(
      id: json['id'] as String? ?? '',
      authorId: json['authorId'] as String? ?? '',
      authorName: json['authorName'] as String? ?? 'Anonymous',
      category: json['category'] as String? ?? communityCategories.first,
      title: json['title'] as String? ?? '',
      content: json['content'] as String? ?? '',
      createdAt: (json['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      likes: List<String>.from(json['likes'] ?? []),
      commentCount: (json['commentCount'] as num?)?.toInt() ?? 0,
      reports: List<String>.from(json['reports'] ?? []),
      company: json['company'] as String? ?? '',
      position: json['position'] as String? ?? '',
      interviewResult: json['interviewResult'] as String? ?? '',
      difficulty: ((json['difficulty'] as num?)?.toInt() ?? 0).clamp(0, 5),
    );
  }
}

// 댓글 1개
class Comment {
  final String id;
  final String authorId;
  final String authorName;
  final String content;
  final DateTime createdAt;

  const Comment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.content,
    required this.createdAt,
  });

  bool isMine(String userId) => authorId == userId;

  // Map으로 변환
  Map<String, dynamic> toJson() => {
        'id': id,
        'authorId': authorId,
        'authorName': authorName,
        'content': content,
        'createdAt': Timestamp.fromDate(createdAt),
      };

  // Comment로 변환
  factory Comment.fromJson(Map<String, dynamic> json) {
    return Comment(
      id: json['id'] as String? ?? '',
      authorId: json['authorId'] as String? ?? '',
      authorName: json['authorName'] as String? ?? 'Anonymous',
      content: json['content'] as String? ?? '',
      createdAt: (json['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}

// 게시글, 댓글 Firestore 읽기/쓰기 (UserManager처럼 static으로 사용)
class CommunityManager {
  static final CollectionReference<Map<String, dynamic>> _postsRef =
      FirebaseFirestore.instance.collection('posts');

  // 특정 게시글의 댓글 컬렉션
  static CollectionReference<Map<String, dynamic>> _commentsRef(
          String postId) =>
      _postsRef.doc(postId).collection('comments');

  // 화면에 표시할 이름 (이름이 비어 있는 계정은 'Anonymous')
  static String _displayName(UserData user) =>
      user.name.trim().isEmpty ? 'Anonymous' : user.name.trim();

  // ---------------- 게시글 ----------------

  // 게시글 목록 (최신순, 실시간)
  // 카테고리, 내 글 필터는 화면에서 where로 처리 -> Firestore 복합 색인이 필요 없음
  static Stream<List<Post>> postsStream({bool verifyNetwork = true}) async* {
    if (verifyNetwork) {
      await refreshPosts(); // 최초 불러오기 네트워크 체크
    }
    yield* _postsRef
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => Post.fromJson({...doc.data(), 'id': doc.id}))
            .where((post) => !post.isHidden) // 신고 누적된 글 숨김
            .toList());
  }

  // 아래로 당겨서 새로고침: 캐시가 아닌 서버에서 게시글 목록을 한 번 다시 받아옴
  // (받아온 결과는 Firestore 캐시에 반영되어 postsStream에도 그대로 전달됨)
  static Future<void> refreshPosts() async {
    await Network.run(
      () => _postsRef
          .orderBy('createdAt', descending: true)
          .get(const GetOptions(source: Source.server)),
    );
  }

  // 게시글 1개 (상세 화면용, 좋아요/댓글 수 실시간 반영). 삭제된 글이면 null
  static Stream<Post?> postStream(String postId) async* {
    // 서버 단건 조회로 네트워크 체크
    await Network.run(
      () => _postsRef.doc(postId).get(const GetOptions(source: Source.server)),
    );
    yield* _postsRef.doc(postId).snapshots().map((doc) {
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      return Post.fromJson({...data, 'id': doc.id});
    });
  }

  // 새 글 작성
  static String newPostId() => _postsRef.doc().id;

  static Future<void> addPost({
    String? postId,
    required UserData author,
    required String category,
    required String title,
    required String content,
    String company = '',
    String position = '',
    String interviewResult = '',
    int difficulty = 0,
  }) async {
    final docRef = _postsRef.doc(postId); // 새 문서 id 자동 생성
    final post = Post(
      id: docRef.id,
      authorId: author.id,
      authorName: _displayName(author),
      category: category,
      title: title.trim(),
      content: content.trim(),
      createdAt: DateTime.now(),
      company: company.trim(),
      position: position.trim(),
      interviewResult: interviewResult,
      difficulty: difficulty,
    );
    await Network.run(() => docRef.set(post.toJson()));
  }

  // 글 수정 (카테고리, 제목, 본문만 변경)
  static Future<void> updatePost(
    Post post, {
    required String category,
    required String title,
    required String content,
    String company = '',
    String position = '',
    String interviewResult = '',
    int difficulty = 0,
  }) async {
    await Network.run(
      () => _postsRef.doc(post.id).update({
        'category': category,
        'title': title.trim(),
        'content': content.trim(),
        'company': company.trim(),
        'position': position.trim(),
        'interviewResult': interviewResult,
        'difficulty': difficulty,
      }),
    );
  }

  // 글 삭제 (Firestore는 하위 댓글을 자동으로 지우지 않으므로 함께 삭제)
  static Future<void> deletePost(Post post) async {
    final comments = await Network.run(
      () => _commentsRef(post.id).get(const GetOptions(source: Source.server)),
    );
    final batch = FirebaseFirestore.instance.batch();
    for (final doc in comments.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(_postsRef.doc(post.id));
    await Network.run(() => batch.commit());
  }

  // 좋아요 누르기 / 취소
  static Future<void> toggleLike(Post post, UserData user) async {
    await Network.run(
      () => _postsRef.doc(post.id).update({
        'likes': post.isLikedBy(user.id)
            ? FieldValue.arrayRemove([user.id])
            : FieldValue.arrayUnion([user.id]),
      }),
    );
  }

  // 신고 (같은 사람이 여러 번 눌러도 1번만 집계됨)
  static Future<void> report(Post post, UserData user) async {
    await Network.run(
      () => _postsRef.doc(post.id).update({
        'reports': FieldValue.arrayUnion([user.id]),
      }),
    );
  }

  // ---------------- 댓글 ----------------

  // 댓글 목록 (오래된 순, 실시간)
  static Stream<List<Comment>> commentsStream(String postId) async* {
    // 서버 댓글 조회로 네트워크 체크
    await Network.run(
      () => _commentsRef(postId)
          .orderBy('createdAt')
          .get(const GetOptions(source: Source.server)),
    );
    yield* _commentsRef(postId).orderBy('createdAt').snapshots().map(
        (snapshot) => snapshot.docs
            .map((doc) => Comment.fromJson({...doc.data(), 'id': doc.id}))
            .toList());
  }

  // 댓글 작성 (댓글 추가와 commentCount 증가를 한 번에 처리)
  static Future<void> addComment(
      Post post, UserData author, String content) async {
    final commentRef = _commentsRef(post.id).doc();
    final comment = Comment(
      id: commentRef.id,
      authorId: author.id,
      authorName: _displayName(author),
      content: content.trim(),
      createdAt: DateTime.now(),
    );
    final batch = FirebaseFirestore.instance.batch();
    batch.set(commentRef, comment.toJson());
    batch.update(
        _postsRef.doc(post.id), {'commentCount': FieldValue.increment(1)});
    await Network.run(() => batch.commit());
  }

  // 댓글 삭제 (commentCount 감소도 함께 처리)
  static Future<void> deleteComment(Post post, Comment comment) async {
    final batch = FirebaseFirestore.instance.batch();
    batch.delete(_commentsRef(post.id).doc(comment.id));
    batch.update(
        _postsRef.doc(post.id), {'commentCount': FieldValue.increment(-1)});
    await Network.run(() => batch.commit());
  }
}
