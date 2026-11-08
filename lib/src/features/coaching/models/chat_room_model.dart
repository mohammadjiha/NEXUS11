class ChatRoomModel {
  final String id;
  final List<String> participants;
  final String? lastMessage;
  final DateTime? lastMessageTime;
  final Map<String, int> unreadCounts;
  final Map<String, String> participantNames; // UID -> Name

  ChatRoomModel({
    required this.id,
    required this.participants,
    this.lastMessage,
    this.lastMessageTime,
    required this.unreadCounts,
    required this.participantNames,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'participants': participants,
      'lastMessage': lastMessage,
      'lastMessageTime': lastMessageTime?.toIso8601String(),
      'unreadCounts': unreadCounts,
      'participantNames': participantNames,
    };
  }

  factory ChatRoomModel.fromMap(Map<String, dynamic> map) {
    return ChatRoomModel(
      id: map['id'] as String? ?? '',
      participants: List<String>.from(map['participants'] as Iterable<Object?>? ?? []),
      lastMessage: map['lastMessage'] as String?,
      lastMessageTime: map['lastMessageTime'] != null
          ? DateTime.tryParse(map['lastMessageTime'] as String)
          : null,
      unreadCounts: Map<String, int>.from(map['unreadCounts'] as Map<dynamic, dynamic>? ?? {}),
      participantNames: Map<String, String>.from(map['participantNames'] as Map<dynamic, dynamic>? ?? {}),
    );
  }
}
