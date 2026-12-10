import 'package:flutter_test/flutter_test.dart';
import 'package:powerliftingapp/services/athlete_tutorial_service.dart';

void main() {
  group('AthleteTutorialProfile', () {
    test('muestra el tutorial a atleta listo con versión pendiente', () {
      const profile = AthleteTutorialProfile(
        isCoach: false,
        onboardingRequired: false,
        completedVersion: 0,
      );

      expect(profile.shouldShow(1), isTrue);
    });

    test('no lo muestra a coach ni antes de completar evaluación', () {
      const coach = AthleteTutorialProfile(
        isCoach: true,
        onboardingRequired: false,
        completedVersion: 0,
      );
      const pending = AthleteTutorialProfile(
        isCoach: false,
        onboardingRequired: true,
        completedVersion: 0,
      );

      expect(coach.shouldShow(1), isFalse);
      expect(pending.shouldShow(1), isFalse);
    });

    test('una versión completada o superior no vuelve a mostrarse', () {
      const current = AthleteTutorialProfile(
        isCoach: false,
        onboardingRequired: false,
        completedVersion: 1,
      );
      const future = AthleteTutorialProfile(
        isCoach: false,
        onboardingRequired: false,
        completedVersion: 2,
      );

      expect(current.shouldShow(1), isFalse);
      expect(future.shouldShow(1), isFalse);
    });

    test('una nueva versión vuelve a ser elegible', () {
      const profile = AthleteTutorialProfile(
        isCoach: false,
        onboardingRequired: false,
        completedVersion: 1,
      );

      expect(profile.shouldShow(2), isTrue);
    });
  });
}
