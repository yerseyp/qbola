import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:qbola/app/call_controller.dart';
import 'package:qbola/app/call_scope.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Paleta propia de la **pantalla de llamada**: cubanía contemporánea.
///
/// El acento de marca de Qbolá (índigo) se mantiene en el resto de la app; la
/// llamada usa una paleta caribeña cálida y profesional sobre fondos de
/// petróleo profundo, con contraste accesible. Es una superficie inmersiva, no
/// una identidad nueva: reutiliza el logo y los tokens existentes.
abstract final class QbolaCallPalette {
  /// Fondo más profundo (casi negro con tinte petróleo).
  static const Color deep = Color(0xFF08201F);

  /// Verde petróleo (superficie de la llamada).
  static const Color petrol = Color(0xFF123E46);

  /// Turquesa caribeño (acento positivo / aceptar).
  static const Color turquoise = Color(0xFF24B8B0);

  /// Coral (rechazar / colgar).
  static const Color coral = Color(0xFFE66D57);

  /// Amarillo cálido (avisos / conexión en retransmisión).
  static const Color amber = Color(0xFFE8BC55);

  /// Texto principal sobre fondo oscuro.
  static const Color onDark = Color(0xFFF1FBFA);

  /// Texto secundario sobre fondo oscuro.
  static const Color onDarkMuted = Color(0xFF9BC3C0);
}

/// Pantalla de una llamada de voz 1:1: saliente, entrante o en curso.
///
/// El estado real lo lleva el [CallController] (publicado por `CallScope`); esta
/// pantalla solo lo dibuja y traduce los controles en acciones. Las acciones
/// **deliberadas** (responder/rechazar/colgar) usan un control de deslizamiento,
/// con su equivalente accesible para TalkBack (`Semantics.onTap`). Los
/// conmutadores (micrófono/altavoz/pausa) son de un toque porque su efecto es
/// reversible e inmediato.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key, this.contact, this.start = false});

  /// Contacto con el que se habla.
  ///
  /// `null` al **reabrir** una llamada en curso (desde la `MiniCallBar`): en ese
  /// caso se toma el par de la sesión ([CallController.peer]).
  final Contact? contact;

  /// `true` para **iniciar** una llamada saliente al abrir la pantalla.
  final bool start;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen>
    with SingleTickerProviderStateMixin {
  bool _popped = false;

  /// Animación ambiental (halo del avatar). Un único controlador lento: se
  /// detiene fuera de los estados que suenan para no gastar batería.
  late final AnimationController _pulse;
  bool _reducedMotion = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    if (widget.start) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startCall());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  /// Arranca o detiene el halo según el estado y las preferencias de animación.
  void _syncPulse(CallState state) {
    final bool shouldPulse =
        !_reducedMotion &&
        (state == CallState.ringing || state == CallState.outgoing);
    if (shouldPulse) {
      if (!_pulse.isAnimating) {
        _pulse.repeat(reverse: true);
      }
    } else if (_pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  void _startCall() {
    if (!mounted) {
      return;
    }
    final CallController? calls = CallScope.controllerOf(context);
    if (calls == null) {
      Navigator.of(context).maybePop();
      return;
    }
    final Contact? contact = widget.contact;
    if (contact != null && !calls.hasCall) {
      unawaited(calls.call(contact));
    }
  }

  /// Oculta la pantalla **sin** colgar (C7.1).
  void _minimize() {
    Navigator.of(context).maybePop();
  }

  Future<void> _hangup() async {
    final CallController? calls = CallScope.controllerOf(context);
    await calls?.hangup();
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _reject() async {
    final CallController? calls = CallScope.controllerOf(context);
    await calls?.reject();
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _accept() async {
    final CallController? calls = CallScope.controllerOf(context);
    await calls?.accept();
  }

  /// Cierra la pantalla cuando la llamada termina (desde cualquier lado).
  ///
  /// Mantiene visible un instante el **motivo** (Ocupado / Rechazada / Sin
  /// respuesta / …) antes de volver.
  void _onStateChanged(CallState state) {
    if (state.isTerminal && !_popped && mounted) {
      _popped = true;
      final CallController? calls = CallScope.controllerOf(context);
      Timer(const Duration(seconds: 2), () {
        if (!mounted) {
          return;
        }
        calls?.reset();
        Navigator.of(context).maybePop();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final CallController? calls = CallScope.controllerOf(context);
    if (calls == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Llamada')),
        body: const Center(
          child: Text('Las llamadas no están disponibles en este dispositivo.'),
        ),
      );
    }
    return ListenableBuilder(
      listenable: calls,
      builder: (BuildContext context, Widget? _) {
        _onStateChanged(calls.state);
        _syncPulse(calls.state);
        return _callView(context, calls);
      },
    );
  }

  Widget _callView(BuildContext context, CallController calls) {
    final CallState state = calls.state;
    final bool incoming = state == CallState.ringing;
    final bool active = state == CallState.connected;
    final bool ringing = state == CallState.ringing || state == CallState.outgoing;
    // Al reabrir desde la `MiniCallBar` no hay contacto: se toma el de la sesión.
    final String alias =
        (widget.contact ?? calls.peer)?.alias.value ?? 'Llamada';

    return Scaffold(
      backgroundColor: QbolaCallPalette.deep,
      body: DecoratedBox(
        // Geometría sutil: un resplandor radial de petróleo tras la identidad,
        // sin imágenes ni adornos turísticos.
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.45),
            radius: 1.1,
            colors: <Color>[QbolaCallPalette.petrol, QbolaCallPalette.deep],
            stops: <double>[0, 1],
          ),
        ),
        child: SafeArea(
          child: SizedBox(
            width: double.infinity,
            child: Column(
              children: <Widget>[
                _topBar(incoming: incoming),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: _identity(
                        calls,
                        alias: alias,
                        ringing: ringing,
                        active: active,
                      ),
                    ),
                  ),
                ),
                _controls(calls, state: state),
                const SizedBox(height: QbolaSpacing.xxl),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar({required bool incoming}) {
    return SizedBox(
      height: QbolaSizes.appBarHeight,
      child: Row(
        children: <Widget>[
          const SizedBox(width: QbolaSpacing.lg),
          Text(
            'LLAMADA DE VOZ',
            style: TextStyle(
              color: QbolaCallPalette.onDarkMuted.withValues(alpha: 0.85),
              fontSize: 11,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          // Minimizar: oculta la pantalla sin colgar (C7.1). En llamada
          // entrante no se ofrece: la pantalla es el propio timbre.
          if (!incoming)
            IconButton(
              tooltip: 'Ocultar la llamada',
              onPressed: _minimize,
              icon: const Icon(
                Icons.keyboard_arrow_down,
                color: QbolaCallPalette.onDarkMuted,
              ),
            )
          else
            const SizedBox(width: QbolaSpacing.md),
        ],
      ),
    );
  }

  Widget _identity(
    CallController calls, {
    required String alias,
    required bool ringing,
    required bool active,
  }) {
    final ThemeData theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          width: 200,
          height: 200,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              if (ringing)
                _AmbientHalo(
                  animation: _pulse,
                  diameter: 152,
                  color: QbolaCallPalette.turquoise,
                ),
              QbolaAvatar(label: alias, size: QbolaSizes.avatarXl),
            ],
          ),
        ),
        const SizedBox(height: QbolaSpacing.xl),
        Text(
          alias,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: QbolaCallPalette.onDark,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: QbolaSpacing.sm),
        Text(
          _statusLabel(calls),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            color: QbolaCallPalette.onDarkMuted,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
        if (active) ...<Widget>[
          const SizedBox(height: QbolaSpacing.lg),
          _ConnectionChip(calls: calls),
        ],
      ],
    );
  }

  Widget _controls(CallController calls, {required CallState state}) {
    // Al aceptar **sin SDP** la máquina sigue en `ringing` con `acceptPending`:
    // ya se está conectando, así que **no** se vuelve a pedir aceptar (evita la
    // "segunda pantalla pidiendo aceptar").
    final bool incoming = state == CallState.ringing && !calls.acceptPending;
    final bool active = state == CallState.connected;
    final bool terminal = state.isTerminal;

    // Estado terminal: sin controles (la pantalla se cierra sola con el motivo).
    if (terminal) {
      return const SizedBox(height: QbolaSpacing.huge);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.xl),
      child: Column(
        children: <Widget>[
          if (active) ...<Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: <Widget>[
                _CallToggle(
                  icon: calls.muted ? Icons.mic_off : Icons.mic,
                  label: calls.muted ? 'Reactivar' : 'Silenciar',
                  semanticsLabel: calls.muted
                      ? 'Micrófono silenciado. Activar el micrófono'
                      : 'Micrófono activo. Silenciar',
                  active: calls.muted,
                  onTap: () => unawaited(calls.toggleMute()),
                ),
                _CallToggle(
                  icon: calls.speaker ? Icons.volume_up : Icons.volume_down,
                  label: 'Altavoz',
                  semanticsLabel: calls.speaker
                      ? 'Altavoz activado. Usar el auricular'
                      : 'Altavoz desactivado. Activar el altavoz',
                  active: calls.speaker,
                  onTap: () => unawaited(calls.toggleSpeaker()),
                ),
                _CallToggle(
                  icon: calls.held ? Icons.play_arrow : Icons.pause,
                  label: calls.held ? 'Reanudar' : 'Pausar',
                  semanticsLabel: calls.held
                      ? 'Llamada en espera. Reanudar'
                      : 'Llamada en curso. Poner en espera',
                  active: calls.held,
                  onTap: () => unawaited(calls.toggleHold()),
                ),
              ],
            ),
            const SizedBox(height: QbolaSpacing.xl),
          ],
          // **Un único** control deslizante: hacia la izquierda cuelga/rechaza;
          // hacia la derecha acepta (solo cuando la llamada es entrante).
          CallSlideControl(
            allowAccept: incoming,
            hangupLabel: incoming
                ? 'Rechazar'
                : (active ? 'Colgar' : 'Cancelar'),
            onHangup: incoming
                ? () => unawaited(_reject())
                : () => unawaited(_hangup()),
            onAccept: () => unawaited(_accept()),
          ),
        ],
      ),
    );
  }

  String _statusLabel(CallController calls) {
    // La pausa manda sobre el cronómetro/estado: se vea quien la haya puesto.
    if (calls.onHold) {
      return 'En espera';
    }
    return switch (calls.state) {
      CallState.idle => 'Preparando…',
      CallState.outgoing => 'Llamando…',
      // C8.4: si ya se aceptó pero el SDP aún no llegó, se está conectando.
      CallState.ringing => calls.acceptPending
          ? 'Conectando…'
          : 'Llamada entrante',
      CallState.connecting => 'Conectando…',
      CallState.connected => _format(calls.elapsed),
      CallState.ending => 'Finalizando…',
      CallState.ended => 'Llamada finalizada',
      CallState.rejected => 'Llamada rechazada',
      CallState.busy => 'Ocupado',
      CallState.failed => 'Error de conexión',
      CallState.timeout => 'Sin respuesta',
    };
  }

  static String _format(Duration value) {
    final int seconds = value.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}

/// Chip discreto con la **ruta** de la llamada y el RTT (sin exponer direcciones).
class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({required this.calls});

  final CallController calls;

  @override
  Widget build(BuildContext context) {
    final IceSelectedPair? pair = calls.connectivity?.selectedPair;
    final bool relayed =
        pair != null &&
        (pair.localType == IceCandidateType.relay ||
            pair.remoteType == IceCandidateType.relay);
    final String route = pair == null
        ? 'Conectando…'
        : (relayed ? 'Retransmisión' : 'P2P');
    final int rtt = pair?.roundTripMillis ?? 0;
    final Color color = relayed
        ? QbolaCallPalette.amber
        : QbolaCallPalette.turquoise;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: QbolaSpacing.md,
        vertical: QbolaSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(QbolaRadius.pill),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.lock_outline, size: QbolaSizes.iconSm, color: color),
          const SizedBox(width: QbolaSpacing.sm),
          Text(
            rtt > 0 ? '$route · $rtt ms' : route,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// Halo ambiental del avatar: dos anillos suaves que laten con una única
/// animación lenta (bajo coste, sin bucles de reconstrucción del árbol).
class _AmbientHalo extends StatelessWidget {
  const _AmbientHalo({
    required this.animation,
    required this.diameter,
    required this.color,
  });

  final Animation<double> animation;
  final double diameter;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (BuildContext context, Widget? _) {
        return SizedBox(
          width: diameter,
          height: diameter,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              _ring(animation.value % 1.0),
              _ring((animation.value + 0.5) % 1.0),
            ],
          ),
        );
      },
    );
  }

  Widget _ring(double phase) {
    return Transform.scale(
      scale: 1 + 0.26 * phase,
      child: Opacity(
        opacity: (1 - phase) * 0.4,
        child: Container(
          width: diameter,
          height: diameter,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 2),
          ),
        ),
      ),
    );
  }
}

/// Conmutador circular de llamada (micrófono / altavoz / pausa).
class _CallToggle extends StatelessWidget {
  const _CallToggle({
    required this.icon,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final Color background = active
        ? QbolaCallPalette.turquoise
        : Colors.white.withValues(alpha: 0.08);
    final Color foreground = active
        ? QbolaCallPalette.deep
        : QbolaCallPalette.onDark;

    return Semantics(
      button: true,
      toggled: active,
      label: semanticsLabel,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Material(
            color: background,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: 64,
                height: 64,
                child: Icon(icon, color: foreground, size: QbolaSizes.iconLg),
              ),
            ),
          ),
          const SizedBox(height: QbolaSpacing.sm),
          Text(
            label,
            style: const TextStyle(
              color: QbolaCallPalette.onDarkMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Control **deslizante único** de la llamada: un botón central que, al
/// deslizarse, **hacia la izquierda** rechaza la entrante o cuelga la activa y
/// **hacia la derecha** acepta (solo cuando la llamada es entrante).
///
/// Según el estado solo se ofrece el destino válido, así que nunca aparenta una
/// acción que no exista. Evita el toque accidental con una sola zona clara. Para
/// TalkBack expone acciones de accesibilidad (`CustomSemanticsAction`), de modo
/// que el gesto **no** es la única forma de activarlas.
/// Control deslizante único de la llamada: a la **izquierda** colgar/rechazar
/// (y en la entrante, a la **derecha**, aceptar).
///
/// Público para poder cubrirlo con tests de widget: el fallo de quedar
/// "trabado" tras aceptar es justo el tipo de cosa que hay que fijar.
class CallSlideControl extends StatefulWidget {
  const CallSlideControl({
    super.key,
    required this.allowAccept,
    required this.onHangup,
    required this.onAccept,
    required this.hangupLabel,
  });

  /// `true` solo en la llamada entrante: habilita el destino **derecho**
  /// (aceptar). En saliente/conectada solo vale el izquierdo.
  final bool allowAccept;

  /// Destino **izquierdo**: rechazar (entrante) o colgar/cancelar.
  final VoidCallback onHangup;

  /// Destino **derecho**: aceptar.
  final VoidCallback onAccept;

  /// Texto de la pista izquierda (Rechazar / Colgar / Cancelar).
  final String hangupLabel;

  @override
  State<CallSlideControl> createState() => _CallSlideControlState();
}

class _CallSlideControlState extends State<CallSlideControl> {
  static const double _height = 64;
  static const double _gap = 4;
  static const CustomSemanticsAction _acceptAction = CustomSemanticsAction(
    label: 'Aceptar la llamada',
  );
  static const CustomSemanticsAction _rejectAction = CustomSemanticsAction(
    label: 'Rechazar o colgar la llamada',
  );

  /// Posición del botón: `-1` = izquierda (colgar/rechazar), `+1` = derecha
  /// (aceptar). En estados sin aceptar nunca pasa de 0.
  double _drag = 0;

  /// `true` cuando ya se disparó **en el gesto actual**: evita que seguir
  /// arrastrando lo dispare dos veces.
  bool _fired = false;

  /// `true` mientras hay un arrastre en curso: impide **rearmar** el control a
  /// mitad de un gesto (si no, un mismo arrastre podría aceptar y luego colgar).
  bool _dragging = false;

  void _complete({required bool accept}) {
    if (_fired) {
      return;
    }
    _fired = true;
    HapticFeedback.mediumImpact();
    if (accept) {
      widget.onAccept();
    } else {
      widget.onHangup();
    }
  }

  /// Rearma el control para que vuelva a responder a un gesto nuevo.
  void _reset() {
    if (!mounted) {
      return;
    }
    setState(() {
      _dragging = false;
      _fired = false;
      _drag = 0;
    });
  }

  @override
  void didUpdateWidget(covariant CallSlideControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    // El control cambió de **modo** ("Rechazar" → "Cancelar"/"Colgar", o pasó a
    // permitir aceptar): es una decisión nueva, así que hay que **rearmarlo**.
    // Si no, `_fired` quedaría en `true` para siempre —el `State` se reutiliza
    // en la misma posición del árbol— y el botón de colgar dejaría de responder.
    if (oldWidget.allowAccept != widget.allowAccept ||
        oldWidget.hangupLabel != widget.hangupLabel) {
      _drag = 0;
      if (!_dragging) {
        _fired = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        final double knob = _height - _gap * 2;
        final double travel = math.max(1, (width - knob) / 2 - _gap);
        final double knobLeft = (width - knob) / 2 + _drag * travel;
        final Color activeColor = _drag > 0
            ? QbolaCallPalette.turquoise
            : (_drag < 0 ? QbolaCallPalette.coral : QbolaCallPalette.onDark);

        return Semantics(
          container: true,
          label: widget.allowAccept
              ? 'Responder o rechazar la llamada'
              : 'Colgar la llamada',
          customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
            if (widget.allowAccept)
              _acceptAction: () => _complete(accept: true),
            _rejectAction: () => _complete(accept: false),
          },
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) {
                // Cada gesto empieza **limpio**: el botón vuelve al centro y se
                // rearma. Así el control no puede quedarse "trabado" a un lado
                // por un gesto anterior (p. ej. tras aceptar una entrante).
                _dragging = true;
                if (_fired || _drag != 0) {
                  setState(() {
                    _fired = false;
                    _drag = 0;
                  });
                }
              },
              onHorizontalDragUpdate: (DragUpdateDetails details) {
                if (_fired) {
                  return; // Este gesto ya se resolvió.
                }
                final double next = (_drag + details.delta.dx / travel)
                    .clamp(-1.0, widget.allowAccept ? 1.0 : 0.0);
                setState(() => _drag = next);
                if (widget.allowAccept && next >= 1) {
                  _complete(accept: true);
                } else if (next <= -1) {
                  _complete(accept: false);
                }
              },
              onHorizontalDragEnd: (DragEndDetails _) => _reset(),
              onHorizontalDragCancel: _reset,
              child: SizedBox(
                width: double.infinity,
                height: _height,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(_height / 2),
                          border: Border.all(
                            color: QbolaCallPalette.onDarkMuted.withValues(
                              alpha: 0.25,
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Izquierda = colgar/rechazar; se desvanece al acercarse al centro.
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 20),
                        child: _Hint(
                          label: widget.hangupLabel,
                          icon: Icons.call_end,
                          color: QbolaCallPalette.coral,
                          opacity: 1 - _drag.abs(),
                        ),
                      ),
                    ),
                    // Derecha = aceptar (solo si el estado lo permite).
                    if (widget.allowAccept)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 20),
                          child: _Hint(
                            label: 'Aceptar',
                            icon: Icons.call,
                            color: QbolaCallPalette.turquoise,
                            opacity: 1 - _drag.abs(),
                          ),
                        ),
                      ),
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 90),
                      curve: Curves.easeOut,
                      left: knobLeft,
                      top: _gap,
                      width: knob,
                      height: knob,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: activeColor,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _drag < 0 ? Icons.call_end : Icons.call,
                          color: QbolaCallPalette.deep,
                          size: QbolaSizes.iconLg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Pista de texto e icono dentro del control de respuesta.
class _Hint extends StatelessWidget {
  const _Hint({
    required this.label,
    required this.icon,
    required this.color,
    required this.opacity,
  });

  final String label;
  final IconData icon;
  final Color color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: QbolaSizes.iconSm, color: color),
          const SizedBox(width: QbolaSpacing.xs),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}
