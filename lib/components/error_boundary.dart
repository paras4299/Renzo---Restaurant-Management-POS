import 'package:flutter/material.dart';
import 'ds_components.dart';
import '../theme/design_system.dart';
import '../utils/error_reporter.dart';

/// Wraps any widget tree in a try/catch. If a build throws, shows a
/// friendly fallback instead of the red error screen.
class ErrorBoundary extends StatefulWidget {
  final Widget child;
  final String label;
  final VoidCallback? onRetry;

  const ErrorBoundary({super.key, required this.child, this.label = 'Screen', this.onRetry});

  @override
  State<ErrorBoundary> createState() => _ErrorBoundaryState();
}

class _ErrorBoundaryState extends State<ErrorBoundary> {
  Object? _error;

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return _buildErrorUI();
    }
    return _SafeBuilder(
      builder: (context) => widget.child,
      onError: (e, st) {
        ErrorReporter.instance.report('Build failed in ${widget.label}', error: e, stack: st, source: 'ErrorBoundary.${widget.label}');
        if (mounted) setState(() { _error = e; });
      },
    );
  }

  Widget _buildErrorUI() {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 80, height: 80,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.errorLight,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                    ),
                    child: const Icon(Icons.warning_amber_rounded, size: 40, color: AppColors.error),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text('${widget.label} crashed', style: AppTypography.h2, textAlign: TextAlign.center),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    "Something went wrong. The error has been logged. The rest of the app is still working.",
                    style: AppTypography.bodySecondary, textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      '$_error',
                      style: AppTypography.bodySm.copyWith(fontFamily: 'monospace', color: AppColors.textSecondary),
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DSButton(label: 'Reload', icon: Icons.refresh_rounded, onPressed: widget.onRetry ?? () => setState(() { _error = null; })),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Internal builder that catches build errors.
class _SafeBuilder extends StatelessWidget {
  final WidgetBuilder builder;
  final void Function(Object error, StackTrace stack) onError;

  const _SafeBuilder({required this.builder, required this.onError});

  @override
  Widget build(BuildContext context) {
    try {
      return builder(context);
    } catch (e, st) {
      onError(e, st);
      // Return an empty box; the parent will re-render with error state.
      return const SizedBox.shrink();
    }
  }
}
