import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/add_contact_screen.dart';
import 'package:qbola/ui/onboarding/scan_qr_screen.dart';
import 'package:qbola/ui/onboarding/search_username_screen.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Abre el alta de contacto (pantalla de opciones).
///
/// Si se pasa [conversations], al confirmar el contacto se abre directamente su
/// conversación; sin él (p. ej. al volver a verificar desde un chat), el alta
/// se limita a guardar el contacto.
Future<void> openAddContactOptions(
  BuildContext context,
  OnboardingController controller, {
  ConversationsController? conversations,
}) {
  return Navigator.of(context).push<void>(
    QbolaPageRoute<void>(
      builder: (_) => AddContactOptionsScreen(
        controller: controller,
        conversations: conversations,
      ),
    ),
  );
}

/// Alta de contacto: **¿cómo quieres agregarlo?** (diseño §5).
///
/// Tres caminos: escanear con la cámara, importar un QR desde una imagen o
/// introducir el código a mano. Todos desembocan en [AddContactScreen] con el
/// código ya cargado (o vacío), donde se verifica y se confirma.
class AddContactOptionsScreen extends StatefulWidget {
  const AddContactOptionsScreen({
    super.key,
    required this.controller,
    this.conversations,
  });

  final OnboardingController controller;

  /// Conversaciones de la app; al confirmar, se abre el chat del contacto.
  final ConversationsController? conversations;

  @override
  State<AddContactOptionsScreen> createState() =>
      _AddContactOptionsScreenState();
}

class _AddContactOptionsScreenState extends State<AddContactOptionsScreen> {
  final ImagePicker _picker = ImagePicker();
  bool _importing = false;

  Future<void> _scan() async {
    final QrScanResult? result = await Navigator.of(context).push<QrScanResult>(
      QbolaPageRoute<QrScanResult>(builder: (_) => const ScanQrScreen()),
    );
    if (!mounted || result is! QrScanned) {
      return;
    }
    await _openCodeEntry(result.text);
  }

  /// Elige una imagen de la galería y busca un QR dentro.
  Future<void> _import() async {
    if (_importing) {
      return;
    }
    setState(() => _importing = true);
    try {
      final XFile? file = await _picker.pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) {
        return;
      }
      final String? text = await _readQrFromImage(file.path);
      if (!mounted) {
        return;
      }
      if (text == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se encontró ningún código QR en esa imagen.'),
          ),
        );
        return;
      }
      await _openCodeEntry(text);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo importar el QR: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _importing = false);
      }
    }
  }

  /// Decodifica un QR de un fichero de imagen (no arranca la cámara).
  Future<String?> _readQrFromImage(String path) async {
    final MobileScannerController controller = MobileScannerController(
      formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
    );
    try {
      final BarcodeCapture? capture = await controller.analyzeImage(path);
      for (final Barcode barcode in capture?.barcodes ?? const <Barcode>[]) {
        final String? value = barcode.rawValue;
        if (value != null && value.isNotEmpty) {
          return value;
        }
      }
      return null;
    } finally {
      await controller.dispose();
    }
  }

  /// Abre la pantalla de código con [code] ya cargado y verificado.
  ///
  /// Si el contacto llega a guardarse, cierra también esta pantalla para que
  /// quien abrió el alta recupere el control (p. ej. el asistente de bienvenida).
  Future<void> _openCodeEntry(String code) async {
    final bool? saved = await Navigator.of(context).push<bool>(
      QbolaPageRoute<bool>(
        builder: (_) => AddContactScreen(
          controller: widget.controller,
          conversations: widget.conversations,
          initialCode: code,
        ),
      ),
    );
    if (saved == true && mounted) {
      Navigator.of(context).pop();
    }
  }

  /// Abre la búsqueda por `@usuario` (descubrimiento global exacto).
  Future<void> _searchUsername() async {
    await Navigator.of(context).push<void>(
      QbolaPageRoute<void>(
        builder: (_) => SearchUsernameScreen(
          controller: widget.controller,
          conversations: widget.conversations,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Agregar contacto')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(QbolaSpacing.xxl),
          children: <Widget>[
            Text('¿Cómo quieres agregarlo?', style: textTheme.titleMedium),
            const SizedBox(height: QbolaSpacing.xl),
            _OptionCard(
              icon: Icons.qr_code_scanner,
              title: 'Escanear QR',
              subtitle: 'Con la cámara del dispositivo',
              onTap: _scan,
            ),
            const SizedBox(height: QbolaSpacing.lg),
            _OptionCard(
              icon: Icons.image_outlined,
              title: 'Importar QR',
              subtitle: 'Desde una imagen de tu galería',
              busy: _importing,
              onTap: _import,
            ),
            const SizedBox(height: QbolaSpacing.lg),
            _OptionCard(
              icon: Icons.alternate_email,
              title: 'Buscar por @usuario',
              subtitle: 'Por su nombre en Qbolá',
              onTap: _searchUsername,
            ),
            const SizedBox(height: QbolaSpacing.lg),
            _OptionCard(
              icon: Icons.keyboard_alt_outlined,
              title: 'Introducir código',
              subtitle: 'El texto que empieza por "qbola:card:"',
              onTap: () => _openCodeEntry(''),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta grande de opción del alta de contacto.
class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final BorderRadius radius = BorderRadius.circular(QbolaRadius.lg);

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: scheme.outlineVariant),
          ),
          padding: const EdgeInsets.symmetric(
            vertical: QbolaSpacing.xl,
            horizontal: QbolaSpacing.lg,
          ),
          child: Column(
            children: <Widget>[
              if (busy)
                const SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else
                Icon(icon, size: 44, color: scheme.primary),
              const SizedBox(height: QbolaSpacing.md),
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: QbolaSpacing.hair),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
