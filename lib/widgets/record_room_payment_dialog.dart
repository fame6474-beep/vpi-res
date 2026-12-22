import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/audit_service.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

/// Opens a dialog allowing staff to either mark the remaining hotel room folio
/// balance as fully PAID or record a PARTIAL payment with payment mode tracking.
/// Returns the updated [Reservation] if saved, or `null` if cancelled/unchanged.
Future<Reservation?> recordRoomPaymentDialog(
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

  final double totalDue = fresh.unpaidBalanceTotal;
  if (totalDue <= 0.01) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('This reservation folio is already fully paid.'),
        backgroundColor: AppTheme.cleanGreen,
      ),
    );
    return fresh;
  }

  final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  String fmtMoney(double v) => v % 1 == 0
      ? currency.format(v)
      : NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2).format(v);

  bool isPartialMode = false;
  String selectedMethod = (fresh.checkoutPaymentMethod != null &&
          fresh.checkoutPaymentMethod!.trim().isNotEmpty &&
          fresh.checkoutPaymentMethod!.trim() != 'Pre-Paid')
      ? fresh.checkoutPaymentMethod!.trim()
      : 'UPI';
  final amountCtrl = TextEditingController(
    text: (totalDue / 2).round().toString(),
  );
  final noteCtrl = TextEditingController();
  bool saving = false;
  String? errorMsg;
  Reservation? savedResult;

  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final parsedAmt = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
          final effectivePayAmt = isPartialMode ? parsedAmt : totalDue;
          final afterBalance = (totalDue - effectivePayAmt).clamp(0.0, totalDue);

          Future<void> submit() async {
            if (saving) return;
            if (isPartialMode) {
              if (parsedAmt <= 0) {
                setDlg(() => errorMsg = 'Enter a valid partial payment amount greater than ₹0.');
                return;
              }
              if (parsedAmt > totalDue + 0.01) {
                setDlg(() => errorMsg = 'Amount cannot exceed remaining balance (${fmtMoney(totalDue)}).');
                return;
              }
            }
            setDlg(() {
              saving = true;
              errorMsg = null;
            });

            final actor = AuthService().currentUser;
            final updated = await api.recordReservationPayment(
              reservation: fresh,
              amount: effectivePayAmt,
              paymentMethod: selectedMethod,
              markFullPaid: !isPartialMode || (totalDue - effectivePayAmt) <= 0.01,
              note: noteCtrl.text.trim(),
              receivedBy: '${actor.name} (${actor.roleCode})',
            );
            if (updated == null) {
              if (!ctx.mounted) return;
              setDlg(() {
                saving = false;
                errorMsg = 'Could not save payment right now. Please try again.';
              });
              return;
            }

            await AuditService().logEvent(
              actor: '${actor.name} (${actor.roleCode})',
              action: updated.isPaid ? 'FOLIO_MARKED_PAID' : 'FOLIO_PARTIAL_PAYMENT',
              category: 'FINANCE',
              entity: 'Room ${fresh.roomNumber} • #${fresh.reservationNumber}',
              desc: updated.isPaid
                  ? 'Marked folio PAID (${fmtMoney(effectivePayAmt)} via $selectedMethod) for ${fresh.guestName}.'
                  : 'Recorded partial payment of ${fmtMoney(effectivePayAmt)} via $selectedMethod (Remaining due: ${fmtMoney(updated.unpaidBalanceTotal)}) for ${fresh.guestName}.',
            );

            savedResult = updated;
            if (ctx.mounted) Navigator.pop(ctx);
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
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: const Icon(Icons.payments_outlined, color: Color(0xFF059669), size: 19),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Receive Payment / Mark Paid',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'Room ${fresh.roomNumber} • #${fresh.reservationNumber} • ${fresh.guestName}',
                        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        children: [
                          _summaryRow('Room Tariff (incl. GST)', fmtMoney(fresh.totalAmount)),
                          if (fresh.extraChargesTotal > 0) ...[
                            const SizedBox(height: 4),
                            _summaryRow('POS / Extra Charges', fmtMoney(fresh.extraChargesTotal)),
                          ],
                          if (fresh.effectivePaidTotal > 0.01) ...[
                            const SizedBox(height: 4),
                            _summaryRow(
                              'Already Received',
                              '- ${fmtMoney(fresh.effectivePaidTotal)}',
                              valueColor: const Color(0xFF059669),
                            ),
                          ],
                          const Divider(height: 14),
                          _summaryRow(
                            'Remaining Balance Due',
                            fmtMoney(totalDue),
                            isBold: true,
                            valueColor: const Color(0xFFB45309),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Payment Mode Toggle: Full vs Partial
                    const Text(
                      'Payment Type:',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: Center(
                              child: Text(
                                'Mark Full Paid (${fmtMoney(totalDue)})',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: !isPartialMode ? Colors.white : AppTheme.textPrimary,
                                ),
                              ),
                            ),
                            selected: !isPartialMode,
                            selectedColor: const Color(0xFF059669),
                            onSelected: saving
                                ? null
                                : (_) => setDlg(() {
                                      isPartialMode = false;
                                      errorMsg = null;
                                    }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: Center(
                              child: Text(
                                'Pay Partial Amount',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: isPartialMode ? Colors.white : AppTheme.textPrimary,
                                ),
                              ),
                            ),
                            selected: isPartialMode,
                            selectedColor: const Color(0xFF0284C7),
                            onSelected: saving
                                ? null
                                : (_) => setDlg(() {
                                      isPartialMode = true;
                                      errorMsg = null;
                                    }),
                          ),
                        ),
                      ],
                    ),

                    if (isPartialMode) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Partial Amount Received (₹):',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: amountCtrl,
                        enabled: !saving,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                        decoration: InputDecoration(
                          prefixText: '₹ ',
                          hintText: 'Enter amount (max ${fmtMoney(totalDue)})',
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onChanged: (_) => setDlg(() => errorMsg = null),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final pct in [0.25, 0.50, 0.75])
                            ActionChip(
                              label: Text(
                                '${(pct * 100).round()}% (${fmtMoney((totalDue * pct).roundToDouble())})',
                                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
                              ),
                              onPressed: saving
                                  ? null
                                  : () => setDlg(() {
                                        amountCtrl.text = (totalDue * pct).round().toString();
                                        errorMsg = null;
                                      }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Balance Remaining After Payment: ${fmtMoney(afterBalance)}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0369A1),
                        ),
                      ),
                    ],

                    const SizedBox(height: 12),
                    const Text(
                      'Mode of Payment:',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: ['UPI', 'Cash', 'Card', 'Bank Transfer'].map((m) {
                        final sel = selectedMethod == m;
                        return ChoiceChip(
                          label: Text(
                            m,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: sel ? Colors.white : AppTheme.textPrimary,
                            ),
                          ),
                          selected: sel,
                          selectedColor: AppTheme.primaryContainer,
                          onSelected: saving ? null : (_) => setDlg(() => selectedMethod = m),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      enabled: !saving,
                      style: const TextStyle(fontSize: 11.5),
                      decoration: InputDecoration(
                        labelText: 'Reference / Receipt Note (Optional)',
                        hintText: 'e.g. GPay ref 4189... / Advance collected at desk',
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),

                    if (fresh.paymentHistory.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Previous Payments Recorded:',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.textSecondary),
                      ),
                      const SizedBox(height: 4),
                      ...fresh.paymentHistory.map((p) {
                        final amt = (p['amount'] as num?)?.toDouble() ?? 0.0;
                        final method = (p['method'] ?? 'Cash').toString();
                        final rawDate = (p['date'] ?? '').toString();
                        final parsedDt = DateTime.tryParse(rawDate);
                        final dateStr = parsedDt != null
                            ? DateFormat('dd MMM, hh:mm a').format(parsedDt.toLocal())
                            : rawDate;
                        return Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '• ${fmtMoney(amt)} via $method${dateStr.isNotEmpty ? ' ($dateStr)' : ''}',
                            style: const TextStyle(fontSize: 10.5, color: Color(0xFF047857)),
                          ),
                        );
                      }),
                    ],

                    if (errorMsg != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        errorMsg!,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.errorRed,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                onPressed: saving ? null : submit,
                icon: Icon(saving ? Icons.hourglass_top : Icons.check_circle_outline, size: 16),
                label: Text(
                  saving
                      ? 'Saving...'
                      : (isPartialMode
                          ? 'Record Partial (${fmtMoney(effectivePayAmt)})'
                          : 'Mark Paid (${fmtMoney(totalDue)})'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isPartialMode ? const Color(0xFF0284C7) : const Color(0xFF059669),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  } finally {
    amountCtrl.dispose();
    noteCtrl.dispose();
  }

  if (savedResult != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          savedResult!.isPaid
              ? 'Payment marked PAID for #${savedResult!.reservationNumber}!'
              : 'Partial payment recorded • Remaining balance: ${fmtMoney(savedResult!.unpaidBalanceTotal)}',
        ),
        backgroundColor: AppTheme.cleanGreen,
      ),
    );
  }
  return savedResult;
}

Widget _summaryRow(
  String label,
  String value, {
  bool isBold = false,
  Color? valueColor,
}) {
  return Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: TextStyle(
          fontSize: isBold ? 12 : 11,
          fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
          color: AppTheme.textPrimary,
        ),
      ),
      Text(
        value,
        style: TextStyle(
          fontSize: isBold ? 13 : 11.5,
          fontWeight: isBold ? FontWeight.w800 : FontWeight.w700,
          color: valueColor ?? AppTheme.textPrimary,
        ),
      ),
    ],
  );
}
