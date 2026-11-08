import 'package:cloud_firestore/cloud_firestore.dart';

/// The topic a post belongs to. Chosen on step 1 of the composer.
///
/// A fixed enum, not free text: a category the feed can filter and count has
/// to be a closed set. `tags` on the food collection is free text and that is
/// exactly why nothing can be keyed off it.
///
/// Stored as the enum's `name`, so reordering this list can't reclassify
/// documents already written.
enum PostCategory {
  general,
  fitness,
  healthcare,
  weightLoss,
  recipe,
  nutrition,
  diet,
  meditation,
  supplement,
  aiMl,
}

extension PostCategoryX on PostCategory {
  static PostCategory fromName(String? raw) => PostCategory.values.firstWhere(
        (c) => c.name == raw,
        // Posts written before categories existed have none. They read as
        // General rather than disappearing from a filtered feed.
        orElse: () => PostCategory.general,
      );
}

class Post {
  final String id;
  final String gymId;
  final String userId;
  final String userName;
  final String userAvatar;
  final String? userRole;
  final String? gymName;
  final String content;
  final String? imageUrl;
  final DateTime createdAt;
  final int likesCount;
  final int commentsCount;
  final List<String> likedBy;

  // Optional Workout Data
  final bool isWorkout;
  final String? workoutTitle;
  final String? workoutSubtitle;
  final int? formScore;
  final int? durationMin;
  final int? setsCount;
  final int? volume;
  final int? calories;

  // Optional PR Badge
  final bool hasPR;
  final String? prTitle;
  final String? prSubtitle;

  /// "Hide from Community" — the post is visible only to its author.
  ///
  /// Enforced in THREE places, because any one of them alone is not privacy:
  ///   1. the feed query excludes it (so it never leaves Firestore), and
  ///   2. the security rules deny reading it to anyone but the author, and
  ///   3. the card shows a "Private" badge so the author knows.
  ///
  /// Filtering only in the widget would still send the document to every phone
  /// in the gym, where anyone with the app open could read it off the wire.
  final bool isPrivate;

  /// Poll question options, in display order. Empty means this is not a poll.
  ///
  /// Kept separate from [pollVotes] so the question can be read without
  /// downloading who voted for what.
  final List<String> pollOptions;

  /// The post's topic. See [PostCategory].
  final PostCategory category;

  /// Pinned to the top of the gym's feed.
  ///
  /// This is the reference design's "Boost Post" — but mapped onto something
  /// this app actually has. The reference gates it on "pro members"; there is
  /// no Pro tier here. There IS a staff/member split (owner, admin, coach vs
  /// player), and "the gym can pin an announcement" is a real need that the
  /// same control serves.
  ///
  /// Enforced in the rules, not here: a player's client could set the flag,
  /// and only the server can refuse it.
  final bool isPinned;

  /// uid -> the index they chose in [pollOptions].
  ///
  /// A map, not a list of vote documents: one person gets one vote, changing
  /// it overwrites their own key, and the whole tally arrives with the post
  /// instead of costing a second read per card in the feed.
  ///
  /// The trade-off is honest to state: everyone can see who voted for what.
  /// For a gym feed that is acceptable; for an anonymous poll it would not be,
  /// and that version needs a subcollection plus aggregation.
  final Map<String, int> pollVotes;

  bool get isPoll => pollOptions.length >= 2;

  int get pollTotalVotes => pollVotes.length;

  /// How many chose [index].
  int pollVotesFor(int index) =>
      pollVotes.values.where((v) => v == index).length;

  /// The option this user picked, or null.
  int? pollChoiceOf(String? uid) => uid == null ? null : pollVotes[uid];

  Post({
    required this.id,
    required this.gymId,
    required this.userId,
    required this.userName,
    required this.userAvatar,
    this.userRole,
    this.gymName,
    required this.content,
    this.imageUrl,
    required this.createdAt,
    this.likesCount = 0,
    this.commentsCount = 0,
    this.likedBy = const [],
    this.isWorkout = false,
    this.workoutTitle,
    this.workoutSubtitle,
    this.formScore,
    this.durationMin,
    this.setsCount,
    this.volume,
    this.calories,
    this.hasPR = false,
    this.prTitle,
    this.prSubtitle,
    this.isPrivate = false,
    this.category = PostCategory.general,
    this.isPinned = false,
    this.pollOptions = const [],
    this.pollVotes = const {},
  });

  factory Post.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return Post(
      id: doc.id,
      gymId: data['gymId'] as String? ?? '',
      userId: data['userId'] as String? ?? '',
      userName: data['userName'] as String? ?? 'Unknown',
      userAvatar: data['userAvatar'] as String? ?? '',
      userRole: data['userRole'] as String?,
      gymName: data['gymName'] as String?,
      content: data['content'] as String? ?? '',
      imageUrl: data['imageUrl'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      likesCount: data['likesCount'] as int? ?? 0,
      commentsCount: data['commentsCount'] as int? ?? 0,
      likedBy: List<String>.from(data['likedBy'] as Iterable<Object?>? ?? []),
      isWorkout: data['isWorkout'] as bool? ?? false,
      workoutTitle: data['workoutTitle'] as String?,
      workoutSubtitle: data['workoutSubtitle'] as String?,
      formScore: data['formScore'] as int?,
      durationMin: data['durationMin'] as int?,
      setsCount: data['setsCount'] as int?,
      volume: data['volume'] as int?,
      calories: data['calories'] as int?,
      hasPR: data['hasPR'] as bool? ?? false,
      prTitle: data['prTitle'] as String?,
      prSubtitle: data['prSubtitle'] as String?,
      // Absent means public. Every post written before this field existed
      // would otherwise vanish from the feed at once.
      isPrivate: data['isPrivate'] == true,
      category: PostCategoryX.fromName(data['category'] as String?),
      isPinned: data['isPinned'] == true,
      pollOptions:
          (data['pollOptions'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      // Firestore hands back Map<String, dynamic>; the values are ints but the
      // static type is not, so each is coerced rather than cast wholesale.
      pollVotes:
          (data['pollVotes'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, (v as num?)?.toInt() ?? 0),
          ) ??
          const {},
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'gymId': gymId,
      'userId': userId,
      'userName': userName,
      'userAvatar': userAvatar,
      'userRole': userRole,
      'gymName': gymName,
      'content': content,
      'imageUrl': imageUrl,
      'createdAt': Timestamp.fromDate(createdAt),
      'likesCount': likesCount,
      'commentsCount': commentsCount,
      'likedBy': likedBy,
      'isWorkout': isWorkout,
      'workoutTitle': workoutTitle,
      'workoutSubtitle': workoutSubtitle,
      'formScore': formScore,
      'durationMin': durationMin,
      'setsCount': setsCount,
      'volume': volume,
      'calories': calories,
      'hasPR': hasPR,
      'prTitle': prTitle,
      'prSubtitle': prSubtitle,
      'isPrivate': isPrivate,
      'category': category.name,
      'isPinned': isPinned,
      'pollOptions': pollOptions,
      'pollVotes': pollVotes,
    };
  }

  Post copyWith({
    String? id,
    String? gymId,
    String? userId,
    String? userName,
    String? userAvatar,
    String? userRole,
    String? gymName,
    String? content,
    String? imageUrl,
    DateTime? createdAt,
    int? likesCount,
    int? commentsCount,
    List<String>? likedBy,
    bool? isWorkout,
    String? workoutTitle,
    String? workoutSubtitle,
    int? formScore,
    int? durationMin,
    int? setsCount,
    int? volume,
    int? calories,
    bool? hasPR,
    String? prTitle,
    String? prSubtitle,
    bool? isPrivate,
    PostCategory? category,
    bool? isPinned,
    List<String>? pollOptions,
    Map<String, int>? pollVotes,
  }) {
    return Post(
      id: id ?? this.id,
      gymId: gymId ?? this.gymId,
      userId: userId ?? this.userId,
      userName: userName ?? this.userName,
      userAvatar: userAvatar ?? this.userAvatar,
      userRole: userRole ?? this.userRole,
      gymName: gymName ?? this.gymName,
      content: content ?? this.content,
      imageUrl: imageUrl ?? this.imageUrl,
      createdAt: createdAt ?? this.createdAt,
      likesCount: likesCount ?? this.likesCount,
      commentsCount: commentsCount ?? this.commentsCount,
      likedBy: likedBy ?? this.likedBy,
      isWorkout: isWorkout ?? this.isWorkout,
      workoutTitle: workoutTitle ?? this.workoutTitle,
      workoutSubtitle: workoutSubtitle ?? this.workoutSubtitle,
      formScore: formScore ?? this.formScore,
      durationMin: durationMin ?? this.durationMin,
      setsCount: setsCount ?? this.setsCount,
      volume: volume ?? this.volume,
      calories: calories ?? this.calories,
      hasPR: hasPR ?? this.hasPR,
      prTitle: prTitle ?? this.prTitle,
      prSubtitle: prSubtitle ?? this.prSubtitle,
      isPrivate: isPrivate ?? this.isPrivate,
      category: category ?? this.category,
      isPinned: isPinned ?? this.isPinned,
      pollOptions: pollOptions ?? this.pollOptions,
      pollVotes: pollVotes ?? this.pollVotes,
    );
  }
}
