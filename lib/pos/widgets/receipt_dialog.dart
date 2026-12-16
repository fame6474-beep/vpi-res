import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/models.dart';
import '../services/pdf_export_service.dart';
import '../state/pos_store.dart';

class ReceiptPreviewDialog extends StatefulWidget {
  final BillOrder order;

  const ReceiptPreviewDialog({super.key, required this.order});

  static Future<void> show(BuildContext context, BillOrder order) {
    return showDialog(
      context: context,
      builder: (_) => ReceiptPreviewDialog(order: order),
    );
  }

  static Future<void> showShareDialog(
    BuildContext context,
    BillOrder order, {
    required StoreProfile profile,
    required bool isSms,
  }) async {
    final targetCtrl = TextEditingController(
      text: isSms ? order.guestPhone : '',
    );
    final shareText =
        PdfExportService.buildReceiptShareText(order, profile: profile);
    try {
      await showDialog(
        context: context,
        builder: (dCtx) => AlertDialog(
          title: Text(
            isSms
                ? 'Share Receipt via SMS • ${order.id}'
                : 'Share Receipt via Email • ${order.id}',
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: targetCtrl,
                  keyboardType: isSms
                      ? TextInputType.phone
                      : TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: isSms
                        ? 'Guest Mobile Number (optional)'
                        : 'Guest Email Address (optional)',
                    hintText: isSms ? '+91 98...' : 'guest@example.com',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  constraints: const BoxConstraints(maxHeight: 200),
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      shareText,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: Color(0xFF111827),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: shareText));
                if (dCtx.mounted) Navigator.pop(dCtx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          'Receipt ${order.id} copied to clipboard cleanly.'),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.copy, size: 17),
              label: const Text('Copy Text'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFC62828),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final target = targetCtrl.text.trim();
                await Clipboard.setData(ClipboardData(text: shareText));
                if (isSms) {
                  PdfExportService.shareReceiptBySms(
                    order,
                    profile: profile,
                    phone: target,
                  );
                } else {
                  PdfExportService.shareReceiptByEmail(
                    order,
                    profile: profile,
                    recipientEmail: target,
                  );
                }
                if (dCtx.mounted) Navigator.pop(dCtx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isSms
                            ? 'Opened SMS share & copied ${order.id} receipt text.'
                            : 'Opened Email draft & copied ${order.id} receipt text.',
                      ),
                    ),
                  );
                }
              },
              icon: Icon(isSms ? Icons.sms_outlined : Icons.email_outlined,
                  size: 17),
              label: Text(isSms ? 'Send SMS' : 'Open Email App'),
            ),
          ],
        ),
      );
    } finally {
      targetCtrl.dispose();
    }
  }

  static Future<bool> confirmCancelBill(
    BuildContext context,
    POSStore store,
    BillOrder order,
  ) async {
    final reasonCtrl = TextEditingController();
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.cancel_outlined, color: Color(0xFFC62828), size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Cancel Bill ${order.id}?',
                overflow: TextOverflow.ellipsis,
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
              Text(
                'This marks ${order.id} (${order.tableNumber} • ₹${order.total.toStringAsFixed(2)}) as CANCELLED while keeping its permanent record in history.',
                style: const TextStyle(fontSize: 14, color: Color(0xFF1F2937)),
              ),
              const SizedBox(height: 6),
              const Text(
                '• Restores inventory stock & reverses any Room Charge folio\n• Excludes cancelled amount from revenue totals',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF4B5563)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  'Wrong Entry',
                  'Customer Cancelled',
                  'Duplicate Bill',
                  'Item Unavailable',
                ].map((tag) {
                  return ActionChip(
                    label: Text(tag, style: const TextStyle(fontSize: 12)),
                    onPressed: () => reasonCtrl.text = tag,
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Cancellation Reason (Optional)',
                  hintText: 'e.g. Wrong entry / customer changed order',
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Bill'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFC62828),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.block, size: 18),
            label: const Text('Mark Cancelled'),
          ),
        ],
      ),
    );

      if (confirmed == true) {
        await store.cancelBill(order.id, reason: reasonCtrl.text.trim());
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Bill ${order.id} marked as CANCELLED (retained in history).'),
              backgroundColor: const Color(0xFFB45309),
            ),
          );
        }
        return true;
      }
      return false;
    } finally {
      reasonCtrl.dispose();
    }
  }

  @override
  State<ReceiptPreviewDialog> createState() => _ReceiptPreviewDialogState();
}

class _ReceiptPreviewDialogState extends State<ReceiptPreviewDialog> {
  bool _editItemsMode = false;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final profile = store.storeProfile;
    final matching = store.orders.where((o) => o.id == widget.order.id);
    final liveOrder = matching.isNotEmpty ? matching.first : widget.order;
    final canEditOpen = liveOrder.isOpen &&
        ((store.currentUser?.role.canCancelOrders ?? false) ||
            (store.currentUser?.role.canTakeOrders ?? false));

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.5),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Row(
                      children: [
                        const Icon(Icons.receipt_long,
                            color: Color(0xFFC62828), size: 24),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Receipt • ${liveOrder.id}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (canEditOpen)
                        TextButton.icon(
                          onPressed: () =>
                              setState(() => _editItemsMode = !_editItemsMode),
                          icon: Icon(
                            _editItemsMode ? Icons.receipt : Icons.edit_note,
                            size: 18,
                            color: const Color(0xFFC62828),
                          ),
                          label: Text(
                            _editItemsMode ? 'View Slip' : 'Edit Items',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFC62828),
                            ),
                          ),
                        ),
                      IconButton(
                        icon: const Icon(Icons.close,
                            color: Color(0xFF111827), size: 24),
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),

              Flexible(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                  ),
                  child: SingleChildScrollView(
                    child: _editItemsMode && canEditOpen
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Padding(
                                padding: EdgeInsets.all(6),
                                child: Text(
                                  'Edit quantity or void item (emits ADD/CANCEL delta KOT/BOT & adjusts stock):',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF111827),
                                  ),
                                ),
                              ),
                              ...List.generate(liveOrder.items.length, (idx) {
                                final item = liveOrder.items[idx];
                                final name = item['name']?.toString() ?? 'Item';
                                final qty =
                                    (item['quantity'] as num?)?.toInt() ?? 1;
                                final price =
                                    (item['price'] as num?)?.toDouble() ?? 0.0;
                                return Card(
                                  color: Colors.white,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14,
                                                ),
                                              ),
                                              Text(
                                                '₹${price.toStringAsFixed(0)} x $qty = ₹${(price * qty).toStringAsFixed(2)}',
                                                style: const TextStyle(
                                                    fontSize: 12,
                                                    color: Color(0xFF475569)),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: qty <= 1
                                              ? 'Remove item & emit CANCEL delta'
                                              : 'Decrease qty & emit CANCEL delta',
                                          icon: const Icon(
                                              Icons.remove_circle_outline,
                                              color: Color(0xFFC2410C)),
                                          onPressed: () async {
                                            final wasLast =
                                                liveOrder.items.length == 1 &&
                                                    qty <= 1;
                                            final ok = await store
                                                .editOpenBillItemQuantity(
                                              orderId: liveOrder.id,
                                              itemIndex: idx,
                                              newQuantity: qty - 1,
                                              reason: qty <= 1
                                                  ? 'Removed at Counter'
                                                  : 'Qty Reduced at Counter',
                                            );
                                            if (wasLast && ok && context.mounted) {
                                              Navigator.pop(context);
                                            }
                                          },
                                        ),
                                        Text('$qty',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 15)),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: 'Increase qty & emit ADD delta',
                                          icon: const Icon(
                                              Icons.add_circle_outline,
                                              color: Color(0xFF15803D)),
                                          onPressed: () async {
                                            await store.editOpenBillItemQuantity(
                                              orderId: liveOrder.id,
                                              itemIndex: idx,
                                              newQuantity: qty + 1,
                                              reason: 'Extra Qty Added',
                                            );
                                          },
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: 'Void Item with Reason',
                                          icon: const Icon(Icons.delete_forever,
                                              color: Color(0xFFC62828)),
                                          onPressed: () async {
                                            final reasonCtrl =
                                                TextEditingController();
                                            final String? confirm;
                                            try {
                                              confirm =
                                                  await showDialog<String>(
                                                context: context,
                                                builder: (dCtx) => AlertDialog(
                                                  title: Text('Void $name?'),
                                                  content: TextField(
                                                    controller: reasonCtrl,
                                                    decoration:
                                                        const InputDecoration(
                                                      labelText:
                                                          'Void Reason (Required)',
                                                      hintText:
                                                          'e.g. Guest changed mind, Wrong punch',
                                                    ),
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                      onPressed: () =>
                                                          Navigator.pop(dCtx),
                                                      child: const Text('Cancel'),
                                                    ),
                                                    ElevatedButton(
                                                      onPressed: () {
                                                        if (reasonCtrl.text
                                                            .trim()
                                                            .isEmpty) {
                                                          return;
                                                        }
                                                        Navigator.pop(
                                                            dCtx,
                                                            reasonCtrl.text
                                                                .trim());
                                                      },
                                                      child: const Text(
                                                          'Void & Send CANCEL Slip'),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            } finally {
                                              reasonCtrl.dispose();
                                            }
                                            if (confirm == null) return;
                                            final wasLast =
                                                liveOrder.items.length == 1;
                                            await store.editOpenBillItemQuantity(
                                              orderId: liveOrder.id,
                                              itemIndex: idx,
                                              newQuantity: 0,
                                              reason: confirm,
                                            );
                                            if (wasLast && context.mounted) {
                                              Navigator.pop(context);
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                              Padding(
                                padding: const EdgeInsets.all(8),
                                child: Text(
                                  'Updated Total: ₹${liveOrder.total.toStringAsFixed(2)}',
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFFC62828),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ThermalReceiptPaper(order: liveOrder, profile: profile),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Action Buttons: Cancel (when active) + Print + Save PDF
              Row(
                children: [
                  if (!liveOrder.isCancelled) ...[
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFC62828),
                        side: const BorderSide(
                            color: Color(0xFFC62828), width: 1.5),
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(
                            vertical: 12, horizontal: 12),
                      ),
                      onPressed: () => ReceiptPreviewDialog.confirmCancelBill(
                        context,
                        store,
                        liveOrder,
                      ),
                      icon: const Icon(Icons.block, size: 18),
                      label: const Text('Cancel Bill',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 8),
                  ],
                  IconButton(
                    tooltip: 'Share via Email',
                    icon: const Icon(Icons.email_outlined, size: 21),
                    onPressed: () => ReceiptPreviewDialog.showShareDialog(
                      context,
                      liveOrder,
                      profile: profile,
                      isSms: false,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Share via SMS',
                    icon: const Icon(Icons.sms_outlined, size: 21),
                    onPressed: () => ReceiptPreviewDialog.showShareDialog(
                      context,
                      liveOrder,
                      profile: profile,
                      isSms: true,
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFC62828),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(
                          vertical: 12, horizontal: 14),
                    ),
                    onPressed: () async {
                      await store.incrementReprintCount(liveOrder.id);
                      await PdfExportService.printReceipt(
                        liveOrder,
                        profile: profile,
                      );
                    },
                    icon: const Icon(Icons.print, size: 19),
                    label: Text(
                      liveOrder.reprintCount > 0
                          ? 'Reprint (${liveOrder.reprintCount})'
                          : 'Print',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFFC107),
                        foregroundColor: const Color(0xFF111827),
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () async {
                        await PdfExportService.downloadReceiptPdf(
                          liveOrder,
                          profile: profile,
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content:
                                  Text('Saved PDF Receipt for ${liveOrder.id}!'),
                              backgroundColor: Colors.green[700],
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.download, size: 19),
                      label: const Text('Save PDF',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ThermalReceiptPaper extends StatelessWidget {
  final BillOrder order;
  final StoreProfile profile;

  const ThermalReceiptPaper({
    super.key,
    required this.order,
    required this.profile,
  });

  @override
  Widget build(BuildContext context) {
    final dateStr = DateFormat('dd-MM-yyyy hh:mm a').format(order.createdAt);
    final resolved = PdfExportService.resolveStoreProfile(profile);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFAFAFA),
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Colors.black45,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: DefaultTextStyle(
        style: const TextStyle(
          color: Color(0xFF0F172A),
          fontFamily: 'monospace',
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              resolved.hotelName.toUpperCase(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Colors.black,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '${resolved.address}\nTel: ${resolved.phone}\nGSTIN: ${resolved.gstin} • FL3 Lic: ${resolved.licenseNo}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0xFF111827),
              ),
            ),
            const _DashedDivider(),
            if (order.isCancelled) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  border: Border.all(color: const Color(0xFFC62828)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(
                  children: [
                    const Text(
                      'CANCELLED BILL (RETAINED RECORD)',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                        color: Color(0xFFB91C1C),
                      ),
                    ),
                    if (order.cancelReason.isNotEmpty || order.cancelledBy.isNotEmpty)
                      Text(
                        '${order.cancelledBy.isNotEmpty ? 'By ${order.cancelledBy}' : ''}'
                        '${order.cancelReason.isNotEmpty ? ' • ${order.cancelReason}' : ''}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF991B1B),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            Text(
              order.isCancelled
                  ? 'VOIDED / CANCELLED INVOICE'
                  : (order.isOpen
                      ? 'PROVISIONAL RUNNING TABLE BILL'
                      : 'TAX INVOICE / CUSTOMER RECEIPT${order.reprintCount > 0 ? ' (COPY #${order.reprintCount})' : ''}'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: order.isCancelled ? const Color(0xFFB91C1C) : Colors.black,
              ),
            ),
            const _DashedDivider(),
            _metaRow('Bill No:', order.id, boldValue: true),
            _metaRow('Table/Room:', order.tableNumber, boldValue: true),
            _metaRow('Date:', dateStr),
            if (order.guestName.isNotEmpty &&
                !(context.read<POSStore>().hideRoomOccupantName &&
                    (order.roomNumber.isNotEmpty ||
                        order.tableNumber.toLowerCase().startsWith('room'))))
              _metaRow(
                'Guest:',
                '${order.guestName}${order.guestPhone.isNotEmpty ? ' (${order.guestPhone})' : ''}',
              ),
            const _DashedDivider(),
            const Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text('Item',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 32,
                  child: Text('Qty',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 48,
                  child: Text('Rate',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 62,
                  child: Text('Amt',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const Divider(color: Colors.black54, height: 8),
            ...order.items.map((item) {
              final name = item['name']?.toString() ?? 'Item';
              final note = item['note']?.toString() ?? '';
              final qty = (item['quantity'] as num?)?.toInt() ?? 1;
              final price = (item['price'] as num?)?.toDouble() ?? 0.0;
              final amt = price * qty;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: Text(name)),
                        SizedBox(
                          width: 32,
                          child: Text('$qty', textAlign: TextAlign.center),
                        ),
                        SizedBox(
                          width: 48,
                          child: Text(price.toStringAsFixed(0),
                              textAlign: TextAlign.right),
                        ),
                        SizedBox(
                          width: 62,
                          child: Text(amt.toStringAsFixed(2),
                              textAlign: TextAlign.right),
                        ),
                      ],
                    ),
                    if (note.isNotEmpty)
                      Text('  Note: $note',
                          style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFF1F2937))),
                  ],
                ),
              );
            }),
            const _DashedDivider(),
            _amountRow('Subtotal', order.subtotal),
            if (order.alcoholSubtotal > 0)
              _amountRow(
                profile.liquorTaxPercent > 0
                    ? 'Bar Liquor (${profile.liquorTaxLabel})'
                    : 'Liquor / Alcohol (No GST)',
                order.alcoholSubtotal,
              ),
            if (order.couponDiscount > 0 || order.adHocDiscount > 0) ...[
              if (order.couponDiscount > 0)
                _amountRow(
                  'Coupon${order.couponCode.isNotEmpty ? ' (${order.couponCode})' : ''}',
                  -order.couponDiscount,
                ),
              if (order.adHocDiscount > 0)
                _amountRow(
                  'Manager Discount${order.discountReason.isNotEmpty ? ' (${order.discountReason})' : ''}',
                  -order.adHocDiscount,
                ),
            ] else if (order.discount > 0) ...[
              _amountRow(
                'Discount${order.couponCode.isNotEmpty ? ' (${order.couponCode})' : ''}',
                -order.discount,
              ),
              if (order.discountReason.isNotEmpty)
                _metaRow('Discount Reason:', order.discountReason),
            ],
            _amountRow('Food & Mixers CGST (2.5%)', order.cgst),
            _amountRow('Food & Mixers SGST (2.5%)', order.sgst),
            if (order.liquorTax > 0)
              _amountRow(
                '${profile.liquorTaxLabel} (${profile.liquorTaxPercent.toStringAsFixed(1)}%)',
                order.liquorTax,
              ),
            if (order.serviceCharge > 0)
              _amountRow('Service Charge (5%)', order.serviceCharge),
            if (order.roundOff.abs() > 0.001)
              _amountRow('Round-Off', order.roundOff),
            const Divider(color: Colors.black87, height: 10),
            _amountRow('GRAND TOTAL', order.total, isGrand: true),
            if (order.refundedAmount > 0)
              _amountRow('Refunded', -order.refundedAmount),
            const _DashedDivider(),
            _metaRow(
              'Status / Payment:',
              order.isCancelled ? 'CANCELLED (${order.paymentMethod})' : order.paymentMethod,
              boldValue: true,
            ),
            if (order.cashTendered > 0)
              _metaRow(
                'Cash Received / Change:',
                '₹${order.cashTendered.toStringAsFixed(0)} / ₹${order.changeDue.toStringAsFixed(2)}',
              ),
            if (order.splitSummary.isNotEmpty &&
                order.splitSummary != 'Full Bill')
              _metaRow('Split:', order.splitSummary),
            const SizedBox(height: 12),
            Text(
              '${profile.receiptFooter}\n${profile.tagline}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metaRow(String label, String value, {bool boldValue = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF1F2937),
              fontWeight: FontWeight.w600,
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: const Color(0xFF0F172A),
                fontWeight: boldValue ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _amountRow(String label, double amount, {bool isGrand = false}) {
    final sign = amount < 0 ? '-' : '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: isGrand ? 15 : 12,
              color: const Color(0xFF0F172A),
              fontWeight: isGrand ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
          Text(
            '$sign₹${amount.abs().toStringAsFixed(2)}',
            style: TextStyle(
              fontSize: isGrand ? 15 : 12,
              color: const Color(0xFF0F172A),
              fontWeight: isGrand ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedDivider extends StatelessWidget {
  const _DashedDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final dashCount = (constraints.maxWidth / 7).floor();
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(
              dashCount,
              (_) => const SizedBox(
                width: 4,
                height: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Colors.black54),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
