import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/config_service.dart';
import '../services/ota_booking_import_service.dart';
import '../theme/app_theme.dart';

/// Opens the Agoda Booking & iCal Sync modal allowing hotel staff to fetch
/// bookings from Agoda iCal (.ics) URLs or upload an exported Agoda .ics / .csv
/// file directly into the live Calendar & Front Desk.
Future<void> showAgodaSyncDialog(
  BuildContext context, {
  VoidCallback? onImported,
  String? initialIcalUrl,
}) async {
  final api = ApiService();
  final cfg = ConfigService();
  final rooms = cfg.rooms.isNotEmpty ? cfg.rooms : await api.getRooms();
  final agodaChannel = cfg.channels.where((c) => c.code.toUpperCase() == 'AGODA').firstOrNull;

  final mappedRoomFeeds = <({Room room, String url})>[];
  for (final rm in rooms) {
    final directIcal = (rm.otaMappings['agodaIcal'] ?? '').trim();
    final idOrUrl = (rm.otaMappings['agoda'] ?? '').trim();
    final feedUrl = directIcal.isNotEmpty
        ? directIcal
        : (idOrUrl.startsWith('http') ? idOrUrl : '');
    if (feedUrl.isNotEmpty) {
      mappedRoomFeeds.add((room: rm, url: feedUrl));
    }
  }

  final urlCtrl = TextEditingController(
    text: (initialIcalUrl ?? '').trim().isNotEmpty
        ? initialIcalUrl!.trim()
        : (mappedRoomFeeds.isNotEmpty
            ? mappedRoomFeeds.first.url
            : (agodaChannel?.icalImportUrl ?? '')),
  );
  String? selectedRoomNum = mappedRoomFeeds.isNotEmpty
      ? mappedRoomFeeds.first.room.roomNumber
      : (rooms.isNotEmpty ? rooms.first.roomNumber : null);

  List<ImportedOtaBooking> preview = [];
  bool busy = false;
  String? errorMsg;
  String? statusMsg;

  if (!context.mounted) {
    urlCtrl.dispose();
    return;
  }

  try {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          Future<void> fetchFromUrl() async {
            final url = urlCtrl.text.trim();
            if (url.isEmpty) {
              setDlg(() {
                errorMsg = 'Paste an Agoda iCal (.ics) link or upload a file below.';
                statusMsg = null;
              });
              return;
            }
            setDlg(() {
              busy = true;
              errorMsg = null;
              statusMsg = null;
            });
            final res = await OtaBookingImportService.fetchIcalText(url);
            if (!ctx.mounted) return;
            if (!res.ok || res.ics == null) {
              setDlg(() {
                busy = false;
                errorMsg = res.error ?? 'Could not fetch Agoda iCal feed.';
              });
              return;
            }
            final parsed = OtaBookingImportService.parseIcalEvents(
              res.ics!,
              rooms: rooms,
              assignedRoomNumber: selectedRoomNum,
            );
            setDlg(() {
              busy = false;
              preview = parsed;
              statusMsg = parsed.isEmpty
                  ? 'Connected to Agoda feed, but no upcoming VEVENT bookings were found.'
                  : 'Found ${parsed.length} Agoda booking(s) in feed. Review below and click Import.';
            });
          }

          Future<void> syncAllMappedRooms() async {
            if (mappedRoomFeeds.isEmpty) return;
            setDlg(() {
              busy = true;
              errorMsg = null;
              statusMsg = null;
            });
            final collected = <ImportedOtaBooking>[];
            final errs = <String>[];
            for (final entry in mappedRoomFeeds) {
              final res = await OtaBookingImportService.fetchIcalText(entry.url);
              if (res.ok && res.ics != null) {
                collected.addAll(
                  OtaBookingImportService.parseIcalEvents(
                    res.ics!,
                    rooms: rooms,
                    assignedRoomNumber: entry.room.roomNumber,
                  ),
                );
              } else {
                errs.add('Room ${entry.room.roomNumber}: ${res.error}');
              }
            }
            if (!ctx.mounted) return;
            setDlg(() {
              busy = false;
              preview = collected;
              errorMsg = errs.isNotEmpty ? errs.join('\n') : null;
              statusMsg = collected.isNotEmpty
                  ? 'Found ${collected.length} booking(s) across ${mappedRoomFeeds.length} mapped room feed(s).'
                  : (errs.isEmpty ? 'No bookings found in mapped Agoda room feeds.' : null);
            });
          }

          Future<void> pickFile() async {
            final f = await FilePicker.pickFile(
              type: FileType.custom,
              allowedExtensions: ['ics', 'csv', 'txt'],
            );
            if (f == null || !ctx.mounted) return;
            setDlg(() {
              busy = true;
              errorMsg = null;
              statusMsg = null;
            });
            try {
              final bytes = await f.readAsBytes();
              final text = utf8.decode(bytes, allowMalformed: true);
              final lower = f.name.toLowerCase();
              final parsed = (lower.endsWith('.ics') || text.contains('BEGIN:VCALENDAR'))
                  ? OtaBookingImportService.parseIcalEvents(
                      text,
                      rooms: rooms,
                      assignedRoomNumber: selectedRoomNum,
                    )
                  : OtaBookingImportService.parseAgodaCsv(
                      text,
                      rooms: rooms,
                      assignedRoomNumber: selectedRoomNum,
                    );
              if (!ctx.mounted) return;
              setDlg(() {
                busy = false;
                preview = parsed;
                if (parsed.isEmpty) {
                  errorMsg = 'No valid bookings were found in "${f.name}". Make sure it is an Agoda .ics calendar file or YCS bookings .csv.';
                } else {
                  statusMsg = 'Parsed ${parsed.length} Agoda booking(s) from "${f.name}".';
                }
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setDlg(() {
                busy = false;
                errorMsg = 'Could not read file: $e';
              });
            }
          }

          Future<void> commitImport() async {
            if (preview.isEmpty || busy) return;
            setDlg(() {
              busy = true;
              errorMsg = null;
            });
            final result = await OtaBookingImportService.importBookings(
              preview,
              apiService: api,
            );
            if (!ctx.mounted) return;
            setDlg(() {
              busy = false;
              statusMsg =
                  'Imported ${result.importedCount} new booking(s) • Skipped ${result.skippedDuplicates} duplicate(s)'
                  '${result.cancelledCount > 0 ? ' • Cancelled ${result.cancelledCount}' : ''}'
                  '${result.failedCount > 0 ? ' • ${result.failedCount} could not be placed' : ''}';
              if (result.importedCount > 0 || result.cancelledCount > 0) {
                preview = [];
              }
            });
            onImported?.call();
          }

          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFED7AA)),
                  ),
                  child: const Icon(Icons.travel_explore, color: AppTheme.channelAgoda, size: 19),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sync Agoda Bookings to Calendar',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'Import via Agoda YCS iCal (.ics) feed or exported bookings CSV',
                        style: TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: 'Close',
                ),
              ],
            ),
            content: SizedBox(
              width: 580,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Text(
                        'In Agoda YCS: copy your room’s Export Calendar (.ics) link or download your Bookings CSV/iCal file. Duplicates are skipped automatically.',
                        style: TextStyle(fontSize: 11.5, color: Color(0xFF334155)),
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (mappedRoomFeeds.isNotEmpty) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${mappedRoomFeeds.length} room(s) have saved Agoda iCal URLs:',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                          ElevatedButton.icon(
                            onPressed: busy ? null : syncAllMappedRooms,
                            icon: const Icon(Icons.sync, size: 14),
                            label: const Text('Fetch All Mapped Rooms', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.channelAgoda,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],

                    const Text(
                      'Option 1: Agoda iCal (.ics) Link',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: urlCtrl,
                            style: const TextStyle(fontSize: 12),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'https://ycs.agoda.com/.../calendar.ics',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 125,
                          child: DropdownButtonFormField<String>(
                            initialValue: rooms.any((r) => r.roomNumber == selectedRoomNum)
                                ? selectedRoomNum
                                : null,
                            isDense: true,
                            decoration: InputDecoration(
                              labelText: 'Target Room',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                            ),
                            items: rooms
                                .map((r) => DropdownMenuItem(
                                      value: r.roomNumber,
                                      child: Text('Rm ${r.roomNumber}', style: const TextStyle(fontSize: 12)),
                                    ))
                                .toList(),
                            onChanged: (v) => setDlg(() => selectedRoomNum = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: busy ? null : fetchFromUrl,
                          icon: const Icon(Icons.cloud_download_outlined, size: 15),
                          label: const Text('Fetch Feed & Preview', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: busy ? null : pickFile,
                          icon: const Icon(Icons.upload_file, size: 15, color: Color(0xFF0F766E)),
                          label: const Text(
                            'Option 2: Upload .ics / .csv File',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF0F766E)),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFF99F6E4)),
                            backgroundColor: const Color(0xFFF0FDFA),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          ),
                        ),
                      ],
                    ),

                    if (busy) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                    ],
                    if (errorMsg != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Text(errorMsg!, style: const TextStyle(fontSize: 11.5, color: Color(0xFF991B1B))),
                      ),
                    ],
                    if (statusMsg != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFBBF7D0)),
                        ),
                        child: Text(statusMsg!, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF166534))),
                      ),
                    ],

                    if (preview.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Bookings Ready to Sync (${preview.length})',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 210),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: preview.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final b = preview[i];
                            return ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                radius: 14,
                                backgroundColor: b.status == 'CANCELLED'
                                    ? const Color(0xFFFEE2E2)
                                    : const Color(0xFFFFF7ED),
                                child: Text(
                                  b.roomNumber,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: b.status == 'CANCELLED'
                                        ? const Color(0xFFDC2626)
                                        : AppTheme.channelAgoda,
                                  ),
                                ),
                              ),
                              title: Text(
                                '${b.guestName} • ${b.checkInDate} → ${b.checkOutDate} (${b.nights}N)',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                'Ref: ${b.externalId} • ₹${b.totalAmount.toStringAsFixed(0)} • ${b.status}',
                                style: const TextStyle(fontSize: 10.5),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
              if (preview.isNotEmpty)
                ElevatedButton.icon(
                  onPressed: busy ? null : commitImport,
                  icon: const Icon(Icons.event_available, size: 16),
                  label: Text(
                    'Import ${preview.length} to Calendar',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.cleanGreen,
                    foregroundColor: Colors.white,
                  ),
                ),
            ],
          );
        },
      ),
    );
  } finally {
    urlCtrl.dispose();
  }
}
