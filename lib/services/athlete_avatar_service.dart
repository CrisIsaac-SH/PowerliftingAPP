import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AthleteAvatarService {
  AthleteAvatarService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;
  final SupabaseClient _client;
  static const bucket = 'athlete-avatars';

  String? publicUrl(String? path, {int? refresh}) {
    if (path == null || path.isEmpty) return null;
    final url = _client.storage.from(bucket).getPublicUrl(path);
    return refresh == null ? url : '$url?v=$refresh';
  }

  Future<String?> chooseAndSave() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 78,
    );
    if (image == null) return null;
    final bytes = await image.readAsBytes();
    if (bytes.length > 2097152) {
      throw Exception('La imagen debe pesar menos de 2 MB');
    }
    final jpeg = bytes.length > 3 && bytes[0] == 0xff && bytes[1] == 0xd8;
    final png =
        bytes.length > 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47;
    if (!jpeg && !png) throw Exception('Elige una imagen JPG o PNG');
    final user = _client.auth.currentUser;
    if (user == null) throw Exception('Inicia sesión para agregar tu foto');
    final path = '${user.id}/avatar.${jpeg ? 'jpg' : 'png'}';
    final previous = await _client
        .from('profiles')
        .select('avatar_path')
        .eq('id', user.id)
        .maybeSingle();
    await _client.storage
        .from(bucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: jpeg ? 'image/jpeg' : 'image/png',
            upsert: true,
          ),
        );
    await _client
        .from('profiles')
        .update({'avatar_path': path})
        .eq('id', user.id);
    final old = previous?['avatar_path']?.toString();
    if (old != null && old != path && old.startsWith('${user.id}/')) {
      try {
        await _client.storage.from(bucket).remove([old]);
      } catch (_) {
        /* no bloquear el cambio */
      }
    }
    return path;
  }
}
