import 'package:get/get.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/controllers/booking_controller.dart';
import 'package:riden_driver_app/controllers/device_controller.dart';
import 'package:riden_driver_app/controllers/location_controller.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/services/tracking_service.dart';
import 'package:riden_driver_app/controllers/notification_controller.dart';
import 'package:riden_driver_app/services/car_bridge.dart';
import 'package:riden_driver_app/controllers/earning_controller.dart';

class InitialBinding extends Bindings {
  @override
  void dependencies() {
    Get.put(AuthController(), permanent: true);
    Get.put(VehicleController(), permanent: true);
    Get.put(BookingController(), permanent: true);
    Get.put(LocationController(), permanent: true);
    Get.put(TrackingService(), permanent: true);
    Get.put(NotificationController(), permanent: true);
    Get.put(CarBridgeService(), permanent: true);  // CarPlay / Android Auto
    Get.put(EarningController(), permanent: true);
    // Privacy-gated device signals: asks the server whether collection is on
    // and only then collects. Fire-and-forget (never holds up startup) and
    // silent while the flag is off.
    Get.put(DeviceController(), permanent: true).warmUp();
  }
}
