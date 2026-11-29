import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

/// Uploads manual-payment (Vodafone Cash / Fawry / InstaPay) transfer proof
/// screenshots to Firebase Storage.
class PaymentProofStorageService {
  PaymentProofStorageService._();

  static final PaymentProofStorageService instance = PaymentProofStorageService._();

  final ImagePicker _picker = ImagePicker();
  final FirebaseStorage _storage = FirebaseStorage.instance;

  Future<XFile?> pickFromGallery() {
    return _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 2048,
    );
  }

  /// Lets the player crop the screenshot to the part that matters (amount,
  /// reference, date) — free aspect ratio. Returns the cropped image, or the
  /// original if they back out or the cropper isn't available (e.g. web).
  Future<XFile> crop(BuildContext context, XFile image) async {
    if (kIsWeb) return image;
    try {
      final cropped = await ImageCropper().cropImage(
        sourcePath: image.path,
        compressQuality: 90,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Crop screenshot',
            toolbarColor: const Color(0xFF0B1F3A),
            toolbarWidgetColor: Colors.white,
            statusBarLight: false,
            activeControlsWidgetColor: const Color(0xFFE63946),
            initAspectRatio: CropAspectRatioPreset.original,
            lockAspectRatio: false,
            hideBottomControls: false,
          ),
          IOSUiSettings(
            title: 'Crop screenshot',
            aspectRatioLockEnabled: false,
            resetAspectRatioEnabled: true,
            doneButtonTitle: 'Use',
          ),
        ],
      );
      return cropped == null ? image : XFile(cropped.path);
    } catch (_) {
      return image;
    }
  }

  Future<XFile?> pickFromCamera() {
    return _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
      maxWidth: 2048,
    );
  }

  Future<String> uploadPaymentProof({
    required XFile image,
    required String userId,
    required String bookingId,
  }) async {
    final extension = _extensionForPath(image.path, image.name);
    final contentType = _contentTypeForExtension(extension);
    final objectPath =
        'payment_proofs/$userId/${bookingId}_${DateTime.now().millisecondsSinceEpoch}.$extension';
    final ref = _storage.ref(objectPath);
    final metadata = SettableMetadata(contentType: contentType);

    if (kIsWeb) {
      final bytes = await image.readAsBytes();
      await ref.putData(bytes, metadata);
    } else {
      await ref.putFile(File(image.path), metadata);
    }

    return ref.getDownloadURL();
  }

  String _extensionForPath(String path, String name) {
    final source = name.isNotEmpty ? name : path;
    final dotIndex = source.lastIndexOf('.');
    if (dotIndex == -1 || dotIndex == source.length - 1) {
      return 'jpg';
    }
    final ext = source.substring(dotIndex + 1).toLowerCase();
    if (ext == 'jpeg' || ext == 'jpg' || ext == 'png' || ext == 'webp') {
      return ext == 'jpeg' ? 'jpg' : ext;
    }
    return 'jpg';
  }

  String _contentTypeForExtension(String extension) {
    switch (extension) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }
}
