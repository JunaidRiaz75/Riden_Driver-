import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/models/lost_item.dart';
import 'package:riden_driver_app/screens/lost_item/lost_item_chat_screen.dart';
import 'package:riden_driver_app/services/lost_item_repository.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/widgets/glass_container.dart';

/// Looks up whether a finished trip has a lost-item thread. Returns it when
/// it does, and null when the trip isn't completed, has none (404), isn't the
/// driver's (403), or can't be reached — the history entry is quiet and never
/// reports an error for something the driver didn't ask for. The server is
/// only asked for completed trips.
Future<LostItemCase?> lostItemThreadForTrip({
  required LostItemRepository repo,
  required String rideId,
  required bool tripCompleted,
}) async {
  if (!tripCompleted || rideId.isEmpty) return null;
  return repo.fetchIfExists(rideId);
}

/// A quiet "Lost item chat" row in a completed trip's detail, shown only when
/// the backend says a thread exists for that trip. Opens the chat screen (a
/// closed case opens read-only, with its transcript).
class LostItemChatEntry extends StatefulWidget {
  const LostItemChatEntry({
    super.key,
    required this.rideId,
    required this.tripCompleted,
    this.repo,
  });

  final String rideId;
  final bool tripCompleted;
  final LostItemRepository? repo;

  @override
  State<LostItemChatEntry> createState() => _LostItemChatEntryState();
}

class _LostItemChatEntryState extends State<LostItemChatEntry> {
  LostItemCase? _thread;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await lostItemThreadForTrip(
      repo: widget.repo ?? LostItemRepository.I,
      rideId: widget.rideId,
      tripCompleted: widget.tripCompleted,
    );
    if (mounted && t != null) setState(() => _thread = t);
  }

  @override
  Widget build(BuildContext context) {
    final t = _thread;
    if (t == null) return const SizedBox.shrink();
    final closed = t.status != 'open';
    final subtitle = closed
        ? (t.status == 'resolved' ? 'Resolved' : 'Expired')
        : 'Chat with the passenger about what they left behind';
    return Padding(
      padding: EdgeInsets.only(top: 16.h),
      child: GestureDetector(
        onTap: () => Get.to(() => LostItemChatScreen(rideId: widget.rideId)),
        child: GlassContainer(
          radius: 16.r,
          backgroundColor: RidenColors.containerGray.withValues(alpha: 0.4),
          child: Padding(
            padding: EdgeInsets.all(14.r),
            child: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(8.r),
                  decoration: BoxDecoration(
                    color: RidenColors.accentCyan.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.forum_outlined,
                    color: RidenColors.accentCyan,
                    size: 20.sp,
                  ),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lost item chat',
                        style: AppTypography.label(
                          context.textPrimary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        subtitle,
                        style: AppTypography.caption(context.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: context.textSecondary,
                  size: 20.sp,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
