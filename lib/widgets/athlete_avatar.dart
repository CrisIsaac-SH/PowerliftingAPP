import 'package:flutter/material.dart';
import '../services/athlete_avatar_service.dart';

class AthleteAvatar extends StatelessWidget {
  const AthleteAvatar({
    super.key,
    required this.path,
    this.refresh,
    this.radius = 30,
  });
  final String? path;
  final int? refresh;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = AthleteAvatarService().publicUrl(path, refresh: refresh);
    return CircleAvatar(
      radius: radius,
      backgroundColor: Colors.redAccent.withValues(alpha: 0.25),
      foregroundImage: url == null ? null : NetworkImage(url),
      onForegroundImageError: url == null ? null : (error, stackTrace) {},
      child: const Icon(Icons.person, color: Colors.white),
    );
  }
}
