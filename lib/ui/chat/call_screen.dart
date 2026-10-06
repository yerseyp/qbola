import 'package:flutter/material.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Llamada de voz/vídeo con un contacto.
///
/// El transporte de llamadas todavía no existe: esta pantalla ofrece el marco
/// de la experiencia (nombre, altavoz, vídeo, silencio y finalizar) sobre un
/// fondo oscuro. Se cierra con "Finalizar" o con el gesto de volver.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key, required this.contact});

  /// Contacto con el que se establece la llamada.
  final Contact contact;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  bool _speaker = false;
  bool _muted = false;
  bool _video = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: QbolaPalette.d50,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[QbolaPalette.d50, QbolaPalette.indigo950],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.xxl),
            child: Column(
              children: <Widget>[
                const Spacer(),
                QbolaAvatar(
                  label: widget.contact.alias.value,
                  size: QbolaSizes.avatarXl,
                ),
                const SizedBox(height: QbolaSpacing.xxl),
                Text(
                  widget.contact.alias.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: QbolaPalette.dText,
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: QbolaSpacing.sm),
                const Text(
                  'Llamada sin conexión',
                  style: TextStyle(color: QbolaPalette.dMuted),
                ),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: <Widget>[
                    _CallControl(
                      icon: _speaker
                          ? Icons.volume_up
                          : Icons.volume_off_outlined,
                      label: 'Altavoz',
                      active: _speaker,
                      onTap: () => setState(() => _speaker = !_speaker),
                    ),
                    _CallControl(
                      icon: _video ? Icons.videocam : Icons.videocam_outlined,
                      label: 'Vídeo',
                      active: _video,
                      onTap: () => setState(() => _video = !_video),
                    ),
                    _CallControl(
                      icon: _muted ? Icons.mic_off : Icons.mic_none_outlined,
                      label: 'Silenciar',
                      active: _muted,
                      onTap: () => setState(() => _muted = !_muted),
                    ),
                  ],
                ),
                const SizedBox(height: QbolaSpacing.xxl),
                _CallControl(
                  icon: Icons.call_end,
                  label: 'Finalizar',
                  background: QbolaPalette.changedLight,
                  foreground: QbolaPalette.n0,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(height: QbolaSpacing.xxl),
                const Text(
                  'Las llamadas funcionarán cuando llegue la mensajería.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: QbolaPalette.dMuted, fontSize: 12),
                ),
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón circular de la pantalla de llamada con una etiqueta debajo.
class _CallControl extends StatelessWidget {
  const _CallControl({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.background,
    this.foreground,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Si el control está activo (altavoz/vídeo/silencio alternados).
  final bool active;

  /// Fondo explícito; por defecto, un contenedor translúcido.
  final Color? background;

  /// Color del icono; por defecto, blanco.
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final Color bg =
        background ?? (active ? QbolaPalette.n0 : const Color(0x1FFFFFFF));
    final Color fg =
        foreground ?? (active ? QbolaPalette.indigo900 : QbolaPalette.dText);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Material(
          color: bg,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 64,
              height: 64,
              child: Icon(icon, color: fg, size: QbolaSizes.iconLg),
            ),
          ),
        ),
        const SizedBox(height: QbolaSpacing.sm),
        Text(
          label,
          style: const TextStyle(color: QbolaPalette.dMuted, fontSize: 12),
        ),
      ],
    );
  }
}
