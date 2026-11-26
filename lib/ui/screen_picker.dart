import 'package:flutter/material.dart';

import '../core/phone_model.dart';
import '../core/protocol.dart';
import '../services/remote_link.dart';

/// "Which screen should it work on?": the desktop's screens with small live pictures. Asks the
/// desktop for them when shown; hidden when the computer has only one screen.
class ScreenPicker extends StatefulWidget {
  const ScreenPicker({super.key, required this.link, required this.selectedId, required this.onSelect});
  final RemoteLink link;
  final String? selectedId;
  final ValueChanged<String?> onSelect;

  @override
  State<ScreenPicker> createState() => _ScreenPickerState();
}

class _ScreenPickerState extends State<ScreenPicker> {
  @override
  void initState() {
    super.initState();
    widget.link.requestScreens();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PhoneModel>(
    valueListenable: widget.link.model,
    builder: (context, model, _) {
      final screens = model.screens;
      if (screens == null) return const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator());
      if (screens.length < 2) return const SizedBox.shrink();
      // A screen chosen before that's gone (or none yet): the user picks again.
      if (widget.selectedId != null && !screens.any((screen) => screen.id == widget.selectedId)) WidgetsBinding.instance.addPostFrameCallback((_) => widget.onSelect(null));
      final scheme = Theme.of(context).colorScheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Which screen should it work on?', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final ScreenOption screen in screens)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => widget.onSelect(screen.id),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: screen.id == widget.selectedId ? scheme.primary : scheme.outline, width: screen.id == widget.selectedId ? 2 : 1),
                  ),
                  child: Row(
                    children: [
                      if (screen.thumbnail != null) ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.memory(screen.thumbnail!, width: 96, fit: BoxFit.contain)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [Text(screen.title, style: const TextStyle(fontWeight: FontWeight.w600)), Text(screen.detail, style: Theme.of(context).textTheme.bodySmall)],
                        ),
                      ),
                      Icon(screen.id == widget.selectedId ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// The screen choice is needed: more than one screen and none picked.
bool needsScreenChoice(PhoneModel model, String? selectedId) {
  final screens = model.screens;
  return screens == null || (screens.length > 1 && !screens.any((screen) => screen.id == selectedId));
}

/// The display id to send (only when there's a choice to make).
String? chosenScreen(PhoneModel model, String? selectedId) => (model.screens?.length ?? 0) > 1 ? selectedId : null;
