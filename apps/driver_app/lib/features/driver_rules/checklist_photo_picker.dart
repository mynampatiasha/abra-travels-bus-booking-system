import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_localization/shared_localization.dart';
import '../../core/l10n/driver_strings.dart';

/// Where the driver takes a checklist photo from.
enum PhotoSource { camera, files }

/// The camera could not be used: the driver turned the permission off, or the
/// device has no camera. [denied] tells the two apart for the message.
class CameraUnavailableException implements Exception {
  const CameraUnavailableException({required this.denied});

  final bool denied;
}

/// Opens the camera and returns the photo as the same [PlatformFile] the file
/// picker gives, so everything after it (upload, attach) stays the same.
/// Null when the driver closes the camera without taking one.
///
/// On the web, image_picker uses the browser's `capture` file input: phones
/// open the camera, desktop browsers fall back to choosing a file.
Future<PlatformFile?> captureWithCamera() async {
  final XFile? shot;
  try {
    shot = await ImagePicker().pickImage(source: ImageSource.camera);
  } on PlatformException catch (e) {
    throw CameraUnavailableException(denied: e.code == 'camera_access_denied');
  }
  if (shot == null) return null;
  final bytes = await shot.readAsBytes();
  final name = shot.name.isEmpty ? 'photo-${DateTime.now().millisecondsSinceEpoch}.jpg' : shot.name;
  return PlatformFile(name: name, size: bytes.length, bytes: bytes);
}

/// Takes one camera photo. Tests replace it.
final cameraCaptureProvider = Provider<Future<PlatformFile?> Function()>((ref) => captureWithCamera);

/// Asks the driver whether to take a photo or choose one; Take photo comes first.
Future<PhotoSource?> choosePhotoSource(BuildContext context) {
  final l10n = AbraLocalizations.of(context);
  return showModalBottomSheet<PhotoSource>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const Key('photo-source-camera'),
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(l10n.text(DriverStrings.takePhoto)),
            onTap: () => Navigator.of(sheet).pop(PhotoSource.camera),
          ),
          ListTile(
            key: const Key('photo-source-files'),
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(l10n.text(DriverStrings.chooseFromFiles)),
            onTap: () => Navigator.of(sheet).pop(PhotoSource.files),
          ),
        ],
      ),
    ),
  );
}

/// Opens the camera and shows the photo with Retake and Use photo.
/// Returns the accepted photo, or null when the driver gives up.
Future<PlatformFile?> takeCheckedPhoto(BuildContext context, Future<PlatformFile?> Function() capture) async {
  while (true) {
    final shot = await capture();
    if (shot == null || !context.mounted) return null;
    final use = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(fullscreenDialog: true, builder: (_) => PhotoPreviewScreen(photo: shot)),
    );
    if (use == true) return shot;
    if (use != false || !context.mounted) return null; // closed, not Retake
  }
}

/// The photo just taken, before it is attached.
class PhotoPreviewScreen extends StatelessWidget {
  const PhotoPreviewScreen({required this.photo, super.key});

  final PlatformFile photo;

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final bytes = photo.bytes;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(l10n.text(DriverStrings.photoPreviewTitle)),
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: bytes == null
                  ? const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 64)
                  : Image.memory(
                      bytes,
                      key: const Key('photo-preview-image'),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 64),
                    ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('photo-retake'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.refresh),
                      label: Text(l10n.text(DriverStrings.retakePhoto)),
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('photo-use'),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      icon: const Icon(Icons.check),
                      label: Text(l10n.text(DriverStrings.usePhoto)),
                      onPressed: () => Navigator.of(context).pop(true),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
