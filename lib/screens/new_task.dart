import 'package:flutter/material.dart';

import '../core/phone_model.dart';
import '../core/protocol.dart';
import '../services/remote_link.dart';
import '../ui/screen_picker.dart';
import '../ui/theme.dart';

const _examples = [
  'Find the email from my landlord and summarize what they need',
  'Turn the notes in this document into a checklist in Notion',
  'Rename the screenshots on my Desktop by date',
];

/// A new task for the agent on the computer, with the same choices as the Agents window there.
class NewTaskScreen extends StatefulWidget {
  const NewTaskScreen({super.key, required this.link});
  final RemoteLink link;

  @override
  State<NewTaskScreen> createState() => _NewTaskScreenState();
}

class _NewTaskScreenState extends State<NewTaskScreen> {
  final _task = TextEditingController();
  bool _allowComputer = false;
  String? _screenId;

  @override
  void initState() {
    super.initState();
    _task.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _task.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PhoneModel>(
    valueListenable: widget.link.model,
    builder: (context, model, _) {
      final state = model.state;
      final text = Theme.of(context).textTheme;
      if (state == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Waiting for your computer…')));
      final setup = state.setup;
      final problem = newTaskProblem(state, _task.text, allowComputer: _allowComputer);
      final needsScreen = _allowComputer && needsScreenChoice(model, _screenId);
      return Scaffold(
        appBar: AppBar(title: const Text('New task')),
        body: SafeArea(
          child: ListView(
            padding: pagePadding,
            children: [
              TextField(
                controller: _task,
                autofocus: true,
                minLines: 3,
                maxLines: 8,
                maxLength: 4000,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(hintText: 'What should Ghostpointer do?', counterText: ''),
              ),
              if (_task.text.isEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [for (final example in _examples) ActionChip(label: Text(example), onPressed: () => _task.text = example)]),
              ],
              const SizedBox(height: 16),
              if (setup.isComputerAvailable)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _allowComputer,
                  onChanged: (value) => setState(() => _allowComputer = value),
                  title: const Text('Let it use my mouse and keyboard'),
                  subtitle: const Text('It works on its own and asks you before anything that sends, submits, deletes or pays. You can follow it live here and stop it any time.'),
                ),
              if (_allowComputer) ScreenPicker(link: widget.link, selectedId: _screenId, onSelect: (id) => setState(() => _screenId = id)),
              const Divider(height: 32),
              SettingSwitches(link: widget.link, state: state),
              const SizedBox(height: 8),
              Text(
                setup.connectors.isEmpty ? 'No connectors on your computer yet.' : 'Connectors: ${setup.connectors.join(', ')}',
                style: text.bodySmall,
              ),
              if (setup.canAskColleague) Text('It can ask your linked colleagues.', style: text.bodySmall),
              const SizedBox(height: 24),
              if (problem != null && _task.text.trim().isNotEmpty) ...[Text(problem, style: const TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 8)],
              FilledButton(
                onPressed: problem != null || needsScreen
                    ? null
                    : () async {
                        await widget.link.startTask(_task.text, allowComputer: _allowComputer, displayId: _allowComputer ? chosenScreen(model, _screenId) : null);
                        if (context.mounted) Navigator.of(context).pop();
                      },
                child: const Text('Start'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// "Submit for me without asking" and Study mode: the desktop's settings, changed from here.
class SettingSwitches extends StatelessWidget {
  const SettingSwitches({super.key, required this.link, required this.state});
  final RemoteLink link;
  final RemoteState state;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: state.isAutoApproveOn,
        onChanged: link.setAutoApprove,
        title: const Text('Submit for me without asking'),
        subtitle: const Text('Routine confirmations count down 5 seconds, then approve themselves. Never payments or deletions. Off again when the app on your computer restarts.'),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: state.setup.isStudyModeOn,
        onChanged: link.setStudyMode,
        title: const Text('Study mode'),
        subtitle: const Text('I practise with questions I find online: answer them and explain why.'),
      ),
    ],
  );
}
