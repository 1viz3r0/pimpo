import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import 'media_storage_service.dart';
import 'theme.dart';
import 'widgets.dart';

/// Picks a photo from camera or gallery, compressed by `image_picker`
/// (1280 px / 78% JPEG; avatars 512 px / 82%) and returns the raw bytes.
Future<Uint8List?> pickPimpoPhotoBytes(
  BuildContext context, {
  bool avatar = false,
  bool avatarSheet = false,
}) async {
  final String? source = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      final bool dark = sheetContext.pDark;
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          decoration: BoxDecoration(
            color: dark ? PimpoColors.cardDark : PimpoColors.cardLight,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: dark ? PimpoColors.borderDark : const Color(0xFF111111),
              width: dark ? 1 : 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                avatar ? 'PROFILE PHOTO' : 'ADD PHOTO',
                style: sheetContext.pMono(
                  size: 10,
                  weight: FontWeight.w900,
                  color: sheetContext.pMuted,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 10),
              _PhotoSourceOption(
                icon: Icons.photo_camera_rounded,
                label: avatarSheet ? 'Take Photo' : 'CAMERA',
                subtitle: 'Open camera',
                onTap: () => Navigator.of(sheetContext).pop('camera'),
              ),
              const SizedBox(height: 8),
              _PhotoSourceOption(
                icon: Icons.photo_library_rounded,
                label: avatarSheet ? 'Choose from Gallery' : 'GALLERY',
                subtitle: 'Pick an existing photo',
                onTap: () => Navigator.of(sheetContext).pop('gallery'),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (source == null) return null;
  try {
    if (source == 'camera') {
      PermissionStatus status = await Permission.camera.status;
      if (!status.isGranted) status = await Permission.camera.request();
      if (!status.isGranted) {
        if (context.mounted) {
          showPimpoToast(context, 'Camera permission is needed to take a photo.', coral: true);
        }
        return null;
      }
    }
    final Uint8List? bytes = await MediaStorageService.pickCompressedPhoto(
      source: source == 'camera' ? ImageSource.camera : ImageSource.gallery,
      avatar: avatar,
    );
    if (bytes == null) {
      if (context.mounted) {
        showPimpoToast(context, 'Could not open that photo.', coral: true);
      }
      return null;
    }
    return bytes;
  } catch (_) {
    if (context.mounted) showPimpoToast(context, 'Could not open that photo.', coral: true);
    return null;
  }
}

class _PhotoSourceOption extends StatelessWidget {
  const _PhotoSourceOption({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: context.pField,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.pLine),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: PimpoColors.cobalt.withValues(alpha: context.pDark ? 0.20 : 0.10),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 18, color: PimpoColors.cobalt),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    style: context.pStyle(
                      size: 13,
                      weight: FontWeight.w800,
                      color: context.pInk,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: context.pMono(size: 8.5, color: context.pMuted),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: context.pMuted),
          ],
        ),
      ),
    );
  }
}

/// Legacy helper retained for callers that still expect base64. New code should
/// use [pickPimpoPhotoBytes] and upload through MediaStorageService.
Future<String?> pickPimpoPhotoBase64(BuildContext context, {bool avatar = false}) async {
  final Uint8List? bytes = await pickPimpoPhotoBytes(context, avatar: avatar);
  if (bytes == null || bytes.isEmpty) return null;
  return base64Encode(bytes);
}

/// Decodes a base64 photo string defensively.
Uint8List? decodePimpoPhotoBase64(String? raw) {
  final String value = (raw ?? '').trim();
  if (value.isEmpty) return null;
  try {
    final List<int> bytes = base64Decode(value);
    if (bytes.isEmpty) return null;
    return Uint8List.fromList(bytes);
  } catch (_) {
    return null;
  }
}

/// Renders cached local media first, then legacy base64, then a network URL.
Widget? buildPimpoPhoto({
  String? photoBase64,
  String? imageUrl,
  String? mediaUrl,
  String? cacheId,
  BoxFit fit = BoxFit.cover,
  double? width,
  double? height,
}) {
  final String id = (cacheId ?? '').trim();
  if (id.isNotEmpty) {
    final Uint8List? cached = MediaStorageService.readMedia(id, ext: 'jpg');
    if (cached != null) {
      return Image.memory(
        cached,
        fit: fit,
        width: width,
        height: height,
        gaplessPlayback: true,
      );
    }
  }
  final Uint8List? bytes = decodePimpoPhotoBase64(photoBase64);
  if (bytes != null) {
    return Image.memory(bytes, fit: fit, width: width, height: height, gaplessPlayback: true);
  }
  final String url = (mediaUrl ?? '').trim().isNotEmpty
      ? mediaUrl!.trim()
      : (imageUrl ?? '').trim();
  if (url.isNotEmpty) {
    return Image.network(
      url,
      fit: fit,
      width: width,
      height: height,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
  }
  return null;
}
