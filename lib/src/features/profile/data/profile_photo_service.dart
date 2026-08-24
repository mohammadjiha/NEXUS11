import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/theme/nexus_palette.dart';
import '../../onboarding/controllers/firebase_storage_service.dart';
import '../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../auth/data/auth_repository.dart';
import '../providers/profile_provider.dart';

/// Pick → crop → upload → save the user's profile photo.
///
/// Lifted out of ProfileSettingsScreen so the avatar picker can offer the
/// same "upload your own" path. It was a private method on one screen, which
/// meant the only way for a second screen to offer it was to copy it — and a
/// copied upload path drifts: one gets a fix, the other doesn't.
///
/// Returns true when a photo was uploaded and saved.
Future<bool> pickCropAndUploadProfilePhoto(
  BuildContext context,
  WidgetRef ref,
) async {
  final user = ref.read(authStateProvider).asData?.value;
  if (user == null) return false;

  final image = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    imageQuality: 82,
    maxWidth: 1200,
  );
  if (image == null) return false;

  // The avatar is rendered in a circle, so an uncropped photo lost whatever
  // fell outside that circle — arbitrarily. Let the user choose the framing
  // themselves, locked to 1:1 so what they see here is what the avatar shows.
  final cropped = await ImageCropper().cropImage(
    sourcePath: image.path,
    aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
    compressFormat: ImageCompressFormat.jpg,
    compressQuality: 82,
    uiSettings: [
      AndroidUiSettings(
        toolbarTitle: L.t('Adjust photo', 'عدّل الصورة'),
        toolbarColor: NexusPalette.ink,
        toolbarWidgetColor: Colors.white,
        // Was #FA4D5E, the old red — the cropper was the last screen in the
        // app still showing it.
        activeControlsWidgetColor: kBrandOrange,
        initAspectRatio: CropAspectRatioPreset.square,
        lockAspectRatio: true,
        hideBottomControls: true,
      ),
      IOSUiSettings(
        title: L.t('Adjust photo', 'عدّل الصورة'),
        aspectRatioLockEnabled: true,
        resetAspectRatioEnabled: false,
      ),
    ],
  );
  // Cancelling the crop cancels the whole change — nothing is uploaded.
  if (cropped == null) return false;

  final bytes = await cropped.readAsBytes();
  final url = await FirebaseStorageService().uploadProfileImage(
    user.uid,
    bytes,
    'profile_${DateTime.now().millisecondsSinceEpoch}.jpg',
  );
  if (url == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('photo_upload_failed'.tr(context)),
          backgroundColor: NexusPalette.bad,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    return false;
  }

  await ref.read(authRepositoryProvider).updateCurrentUserPhotoUrl(url);
  ref.invalidate(profileUserProvider);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('profile_photo_saved'.tr(context)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
  return true;
}
