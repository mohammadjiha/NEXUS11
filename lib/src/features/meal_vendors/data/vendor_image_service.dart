import 'package:firebase_storage/firebase_storage.dart';
// foundation, not dart:typed_data — it re-exports Uint8List, and importing
// both is what the analyzer's unnecessary_import flags.
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

/// Pick, shrink and upload the two pictures a kitchen owns: its logo and one
/// photo per listing.
///
/// WHY THE RESIZE IS NOT OPTIONAL
/// ──────────────────────────────
/// A phone camera writes 3–8 MB per shot. The storage rule refuses anything
/// over 5 MB, so half of them would fail outright — and the half that got
/// through would be worse, because every player opening the market downloads
/// them. A menu of ten dishes at 4 MB each is a 40 MB screen.
///
/// The shrink is handed to image_picker rather than decoded in Dart. That is
/// what profile_photo_service.dart already does (`imageQuality: 82,
/// maxWidth: 1200`), it runs in platform code instead of on the UI isolate,
/// and it avoids taking on `package:image`, which this project does not
/// depend on directly.
class VendorImageService {
  const VendorImageService._();

  static final _storage = FirebaseStorage.instance;

  /// Opens the gallery and returns downscaled JPEG bytes, or null if the
  /// person backed out.
  ///
  /// The ceiling is per kind of picture — see VendorImageKind — because they
  /// are drawn at very different sizes.
  ///
  /// This used to be one budget for all of them, 1200px at quality 82, copied
  /// from the profile-photo path. That was wrong for the two full-width ones:
  /// a banner or a dish photo spans the screen, and a 430pt-wide iPhone at 3x
  /// draws 1290 physical pixels — so a kitchen that uploaded a sharp 4000px
  /// photograph was shown a copy we had shrunk BELOW what the screen needs.
  /// Food is the one thing on this screen people judge by how it looks.
  static Future<Uint8List?> pickAndShrink({
    int maxWidth = 1200,
    int quality = 82,
  }) async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: quality,
      maxWidth: maxWidth.toDouble(),
    );
    if (file == null) return null;
    return file.readAsBytes();
  }

  /// Uploads to `vendorAssets/{vendorId}/...` and returns the download URL.
  ///
  /// The path is keyed on the KITCHEN, not on the person uploading — see the
  /// matching note in storage.rules. A kitchen with two staff logins keeps one
  /// set of artwork.
  ///
  /// [slot] is 'logo' or a product id. A fixed slot name means re-uploading
  /// replaces the old file instead of leaving it orphaned in Storage, paid for
  /// and referenced by nothing.
  static Future<String?> upload({
    required String vendorId,
    required String slot,
    required Uint8List bytes,
  }) async {
    if (vendorId.trim().isEmpty || slot.trim().isEmpty) return null;
    try {
      final ref = _storage.ref().child('vendorAssets/$vendorId/$slot.jpg');
      await ref.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
      return await ref.getDownloadURL();
    } catch (e) {
      // Returned as null rather than thrown: a missing picture must never be
      // the reason a kitchen cannot save a meal it has already typed out.
      debugPrint('VendorImageService: upload failed — $e');
      return null;
    }
  }
}
