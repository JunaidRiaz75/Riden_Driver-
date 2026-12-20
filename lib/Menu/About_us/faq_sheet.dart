import 'package:riden_driver_app/widgets/glass_container.dart';
import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/widgets/riden_top_bar.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/services/faq_service.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';

class FaqSheet extends StatefulWidget {
  final VoidCallback onHomePressed;
  final VoidCallback onMenuPressed;
  final VoidCallback onBackPressed;
  final VoidCallback onActionPressed;

  const FaqSheet({
    super.key,
    required this.onHomePressed,
    required this.onMenuPressed,
    required this.onBackPressed,
    required this.onActionPressed,
  });

  @override
  State<FaqSheet> createState() => _FaqSheetState();
}

class _FaqSheetState extends State<FaqSheet> {
  String? _expandedKey;
  bool _isLoading = true;
  List<FaqCategory> _categories = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final categories = await FaqService.getFaqs(role: 'driver');
    if (!mounted) return;
    setState(() {
      _categories = categories;
      _isLoading = false;
    });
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

        // Bottom Sheet
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85 ,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: context.sheetBackground,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(30.r),
                  topRight: Radius.circular(30.r),
                ),
              ),
              child: CustomPaint(
                painter: ConicBorderPainter(radius: 30, onlyTop: true, lightMode: Theme.of(context).brightness != Brightness.dark),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RidenDragHandle(onDismiss: widget.onHomePressed),
                    SizedBox(height: 24.h),

                    // Header
                    Center(
                      child: Text(
                        "FAQ'S",
                        style: AppTypography.h1(
                            Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
                      ),
                    ),
                    SizedBox(height: 20.h),

                    // Scrollable Content
                    Flexible(
                      child: _isLoading
                          ? const Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          : _categories.isEmpty
                              ? Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    'No FAQs available right now.',
                                    style: AppTypography.bodyMedium(Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.white70
                                        : Colors.black54),
                                  ),
                                )
                              : SingleChildScrollView(
                                  padding: EdgeInsets.symmetric(horizontal: 20.w),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      for (final category in _categories) ...[
                                        Padding(
                                          padding: EdgeInsets.only(bottom: 8.h),
                                          child: Text(
                                            category.name,
                                            style: AppTypography.h3(Theme.of(context).brightness ==
                                                    Brightness.dark
                                                ? Colors.white
                                                : Colors.black),
                                          ),
                                        ),
                                        ...category.items.map((item) {
                                          final key = '${category.id}:${item.question}';
                                          final isExpanded = _expandedKey == key;
                                          return Padding(
                                            padding: EdgeInsets.only(bottom: 16.h),
                                            child: _buildFaqItem(key, item, isExpanded),
                                          );
                                        }),
                                        SizedBox(height: 8.h),
                                      ],
                                      SizedBox(height: 12.h),
                                    ],
                                  ),
                                ),
                    ),

                    // Fixed Bottom Section
                   /*  PersistentBottomSection(
                      onHomePressed: widget.onHomePressed,
                      onMenuPressed: widget.onMenuPressed,
                      onActionPressed: widget.onActionPressed,
                      isMenuActive: true,
                    ), */
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFaqItem(String key, FaqItem item, bool isExpanded) {
    return GlassContainer(
        radius: 24.r,
        backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
      child: Column(
        children: [
          ListTile(
            onTap: () {
              setState(() {
                _expandedKey = isExpanded ? null : key;
              });
            },
            title: Text(
              item.question,
              style: AppTypography.bodyLarge(
                  Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black),
            ),
            trailing: Icon(
              isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
              color: Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
            ),
          ),
          if (isExpanded)
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: Text(
                item.answer,
                style: AppTypography.bodySmall(
                        Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87)
                    .copyWith(height: 1.5),
              ),
            ),
        ],
      ),
    );
  }
}



