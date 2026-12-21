import 'package:image_picker/image_picker.dart';

import '../state/app_state.dart';

/// MIME-тип по расширению файла (для multipart-загрузки).
String mimeTypeForFile(String filename) {
  final lower = filename.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.heic') || lower.endsWith('.heif')) return 'image/heic';
  if (lower.endsWith('.bmp')) return 'image/bmp';
  if (lower.endsWith('.mp4') || lower.endsWith('.m4v')) return 'video/mp4';
  if (lower.endsWith('.webm')) return 'video/webm';
  if (lower.endsWith('.mov')) return 'video/quicktime';
  return 'image/jpeg';
}

/// Можно ли загрузить файл на сервер (нужен токен авторизации).
bool canUploadToServer(AppState state) => state.isAuthed;

/// Загружает выбранный с устройства файл на сервер: `POST /upload`
/// (multipart, поле `file`) — как `uploadFile()` из `src/lib/api.ts`.
Future<String> uploadPickedFile({
  required AppState state,
  required XFile file,
}) async {
  if (!state.isAuthed) {
    throw StateError('Войдите, чтобы загрузить файл');
  }
  final name = file.name.isNotEmpty ? file.name : 'file';
  // Не читаем гигабайтное видео в память: сервер всё равно принимает до 50 МБ.
  const maxBytes = 50 * 1024 * 1024;
  final length = await file.length();
  if (length > maxBytes) {
    throw StateError('Файл больше 50 МБ. Выберите файл меньше или сожмите видео.');
  }
  final bytes = await file.readAsBytes();
  return state.api.uploadFile(bytes: bytes, filename: name, mimeType: mimeTypeForFile(name));
}

/// Выбор нескольких изображений с устройства (системный фото-пикер Android).
Future<List<XFile>> pickGalleryImages({int? limit}) async {
  final picker = ImagePicker();
  return picker.pickMultiImage(
    maxWidth: 1920,
    maxHeight: 1920,
    imageQuality: 88,
    limit: limit != null && limit > 1 ? limit : null,
  );
}

/// Выбор одного изображения с устройства.
Future<XFile?> pickGalleryImage({double maxWidth = 1920, double maxHeight = 1920, int imageQuality = 88}) {
  return ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
    imageQuality: imageQuality,
  );
}

/// Выбор видео с устройства.
Future<XFile?> pickGalleryVideo() => ImagePicker().pickVideo(source: ImageSource.gallery);
