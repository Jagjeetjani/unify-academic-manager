import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app/theme.dart';
import '../../core/services/firebase_bootstrap.dart';

typedef FeedbackSubmitter = Future<void> Function({
  required String category,
  required String message,
  required String platform,
  required String appVersion,
});

enum FeedbackCategory {
  bug('bug', 'Bug', Icons.bug_report_outlined),
  mess('mess', 'Mess Wrong', Icons.restaurant_outlined),
  feature('feature', 'Feature Idea', Icons.lightbulb_outline_rounded),
  other('other', 'Other', Icons.chat_bubble_outline_rounded);

  const FeedbackCategory(this.value, this.label, this.icon);
  final String value;
  final String label;
  final IconData icon;
}

Future<void> _defaultSubmitFeedback({
  required String category,
  required String message,
  required String platform,
  required String appVersion,
}) async {
  if (!FirebaseBootstrap.isAvailable) {
    throw StateError('Feedback requires an active internet connection.');
  }
  await FirebaseFirestore.instance.collection('feedback').add({
    'category': category,
    'message': message,
    'platform': platform,
    'appVersion': appVersion,
    'status': 'open',
    'createdAt': FieldValue.serverTimestamp(),
  });
}

Future<void> showFeedbackSheet(
  BuildContext context, {
  FeedbackSubmitter? submitter,
}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FeedbackSheet(submitter: submitter),
    );

/// Zero-PII student feedback & bug-report bottom sheet writing to `feedback`.
class FeedbackSheet extends StatefulWidget {
  const FeedbackSheet({super.key, this.submitter});

  final FeedbackSubmitter? submitter;

  @override
  State<FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<FeedbackSheet> {
  final TextEditingController _msgCtrl = TextEditingController();
  FeedbackCategory _category = FeedbackCategory.bug;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  static String _currentPlatform() {
    if (kIsWeb) return 'android';
    return Platform.isIOS ? 'ios' : 'android';
  }

  Future<void> _submit() async {
    final text = _msgCtrl.text.trim();
    if (text.length < 4) {
      setState(() => _error = 'Please enter at least 4 characters.');
      return;
    }
    if (text.length > 1000) {
      setState(() => _error = 'Please keep feedback under 1000 characters.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final fn = widget.submitter ?? _defaultSubmitFeedback;
      await fn(
        category: _category.value,
        message: text,
        platform: _currentPlatform(),
        appVersion: kUnifyAppVersion,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        const SnackBar(content: Text('Thanks! Feedback sent anonymously.')),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'Could not send feedback right now. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = CuPalette.isDark(context);
    final bg = theme.cardTheme.color ??
        (isDark ? CuPalette.darkCard : CuPalette.lightCard);
    final primary = theme.colorScheme.primary;
    final len = _msgCtrl.text.trim().length;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    final viewPaddingBottom = MediaQuery.viewPaddingOf(context).bottom;
    final bottomInset = viewInsetsBottom > 0
        ? viewInsetsBottom + 12.0
        : viewPaddingBottom;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: theme.dividerColor, width: 0.6)),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 24 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: CuPalette.tertiaryLabel(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Report Issue / Request Feature',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: CuPalette.label(context),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Sent anonymously — no UID, name, or academic data is attached.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final cat in FeedbackCategory.values)
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _category = cat);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _category == cat
                              ? primary
                              : CuPalette.secondaryFill(context),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              cat.icon,
                              size: 14,
                              color: _category == cat
                                  ? theme.colorScheme.onPrimary
                                  : CuPalette.secondaryLabel(context),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              cat.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: _category == cat
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: _category == cat
                                    ? theme.colorScheme.onPrimary
                                    : CuPalette.label(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('feedback-message-input'),
                controller: _msgCtrl,
                maxLines: 4,
                maxLength: 1000,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                  setState(() {});
                },
                decoration: const InputDecoration(
                  hintText: 'Describe the issue, wrong mess dish, or feature idea...',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: _error != null
                        ? Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 12,
                              color: CuPalette.red(context),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Text(
                    '$len/1000',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: CuPalette.tertiaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey('feedback-submit-btn'),
                onPressed: _submitting ? null : _submit,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                child: Text(_submitting ? 'Sending...' : 'Submit Feedback'),
              ),
            ],
          ),
        ),
      );
  }
}
