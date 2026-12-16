import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

typedef GalleryVideoPicker = Future<FilePickerResult?> Function();

/// 桌面端的相册选择器也会打开文件对话框，避免重复提供本地文件入口。
final galleryVideoPickerProvider = Provider<GalleryVideoPicker?>((ref) {
  if (kIsWeb) return null;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => _pickVideo,
    _ => null,
  };
});

Future<FilePickerResult?> _pickVideo() async {
  final video = await ImagePicker().pickVideo(source: ImageSource.gallery);
  if (video == null) return null;

  // 保留缓存路径，确认导入时由本地文件流程流式复制，避免整段视频读入内存。
  return FilePickerResult([
    PlatformFile(
      name: video.name,
      path: video.path,
      size: await video.length(),
    ),
  ]);
}
