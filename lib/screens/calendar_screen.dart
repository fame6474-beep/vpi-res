import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/agoda_sync_dialog.dart';
import '../widgets/new_reservation_dialog.dart';
import '../widgets/reservation_detail_dialog.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  final ApiService _api = ApiService();
  List<Room> _rooms = [];
  List<Reservation> _reservations = [];
  bool _loading = true;
  bool _showPaxBreakdown = false;
  DateTime _startDate = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  ).subtract(const Duration(days: 1));
  final int _viewDays = 14;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final rooms = await _api.getRooms();
    final res = await _api.getReservations();
    if (!mounted) return;
    setState(() {
      _rooms = rooms;
      _reservations = res;
      _loading = false;
    });
  }

  void _openReservationDetail(Reservation res) {
    showDialog(
      context: context,
      builder: (_) => ReservationDetailDialog(
        reservation: res,
        onRefresh: _loadData,
      ),
    );
  }

  Color _getChannelColor(String code) {
    switch (code) {
      case 'BOOKING_COM':
        return AppTheme.channelBooking;
      case 'AIRBNB':
        return AppTheme.channelAirbnb;
      case 'AGODA':
        return AppTheme.channelAgoda;
      case 'TREEBO':
        return AppTheme.channelTreebo;
      case 'EXPEDIA':
        return AppTheme.channelExpedia;
      default:
        return AppTheme.channelDirect;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.primaryContainer));
    }

    final dates = List.generate(_viewDays, (i) => _startDate.add(Duration(days: i)));
    final today = DateTime.now();
    final todayStr = DateFormat('yyyy-MM-dd').format(today);
    final totalRooms = _rooms.isNotEmpty ? _rooms.length : 12;

    // Daily occupancy & headcount metrics for dark graph header
    final dailyGraph = dates.map((d) {
      final dStr = DateFormat('yyyy-MM-dd').format(d);
      final active = _reservations.where((r) {
        if (r.status == 'CANCELLED' || r.status == 'NO_SHOW') return false;
        if (dStr == todayStr && r.status != 'CHECKED_IN' && r.status != 'IN_HOUSE') {
          return false;
        }
        if (dStr.compareTo(todayStr) > 0 && r.status == 'CHECKED_OUT') {
          return false;
        }
        return r.checkInDate.compareTo(dStr) <= 0 && r.checkOutDate.compareTo(dStr) > 0;
      }).toList();
      final filled = active.length;
      final available = (totalRooms - filled).clamp(0, totalRooms);
      final adults = active.fold<int>(0, (s, r) => s + r.adults);
      final children = active.fold<int>(0, (s, r) => s + r.children);
      return {
        'date': d,
        'isToday': d.year == today.year && d.month == today.month && d.day == today.day,
        'filled': filled,
        'available': available,
        'pct': totalRooms > 0 ? ((filled / totalRooms) * 100).round() : 0,
        'adults': adults,
        'children': children,
        'pax': adults + children,
      };
    }).toList();

    final todayMetric = dailyGraph.firstWhere(
      (g) => g['isToday'] == true,
      orElse: () => dailyGraph.first,
    );

    const double roomColWidth = 190;
    const double dateColWidth = 90;
    const double rowHeight = 56;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Stitch Command & Control Header Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Tape Chart & Calendar', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppTheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircleAvatar(radius: 3, backgroundColor: AppTheme.primary),
                                  SizedBox(width: 5),
                                  Text('Live Grid', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.onSecondaryContainer)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'Room inventory, date timeline & multi-channel allocation',
                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceLow,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _channelLegend('Booking.com', AppTheme.channelBooking),
                              const SizedBox(width: 12),
                              _channelLegend('Agoda', AppTheme.channelAgoda),
                              const SizedBox(width: 12),
                              _channelLegend('Airbnb', AppTheme.channelAirbnb),
                              const SizedBox(width: 12),
                              _channelLegend('Direct', AppTheme.channelDirect),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => showAgodaSyncDialog(
                            context,
                            onImported: _loadData,
                          ),
                          icon: const Icon(Icons.travel_explore, size: 15, color: AppTheme.channelAgoda),
                          label: const Text(
                            'Sync Agoda',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.channelAgoda),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFFED7AA)),
                            backgroundColor: const Color(0xFFFFF7ED),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: () {
                            showDialog(
                              context: context,
                              builder: (_) => NewReservationDialog(onBookingCreated: _loadData),
                            );
                          },
                          icon: const Icon(Icons.add, size: 16, color: Colors.white),
                          label: const Text('New Reservation', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryContainer,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 2. Dark Slate-to-Indigo Gradient Visual Occupancy & Guest Pax Graph Banner
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF020617), Color(0xFF0F172A), Color(0xFF1E1B4B)],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF1E293B)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: const Color(0x3306B6D4),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.bar_chart, color: Color(0xFF22D3EE), size: 18),
                            ),
                            const SizedBox(width: 10),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Live Inventory Availability & Guest Headcount (Pax) Graph',
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white),
                                ),
                                Text(
                                  'Visual date-by-date room occupancy timeline and resident guest density breakdown.',
                                  style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            _darkMetricPill(
                              dotColor: const Color(0xFF34D399),
                              label: 'AVAILABLE TODAY',
                              value: '${todayMetric['available']} Rooms (${100 - (todayMetric['pct'] as int)}%)',
                              valueColor: const Color(0xFF34D399),
                            ),
                            _darkMetricPill(
                              dotColor: const Color(0xFF22D3EE),
                              label: 'FILLED / BOOKED',
                              value: '${todayMetric['filled']} ${todayMetric['filled'] == 1 ? 'Room' : 'Rooms'} (${todayMetric['pct']}%)',
                              valueColor: const Color(0xFF67E8F9),
                            ),
                            _darkMetricPill(
                              dotColor: const Color(0xFF818CF8),
                              label: 'IN-HOUSE GUEST PAX',
                              value: '${todayMetric['pax']} Guests (${todayMetric['adults']}A, ${todayMetric['children']}C)',
                              valueColor: Colors.white,
                            ),
                            ElevatedButton.icon(
                              onPressed: () => setState(() => _showPaxBreakdown = !_showPaxBreakdown),
                              icon: Icon(_showPaxBreakdown ? Icons.expand_less : Icons.expand_more, size: 16),
                              label: Text(
                                _showPaxBreakdown ? 'Hide Pax Breakdown' : 'Room-by-Room Pax Breakdown',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF06B6D4),
                                foregroundColor: const Color(0xFF020617),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Divider(color: Color(0xFF1E293B), height: 1),
                    const SizedBox(height: 12),

                    // Interactive Bar Chart Columns
                    Container(
                      height: 92,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xCC0F172A),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFF1E293B)),
                      ),
                      child: Row(
                        children: dailyGraph.map((day) {
                          final filled = day['filled'] as int;
                          final isToday = day['isToday'] as bool;
                          final d = day['date'] as DateTime;
                          final fillFrac = (filled / (totalRooms > 0 ? totalRooms : 1)).clamp(0.08, 1.0);
                          return Expanded(
                            child: Tooltip(
                              message:
                                  '${DateFormat('MMM d').format(d)}: $filled/$totalRooms Booked • ${day['pax']} Guests',
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 3),
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                decoration: BoxDecoration(
                                  color: isToday ? const Color(0x66083344) : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  border: isToday ? Border.all(color: const Color(0x8806B6D4)) : null,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.bottomCenter,
                                        child: FractionallySizedBox(
                                          heightFactor: fillFrac,
                                          widthFactor: 0.72,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: filled > 0 ? const Color(0xFF06B6D4) : const Color(0x4410B981),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${d.day}',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: isToday ? const Color(0xFF22D3EE) : const Color(0xFF94A3B8),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),

                    if (_showPaxBreakdown) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0x990F172A),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF1E293B)),
                        ),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: _rooms.map((rm) {
                            final active = _reservations.where((r) => r.roomNumber == rm.roomNumber && r.status == 'CHECKED_IN').toList();
                            final paxText = active.isEmpty ? 'Vacant (0 Pax)' : '${active.first.guestName} (${active.first.adults}A, ${active.first.children}C)';
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text('Rm ${rm.roomNumber}: $paxText', style: const TextStyle(fontSize: 11, color: Colors.white)),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Navigation Toolbar for Dates
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('14-Day Room Allocation Timeline', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                  Row(
                    children: [
                      OutlinedButton(
                        onPressed: () => setState(() => _startDate = _startDate.subtract(const Duration(days: 7))),
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: AppTheme.borderStrong)),
                        child: const Text('← Prev Week', style: TextStyle(fontSize: 11)),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          final now = DateTime.now();
                          setState(() => _startDate = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1)));
                        },
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: AppTheme.borderStrong)),
                        child: const Text('Today', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => setState(() => _startDate = _startDate.add(const Duration(days: 7))),
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: AppTheme.borderStrong)),
                        child: const Text('Next Week →', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // 3. Horizontal Tape Chart Grid
              Container(
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: roomColWidth + (_viewDays * dateColWidth),
                    child: Column(
                      children: [
                        Container(
                          height: 48,
                          decoration: const BoxDecoration(
                            color: AppTheme.surfaceLow,
                            borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                            border: Border(bottom: BorderSide(color: AppTheme.border)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: roomColWidth,
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                alignment: Alignment.centerLeft,
                                child: const Text('ROOM / CATEGORY', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11, color: AppTheme.textSecondary)),
                              ),
                              ...dates.map((d) {
                                final isToday = d.day == today.day && d.month == today.month && d.year == today.year;
                                return Container(
                                  width: dateColWidth,
                                  decoration: BoxDecoration(
                                    color: isToday ? AppTheme.surfaceContainer : null,
                                    border: const Border(left: BorderSide(color: AppTheme.border)),
                                  ),
                                  alignment: Alignment.center,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(DateFormat('E').format(d).toUpperCase(), style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: isToday ? AppTheme.primary : AppTheme.textMuted)),
                                      Text('${d.day}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isToday ? AppTheme.primary : AppTheme.textPrimary)),
                                    ],
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                        ..._rooms.map((room) {
                          final roomBookings = _reservations.where((r) => r.roomNumber == room.roomNumber).toList();
                          return Container(
                            height: rowHeight,
                            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppTheme.border))),
                            child: Stack(
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: roomColWidth,
                                      padding: const EdgeInsets.symmetric(horizontal: 12),
                                      decoration: const BoxDecoration(
                                        color: AppTheme.surface,
                                        border: Border(right: BorderSide(color: AppTheme.border)),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: (room.status == 'MAINTENANCE' || room.status == 'DISABLED')
                                                  ? const Color(0xFFD97706)
                                                  : (room.status == 'CLEAN' ? AppTheme.cleanGreen : AppTheme.dirtyAmber),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Column(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text('Room ${room.roomNumber}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppTheme.textPrimary)),
                                                Text(room.roomTypeName, style: const TextStyle(fontSize: 9.5, color: AppTheme.textMuted), overflow: TextOverflow.ellipsis),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    ...dates.map((_) => Container(width: dateColWidth, decoration: const BoxDecoration(border: Border(right: BorderSide(color: AppTheme.border))))),
                                  ],
                                ),
                                ...roomBookings.map((res) {
                                  try {
                                    final parsedIn = DateTime.parse(res.checkInDate);
                                    final parsedOut = DateTime.parse(res.checkOutDate);
                                    final inDate = DateTime(parsedIn.year, parsedIn.month, parsedIn.day);
                                    final outDate = DateTime(parsedOut.year, parsedOut.month, parsedOut.day);
                                    final gridStart = DateTime(_startDate.year, _startDate.month, _startDate.day);
                                    final diffStart = inDate.difference(gridStart).inDays;
                                    final stayDays = outDate.difference(inDate).inDays.clamp(1, 30);
                                    if (diffStart + stayDays <= 0 || diffStart >= _viewDays) return const SizedBox.shrink();
                                    final visibleStart = diffStart < 0 ? 0 : diffStart;
                                    final visibleDays = diffStart + stayDays > _viewDays ? _viewDays - visibleStart : (diffStart < 0 ? stayDays + diffStart : stayDays);
                                    final leftPos = roomColWidth + (visibleStart * dateColWidth) + 4;
                                    final width = (visibleDays * dateColWidth) - 8;
                                    if (width <= 0) return const SizedBox.shrink();
                                    final color = _getChannelColor(res.channelCode);

                                    return Positioned(
                                      left: leftPos,
                                      top: 8,
                                      bottom: 8,
                                      width: width,
                                      child: Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: () => _openReservationDetail(res),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8),
                                            decoration: BoxDecoration(
                                              color: color,
                                              borderRadius: BorderRadius.circular(8),
                                              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.25), blurRadius: 4, offset: const Offset(0, 2))],
                                            ),
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              '${res.guestName} (${res.adults}A)',
                                              style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  } catch (_) {
                                    return const SizedBox.shrink();
                                  }
                                }),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _darkMetricPill({
    required Color dotColor,
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: Color(0xFF94A3B8))),
              Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: valueColor)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _channelLegend(String name, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(name, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
      ],
    );
  }
}
