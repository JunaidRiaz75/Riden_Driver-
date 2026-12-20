import 'dart:convert';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/debug_log.dart';

class ReviewController extends GetxController {
  var isSubmitting = false.obs;

  /// Posts a review to the ride-scoped endpoint POST /rides/{ride_id}/reviews.
  /// The backend infers the reviewer role (driver/passenger) and the reviewee
  /// from the ride itself, so only [rating] + optional [reviewText] are sent.
  ///
  /// [rideId] is the ride's string id. [rating] is required (1-5).
  Future<bool> submitReview({
    required String rideId,
    required double rating,
    String? reviewText,
  }) async {
    isSubmitting.value = true;
    try {
      final authController = Get.find<AuthController>();
      final token = authController.token.value;

      final Map<String, dynamic> payload = {
        'rating': rating.round(),
      };

      // comment is optional — only include if the driver typed something
      if (reviewText != null && reviewText.trim().isNotEmpty) {
        payload['comment'] = reviewText.trim();
      }

      debugLog('⭐ Submitting Review...');
      debugLog('URL: ${ApiConstants.rideReviewEndpoint(rideId)}');

      final response = await http.post(
        Uri.parse(ApiConstants.rideReviewEndpoint(rideId)),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode(payload),
      );

      // Ride id + status only: payload/response carry the review comment.
      debugLog('Review $rideId -> ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        RidenSnackbar.success(
          title: 'Thank You!',
          message: 'Your rating has been submitted successfully.',
        );
        return true;
      } else {
        String msg = 'Failed to submit review';
        try {
          final data = json.decode(response.body);
          final detail = data['detail'];
          if (detail is String) {
            msg = detail;
          } else if (detail is List && detail.isNotEmpty) {
            msg = detail.first['msg']?.toString() ?? msg;
          } else if (data['message'] != null) {
            msg = data['message'].toString();
          }
        } catch (_) {}
        RidenSnackbar.error(title: 'Error', message: msg);
        return false;
      }
    } catch (e) {
      debugLog('❌ Review Submission Error: $e');
      RidenSnackbar.error(
        title: 'Error',
        message: 'Connection error. Please try again.',
      );
      return false;
    } finally {
      isSubmitting.value = false;
    }
  }
}
