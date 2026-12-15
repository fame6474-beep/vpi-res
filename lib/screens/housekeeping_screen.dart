import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/realtime_service.dart';
import '../theme/app_theme.dart';

class HousekeepingScreen extends StatefulWidget {
  const HousekeepingScreen({super.key});

  @override
  State<HousekeepingScreen> createState() => _HousekeepingScreenState();
}

class _HousekeepingScreenState extends State<HousekeepingScreen> {
  final ApiService _api = ApiService();
  final RealtimeService _realtime = RealtimeService();
  int _lastSyncPulse = 0;
  List<Room> _rooms = [];
  bool _loading = true;
  String _filterStatus = 'ALL';

  @override
  void initState() {
    super.initState();
    _lastSyncPulse = _realtime.syncPulseCount;
    _realtime.addListener(_onRealtimeSync);
    _loadRooms();
  }

  @override
  void dispose() {
    _realtime.removeListener(_onRealtimeSync);
    super.dispose();
  }

  void _onRealtimeSync() {
    if (_realtime.syncPulseCount != _lastSyncPulse) {
      _lastSyncPulse = _realtime.syncPulseCount;
      _loadRooms(silent: true);
    }
  }

  Future<void> _loadRooms({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    final rooms = await _api.getRooms();
    if (!mounted) return;
    setState(() {
      _rooms = rooms;
      _loading = false;
    });
  }

  void _updateStatus(Room room, String newStatus) {
    setState(() {
      final index = _rooms.indexWhere((r) => r.id == room.id);
      if (index != -1) {
        _rooms[index] = Room(
          id: room.id,
          roomNumber: room.roomNumber,
          floor: room.floor,
          status: newStatus,
          roomTypeName: room.roomTypeName,
          basePrice: room.basePrice,
        );
      }
    });

    _api.updateRoomStatus(room.id, newStatus);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Room ${room.roomNumber} status changed to $newStatus'),
        backgroundColor: AppTheme.primaryContainer,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.primaryContainer));
    }

    final cleanCount = _rooms.where((r) => r.status == 'CLEAN').length;
    final dirtyCount = _rooms.where((r) => r.status == 'DIRTY').length;
    final inspectedCount = _rooms.where((r) => r.status == 'SUPERVISOR INSPECTED').length;
    final occupiedCount = _rooms.where((r) => r.status == 'OCCUPIED').length;
    final maintCount = _rooms.where((r) => r.status == 'MAINTENANCE').length;

    final displayedRooms = _filterStatus == 'ALL'
        ? _rooms
        : _rooms.where((r) => r.status == _filterStatus).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Stitch Header
              LayoutBuilder(
                builder: (context, headerConstraints) {
                  return Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: headerConstraints.maxWidth > 680 ? headerConstraints.maxWidth - 180 : headerConstraints.maxWidth,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.auto_awesome, color: AppTheme.primaryContainer, size: 20),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Housekeeping & Sanitation Board',
                                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.textPrimary, letterSpacing: -0.4),
                                  ),
                                  Text(
                                    'Automated room cleaning triggers on guest check-outs, linen changes, and inspection sign-offs.',
                                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _loadRooms,
                        icon: const Icon(Icons.refresh, size: 15),
                        label: const Text('Refresh Status', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.textPrimary,
                          side: const BorderSide(color: AppTheme.borderStrong),
                          backgroundColor: AppTheme.surface,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),

              // 4 Summary Filter Cards
              LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth > 700;
                  final cardWidth = isWide ? (constraints.maxWidth - 48) / 4 : (constraints.maxWidth - 16) / 2;

                  return Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      _buildSummaryCard(
                        title: 'CLEAN & READY',
                        count: '$cleanCount',
                        subtitle: 'Available for check-in',
                        color: const Color(0xFF10B981),
                        isSelected: _filterStatus == 'CLEAN',
                        onTap: () => setState(() => _filterStatus = _filterStatus == 'CLEAN' ? 'ALL' : 'CLEAN'),
                        width: cardWidth,
                      ),
                      _buildSummaryCard(
                        title: 'DIRTY (TURNOVER)',
                        count: '$dirtyCount',
                        subtitle: 'Auto-flagged on checkout',
                        color: const Color(0xFFE11D48),
                        isSelected: _filterStatus == 'DIRTY',
                        onTap: () => setState(() => _filterStatus = _filterStatus == 'DIRTY' ? 'ALL' : 'DIRTY'),
                        width: cardWidth,
                      ),
                      _buildSummaryCard(
                        title: 'SUPERVISOR INSPECTED',
                        count: '$inspectedCount',
                        subtitle: occupiedCount > 0 ? '$occupiedCount currently occupied' : 'Verified by floor supervisor',
                        color: const Color(0xFF4F46E5),
                        isSelected: _filterStatus == 'SUPERVISOR INSPECTED',
                        onTap: () => setState(() => _filterStatus = _filterStatus == 'SUPERVISOR INSPECTED' ? 'ALL' : 'SUPERVISOR INSPECTED'),
                        width: cardWidth,
                      ),
                      _buildSummaryCard(
                        title: 'MAINTENANCE',
                        count: '$maintCount',
                        subtitle: 'Out of order',
                        color: const Color(0xFFD97706),
                        isSelected: _filterStatus == 'MAINTENANCE',
                        onTap: () => setState(() => _filterStatus = _filterStatus == 'MAINTENANCE' ? 'ALL' : 'MAINTENANCE'),
                        width: cardWidth,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),

              // Main Room Cleanliness Matrix Container
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Room Cleanliness Matrix (${displayedRooms.length} Rooms)',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                        ),
                        if (_filterStatus != 'ALL')
                          TextButton(
                            onPressed: () => setState(() => _filterStatus = 'ALL'),
                            child: const Text('Show All Rooms', style: TextStyle(fontSize: 12, color: AppTheme.primaryContainer, fontWeight: FontWeight.w600)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    LayoutBuilder(
                      builder: (context, constraints) {
                        final crossAxisCount = constraints.maxWidth > 1000 ? 4 : (constraints.maxWidth > 680 ? 2 : 1);

                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            crossAxisSpacing: 16,
                            mainAxisSpacing: 16,
                            mainAxisExtent: 120,
                          ),
                          itemCount: displayedRooms.length,
                          itemBuilder: (context, index) {
                            final room = displayedRooms[index];
                            final isClean = room.status == 'CLEAN';
                            final isDirty = room.status == 'DIRTY';
                            final isInspected = room.status == 'SUPERVISOR INSPECTED';
                            final isOccupied = room.status == 'OCCUPIED';
                            final isMaint = room.status == 'MAINTENANCE';

                            Color cardBg = AppTheme.surfaceLow;
                            Color borderColor = AppTheme.border;
                            Color pillBg = AppTheme.cleanGreenLight;
                            Color pillText = const Color(0xFF15803D);

                            if (isDirty) {
                              cardBg = const Color(0xFFFFF1F2);
                              borderColor = const Color(0xFFFECDD3);
                              pillBg = const Color(0xFFFFE4E6);
                              pillText = const Color(0xFFE11D48);
                            } else if (isInspected) {
                              cardBg = const Color(0xFFEEF2FF);
                              borderColor = const Color(0xFFC7D2FE);
                              pillBg = const Color(0xFFE0E7FF);
                              pillText = const Color(0xFF4338CA);
                            } else if (isOccupied) {
                              cardBg = AppTheme.surfaceLow;
                              borderColor = AppTheme.secondaryContainer;
                              pillBg = AppTheme.secondaryContainer;
                              pillText = AppTheme.primary;
                            } else if (isMaint) {
                              cardBg = const Color(0xFFFFFBEB);
                              borderColor = const Color(0xFFFDE68A);
                              pillBg = const Color(0xFFFEF3C7);
                              pillText = const Color(0xFFB45309);
                            } else if (isClean) {
                              cardBg = const Color(0xFFF0FDF4);
                              borderColor = const Color(0xFFBBF7D0);
                              pillBg = const Color(0xFFDCFCE7);
                              pillText = const Color(0xFF15803D);
                            }

                            return Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: borderColor),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            'Room ${room.roomNumber}',
                                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: pillBg,
                                              borderRadius: BorderRadius.circular(20),
                                            ),
                                            child: Text(
                                              room.status,
                                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: pillText),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'Floor ${room.floor} • ${room.roomTypeName}',
                                        style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),

                                  Container(
                                    padding: const EdgeInsets.only(top: 8),
                                    decoration: const BoxDecoration(
                                      border: Border(top: BorderSide(color: Color(0x26C3C6D7))),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        _buildActionButton('Clean', isClean, const Color(0xFF10B981), () => _updateStatus(room, 'CLEAN')),
                                        _buildActionButton('Dirty', isDirty, const Color(0xFFE11D48), () => _updateStatus(room, 'DIRTY')),
                                        _buildActionButton('Inspect', isInspected, const Color(0xFF4F46E5), () => _updateStatus(room, 'SUPERVISOR INSPECTED')),
                                        _buildActionButton('Maint', isMaint, const Color(0xFFD97706), () => _updateStatus(room, 'MAINTENANCE')),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryCard({
    required String title,
    required String count,
    required String subtitle,
    required Color color,
    required bool isSelected,
    required VoidCallback onTap,
    required double width,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: width,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: isSelected ? color.withValues(alpha: 0.08) : AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isSelected ? color : AppTheme.border, width: isSelected ? 1.5 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color, letterSpacing: 0.5),
            ),
            const SizedBox(height: 6),
            Text(
              count,
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: isSelected ? color : AppTheme.textPrimary),
            ),
            const SizedBox(height: 2),
            Text(subtitle, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButton(String label, bool isActive, Color activeColor, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isActive ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
            color: isActive ? Colors.white : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}
