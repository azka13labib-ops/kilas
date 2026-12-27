import 'package:flutter/material.dart';

import '../models/engine_status.dart';
import '../theme/app_colors.dart';

/// Inline checklist card shown on CaptureScreen when required Android permissions are missing.
class PermissionBanner extends StatelessWidget {
  final PermissionStatusInfo permissions;
  final VoidCallback onRequestMicrophone;
  final VoidCallback onRequestNotification;

  const PermissionBanner({
    super.key,
    required this.permissions,
    required this.onRequestMicrophone,
    required this.onRequestNotification,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Izin Diperlukan',
            style: TextStyle(
              color: p.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Aktifkan izin berikut agar buffer audio berjalan di latar belakang.',
            style: TextStyle(color: p.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          _PermissionRow(
            title: 'Mikrofon',
            subtitle: 'Menyimpan audio sementara di RAM',
            granted: permissions.microphone,
            onTap: onRequestMicrophone,
          ),
          const SizedBox(height: 8),
          _PermissionRow(
            title: 'Notifikasi',
            subtitle: 'Tombol simpan cepat saat layar mati',
            granted: permissions.notification,
            onTap: onRequestNotification,
          ),
        ],
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool granted;
  final VoidCallback onTap;

  const _PermissionRow({
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: p.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border, width: 1),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            granted ? Icons.check_circle_outline : Icons.circle_outlined,
            size: 18,
            color: granted ? p.statusGreen : p.textMuted,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(color: p.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          if (!granted)
            TextButton(
              onPressed: onTap,
              style: TextButton.styleFrom(
                foregroundColor: p.interactivePrimary,
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: p.border, width: 1),
                ),
              ),
              child: const Text('Izinkan', style: TextStyle(fontSize: 13)),
            )
          else
            Text(
              'Aktif',
              style: TextStyle(color: p.textMuted, fontSize: 12),
            ),
        ],
      ),
    );
  }
}
