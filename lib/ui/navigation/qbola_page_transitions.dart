import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Transición de pantalla de Qbolá: **fundido con un desplazamiento corto**
/// hacia arriba, curva estándar y sin rebotes.
///
/// Sustituye a las transiciones por plataforma para que navegar se sienta igual
/// en Android y en iOS, en línea con §5.7 del documento de UI/UX.
class QbolaPageTransitionsBuilder extends PageTransitionsBuilder {
  const QbolaPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final Animation<double> curved = animation.drive(
      CurveTween(curve: QbolaCurves.standard),
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.02),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// Ruta de navegación de Qbolá: **200 ms** (§5.7) con la curva estándar.
///
/// Extiende [MaterialPageRoute] para conservar el comportamiento de la
/// plataforma (p. ej. el gesto de volver en iOS) cambiando solo el tiempo de la
/// transición. Debe usarse en lugar de `MaterialPageRoute` en toda la app.
class QbolaPageRoute<T> extends MaterialPageRoute<T> {
  QbolaPageRoute({required super.builder});

  @override
  Duration get transitionDuration => QbolaDurations.normal;
}

/// Ruta de la **pantalla de llamada** (Fase C7.1).
///
/// Es una [QbolaPageRoute] **marcada**: el overlay global de llamada la
/// reconoce para no dibujar la `MiniCallBar` encima de la propia pantalla.
/// Toda apertura de `CallScreen` debe usar esta ruta.
class CallPageRoute<T> extends QbolaPageRoute<T> {
  CallPageRoute({required super.builder});
}
