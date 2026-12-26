import 'dart:async';
import 'package:bfclash/common/airport_meter.dart';
import 'package:bfclash/common/common.dart';
import 'package:material_ui/material_ui.dart';
import 'airport_strings/meter_text.dart';

MeterText _text(BuildContext context) =>
    MeterText(Localizations.localeOf(context).languageCode);
String airportTitle(BuildContext context) => _text(context).title;

class AirportPage extends StatefulWidget {
  const AirportPage({super.key, this.meter});
  final AirportMeter? meter;
  @override
  State<AirportPage> createState() => _AirportPageState();
}

class _AirportPageState extends State<AirportPage> {
  late final meter = widget.meter ?? AirportMeter.shared;
  bool loading = true, error = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await meter.load();
      if (!mounted) return;
      setState(() {
        loading = false;
        error = false;
      });
      await _refresh(staleOnly: true);
    } catch (_) {
      if (mounted) {
        setState(() {
          error = true;
          loading = false;
        });
      }
    }
  }

  Future<void> _refresh({bool staleOnly = false}) async {
    final threshold = DateTime.now()
        .subtract(const Duration(minutes: 30))
        .millisecondsSinceEpoch;
    final pending = meter.accounts
        .where(
          (a) => !staleOnly || a.sampled < threshold || a.sampled < a.edited,
        )
        .toList();
    Future<void> worker() async {
      while (mounted && pending.isNotEmpty) {
        await meter.refresh(pending.removeAt(0));
      }
    }

    await Future.wait([worker(), worker(), worker()]);
  }

  Future<void> _edit([AirportAccount? account]) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _Edit(meter, account),
    );
    if (!mounted || result == null) return;
    final row = meter.accounts.where((a) => a.key == result).firstOrNull;
    if (row != null) await meter.refresh(row);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final t = _text(context);
    return ListenableBuilder(
      listenable: meter,
      builder: (context, _) {
        final rows = meter.accounts.toList();
        return Scaffold(
          appBar: AppBar(
            title: Text(t.title),
            actions: [
              if (rows.isNotEmpty)
                IconButton(
                  tooltip: l.refresh,
                  onPressed: rows.any(meter.busy) ? null : () => _refresh(),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              if (!loading && !error)
                IconButton(
                  tooltip: t.add,
                  onPressed: _edit,
                  icon: const Icon(Icons.add_rounded),
                ),
            ],
          ),
          body: SafeArea(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : error
                ? Center(
                    child: TextButton(
                      onPressed: _load,
                      child: Text('${t.error} · ${l.retry}'),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, box) {
                      final padding = box.maxWidth < 600 ? 14.0 : 24.0;
                      final width = (box.maxWidth - 2 * padding).clamp(
                        0.0,
                        1560.0,
                      );
                      final scale =
                          MediaQuery.textScalerOf(context).scale(14) / 14;
                      final count =
                          ((width + 16) / (376 * scale.clamp(1.0, 2.0)))
                              .floor()
                              .clamp(1, 3);
                      final theme = Theme.of(context);
                      return Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: width + 2 * padding,
                          child: RefreshIndicator(
                            onRefresh: _refresh,
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: EdgeInsets.fromLTRB(
                                padding,
                                10,
                                padding,
                                32,
                              ),
                              children: [
                                Text(
                                  t.note,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 18),
                                if (rows.isEmpty)
                                  Center(
                                    child: FilledButton.icon(
                                      onPressed: _edit,
                                      icon: const Icon(Icons.add),
                                      label: Text(t.add),
                                    ),
                                  )
                                else
                                  Wrap(
                                    spacing: 16,
                                    runSpacing: 16,
                                    children: [
                                      for (final a in rows)
                                        SizedBox(
                                          width:
                                              (width - (count - 1) * 16) /
                                              count,
                                          child: _UsageCard(
                                            a,
                                            meter,
                                            () => _edit(a),
                                          ),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        );
      },
    );
  }
}

String _bytes(int bytes) {
  var value = bytes.toDouble();
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB', 'EiB'];
  var i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  return '${value.toStringAsFixed(i == 0 ? 0 : 2)} ${units[i]}';
}

class _UsageCard extends StatelessWidget {
  const _UsageCard(this.account, this.meter, this.edit);
  final AirportAccount account;
  final AirportMeter meter;
  final VoidCallback edit;
  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final t = _text(context);
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final a = account;
    final busy = meter.busy(a);
    final failed = meter.failed(a);
    final usage = a.usage;
    final ratio = usage == null ? 0.0 : usage.used / usage.total;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: c.onSurfaceVariant,
    );
    final stamp = DateTime.fromMillisecondsSinceEpoch(
      a.sampled,
    ).toString().substring(0, 16);
    final cached =
        a.sampled < a.edited ||
        DateTime.now()
                .difference(DateTime.fromMillisecondsSinceEpoch(a.sampled))
                .inDays >
            0;
    final status = busy
        ? l.loading
        : usage == null
        ? t.failed
        : '${failed
              ? t.cached
              : cached
              ? t.history
              : t.stamp}  $stamp';
    Widget value(String label, int? bytes, TextAlign align) => Expanded(
      child: Column(
        crossAxisAlignment: align == TextAlign.start
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          Text(label, style: muted, textAlign: align),
          const SizedBox(height: 4),
          Text(
            bytes == null ? '—' : _bytes(bytes),
            textAlign: align,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: c.surfaceContainerLow,
      shape: RoundedSuperellipseBorder(
        borderRadius: AppRadius.lg,
        side: BorderSide(color: c.onSurface.withValues(alpha: .075)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    a.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l.refresh,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                  onPressed: busy ? null : () => meter.refresh(a),
                ),
                IconButton(
                  tooltip: t.edit,
                  icon: const Icon(Icons.edit_outlined, size: 19),
                  onPressed: busy ? null : edit,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                value(l.usedTraffic, usage?.used, TextAlign.start),
                const SizedBox(width: 8),
                value(l.totalTraffic, usage?.total, TextAlign.end),
              ],
            ),
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: busy && usage == null ? null : ratio.clamp(0.0, 1.0),
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              color: ratio >= .9 ? c.error : c.primary,
              backgroundColor: c.surfaceContainerHighest,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  failed ? Icons.history_rounded : Icons.schedule_rounded,
                  size: 15,
                  color: failed ? c.error : c.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    status,
                    style: failed ? muted?.copyWith(color: c.error) : muted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Edit extends StatefulWidget {
  const _Edit(this.meter, this.account);
  final AirportMeter meter;
  final AirportAccount? account;
  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  late final name = TextEditingController(text: widget.account?.name);
  late final link = TextEditingController(text: widget.account?.url);
  bool hidden = true, busy = false;
  String? error;
  @override
  void dispose() {
    link.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> _save({bool remove = false}) async {
    if (busy) return;
    final t = _text(context);
    final l = context.appLocalizations;
    if (remove) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(t.remove),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.delete),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (remove) {
        await widget.meter.remove(widget.account!);
      } else {
        await widget.meter.saveLink(
          name.text,
          link.text,
          adding: widget.account == null,
        );
      }
      if (mounted) {
        Navigator.pop(context, remove ? null : name.text.trim().toLowerCase());
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is FormatException ? t.invalid : t.error;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final t = _text(context);
    final theme = Theme.of(context);
    final adding = widget.account == null;
    return AlertDialog(
      scrollable: true,
      title: Text(adding ? t.add : t.edit),
      content: SizedBox(
        width: 430,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (adding)
              TextField(
                controller: name,
                decoration: InputDecoration(labelText: l.name),
              )
            else
              Text(widget.account!.name, style: theme.textTheme.titleMedium),
            const SizedBox(height: 14),
            TextField(
              controller: link,
              obscureText: hidden,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: t.link,
                hintText: 'https://',
                suffixIcon: IconButton(
                  tooltip: hidden ? t.show : t.hide,
                  onPressed: () => setState(() => hidden = !hidden),
                  icon: Icon(
                    hidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(t.hint, style: theme.textTheme.bodySmall),
            if (error != null)
              Text(error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ),
      ),
      actions: [
        if (!adding)
          IconButton(
            tooltip: l.delete,
            onPressed: busy ? null : () => _save(remove: true),
            icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
          ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: busy ? null : () => _save(),
          child: Text(l.save),
        ),
      ],
    );
  }
}
