import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Banner de aviso reutilizable (error o información).
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({super.key, required this.message, this.isError = true});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color color = isError ? scheme.error : scheme.tertiary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(QbolaSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(QbolaRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.40)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            isError ? Icons.error_outline : Icons.info_outline,
            color: color,
            size: QbolaSizes.iconMd,
          ),
          const SizedBox(width: QbolaSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
