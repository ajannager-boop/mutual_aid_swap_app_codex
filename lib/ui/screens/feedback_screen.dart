import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/feedback_sender.dart';
import '../../l10n/app_localizations.dart';

/// "Send feedback" form, adapted from Çetele's FeedbackScreen:
/// category chips, optional name/email, message, sent state, and an
/// error card with retry + copy-for-email fallback.
class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {

  String _category = 'suggestion';
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _message = TextEditingController();
  bool _messageError = false;
  bool _sending = false;
  bool _sent = false;
  bool _showError = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _message.dispose();
    super.dispose();
  }

  Map<String, String> _categoryLabels(AppLocalizations l10n) => {
        'suggestion': l10n.feedbackCategorySuggestion,
        'bug': l10n.feedbackCategoryBug,
        'other': l10n.feedbackCategoryOther,
      };

  /// No url_launcher dependency in this app: the email fallback copies
  /// the composed feedback so the user can paste it into any mail app.
  Future<void> _copyForEmail(AppLocalizations l10n) async {
    final label = _categoryLabels(l10n)[_category] ?? _category;
    final body = StringBuffer('[Elver] $label\n\n');
    if (_name.text.trim().isNotEmpty) {
      body.writeln(_name.text.trim());
      body.writeln();
    }
    body.writeln(_message.text.trim());
    body.writeln();
    body.writeln('---');
    body.writeln(FeedbackSender.deviceInfo(l10n.localeName));
    await Clipboard.setData(ClipboardData(text: body.toString()));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.feedbackCopied)),
      );
    }
  }

  Future<void> _sendInApp(AppLocalizations l10n) async {
    final label = _categoryLabels(l10n)[_category] ?? _category;
    setState(() {
      _sending = true;
      _showError = false;
    });
    final ok = await FeedbackSender.send(
      categoryLabel: label,
      name: _name.text.trim(),
      email: _email.text.trim(),
      message: _message.text.trim(),
      languageCode: l10n.localeName,
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (ok) {
        _sent = true;
      } else {
        _showError = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.feedbackTitle)),
      body: _sent ? _sentBody(l10n) : _formBody(l10n),
    );
  }

  Widget _sentBody(AppLocalizations l10n) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_rounded,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              l10n.feedbackSentTitle,
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(l10n.feedbackSentSub, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.commonOk),
            ),
          ],
        ),
      ),
    );
  }

  Widget _formBody(AppLocalizations l10n) {
    final labels = _categoryLabels(l10n);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(l10n.feedbackSubtitle),
        const SizedBox(height: 8),
        Text(
          l10n.feedbackPrivacyNote,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            for (final entry in labels.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _category == entry.key,
                onSelected: (_) => setState(() => _category = entry.key),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          decoration: InputDecoration(
            labelText: l10n.feedbackNameHint,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: InputDecoration(
            labelText: l10n.feedbackEmailHint,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _message,
          minLines: 5,
          maxLines: 10,
          onChanged: (_) {
            if (_messageError) setState(() => _messageError = false);
          },
          decoration: InputDecoration(
            labelText: l10n.feedbackMessageHint,
            border: const OutlineInputBorder(),
            errorText: _messageError ? l10n.feedbackMessageRequired : null,
          ),
        ),
        if (_showError) ...[
          const SizedBox(height: 16),
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.feedbackError,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      FilledButton(
                        onPressed: _sending ? null : () => _sendInApp(l10n),
                        child: Text(l10n.feedbackRetry),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => _copyForEmail(l10n),
                        child: Text(l10n.feedbackSendViaEmail),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _sending
              ? null
              : () {
                  if (_message.text.trim().isEmpty) {
                    setState(() => _messageError = true);
                  } else {
                    _sendInApp(l10n);
                  }
                },
          icon: _sending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send_rounded),
          label: Text(_sending ? l10n.feedbackSending : l10n.feedbackSend),
        ),
      ],
    );
  }
}
