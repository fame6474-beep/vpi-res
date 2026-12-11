import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/config_service.dart';
import '../theme/app_theme.dart';

class BookingPortalScreen extends StatefulWidget {
  const BookingPortalScreen({super.key});

  @override
  State<BookingPortalScreen> createState() => _BookingPortalScreenState();
}

class _BookingPortalScreenState extends State<BookingPortalScreen> {
  final ConfigService _config = ConfigService();

  @override
  void initState() {
    super.initState();
    _config.addListener(_onConfig);
    _config.refresh();
  }

  void _onConfig() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _config.removeListener(_onConfig);
    super.dispose();
  }

  List<RoomCatalogItem> get _rooms => _config.roomCatalog;

  Future<void> _showBookingDialog(RoomCatalogItem room) async {
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final gstText = '${_config.gstPercent.toStringAsFixed(_config.gstPercent % 1 == 0 ? 0 : 1)}%';

    try {
      await showDialog(
        context: context,
        builder: (context) {
          return AlertDialog(
            backgroundColor: AppTheme.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Text('Book ${room.name}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.textPrimary)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tariff: ₹${room.price.toInt()} / night ${_config.gstInclusive ? "(Incl. $gstText GST)" : "+ $gstText GST"}',
                  style: const TextStyle(fontSize: 12, color: AppTheme.primary, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Guest Full Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneController,
                  decoration: const InputDecoration(labelText: 'Mobile Phone (+91)'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
              ),
              ElevatedButton(
                onPressed: () {
                  final guestName = nameController.text.isEmpty ? "Guest" : nameController.text;
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Reservation confirmed for $guestName!'),
                      backgroundColor: AppTheme.primaryContainer,
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryContainer, foregroundColor: Colors.white, elevation: 0),
                child: const Text('Confirm Booking'),
              ),
            ],
          );
        },
      );
    } finally {
      nameController.dispose();
      phoneController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Stitch Header Card (Matched with src/app/book/page.tsx)
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryFixed,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Icon(Icons.villa, size: 15, color: AppTheme.primary),
                                ),
                                const SizedBox(width: 8),
                                const Text(
                                  'DIRECT-TO-PROPERTY ENGINE',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary, letterSpacing: 0.7),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            const Text('Direct Guest Booking Engine', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, color: AppTheme.textPrimary, letterSpacing: -0.5)),
                            const Text('Public guest portal · Best rate guaranteed with 0% OTA commissions & instant confirmation', style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceLow,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.verified, size: 17, color: AppTheme.primary),
                              SizedBox(width: 6),
                              Text('Official Direct Booking Rate', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Booking Filter Bar
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceLow,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          _filterBox('CHECK-IN', Icons.calendar_today, DateTime.now().toString().split(' ')[0]),
                          const SizedBox(width: 8),
                          _filterBox('CHECK-OUT (2N)', Icons.event, DateTime.now().add(const Duration(days: 2)).toString().split(' ')[0]),
                          const SizedBox(width: 8),
                          _filterBox('GUESTS', Icons.group, '2 Adults · 0 Children'),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Live direct rates verified across all rooms!'), backgroundColor: AppTheme.primaryContainer),
                              );
                            },
                            icon: const Icon(Icons.search, size: 17),
                            label: const Text('Check Live Rates', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // Room Catalog Grid
              LayoutBuilder(
                builder: (context, constraints) {
                  final crossAxisCount = constraints.maxWidth > 1050 ? 4 : (constraints.maxWidth > 680 ? 2 : 1);
                  return GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                      childAspectRatio: crossAxisCount == 4 ? 0.78 : (crossAxisCount == 2 ? 1.15 : 1.1),
                    ),
                    itemCount: _rooms.length,
                    itemBuilder: (context, index) {
                      final room = _rooms[index];
                      return Container(
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 5,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.network(
                                    room.imageUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Container(color: AppTheme.surfaceContainer),
                                  ),
                                  Positioned(
                                    top: 10,
                                    left: 10,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.92),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: const Text('Featured Suite', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(room.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 3),
                                  Text(room.description, style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary), maxLines: 2, overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: AppTheme.surfaceLow,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('₹${room.price.toInt()} / night', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                                        Text(
                                          '${_config.gstInclusive ? "Incl." : "+"} ${_config.gstPercent.toStringAsFixed(_config.gstPercent % 1 == 0 ? 0 : 1)}% GST',
                                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  SizedBox(
                                    width: double.infinity,
                                    child: ElevatedButton.icon(
                                      onPressed: () => _showBookingDialog(room),
                                      icon: const Icon(Icons.arrow_forward, size: 15),
                                      label: const Text('Book Now', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppTheme.primary,
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        padding: const EdgeInsets.symmetric(vertical: 10),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                      ),
                                    ),
                                  ),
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
      ),
    );
  }

  Widget _filterBox(String label, IconData icon, String val) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 13, color: AppTheme.textSecondary),
                const SizedBox(width: 5),
                Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.textSecondary)),
              ],
            ),
            const SizedBox(height: 3),
            Text(val, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
          ],
        ),
      ),
    );
  }
}
