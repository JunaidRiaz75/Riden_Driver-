import 'dart:convert';
import 'package:riden_driver_app/utils/tablet_layout.dart';

import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

/// Record Check Certificate — the driver's authorisation, live from
/// GET /drivers/authorisation-certificate. Unlike waybills this is
/// available at ALL times (online or offline), so the driver can present
/// it like a taxi driver authorisation whenever asked. The View button
/// opens the registered PDF by its permanent URL.
class RecordCheckSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;

  const RecordCheckSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
  });

  @override
  State<RecordCheckSheet> createState() => _RecordCheckSheetState();
}

class _RecordCheckSheetState extends State<RecordCheckSheet> {
  bool _loading = true;
  Map<String, dynamic>? _cert;
  String? _notice;

  static String get _root => ApiConstants.baseUrl.replaceAll('/auth', '');

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final token = Get.find<AuthController>().token.value;
      final res = await http.get(
        Uri.parse('$_root/drivers/authorisation-certificate'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));
      if (!mounted) return;
      if (res.statusCode == 200) {
        setState(() {
          _cert = json.decode(res.body) as Map<String, dynamic>;
          _loading = false;
        });
        return;
      }
      setState(() {
        _notice = res.statusCode == 404
            ? 'Your record check certificate has not been issued yet. '
                'It is issued by Riden operations once your criminal '
                'record and driving record checks are complete.'
            : 'Could not load your certificate right now.';
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _notice = 'Could not load your certificate right now.';
        _loading = false;
      });
    }
  }

  Future<void> _openPdf() async {
    final url = _cert?['download_url'];
    if (url == null) return;
    final full = url.toString().startsWith('http')
        ? url.toString()
        : '$_root$url';
    try {
      await launchUrl(Uri.parse(full), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  String _fmtVehicles() {
    final vs = (_cert?['vehicles'] as List?) ?? const [];
    if (vs.isEmpty) return '—';
    return vs.map((v) => v.toString()).join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30.h,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: widget.onBackPressed,
            ),
          ),
        ),

        // Bottom Sheet
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(
                    radius: 30,
                    onlyTop: true,
                    lightMode: !dark),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RidenDragHandle(onDismiss: widget.onHomePressed),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 20.h),
                        child: Column(
                          children: [
                            Center(
                              child: Text(
                                "Record Check Certificate",
                                textAlign: TextAlign.center,
                                style: AppTypography.h1(
                                  dark ? Colors.white : Colors.black,
                                ),
                              ),
                            ),
                            SizedBox(height: 30.h),
                            if (_loading)
                              const Padding(
                                padding: EdgeInsets.all(40),
                                child:
                                    Center(child: CircularProgressIndicator()),
                              )
                            else if (_cert == null)
                              Padding(
                                padding: EdgeInsets.all(20.r),
                                child: Text(
                                  _notice ?? '',
                                  textAlign: TextAlign.center,
                                  style: AppTypography.bodyMedium(dark
                                          ? Colors.white70
                                          : Colors.black87)
                                      .copyWith(height: 1.5),
                                ),
                              )
                            else ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12.r),
                                child: GlassContainer(
                                  radius: 12.r,
                                  backgroundColor: RidenColors.containerGray
                                      .withValues(alpha: 0.4),
                                  child: Column(
                                    children: [
                                      _buildTableRow("Legal Name",
                                          _cert?['legal_name']?.toString() ?? '—'),
                                      _buildTableRow("Expiration Date",
                                          _cert?['expires_at']?.toString() ?? '—'),
                                      _buildTableRow(
                                          "Vehicle(s)", _fmtVehicles(),
                                          isLongText: true),
                                      _buildTableRow("Certificate Name",
                                          "Record Check Certificate"),
                                      _buildTableRow("Issued By",
                                          _cert?['company']?.toString() ?? 'Riden INC'),
                                      _buildTableRow(
                                          "Safety Record Number",
                                          _cert?['safety_record_no']
                                                  ?.toString() ??
                                              _cert?['serial']?.toString() ??
                                              '—'),
                                      _buildTableRow("Serial",
                                          _cert?['serial']?.toString() ?? '—'),
                                      _buildTableRow(
                                        "Confirmation",
                                        "This confirms the driver named above, "
                                            "driving with ${_cert?['company'] ?? 'Riden INC'}, has "
                                            "undergone a criminal record check and a "
                                            "driving record check and meets all "
                                            "requirements under the passenger "
                                            "transportation regulations.",
                                        isLongText: true,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(height: 20.h),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  onPressed: _openPdf,
                                  icon: const Icon(Icons.picture_as_pdf),
                                  label: const Text(
                                      "View certificate (Driver Authorisation)"),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: RidenColors.primaryBlue,
                                    foregroundColor: Colors.white,
                                    padding:
                                        EdgeInsets.symmetric(vertical: 14.h),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(14.r)),
                                  ),
                                ),
                              ),
                              SizedBox(height: 8.h),
                              Text(
                                "Available at all times — present it when asked, "
                                "like a taxi driver authorisation.",
                                textAlign: TextAlign.center,
                                style: AppTypography.bodySmall(dark
                                    ? Colors.white54
                                    : Colors.black54),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )),
          ),
        ),
      ],
    );
  }

  Widget _buildTableRow(String label, String value, {bool isLongText = false}) {
    final dark = Theme.of(Get.context!).brightness == Brightness.dark;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 4,
            child: Container(
              padding: EdgeInsets.all(16.r),
              decoration: BoxDecoration(
                color: dark
                    ? Colors.white.withValues(alpha: 0.1)
                    : Colors.black.withValues(alpha: 0.05),
                border: Border(
                  bottom: BorderSide(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.05)),
                  right: BorderSide(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.05)),
                ),
              ),
              child: Text(
                label,
                style: AppTypography.label(dark ? Colors.white : Colors.black),
              ),
            ),
          ),
          Expanded(
            flex: 6,
            child: Container(
              padding: EdgeInsets.all(16.r),
              decoration: BoxDecoration(
                color: Colors.transparent,
                border: Border(
                  bottom: BorderSide(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.05)),
                ),
              ),
              child: Text(
                value,
                style: AppTypography.bodySmall(
                        dark ? Colors.white70 : Colors.black87)
                    .copyWith(height: isLongText ? 1.5 : 1.2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
