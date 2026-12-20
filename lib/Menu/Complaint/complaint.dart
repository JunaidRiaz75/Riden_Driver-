import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:flutter/material.dart';
import 'dart:io';
import 'package:get/get.dart';
import 'package:riden_driver_app/Registration/document_upload_sheet.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/riden_primary_button.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/controllers/complaint_controller.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class ComplaintSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;
  final String currentActionText;

  /// Pre-fills the form when this sheet is reached from a specific request
  /// elsewhere (e.g. "request a name change" from Account Details), instead
  /// of a driver-initiated complaint. Null for every other existing caller —
  /// the form behaves exactly as before them.
  final String? initialComplaintType;
  final String? initialTitle;
  final String? initialDescription;
  final bool isNameChangeRequest;

  const ComplaintSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
    required this.currentActionText,
    this.initialComplaintType,
    this.initialTitle,
    this.initialDescription,
    this.isNameChangeRequest = false,
  });

  @override
  State<ComplaintSheet> createState() => _ComplaintSheetState();
}

class _ComplaintSheetState extends State<ComplaintSheet> {
  final ComplaintController _complaintController = Get.put(ComplaintController());
  final TextEditingController _shortTitleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  File? _proofFile;

  // Maps human-readable labels ? backend enum values expected by FastAPI
  static const Map<String, String> _complaintTypeOptions = {
    'Payment / Earnings Issue': 'payment',
    'Passenger Behavior':     'customer',
    'Ride Issue':             'ride',
    'Vehicle Problem':        'vehicle',
    'Account Issue':          'account',
    'Document Issue':         'document',
    'App / Technical Issue':  'app',
    'Other':                  'other',
  };

  // The currently selected enum value sent to the backend
  String? _selectedComplaintValue;

  @override
  void initState() {
    super.initState();
    _selectedComplaintValue =
        widget.initialComplaintType ??
        (widget.isNameChangeRequest ? 'account' : null);
    if (widget.initialTitle != null) {
      _shortTitleController.text = widget.initialTitle!;
    }
    if (widget.initialDescription != null) {
      _descriptionController.text = widget.initialDescription!;
    }
  }

  Future<void> _showProofOptions() async {
    Get.bottomSheet(
      DocumentUploadSheet(
        title: 'Proof of Complaint',
        allowGallery: true,
        onFileSelected: (file) {
          setState(() {
            _proofFile = file;
          });
          Get.back();
        },
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Map Top Bar
        Positioned(
          top: 30,
          left: 0,
          right: 0,
          child: SafeArea(
            child: RidenTopBar(
              onBack: widget.onBackPressed,
            ),
          ),
        ),

        // Standardized Responsive Sheet Overlay
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
              // Tablets: the same phone-width column as the rest of the app.
              maxWidth: TabletLayout.sheetMaxWidth(context),
            ),
            child: MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: CustomPaint(
              painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
              child: Container(
                decoration: BoxDecoration(
                  color: context.sheetBackground,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(30.r),
                    topRight: Radius.circular(30.r),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag Handle
                    RidenDragHandle(onDismiss: widget.onHomePressed),

                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Title
                            Center(
                              child: Text(
                                widget.isNameChangeRequest
                                    ? "Name Change Request"
                                    : "Submit Complaint Tickets",
                                style: AppTypography.h2(
                                  Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                                ),
                              ),
                            ),
                            SizedBox(height: 30.h),

                            // Form Fields
                            if (!widget.isNameChangeRequest) ...[
                              _buildFieldLabel("Complaint Type"),
                              _buildDropdownField(
                                value: _selectedComplaintValue,
                                hintText: "Select Complaint Type",
                                options: _complaintTypeOptions,
                                onChanged: (value) {
                                  if (value != null) {
                                    setState(() {
                                      _selectedComplaintValue = value;
                                    });
                                  }
                                },
                              ),
                              SizedBox(height: 20.h),
                            ],

                            _buildFieldLabel("Title"),
                            _buildTextField(
                              controller: _shortTitleController,
                              hintText: "e.g Passenger was rude",
                            ),
                            SizedBox(height: 20.h),

                            _buildFieldLabel("Description"),
                            _buildTextField(
                              controller: _descriptionController,
                              hintText: "Describe the issue (e.g., Passenger  refused to pay, etc.)",
                              maxLines: 4,
                            ),
                            SizedBox(height: 20.h),

                            if (!widget.isNameChangeRequest) ...[
                              _buildFieldLabel("Attachments"),
                              _buildUploadArea(),
                            ],

                            SizedBox(height: 30.h),

                            // Submit Button
                            Obx(() => RidenPrimaryButton(
                              text: "Submit Complaint",
                              isLoading: _complaintController.isLoading.value,
                              onTap: () async {
                                if (_selectedComplaintValue == null ||
                                    _shortTitleController.text.isEmpty ||
                                    _descriptionController.text.isEmpty) {
                                  Get.snackbar(
                                    'Missing Fields',
                                    'Please fill all required fields.',
                                    backgroundColor: Colors.black87,
                                    colorText: Colors.white,
                                  );
                                  return;
                                }
                                // Same minimums the API enforces (title 5, description 15).
                                if (_shortTitleController.text.trim().length < 5 ||
                                    _descriptionController.text.trim().length < 15) {
                                  Get.snackbar(
                                    'Add more detail',
                                    'The title needs at least 5 characters and the description at least 15.',
                                    backgroundColor: Colors.black87,
                                    colorText: Colors.white,
                                  );
                                  return;
                                }

                                final success = await _complaintController.submitComplaint(
                                  complaintType: _selectedComplaintValue!, // exact backend enum value
                                  subject: _shortTitleController.text,
                                  description: _descriptionController.text,
                                  proof: _proofFile,
                                );

                                if (success) {
                                  widget.onBackPressed();
                                }
                              },
                            )),
                            SizedBox(height: 20.h),
                          ],
                        ),
                      ),
                    ),

                    /* // Fixed Bottom Section
                    PersistentBottomSection(
                      onHomePressed: widget.onHomePressed,
                      onMenuPressed: widget.onMenuPressed,
                      onActionPressed: widget.onActionPressed,
                      actionText: 'You are online now',
                      isMenuActive: true,
                    ), */
                  ],
                ),
              ),
            )),
          ),
        ),
      ],
    );
  }

  Widget _buildFieldLabel(String label) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.only(bottom: 8.h),
        child: Text(
          label,
          style: AppTypography.bodyLarge(
            Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
          ),
        ),
      ),
    );
  }

  Widget _buildDropdownField({
    required String? value,
    required String hintText,
    required Map<String, String> options, // label ? backend enum value
    required ValueChanged<String?> onChanged,
  }) {
    return GlassContainer(
        radius: 16.r,
        backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 4.h),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: value,
            hint: Text(
              hintText,
              style: AppTypography.bodyMedium(Theme.of(context).brightness == Brightness.dark ? Colors.white38 : Colors.black54),
            ),
            dropdownColor: Theme.of(context).brightness == Brightness.dark
                ? RidenColors.containerGray
                : Colors.white,
            icon: Icon(Icons.arrow_drop_down, color: Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87),
            isExpanded: true,
            style: AppTypography.bodyMedium(Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
            // value = backend enum string; child text = human-readable label
            items: options.entries.map((entry) {
              return DropdownMenuItem<String>(
                value: entry.value,       // e.g. 'customer'
                child: Text(entry.key),   // e.g. 'Passenger Behavior'
              );
            }).toList(),
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String hintText,
    bool isDropdown = false,
    int maxLines = 1,
  }) {
    return GlassContainer(
        radius: 16.r,
        backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        style: AppTypography.bodyMedium(Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: AppTypography.bodyMedium(Theme.of(context).brightness == Brightness.dark ? Colors.white38 : Colors.black54),
          border: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
          suffixIcon: isDropdown
            ? Icon(Icons.arrow_drop_down, color: Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87)
            : null,
        ),
      ),
    );
  }

  Widget _buildUploadArea() {
    return Column(
      children: [
        GestureDetector(
          onTap: _showProofOptions,
          child: Container(
            width: double.infinity,
            height: 80,
            decoration: BoxDecoration(
              color: RidenColors.containerGray.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(16.r),
              border: Border.all(
                color: RidenColors.primaryBlue.withValues(alpha: 0.5),
                style: BorderStyle.solid, // Flutter doesn't natively support dashed borders easily without custom painter or package
                width: 1,
              ),
            ),
            child: _proofFile == null
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.upload, color: RidenColors.primaryBlue),
                      SizedBox(height: 4.h),
                      Text(
                        "Upload",
                        style: AppTypography.bodyMedium(RidenColors.primaryBlue),
                      ),
                    ],
                  )
                : Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16.w),
                    child: Row(
                      children: [
                        Container(
                          padding: EdgeInsets.all(10.r),
                          decoration: BoxDecoration(
                            color: RidenColors.primaryBlue.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.check, color: RidenColors.primaryBlue, size: 20.sp),
                        ),
                        SizedBox(width: 12.w),
                        Expanded(
                          child: Text(
                            _proofFile?.path.split('/').last ?? 'Proof selected',
                            style: AppTypography.bodyMedium(
                              Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        SizedBox(height: 12.h),
        Text(
          "File must be less than 5MB and in JPEG or PNG",
          style: AppTypography.caption(
            Theme.of(context).brightness == Brightness.dark ? Colors.white38 : Colors.black54,
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _shortTitleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }
}
