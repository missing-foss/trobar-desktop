// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:material_ui/material_ui.dart';

import 'l10n/gen/app_localizations.dart';

/// What the person chose about tracks no longer on the server.
enum GoneChoice {
  /// Keep the copies as the card's own files: the server forgets them.
  keep,

  /// Delete the copies (asked again first, see [confirmGoneDelete]).
  delete,

  /// None on the card: the server forgets them.
  forget,
}

/// The question during a manual sync: how many, why, Show which, then Keep
/// on this card or Delete from this card, or Forget them when the card has
/// no copy of any. Pops a [GoneChoice], or null for Decide later (and when
/// dismissed): nothing changes, and the next manual sync asks again.
class GoneDialog extends StatefulWidget {
  /// The paths, relative to the card, of the tracks this card holds.
  final List<String> held;

  /// Those it has no copy of.
  final List<String> noCopy;

  const GoneDialog({super.key, required this.held, required this.noCopy});

  @override
  State<GoneDialog> createState() => _GoneDialogState();
}

class _GoneDialogState extends State<GoneDialog> {
  bool _showWhich = false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final all = [...widget.held, ...widget.noCopy];
    final anyHeld = widget.held.isNotEmpty;
    return AlertDialog(
      title: Text(l.goneTitle(all.length)),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(anyHeld ? l.goneBody(all.length) : l.goneBodyNoCopy(all.length)),
            TextButton(
              key: const ValueKey('gone_show_which'),
              onPressed: () => setState(() => _showWhich = !_showWhich),
              child: Text(_showWhich ? l.goneHideList : l.goneShowWhich(all.length)),
            ),
            if (_showWhich)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: SingleChildScrollView(
                  child: SelectableText(
                    all.join('\n'),
                    key: const ValueKey('gone_list'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.goneDecideLater),
        ),
        if (anyHeld) ...[
          TextButton(
            onPressed: () => Navigator.pop(context, GoneChoice.delete),
            child: Text(l.goneDelete),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, GoneChoice.keep),
            child: Text(l.goneKeep),
          ),
        ] else
          FilledButton(
            onPressed: () => Navigator.pop(context, GoneChoice.forget),
            child: Text(l.goneForget(all.length)),
          ),
      ],
    );
  }
}

/// Delete from this card asks first: nothing can bring the tracks back.
/// True when confirmed.
Future<bool> confirmGoneDelete(BuildContext context, int count) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) {
      final l = AppLocalizations.of(context);
      return AlertDialog(
        title: Text(l.goneDeleteTitle(count)),
        content: Text(l.goneDeleteBody(count)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l.cancel)),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(l.goneDeleteConfirm)),
        ],
      );
    },
  );
  return yes ?? false;
}
