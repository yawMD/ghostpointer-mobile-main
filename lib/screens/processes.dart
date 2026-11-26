import 'package:flutter/material.dart';

import '../core/phone_model.dart';
import '../core/protocol.dart';
import '../services/api.dart';
import '../services/remote_link.dart';
import '../ui/screen_picker.dart';
import '../ui/theme.dart';

/// Watch me: the processes recorded on the computer. Pick one, give it the details, run it.
class ProcessesScreen extends StatelessWidget {
  const ProcessesScreen({super.key, required this.link});
  final RemoteLink link;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PhoneModel>(
    valueListenable: link.model,
    builder: (context, model, _) {
      final processes = model.state?.setup.processes ?? const <RemoteProcess>[];
      return Scaffold(
        appBar: AppBar(title: const Text('Watch me')),
        body: processes.isEmpty
            ? const Padding(
                padding: pagePadding,
                child: Center(child: Text('No processes yet. On your computer, open Agents → Watch me and do the task once while it watches. It then shows up here to run with new details.', textAlign: TextAlign.center)),
              )
            : ListView.separated(
                padding: pagePadding,
                itemCount: processes.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final process = processes[index];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(process.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(process.summary.isEmpty ? '${process.steps.length} steps' : process.summary, maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProcessRunScreen(link: link, processId: process.id))),
                  );
                },
              ),
      );
    },
  );
}

class _Row {
  _Row(this.id, List<ProcessInput> inputs) : fields = {for (final input in inputs) input.key: TextEditingController()};
  final String id;
  final Map<String, TextEditingController> fields;

  ProcessRow toRow() => ProcessRow(id, {for (final entry in fields.entries) entry.key: entry.value.text});
  void dispose() {
    for (final field in fields.values) {
      field.dispose();
    }
  }
}

/// One process: what it does, the details for each run (one row per run, done one after another),
/// its secret inputs once, the screen, and Run. Runs ask for approval like any task.
class ProcessRunScreen extends StatefulWidget {
  const ProcessRunScreen({super.key, required this.link, required this.processId});
  final RemoteLink link;
  final String processId;

  @override
  State<ProcessRunScreen> createState() => _ProcessRunScreenState();
}

class _ProcessRunScreenState extends State<ProcessRunScreen> {
  final List<_Row> _rows = [];
  final Map<String, TextEditingController> _secrets = {};
  final _describe = TextEditingController();
  String? _screenId;
  bool _isFilling = false;
  String? _fillProblem;
  int _nextRow = 1;

  RemoteProcess? get _process => widget.link.model.value.state?.setup.processes.where((process) => process.id == widget.processId).firstOrNull;

  @override
  void initState() {
    super.initState();
    final process = _process;
    if (process != null) {
      _addRow(process);
      for (final input in process.secretInputs) {
        _secrets[input.key] = TextEditingController()..addListener(() => setState(() {}));
      }
    }
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    for (final field in _secrets.values) {
      field.dispose();
    }
    _describe.dispose();
    super.dispose();
  }

  _Row _addRow(RemoteProcess process, [Map<String, String> values = const {}]) {
    final row = _Row('row-${_nextRow++}', process.ordinaryInputs);
    for (final entry in values.entries) {
      row.fields[entry.key]?.text = entry.value;
    }
    for (final field in row.fields.values) {
      field.addListener(() => setState(() {}));
    }
    _rows.add(row);
    return row;
  }

  /// "Describe the details in words": the server reads them into rows (one per run).
  Future<void> _fillFromWords(RemoteProcess process) async {
    final text = _describe.text.trim();
    if (text.isEmpty) return;
    setState(() => (_isFilling = true, _fillProblem = null));
    try {
      final filled = await widget.link.api.fillProcessInputs(process.id, text);
      if (!mounted) return;
      setState(() {
        // Empty rows are replaced; rows already typed in stay.
        _rows.removeWhere((row) {
          final isEmpty = row.fields.values.every((field) => field.text.trim().isEmpty);
          if (isEmpty) row.dispose();
          return isEmpty;
        });
        for (final values in filled) {
          _addRow(process, values);
        }
        if (_rows.isEmpty) _addRow(process);
        _describe.clear();
        if (filled.isEmpty) _fillProblem = "Couldn't find the details in that. Try again, or type them below.";
      });
    } on ApiError catch (error) {
      setState(() => _fillProblem = error.message);
    } finally {
      if (mounted) setState(() => _isFilling = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PhoneModel>(
    valueListenable: widget.link.model,
    builder: (context, model, _) {
      final process = _process;
      final state = model.state;
      final text = Theme.of(context).textTheme;
      if (process == null || state == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('That process is gone.')));
      final rows = _rows.map((row) => row.toRow()).toList();
      final secrets = {for (final entry in _secrets.entries) entry.key: entry.value.text};
      final problem = state.isRunning ? 'The agent is working on a task. Run this when it\'s done.' : processRunProblem(process, rows, secrets);
      final toRun = rowsToRun(process, rows);
      final batch = state.setup.batchProcessId == process.id ? state.setup.batchStatuses : const <String, String>{};
      return Scaffold(
        appBar: AppBar(title: Text(process.name)),
        body: SafeArea(
          child: ListView(
            padding: pagePadding,
            children: [
              if (process.summary.isNotEmpty) Text(process.summary, style: text.bodyMedium),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('${process.steps.length} steps learned from your recording', style: text.bodySmall),
                children: [for (final (index, step) in process.steps.indexed) ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Text('${index + 1}.'), title: Text(step))],
              ),
              if (process.inputs.isEmpty) Text('It needs nothing from you: it does the same thing every time.', style: text.bodySmall),
              if (process.ordinaryInputs.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('What should it use?', style: text.titleSmall),
                Text('One run per card: it does them one after another.', style: text.bodySmall),
                const SizedBox(height: 12),
                TextField(
                  controller: _describe,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText: 'Or describe them in words, e.g. "Ada Lovelace, ada@example.com and Alan Turing…"',
                    suffixIcon: IconButton(
                      tooltip: 'Fill in',
                      onPressed: _isFilling ? null : () => _fillFromWords(process),
                      icon: _isFilling ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.auto_awesome_outlined),
                    ),
                  ),
                ),
                if (_fillProblem != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_fillProblem!, style: text.bodySmall)),
                const SizedBox(height: 12),
                for (final (index, row) in _rows.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 6, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text('Run ${index + 1}${_statusLabel(batch[row.id])}', style: text.labelLarge)),
                                if (_rows.length > 1)
                                  IconButton(
                                    tooltip: 'Remove this run',
                                    onPressed: () => setState(() {
                                      _rows.removeAt(index);
                                      row.dispose();
                                    }),
                                    icon: const Icon(Icons.close),
                                  ),
                              ],
                            ),
                            for (final input in process.ordinaryInputs)
                              Padding(
                                padding: const EdgeInsets.only(right: 8, top: 8),
                                child: TextField(
                                  controller: row.fields[input.key],
                                  decoration: InputDecoration(labelText: input.label, helperText: input.description.isEmpty ? null : input.description, hintText: input.example),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                OutlinedButton.icon(onPressed: () => setState(() => _addRow(process)), icon: const Icon(Icons.add), label: const Text('Add another run')),
              ],
              if (process.secretInputs.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('Secrets', style: text.titleSmall),
                Text('Sealed on this phone, kept only in memory on your computer for these runs, typed in for real and never shown to the AI.', style: text.bodySmall),
                for (final input in process.secretInputs)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextField(controller: _secrets[input.key], obscureText: true, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(labelText: input.label, helperText: input.description.isEmpty ? null : input.description)),
                  ),
              ],
              const SizedBox(height: 16),
              ScreenPicker(link: widget.link, selectedId: _screenId, onSelect: (id) => setState(() => _screenId = id)),
              const SizedBox(height: 8),
              if (problem != null) ...[Text(problem, style: const TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 8)],
              FilledButton(
                onPressed: problem != null || needsScreenChoice(model, _screenId)
                    ? null
                    : () async {
                        await widget.link.runProcess(process.id, toRun, secrets, displayId: chosenScreen(model, _screenId));
                        if (context.mounted) Navigator.of(context).popUntil((route) => route.isFirst);
                      },
                child: Text(toRun.length > 1 ? 'Run all ${toRun.length}' : 'Run'),
              ),
              const SizedBox(height: 8),
              Text('It uses the mouse and keyboard on your computer and asks you here before anything that sends, submits, deletes or pays.', style: text.bodySmall),
            ],
          ),
        ),
      );
    },
  );
}

String _statusLabel(String? status) => switch (status) {
  'running' => ' · running',
  'done' => ' · done',
  'failed' => ' · failed',
  'stopped' => ' · stopped',
  'pending' => ' · waiting',
  _ => '',
};
