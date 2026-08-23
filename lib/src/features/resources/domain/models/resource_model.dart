import 'package:cloud_firestore/cloud_firestore.dart';

/// What kind of resource this is. Drives the category chips at the top of the
/// Resources tab and the icon on each card.
///
/// Stored as the enum's `name` string, not its index — so reordering this list
/// later can't silently reclassify every document already in Firestore.
enum ResourceType { article, workshop, tip, video, course }

extension ResourceTypeX on ResourceType {
  static ResourceType fromName(String? raw) {
    return ResourceType.values.firstWhere(
      (t) => t.name == raw,
      orElse: () => ResourceType.article,
    );
  }
}

/// A published piece of content in the Resources library.
///
/// UNLIKE `communityPosts`, this is NOT gym-scoped: one global library, written
/// by the super admin, read by every signed-in user. That is why there is no
/// `gymId` field — adding one later would mean backfilling every document, so
/// the decision is recorded here rather than left implicit.
///
/// Fields the reference design shows but this model deliberately omits:
///
///   * a rating (⭐ 4.5) — nothing in the app collects ratings
///   * a view count (200K) — no view counter exists, and adding one means a
///     write on every open, which is a real cost at scale
///   * "Go Pro" / paywall state — there is no Pro tier; `subscriptionEnd` on a
///     user is their GYM MEMBERSHIP end date, not an in-app purchase
///
/// Each of those needs a decision and a data source before it can be drawn.
/// Inventing them would have meant every card showing the same fake 4.5.
class ResourceItem {
  const ResourceItem({
    required this.id,
    required this.type,
    required this.title,
    required this.excerpt,
    required this.body,
    required this.coverUrl,
    required this.authorName,
    required this.authorTitle,
    required this.authorPhotoUrl,
    required this.tags,
    required this.readMinutes,
    required this.isFeatured,
    required this.isPublished,
    required this.createdAt,
    this.likesCount = 0,
    this.likedBy = const [],
  });

  final String id;
  final ResourceType type;

  final String title;

  /// One or two sentences for the card. Kept separate from [body] so a list of
  /// twenty cards doesn't download twenty full articles.
  final String excerpt;

  /// The article text. Plain text with blank-line paragraph breaks — NOT
  /// markdown or HTML, because rendering either safely needs a package and a
  /// sanitiser, and neither is in the app today.
  final String body;

  final String coverUrl;

  final String authorName;

  /// e.g. "Professional Nutritionist". Free text, shown under the name.
  final String authorTitle;

  final String authorPhotoUrl;

  /// Free-text labels shown as chips ("Wellness", "Healthcare").
  final List<String> tags;

  /// Reading time in minutes, entered by the publisher. Not computed from
  /// [body]: a word-count estimate for Arabic and English differ enough that a
  /// single divisor would be wrong for one of them.
  final int readMinutes;

  /// Shown large at the top of the tab. More than one may be flagged; the list
  /// takes the newest.
  final bool isFeatured;

  /// Lets a draft exist in Firestore without appearing in the app.
  final bool isPublished;

  final DateTime createdAt;

  final int likesCount;
  final List<String> likedBy;

  bool isLikedBy(String? uid) => uid != null && likedBy.contains(uid);

  factory ResourceItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const {};
    return ResourceItem(
      id: doc.id,
      type: ResourceTypeX.fromName(d['type'] as String?),
      title: (d['title'] ?? '') as String,
      excerpt: (d['excerpt'] ?? '') as String,
      body: (d['body'] ?? '') as String,
      coverUrl: (d['coverUrl'] ?? '') as String,
      authorName: (d['authorName'] ?? '') as String,
      authorTitle: (d['authorTitle'] ?? '') as String,
      authorPhotoUrl: (d['authorPhotoUrl'] ?? '') as String,
      tags:
          (d['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
          const [],
      readMinutes: (d['readMinutes'] as num?)?.toInt() ?? 0,
      isFeatured: d['isFeatured'] == true,
      // Absent means published. Older documents written before this field
      // existed would otherwise all vanish from the app at once.
      isPublished: d['isPublished'] != false,
      // A doc written client-side reads its own serverTimestamp back as null
      // for one frame. Falling back to now keeps it at the top of a
      // newest-first list instead of jumping to 1970.
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      likesCount: (d['likesCount'] as num?)?.toInt() ?? 0,
      likedBy:
          (d['likedBy'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
          const [],
    );
  }

  Map<String, dynamic> toMap() => {
    'type': type.name,
    'title': title,
    'excerpt': excerpt,
    'body': body,
    'coverUrl': coverUrl,
    'authorName': authorName,
    'authorTitle': authorTitle,
    'authorPhotoUrl': authorPhotoUrl,
    'tags': tags,
    'readMinutes': readMinutes,
    'isFeatured': isFeatured,
    'isPublished': isPublished,
    'createdAt': Timestamp.fromDate(createdAt),
    'likesCount': likesCount,
    'likedBy': likedBy,
  };
}
