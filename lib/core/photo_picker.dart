import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import 'theme.dart';
import 'v8_widgets.dart';
import 'widgets.dart';

/// Picks a photo from camera or gallery, compressed to a compact JPEG base64
/// string that matches the existing Supabase base64 pipeline.
Future<String?> pickPimpoPhotoBase64(BuildContext context) async {
  final String? source = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: sheetContext.pZineCard(radius: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('ADD PHOTO', style: sheetContext.pMono(size: 10, weight: FontWeight.w900, color: sheetContext.pMuted, letterSpacing: 0.8)),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: V8PillButton(
                      label: 'CAMERA',
                      icon: Icons.photo_camera_rounded,
                      color: PimpoColors.cobalt,
                      filled: true,
                      height: 44,
                      fontSize: 11,
                      expand: true,
                      onTap: () => Navigator.of(sheetContext).pop('camera'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: V8PillButton(
                      label: 'GALLERY',
                      icon: Icons.photo_library_rounded,
                      color: PimpoColors.cobalt,
                      height: 44,
                      fontSize: 11,
                      expand: true,
                      onTap: () => Navigator.of(sheetContext).pop('gallery'),
                    ),
                  ),
                ],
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
    final XFile? file = await ImagePicker().pickImage(
      source: source == 'camera' ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1080,
      maxHeight: 1080,
      imageQuality: 70,
    );
    if (file == null) return null;
    final Uint8List bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    if (bytes.length > 3200 * 1024) {
      if (context.mounted) {
        showPimpoToast(context, 'Photo is too large. Pick a smaller one.', coral: true);
      }
      return null;
    }
    return base64Encode(bytes);
  } catch (_) {
    if (context.mounted) {
      showPimpoToast(context, 'Could not open that photo.', coral: true);
    }
    return null;
  }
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

/// Renders a base64 photo with a network-image fallback.
Widget? buildPimpoPhoto({
  String? photoBase64,
  String? imageUrl,
  BoxFit fit = BoxFit.cover,
  double? width,
  double? height,
}) {
  final Uint8List? bytes = decodePimpoPhotoBase64(photoBase64);
  if (bytes != null) {
    return Image.memory(bytes, fit: fit, width: width, height: height, gaplessPlayback: true);
  }
  final String url = (imageUrl ?? '').trim();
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
