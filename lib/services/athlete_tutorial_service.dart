import 'package:supabase_flutter/supabase_flutter.dart';

const currentAthleteTutorialVersion = 1;

class AthleteTutorialProfile {
  final bool isCoach;
  final bool onboardingRequired;
  final int completedVersion;

  const AthleteTutorialProfile({
    required this.isCoach,
    required this.onboardingRequired,
    required this.completedVersion,
  });

  bool shouldShow(int currentVersion) {
    return !isCoach && !onboardingRequired && completedVersion < currentVersion;
  }
}

class AthleteTutorialService {
  final SupabaseClient _client;

  AthleteTutorialService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  Future<bool> shouldShowForCurrentUser() async {
    final user = _client.auth.currentUser;
    if (user == null) return false;

    final data = await _client
        .from('profiles')
        .select('is_coach, onboarding_required, athlete_tutorial_version')
        .eq('id', user.id)
        .single();
    final profile = AthleteTutorialProfile(
      isCoach: data['is_coach'] == true,
      onboardingRequired: data['onboarding_required'] == true,
      completedVersion:
          (data['athlete_tutorial_version'] as num?)?.toInt() ?? 0,
    );
    return profile.shouldShow(currentAthleteTutorialVersion);
  }

  Future<void> markCompleted() async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('No hay una sesión activa.');

    await _client
        .from('profiles')
        .update({
          'athlete_tutorial_version': currentAthleteTutorialVersion,
          'athlete_tutorial_completed_at': DateTime.now()
              .toUtc()
              .toIso8601String(),
        })
        .eq('id', user.id);
  }
}
