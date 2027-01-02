import 'package:flutter/material.dart';
import '../../core/live_pages.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';

class PageFooter extends StatelessWidget {
  final LoadedRows<Object?> page;
  final String label;
  const PageFooter(this.page, this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    if (page.complete) return const SizedBox.shrink();
    final t = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
            page.failed
                ? t.pageFailed
                : page.next == null && !page.loading
                    ? t.pageWaiting
                    : t.pageScope,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.mutedOf(context), height: 1.4)),
        const SizedBox(height: 8),
        if (page.loading)
          const LinearProgressIndicator()
        else if (page.next != null)
          OutlinedButton.icon(
              key: const ValueKey('next-page'),
              onPressed: page.next,
              icon: Icon(page.failed
                  ? Icons.refresh_rounded
                  : Icons.expand_more_rounded),
              label: Text(page.failed ? t.commonRetry : label,
                  textAlign: TextAlign.center))
      ]),
    );
  }
}
