import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';

enum TrainingOperation { load, generate, save, complete }

/// Traduce fallos conocidos sin exponer consultas, nombres de tablas ni proveedores.
String trainingErrorMessage(Object error, TrainingOperation operation) {
  const unavailable =
      'Los bloques con IA aún no están disponibles. Puedes continuar con tus ejercicios principales.';
  if (error is PostgrestException) {
    if (error.code == 'PGRST205' || error.code == '42P01') return unavailable;
    if (error.code == '42501') {
      return 'No pudimos acceder a estos ejercicios. Vuelve a iniciar sesión e inténtalo nuevamente.';
    }
    if (error.code == 'PGRST301' || error.code == 'PGRST303') {
      return 'Tu sesión ha vencido. Inicia sesión nuevamente para continuar.';
    }
  }
  if (error is FunctionException) {
    if (error.status == 404) return unavailable;
    if (error.details is Map &&
        error.details['code'] == 'CONFIGURATION_ERROR') {
      return unavailable;
    }
    if (error.status == 401) {
      return 'Tu sesión ha vencido. Inicia sesión nuevamente para continuar.';
    }
    if (error.status == 429) {
      return 'Hay muchas solicitudes en este momento. Espera un poco y vuelve a intentarlo.';
    }
    if (error.status == 504) {
      return 'Preparar tus ejercicios está tardando más de lo esperado. Inténtalo nuevamente.';
    }
  }
  if (error is AuthException) {
    return 'No pudimos verificar tu sesión. Inicia sesión nuevamente para continuar.';
  }
  final text = error.toString().toLowerCase();
  if (error is TimeoutException ||
      text.contains('timed out') ||
      text.contains('timeoutexception')) {
    return 'La conexión está tardando más de lo esperado. Inténtalo nuevamente.';
  }
  if (text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('clientexception') ||
      text.contains('failed to fetch') ||
      text.contains('network is unreachable')) {
    return 'No pudimos conectarnos. Revisa tu conexión e inténtalo nuevamente.';
  }
  return switch (operation) {
    TrainingOperation.load =>
      'No pudimos cargar tus ejercicios. Inténtalo nuevamente.',
    TrainingOperation.generate =>
      'No pudimos preparar los ejercicios en este momento. Inténtalo de nuevo.',
    TrainingOperation.save =>
      'No pudimos guardar los ejercicios. Inténtalo nuevamente.',
    TrainingOperation.complete =>
      'No pudimos marcar estos ejercicios como completados. Inténtalo nuevamente.',
  };
}
