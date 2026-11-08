import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../user/models/user_model.dart';
import '../../data/repositories/community_repository.dart';
import '../../domain/models/post_model.dart';

part 'create_post_screen/is_poll.dart';
part 'create_post_screen/poll_editor.dart';
part 'create_post_screen/toggle.dart';

/// Create a community post, in two steps: pick a category, then write it.
///
/// A full screen rather than the old bottom sheet. Two steps, a photo picker,
/// a poll editor and two toggles do not fit in a sheet that also has to leave
/// room for the keyboard.
///
/// ── How this maps onto roles ──────────────────────────────────────────────
///
/// Every signed-in gym member may post. What changes by role is ONE thing:
/// **pinning**. Owner, admin and coach can pin a post to the top of their
/// gym's feed; a player cannot, and the rules refuse it rather than the UI
/// merely hiding it.
///
/// That is the reference design's "Boost Post" re-pointed at something real.
/// The reference gates it on "pro members only" — there is no Pro tier in this
/// app, and `subscriptionEnd` is a GYM MEMBERSHIP date, not a purchase. There
/// IS a staff/member split, and "let the gym pin an announcement" is a genuine
/// need the same control serves.
class CreatePostScreen extends ConsumerStatefulWidget {
  const CreatePostScreen({
    super.key,
    required this.gymId,
    required this.user,
    required this.authorUid,
    required this.authorName,
  });

  final String gymId;
  final UserModel user;
  final String authorUid;
  final String authorName;

  @override
  ConsumerState<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends ConsumerState<CreatePostScreen> {
  // ── Type scale ─────────────────────────────────────────────────────────────
  // Written out here rather than scattered through the widgets, because the
  // sizes only mean anything relative to each other.
  //
  //   _tPage    27 / _sPage 14.5   the screen's title and the line under it
  //   _tSection 18.5               "Post content", "Attach"
  //   _tCard  15.5 / _sCard 12.5   a row's title and its explanation
  //   _tBody      15               what you type, and its placeholder
  //   _tChip      13.5             category tiles, attach chips, badges
  //   _tOption    14               a poll option
  //   _tButton    17               the footer button
  //   _tDialog  20 / _sDialog 14   the success dialog
  //
  // Every tier holds its subtitle near 0.8x its title. Two things were off
  // before: "Attach" sat at 15 while "Post content" sat at 18, though both are
  // section headings; and the category tiles were 13 — smaller than the
  // explanations under the toggles, while being the one choice step 1 exists
  // to make.
  static const _tPage = 27.0;

  static const _sPage = 14.5;

  static const _tSection = 18.5;

  static const _tCard = 15.5;

  static const _sCard = 12.5;

  static const _tBody = 15.0;

  static const _tChip = 13.5;

  static const _tOption = 14.0;

  static const _tButton = 17.0;

  static const _tDialog = 20.0;

  static const _sDialog = 14.0;

  final _controller = TextEditingController();

  int _step = 0;

  PostCategory? _category;

  File? _image;

  bool _private = false;

  bool _pinned = false;

  bool _sending = false;

  final List<TextEditingController> _pollOptions = [];

  /// Well under the rules' 10 KB per-document cap, which counts the whole
  /// document — name, avatar URL, poll options and all — not just the text.
  static const _maxChars = 300;

  static const _maxOptions = 4;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    for (final c in _pollOptions) {
      c.dispose();
    }
    super.dispose();
  }

  // ── Poll editing ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final count = _controller.text.runes.length;
    final over = count > _maxChars;
    final pollReady = !_isPoll || _filledOptions.length >= 2;
    final canPost =
        _controller.text.trim().isNotEmpty && !over && !_sending && pollReady;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            _header(),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 3.h),
                child: _step == 0 ? _stepCategory() : _stepContent(count, over),
              ),
            ),
            _footer(canPost),
          ],
        ),
      ),
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
