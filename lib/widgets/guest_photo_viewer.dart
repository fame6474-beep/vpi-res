import 'dart:convert';
import 'package:flutter/material.dart';

/// Reusable avatar widget for client profile photos with instant tap-to-enlarge lightbox
class GuestAvatar extends StatelessWidget {
  final String? photoUrl;
  final String guestName;
  final double size;
  final BoxShape shape;
  final BorderRadius? borderRadius;
  final bool canEnlarge;
  final bool canEdit;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;
  final Color? borderColor;

  const GuestAvatar({
    super.key,
    required this.photoUrl,
    required this.guestName,
    this.size = 40,
    this.shape = BoxShape.circle,
    this.borderRadius,
    this.canEnlarge = true,
    this.canEdit = false,
    this.onEdit,
    this.onRemove,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final hasPhoto = photoUrl != null && photoUrl!.trim().isNotEmpty;
    final initial = guestName.trim().isNotEmpty ? guestName.trim()[0].toUpperCase() : 'G';

    Widget imageContent;
    if (hasPhoto) {
      imageContent = _buildImage(photoUrl!);
    } else {
      imageContent = Container(
        color: const Color(0xFF2563EB),
        alignment: Alignment.center,
        child: Text(
          initial,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: size * 0.42,
          ),
        ),
      );
    }

    final effectiveRadius = shape == BoxShape.circle
        ? BorderRadius.circular(size / 2)
        : (borderRadius ?? BorderRadius.circular(8));

    Widget avatarWidget = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: shape == BoxShape.circle ? null : effectiveRadius,
        border: Border.all(
          color: borderColor ?? (hasPhoto ? const Color(0xFF3B82F6) : const Color(0x33CBD5E1)),
          width: hasPhoto ? 1.5 : 1.0,
        ),
        boxShadow: hasPhoto
            ? const [BoxShadow(color: Color(0x1A000000), blurRadius: 4, offset: Offset(0, 1))]
            : null,
      ),
      child: ClipRRect(
        borderRadius: effectiveRadius,
        child: imageContent,
      ),
    );

    if (canEnlarge || (canEdit && onEdit != null)) {
      avatarWidget = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () {
            if (hasPhoto && canEnlarge) {
              showGuestPhotoLightbox(
                context,
                photoUrl: photoUrl!,
                guestName: guestName,
                onEdit: onEdit,
                onRemove: onRemove,
              );
            } else if (canEdit && onEdit != null) {
              onEdit!();
            }
          },
          child: avatarWidget,
        ),
      );
    }

    if (!canEdit || onEdit == null) {
      return avatarWidget;
    }

    // Wrap with edit camera badge
    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatarWidget,
        Positioned(
          right: -2,
          bottom: -2,
          child: GestureDetector(
            onTap: onEdit,
            child: Container(
              padding: EdgeInsets.all(size > 50 ? 5 : 3),
              decoration: BoxDecoration(
                color: const Color(0xFF2563EB),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
              ),
              child: Icon(
                Icons.camera_alt,
                size: size > 50 ? 12 : 9,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }

  static Widget _buildImage(String url) {
    if (url.startsWith('data:image')) {
      try {
        final commaIdx = url.indexOf(',');
        final base64Part = commaIdx != -1 ? url.substring(commaIdx + 1) : url;
        final clean = base64Part.replaceAll('\n', '').replaceAll('\r', '').trim();
        final bytes = base64Decode(clean);
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const Center(
            child: Icon(Icons.person, color: Colors.white70),
          ),
        );
      } catch (_) {
        return const Center(child: Icon(Icons.broken_image, color: Colors.grey));
      }
    } else {
      return Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const Center(
          child: Icon(Icons.person, color: Colors.white70),
        ),
      );
    }
  }
}

/// Opens an enlarged high-resolution lightbox modal with zoom, pan, and edit capabilities
void showGuestPhotoLightbox(
  BuildContext context, {
  required String photoUrl,
  required String guestName,
  VoidCallback? onEdit,
  VoidCallback? onRemove,
}) {
  showDialog(
    context: context,
    barrierColor: const Color(0xCC0B0F19),
    builder: (ctx) {
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Container(
          width: 580,
          constraints: const BoxConstraints(maxHeight: 700),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF334155)),
            boxShadow: const [
              BoxShadow(color: Colors.black54, blurRadius: 30, offset: Offset(0, 10)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFF1E293B))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.account_circle, color: Color(0xFF38BDF8), size: 18),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              guestName.isNotEmpty ? guestName : 'Guest Portrait',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            const Text(
                              'Client Profile Picture • Pinch / Scroll to Zoom & Pan',
                              style: TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
                            ),
                          ],
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Color(0xFF94A3B8), size: 20),
                      onPressed: () => Navigator.pop(ctx),
                      tooltip: 'Close Preview',
                    ),
                  ],
                ),
              ),

              // Enlarged Interactive Image Viewer
              Expanded(
                child: Container(
                  color: const Color(0xFF020617),
                  child: Center(
                    child: InteractiveViewer(
                      panEnabled: true,
                      boundaryMargin: const EdgeInsets.all(20),
                      minScale: 0.5,
                      maxScale: 4.0,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: GuestAvatar._buildImage(photoUrl),
                      ),
                    ),
                  ),
                ),
              ),

              // Footer Action Bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: const BoxDecoration(
                  color: Color(0xFF0F172A),
                  border: Border(top: BorderSide(color: Color(0xFF1E293B))),
                  borderRadius: BorderRadius.only(
                    bottomLeft: Radius.circular(16),
                    bottomRight: Radius.circular(16),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (onRemove != null)
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          onRemove();
                        },
                        icon: const Icon(Icons.delete_outline, size: 15, color: Color(0xFFEF4444)),
                        label: const Text('Remove Photo', style: TextStyle(color: Color(0xFFEF4444), fontSize: 12)),
                      )
                    else
                      const SizedBox.shrink(),
                    Row(
                      children: [
                        if (onEdit != null) ...[
                          ElevatedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              onEdit();
                            },
                            icon: const Icon(Icons.photo_camera, size: 14, color: Colors.white),
                            label: const Text('Change Photo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF94A3B8),
                            side: const BorderSide(color: Color(0xFF334155)),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: const Text('Close', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Dialog presenting both Camera capture and File upload choices
Future<void> showGuestPhotoChoiceDialog(
  BuildContext context, {
  required VoidCallback onCamera,
  required VoidCallback onUpload,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: Colors.white,
      title: const Row(
        children: [
          Icon(Icons.add_a_photo, color: Color(0xFF2563EB), size: 20),
          SizedBox(width: 10),
          Text('Select Photo Source', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        ],
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: () {
                Navigator.pop(ctx);
                onCamera();
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFBFDBFE)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.photo_camera, color: Color(0xFF2563EB), size: 22),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Take Photo with Camera', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF1E3A8A))),
                          SizedBox(height: 2),
                          Text('Directly capture live headshot using webcam', style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_ios, size: 12, color: Color(0xFF2563EB)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: () {
                Navigator.pop(ctx);
                onUpload();
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.folder_open, color: Color(0xFF475569), size: 22),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Upload from Device', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF334155))),
                          SizedBox(height: 2),
                          Text('Select an existing JPG, PNG, WEBP file', style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_ios, size: 12, color: Color(0xFF94A3B8)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
        ),
      ],
    ),
  );
}
