import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../services/download_helper.dart' as dl;
import '../services/pdf_export_service.dart';
import '../state/pos_store.dart';

class KOTScreen extends StatefulWidget {
  const KOTScreen({super.key});

  @override
  State<KOTScreen> createState() => _KOTScreenState();
}

class _KOTScreenState extends State<KOTScreen> {
  String _viewFilter = 'active'; // 'active' | 'completed' | 'all'
  String _laneFilter = 'auto'; // 'auto' | 'both' | 'bar' | 'kitchen'
  bool _soundEnabled = true;
  int _knownActiveCount = -1;
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final role = store.currentUser?.role;
    final canBar = role?.canAccessBar ?? true;
    final canRest = role?.canAccessRestaurant ?? true;
    final String effectiveLane;
    if (canBar && !canRest) {
      effectiveLane = 'bar';
    } else if (canRest && !canBar) {
      effectiveLane = 'kitchen';
    } else {
      effectiveLane = _laneFilter == 'auto'
          ? (role == UserRole.kitchen ? 'kitchen' : 'both')
          : _laneFilter;
    }

    bool matches(KOTTicket k) {
      if (_viewFilter == 'active') {
        return k.status != KOTStatus.served && k.status != KOTStatus.cancelled;
      }
      if (_viewFilter == 'completed') return k.status == KOTStatus.served;
      return true;
    }

    final activeTotal = store.kots
        .where((k) =>
            k.status != KOTStatus.served && k.status != KOTStatus.cancelled)
        .length;
    if (_knownActiveCount >= 0 &&
        activeTotal > _knownActiveCount &&
        _soundEnabled) {
      dl.playKdsChime();
    }
    _knownActiveCount = activeTotal;

    final barKots = store.kots
        .where((k) => k.destination == 'BAR' && matches(k))
        .toList();
    final kitchenKots = store.kots
        .where((k) => k.destination == 'KITCHEN' && matches(k))
        .toList();
    final showBar = effectiveLane == 'both' || effectiveLane == 'bar';
    final showKitchen = effectiveLane == 'both' || effectiveLane == 'kitchen';
    final hasServed = store.kots.any((k) =>
        k.status == KOTStatus.served &&
        (effectiveLane == 'both' ||
            (effectiveLane == 'bar' && k.destination == 'BAR') ||
            (effectiveLane == 'kitchen' && k.destination == 'KITCHEN')));

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bar & Kitchen KDS / BDS',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Live SLA timers, item-level bump, course hold/fire & ADD/CANCEL delta slips.',
                    style: TextStyle(color: Color(0xFF374151), fontSize: 15),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (canBar && canRest)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                              value: 'auto',
                              label: Text('Role View',
                                  softWrap: false, maxLines: 1)),
                          ButtonSegment(
                              value: 'both',
                              label:
                                  Text('Both', softWrap: false, maxLines: 1)),
                          ButtonSegment(
                              value: 'bar',
                              label: Text('Bar', softWrap: false, maxLines: 1)),
                          ButtonSegment(
                              value: 'kitchen',
                              label: Text('Kitchen',
                                  softWrap: false, maxLines: 1)),
                        ],
                        selected: {_laneFilter},
                        onSelectionChanged: (s) =>
                            setState(() => _laneFilter = s.first),
                      ),
                    ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                            value: 'active',
                            label:
                                Text('Active', softWrap: false, maxLines: 1)),
                        ButtonSegment(
                            value: 'completed',
                            label:
                                Text('Served', softWrap: false, maxLines: 1)),
                        ButtonSegment(
                            value: 'all',
                            label: Text('All', softWrap: false, maxLines: 1)),
                      ],
                      selected: {_viewFilter},
                      onSelectionChanged: (s) =>
                          setState(() => _viewFilter = s.first),
                    ),
                  ),
                  FilterChip(
                    avatar: Icon(
                      _soundEnabled ? Icons.volume_up : Icons.volume_off,
                      size: 18,
                    ),
                    label: Text(_soundEnabled ? 'Chime ON' : 'Muted'),
                    selected: _soundEnabled,
                    onSelected: (v) {
                      setState(() => _soundEnabled = v);
                      if (v) dl.playKdsChime();
                    },
                  ),
                  Tooltip(
                    message: hasServed
                        ? 'Restore the most recently bumped ticket to Ready'
                        : 'No bumped tickets to recall yet',
                    child: OutlinedButton.icon(
                      onPressed: hasServed
                          ? () async {
                              final dest = effectiveLane == 'kitchen'
                                  ? 'KITCHEN'
                                  : (effectiveLane == 'bar' ? 'BAR' : null);
                              final ok = await store.recallLastServedKOT(
                                  destination: dest);
                              if (context.mounted && ok) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                        'Recalled last bumped ticket to Ready!'),
                                  ),
                                );
                              }
                            }
                          : null,
                      icon: const Icon(Icons.undo, size: 18),
                      label: const Text('Recall Bumped'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),
          Expanded(
            child: (showBar &&
                    showKitchen &&
                    MediaQuery.of(context).size.width >= 760)
                ? Row(
                    children: [
                      Expanded(
                        child: _KOTLane(
                          title: 'BAR COUNTER ORDERS',
                          icon: Icons.local_bar,
                          accentColor: const Color(0xFFB45309),
                          headerBg: const Color(0xFFFEF3C7),
                          tickets: barKots,
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: _KOTLane(
                          title: 'KITCHEN FOOD ORDERS',
                          icon: Icons.restaurant,
                          accentColor: const Color(0xFFC62828),
                          headerBg: const Color(0xFFFEE2E2),
                          tickets: kitchenKots,
                        ),
                      ),
                    ],
                  )
                : ListView(
                    children: [
                      if (showBar) ...[
                        SizedBox(
                          height: showKitchen ? 440 : 620,
                          child: _KOTLane(
                            title: 'BAR COUNTER ORDERS',
                            icon: Icons.local_bar,
                            accentColor: const Color(0xFFB45309),
                            headerBg: const Color(0xFFFEF3C7),
                            tickets: barKots,
                          ),
                        ),
                        if (showKitchen) const SizedBox(height: 16),
                      ],
                      if (showKitchen)
                        SizedBox(
                          height: showBar ? 440 : 620,
                          child: _KOTLane(
                            title: 'KITCHEN FOOD ORDERS',
                            icon: Icons.restaurant,
                            accentColor: const Color(0xFFC62828),
                            headerBg: const Color(0xFFFEE2E2),
                            tickets: kitchenKots,
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _KOTLane extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color accentColor;
  final Color headerBg;
  final List<KOTTicket> tickets;

  const _KOTLane({
    required this.title,
    required this.icon,
    required this.accentColor,
    required this.headerBg,
    required this.tickets,
  });

  Color _statusColor(KOTStatus status) {
    switch (status) {
      case KOTStatus.pending:
        return const Color(0xFFC2410C);
      case KOTStatus.preparing:
        return const Color(0xFFB45309);
      case KOTStatus.ready:
        return const Color(0xFF15803D);
      case KOTStatus.served:
        return const Color(0xFF4B5563);
      case KOTStatus.cancelled:
        return const Color(0xFFC62828);
    }
  }

  Color _statusBg(KOTStatus status) {
    switch (status) {
      case KOTStatus.pending:
        return const Color(0xFFFFEDD5);
      case KOTStatus.preparing:
        return const Color(0xFFFEF3C7);
      case KOTStatus.ready:
        return const Color(0xFFDCFCE7);
      case KOTStatus.served:
        return const Color(0xFFF3F4F6);
      case KOTStatus.cancelled:
        return const Color(0xFFFEE2E2);
    }
  }

  String _formatElapsed(Duration d) {
    final mins = d.inMinutes.toString().padLeft(2, '0');
    final secs = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Color _slaColor(Duration d) {
    if (d.inMinutes >= 20) return const Color(0xFFC62828);
    if (d.inMinutes >= 10) return const Color(0xFFD97706);
    return const Color(0xFF15803D);
  }

  void _confirmCancelKOT(
      BuildContext context, POSStore store, KOTTicket kot) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel Order ${kot.id}?'),
        content: Text(
          'This marks ${kot.id} as a CANCELLED slip, restores stock, and removes these items from any unpaid bill on ${kot.tableNumber}.',
          style: const TextStyle(fontSize: 15),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Keep Order'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFC62828),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              store.cancelKOTOrder(kot.id);
            },
            child: const Text('Yes, Cancel & Restore Stock'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<POSStore>();
    final now = DateTime.now();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: headerBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accentColor, width: 1.5),
            ),
            child: Row(
              children: [
                Icon(icon, color: accentColor, size: 24),
                const SizedBox(width: 10),
                Text(
                  '$title (${tickets.length})',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: tickets.isEmpty
                ? const Center(
                    child: Text(
                      'No orders waiting here right now.',
                      style: TextStyle(color: Color(0xFF4B5563), fontSize: 16),
                    ),
                  )
                : ListView.builder(
                    itemCount: tickets.length,
                    itemBuilder: (context, index) {
                      final kot = tickets[index];
                      final color = _statusColor(kot.status);
                      final bg = _statusBg(kot.status);
                      final elapsed = now.difference(kot.createdAt);
                      final slaColor = _slaColor(elapsed);
                      final isActive = kot.status != KOTStatus.served &&
                          kot.status != KOTStatus.cancelled;

                      return Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: kot.ticketType == 'CANCEL'
                              ? const Color(0xFFFEF2F2)
                              : (!kot.isFired
                                  ? const Color(0xFFFFFBEB)
                                  : const Color(0xFFF8FAFC)),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isActive && elapsed.inMinutes >= 20
                                ? const Color(0xFFC62828)
                                : color,
                            width: isActive && elapsed.inMinutes >= 20 ? 2.4 : 1.8,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${kot.tableNumber} • ${kot.id}',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111827),
                                  ),
                                ),
                                Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (kot.ticketType != 'NEW')
                                      Container(
                                        margin: const EdgeInsets.only(right: 6),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: kot.ticketType == 'ADD'
                                              ? const Color(0xFFDCFCE7)
                                              : const Color(0xFFFEE2E2),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '${kot.ticketType} SLIP',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                            color: kot.ticketType == 'ADD'
                                                ? const Color(0xFF15803D)
                                                : const Color(0xFFC62828),
                                          ),
                                        ),
                                      ),
                                    if (!kot.isFired)
                                      Container(
                                        margin: const EdgeInsets.only(right: 6),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF3C7),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                              color: const Color(0xFFB45309)),
                                        ),
                                        child: const Text(
                                          'HOLD COURSE',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                            color: Color(0xFF92400E),
                                          ),
                                        ),
                                      ),
                                    if (isActive)
                                      Container(
                                        margin: const EdgeInsets.only(right: 6),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: slaColor.withValues(alpha: 0.12),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(color: slaColor),
                                        ),
                                        child: Text(
                                          _formatElapsed(elapsed),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w900,
                                            color: slaColor,
                                          ),
                                        ),
                                      ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: bg,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: color),
                                      ),
                                      child: Text(
                                        kot.status.label,
                                        style: TextStyle(
                                          color: color,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Print Order Slip',
                                      icon: const Icon(Icons.print,
                                          size: 20, color: Color(0xFF111827)),
                                      onPressed: () =>
                                          PdfExportService.printKOT(
                                        kot,
                                        profile: store.storeProfile,
                                      ),
                                    ),
                                    if (store.currentUser?.role.canCancelOrders ??
                                        false)
                                      if (kot.status != KOTStatus.cancelled)
                                        IconButton(
                                          tooltip: 'Cancel Order & Restore Stock',
                                          icon: const Icon(Icons.cancel_outlined,
                                              size: 20,
                                              color: Color(0xFFC62828)),
                                          onPressed: () => _confirmCancelKOT(
                                              context, store, kot),
                                        ),
                                  ],
                                ),
                              ],
                            ),
                            Text(
                              'Bill ${kot.orderId} • Course: ${kot.course} • ${DateFormat('hh:mm a').format(kot.createdAt)}',
                              style: const TextStyle(
                                color: Color(0xFF374151),
                                fontSize: 13.5,
                              ),
                            ),
                            const Divider(height: 16),
                            ...List.generate(kot.items.length, (iIdx) {
                              final item = kot.items[iIdx];
                              return InkWell(
                                onTap: isActive
                                    ? () => store.toggleKOTItemReady(
                                        kot.id, iIdx)
                                    : null,
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (isActive)
                                        Checkbox(
                                          visualDensity: VisualDensity.compact,
                                          value: item.isReady,
                                          activeColor: const Color(0xFF15803D),
                                          onChanged: (_) => store
                                              .toggleKOTItemReady(kot.id, iIdx),
                                        ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item.name,
                                                    softWrap: true,
                                                    style: TextStyle(
                                                      fontSize: 15.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      decoration: item.isReady
                                                          ? TextDecoration
                                                              .lineThrough
                                                          : null,
                                                      color: item.isReady
                                                          ? const Color(
                                                              0xFF64748B)
                                                          : const Color(
                                                              0xFF111827),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  'x${item.quantity}',
                                                  style: TextStyle(
                                                    color: accentColor,
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            if (item.unitNote.trim().isNotEmpty)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                    top: 2),
                                                child: Text(
                                                  item.unitNote,
                                                  softWrap: true,
                                                  style: TextStyle(
                                                    color: accentColor,
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                            if (!kot.isFired && isActive) ...[
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF15803D),
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(0, 44),
                                  ),
                                  onPressed: () => store.fireHeldKOT(kot.id),
                                  icon: const Icon(Icons.local_fire_department,
                                      size: 20),
                                  label: const Text(
                                    'Fire Course Now',
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                            ],
                            if (kot.status.next != null) ...[
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: color,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size(0, 46),
                                  ),
                                  icon: const Icon(Icons.check_circle_outline,
                                      size: 20),
                                  onPressed: () =>
                                      store.advanceKOTStatus(kot.id),
                                  label: Text(
                                    'Mark as ${kot.status.next!.label}',
                                    style: const TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
