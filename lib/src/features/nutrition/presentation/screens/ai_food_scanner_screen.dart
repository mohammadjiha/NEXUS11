import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/services/gemini_proxy_service.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../library_submissions/presentation/suggest_food_screen.dart';
import '../../data/food_repository.dart';
import '../../domain/models/meal_scan.dart';
import '../../providers/ai_food_provider.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'ai_food_scanner_screen/pick_image.dart';
part 'ai_food_scanner_screen/totals_card.dart';

/// Photo of a meal -> the items on the plate -> the player checks them -> one
/// loggable food.
///
/// Gemini names each item and estimates its grams and macros (server:
/// `analyzeFoodPhoto`). The player confirms the amounts before saving
/// (portion size is the biggest source of error in any photo calorie
/// counter), and a wrong guess is fixed by naming the dish and analysing
/// again.
class AIFoodScannerScreen extends ConsumerStatefulWidget {
  const AIFoodScannerScreen({super.key});

  @override
  ConsumerState<AIFoodScannerScreen> createState() => _AIFoodScannerScreenState();
}

class _AIFoodScannerScreenState extends ConsumerState<AIFoodScannerScreen> {
  Uint8List? _imageBytes;

  final ImagePicker _picker = ImagePicker();

  final TextEditingController _hint = TextEditingController();

  /// What the model returned, kept to log what the player changed.
  List<ScannedFoodItem> _original = const [];

  /// The player's editable copy.
  List<ScannedFoodItem> _items = const [];

  bool _saving = false;

  @override
  void dispose() {
    _hint.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Pro gate. Here as well as at the three call sites, because a call
      // site can be added without one and this cannot be bypassed.
      if (!ref.read(proFeatureProvider(ProFeature.foodScan))) {
        await ProLockSheet.show(context, ProFeature.foodScan);
        if (mounted) unawaited(Navigator.of(context).maybePop());
        return;
      }
      if (!mounted) return;
      // A result left over from the last visit must not show under a new photo.
      ref.read(aiFoodScanStateProvider.notifier).reset();
    });
  }

  // ── Editing ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final aiState = ref.watch(aiFoodScanStateProvider);
    ref.listen<AsyncValue<MealScan?>>(aiFoodScanStateProvider, (_, next) {
      final scan = next.asData?.value;
      if (scan != null) {
        setState(() {
          _original = scan.items;
          _items = scan.items;
        });
      }
    });

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(context),
              Expanded(
                child: SingleChildScrollView(
                  primary: false,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_imageBytes == null)
                        _introCard(context)
                      else ...[
                        _photoCard(context),
                        SizedBox(height: 2.h),
                        aiState.when(
                          data: (scan) => scan == null ? _introButtons(context) : _buildResult(context, scan),
                          loading: () => _loadingCard(context),
                          error: (e, _) => _errorCard(context, e),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
