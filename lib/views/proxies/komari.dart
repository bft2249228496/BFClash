import 'dart:async';
import 'package:bfclash/common/common.dart';
import 'package:bfclash/common/komari.dart';
import 'package:bfclash/common/komari_settings.dart';
import 'package:material_ui/material_ui.dart';

import 'komari_usage_card.dart';

class KomariPage extends StatefulWidget {
  const KomariPage({super.key, required this.providers});
  final List<String> providers;
  @override
  State<KomariPage> createState() => _KomariPageState();
}

class _KomariPageState extends State<KomariPage> {
  final address = TextEditingController();
  final store = MonitorSettings();
  String origin = '';
  List<KomariUsage> rows = [];
  Map<String, dynamic> overrides = {};
  bool busy = true, failed = false, empty = false;
  Timer? clock;
  bool editing = false;

  @override
  void initState() {
    super.initState();
    _load();
    clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _load() async {
    try {
      origin = await store.address();
      if (!mounted) return;
      address.text = origin;
      if (origin.isNotEmpty) {
        overrides = await store.settings(origin);
        rows = await store.snapshot(origin);
      }
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _read() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      failed = false;
      empty = false;
    });
    try {
      final uri = komariOrigin(address.text);
      final same = uri.origin == origin;
      final fresh = await readKomari(uri, cached: same ? rows : const []);
      if (!mounted) return;
      empty = fresh.isEmpty;
      if (empty && !same) return;
      final settings = await store.settings(uri.origin);
      if (!identical(fresh, rows)) await store.remember(uri.origin, fresh);
      if (!mounted) return;
      editing = false;
      origin = uri.origin;
      address.text = origin;
      overrides = settings;
      rows = fresh;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _forget() async {
    final l = context.appLocalizations;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.komariForget),
        content: Text(origin),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.delete),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await store.forget(origin);
      if (!mounted) return;
      editing = false;
      address.clear();
      origin = '';
      rows = [];
      overrides = {};
      empty = false;
      failed = false;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _edit(KomariUsage row) async {
    final l = context.appLocalizations;
    String? label = overrides[row.id]?['label'];
    final initial = row.rule(overrides[row.id]?['rule'])?.$1.value ?? '';
    String value = initial;
    final form = GlobalKey<FormState>();
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) {
        void finish(bool automatic) {
          if (!automatic && form.currentState?.validate() != true) return;
          Navigator.pop(ctx, <String, String>{
            if (!automatic &&
                value.trim().isNotEmpty &&
                (value != initial || overrides[row.id]?['rule'] != null))
              'rule': value.trim(),
            if (label != null) 'label': label!,
          });
        }

        return AlertDialog(
          scrollable: true,
          title: Text(row.name),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: initial,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: l.kmRule,
                    hintText: '12@17:18Z',
                  ),
                  validator: (s) =>
                      (s ?? '').isNotEmpty && ResetRule.parse(s ?? '') == null
                      ? '12@17:18Z'
                      : null,
                  onChanged: (s) => value = s,
                ),
                const SizedBox(height: 8),
                Text(l.kmHint, style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: label ?? '',
                  isExpanded: true,
                  decoration: InputDecoration(labelText: l.kmLink),
                  items: [
                    DropdownMenuItem(value: '', child: Text(l.kmSame)),
                    for (final p in {...widget.providers, ?label})
                      DropdownMenuItem(
                        value: p,
                        child: Text(p, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => label = v == '' ? null : v,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l.cancel),
            ),
            TextButton(onPressed: () => finish(true), child: Text(l.kmAuto)),
            FilledButton(onPressed: () => finish(false), child: Text(l.save)),
          ],
        );
      },
    );
    if (!mounted || result == null) return;
    final next = {...overrides, row.id: result};
    if (result.isEmpty) next.remove(row.id);
    setState(() => busy = true);
    try {
      await store.save(origin, next);
      overrides = next;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    clock?.cancel();
    address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final theme = Theme.of(context);
    final links = komariLinks(
      {for (final row in rows) row.id: row.name},
      widget.providers,
      overrides,
    );
    int rank(KomariUsage r) {
      final pos = widget.providers.indexOf(links[r.id] ?? '');
      return pos < 0 ? widget.providers.length : pos;
    }

    final sorted = [...rows]..sort((a, b) => rank(a).compareTo(rank(b)));
    return Scaffold(
      appBar: AppBar(
        title: Text(l.komariUsage),
        actions: [
          if (origin.isNotEmpty)
            IconButton(
              onPressed: busy ? null : _forget,
              tooltip: l.komariForget,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final padding = box.maxWidth < 600 ? 14.0 : 24.0;
            final width = (box.maxWidth - 2 * padding).clamp(0.0, 1560.0);
            final columns = ((width + 16) / (380 * scale.clamp(1.0, 2.0)))
                .floor()
                .clamp(1, 3);
            final compact = width < 520 * scale;
            final showField = editing || origin.isEmpty;
            final refresh = FilledButton.icon(
              onPressed: busy ? null : _read,
              icon: const Icon(Icons.refresh_rounded, size: 20),
              label: Text(l.refresh),
            );
            final field = TextField(
              controller: address,
              enabled: !busy,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              onSubmitted: (_) => _read(),
              decoration: InputDecoration(
                labelText: 'Komari HTTPS',
                hintText: 'https://monitor.example.com',
                prefixIcon: const Icon(Icons.link_rounded),
                suffixIcon: origin.isEmpty
                    ? null
                    : IconButton(
                        tooltip: l.cancel,
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                address.text = origin;
                                editing = failed = empty = false;
                              }),
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            );
            final now = DateTime.now();
            return Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: width + 2 * padding,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(padding, 8, padding, 24),
                  children: [
                    if (showField && compact) field,
                    Row(
                      children: [
                        if (!showField)
                          Expanded(
                            child: Row(
                              children: [
                                Icon(
                                  Icons.dns_outlined,
                                  color: theme.colorScheme.primary,
                                  size: 21,
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  fit: compact ? FlexFit.tight : FlexFit.loose,
                                  child: Tooltip(
                                    message: origin,
                                    child: Text(
                                      origin,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: l.edit,
                                  onPressed: busy
                                      ? null
                                      : () => setState(() => editing = true),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 19,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (!compact)
                          Expanded(child: field)
                        else
                          const Spacer(),
                        const SizedBox(width: 12),
                        if (!showField && compact)
                          IconButton.filled(
                            onPressed: busy ? null : _read,
                            tooltip: l.refresh,
                            icon: const Icon(Icons.refresh_rounded),
                          )
                        else
                          refresh,
                      ],
                    ),
                    if (showField) ...[
                      const SizedBox(height: 8),
                      Text(l.komariNotice, style: theme.textTheme.bodySmall),
                      if (origin.isNotEmpty && sorted.isNotEmpty)
                        Text(origin, style: theme.textTheme.labelMedium),
                    ],
                    const SizedBox(height: 12),
                    if (busy) const LinearProgressIndicator(),
                    if (failed || empty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          failed ? l.komariError : l.komariEmpty,
                          style: TextStyle(
                            color: failed ? theme.colorScheme.error : null,
                          ),
                        ),
                      ),
                    for (var start = 0; start < sorted.length; start += columns)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = start; i < start + columns; i++) ...[
                                if (i > start) const SizedBox(width: 16),
                                Expanded(
                                  child: i >= sorted.length
                                      ? const SizedBox.shrink()
                                      : KomariUsageCard(
                                          key: ValueKey(sorted[i].id),
                                          row: sorted[i],
                                          label: links[sorted[i].id],
                                          manualRule:
                                              overrides[sorted[i].id]?['rule'],
                                          now: now,
                                          onEdit: busy
                                              ? null
                                              : () => _edit(sorted[i]),
                                        ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
