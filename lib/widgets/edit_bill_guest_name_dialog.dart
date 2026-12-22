import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

/// Prompts the user to edit (or reset) the guest name printed on a hotel room
/// checkout bill / GST Tax Invoice without altering the booking guest record or CRM.
/// Returns the updated [Reservation] if saved, or `null` if cancelled or failed.
Future<Reservation?> editAndSaveBillGuestName(
  BuildContext context,
  Reservation initialReservation, {
  bool fetchFresh = true,
  ApiService? apiService,
}) async {
  final api = apiService ?? ApiService();
  final fresh = fetchFresh
      ? await api.getFreshReservation(initialReservation)
      : initialReservation;
  if (!context.mounted) return null;

  final controller = TextEditingController(text: fresh.effectiveInvoiceGuestName);
  String? submittedName;

  try {
    submittedName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: const Icon(Icons.badge_outlined, color: AppTheme.primary, size: 18),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Edit Checkout Bill Holder Name',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Room ${fresh.roomNumber} • #${fresh.reservationNumber} (${fresh.status})',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Booking Guest Name: ${fresh.guestName}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Name Printed on Hotel Checkout Bill / Tax Invoice:',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                minLines: 2,
                maxLines: 4,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: '${fresh.guestName}\nCompany Name / GSTIN (press Enter for next line)',
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(bottom: 18),
                    child: Icon(Icons.person_outline, size: 17),
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Press Enter to add a Company Name or details on the next line. Only updates this hotel room checkout bill & GST Tax Invoice.',
                style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
        actions: [
          if (fresh.invoiceGuestName != null &&
              fresh.invoiceGuestName!.trim().isNotEmpty &&
              fresh.invoiceGuestName!.trim() != fresh.guestName.trim())
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text(
                'Reset to Booking Name',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, controller.text),
            icon: const Icon(Icons.check, size: 15),
            label: const Text('Save Bill Name'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  } finally {
    controller.dispose();
  }

  if (submittedName == null) return null;

  final trimmed = submittedName
      .replaceAll('\r\n', '\n')
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .join('\n');
  final String? normalizedOverride =
      (trimmed.isEmpty || trimmed == fresh.guestName.trim()) ? null : trimmed;

  final ok = await api.updateReservationInvoiceGuestName(
    fresh.id.isNotEmpty ? fresh.id : fresh.reservationNumber,
    normalizedOverride,
  );
  if (!context.mounted) return null;

  if (!ok) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Could not update checkout bill holder name. Please try again.'),
        backgroundColor: AppTheme.errorRed,
      ),
    );
    return null;
  }

  final updated = fresh.copyWith(
    invoiceGuestName: normalizedOverride,
    clearInvoiceGuestName: normalizedOverride == null,
  );
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        'Checkout bill holder updated to "${updated.effectiveInvoiceGuestName}"',
      ),
      backgroundColor: AppTheme.cleanGreen,
    ),
  );
  return updated;
}

/// Prompts the user to edit (or reset to auto-generated) the Bill / Invoice
/// Number printed on a hotel room bill / GST Tax Invoice.
/// Returns the updated [Reservation] if saved, or `null` if cancelled or failed.
Future<Reservation?> editAndSaveBillNumber(
  BuildContext context,
  Reservation initialReservation, {
  bool fetchFresh = true,
  ApiService? apiService,
  String? fallbackAutoInvoiceNumber,
}) async {
  final api = apiService ?? ApiService();
  final fresh = fetchFresh
      ? await api.getFreshReservation(initialReservation)
      : initialReservation;
  if (!context.mounted) return null;

  final existingCustom = (fresh.invoiceNumber ?? '').trim();
  final controller = TextEditingController(
    text: existingCustom.isNotEmpty
        ? existingCustom
        : (fallbackAutoInvoiceNumber ?? ''),
  );
  String? submittedNumber;

  try {
    submittedNumber = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: const Icon(Icons.receipt_long_outlined, color: AppTheme.primary, size: 18),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Edit Hotel Room Bill Number',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Text(
                  'Room ${fresh.roomNumber} • #${fresh.reservationNumber} • ${fresh.effectiveInvoiceGuestName.split('\n').first}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Bill / Invoice Number Printed on Tax Invoice:',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: controller,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (v) => Navigator.pop(ctx, v),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                ),
                decoration: InputDecoration(
                  hintText: 'e.g. VP-INV-0280 or GST/26-27/015',
                  prefixIcon: const Icon(Icons.tag, size: 17),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Leave blank or reset to use the automatic sequential invoice number.',
                style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
        actions: [
          if (existingCustom.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text(
                'Reset to Auto',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, controller.text),
            icon: const Icon(Icons.check, size: 15),
            label: const Text('Save Bill Number'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  } finally {
    controller.dispose();
  }

  if (submittedNumber == null) return null;

  final trimmed = submittedNumber.trim();
  final String? normalizedOverride = trimmed.isEmpty ? null : trimmed;

  final ok = await api.updateReservationInvoiceNumber(
    fresh.id.isNotEmpty ? fresh.id : fresh.reservationNumber,
    normalizedOverride,
  );
  if (!context.mounted) return null;

  if (!ok) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Could not update hotel room bill number. Please try again.'),
        backgroundColor: AppTheme.errorRed,
      ),
    );
    return null;
  }

  final updated = fresh.copyWith(
    invoiceNumber: normalizedOverride,
    clearInvoiceNumber: normalizedOverride == null,
  );
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        normalizedOverride != null
            ? 'Bill number updated to "$normalizedOverride"'
            : 'Bill number reset to auto sequence',
      ),
      backgroundColor: AppTheme.cleanGreen,
    ),
  );
  return updated;
}
