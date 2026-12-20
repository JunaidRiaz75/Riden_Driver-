import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';
import 'package:riden_driver_app/models/driver_vehicle.dart';
import 'package:riden_driver_app/models/vehicle_facts.dart';
import 'package:riden_driver_app/models/vehicle_profile.dart';
import 'package:riden_driver_app/models/vehicle_type_model.dart';
import 'package:http_parser/http_parser.dart';
import 'package:riden_driver_app/utils/authed_http.dart';
import 'package:riden_driver_app/utils/image_type.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/utils/debug_log.dart';
import 'package:riden_driver_app/utils/single_flight.dart';

/// A licence plate as it is stored: trimmed, inner runs of whitespace
/// collapsed to one space, upper-case. The backend's duplicate-plate check
/// is an exact match, so " new-2 " and "NEW-2" must not both get through.
String normalizePlate(String plate) =>
    plate.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();

class VehicleController extends GetxController {
  /// Id of the car the last successful [createVehicle] registered (it may
  /// not be the current car — a second car is created inactive).
  var lastCreatedVehicleId = ''.obs;

  var isLoading = false.obs;
  var vehicleModel = ''.obs;
  var licensePlate = ''.obs;
  var color = ''.obs;
  var vehicleType = ''.obs;
  var category = ''.obs;
  // From GET /driver/vehicle: is this the car currently in use.
  var isActive = true.obs;
  var manufacturingYear = 0.obs;
  // The car's photo — review-gated like profile photos: riders only see
  // it once the Riden team approves it; the driver sees it right away
  // with its review status.
  var photoUrl = ''.obs;
  var photoStatus = ''.obs; // '' | pending | approved | rejected
  var photoRejectionReason = ''.obs;
  var isUploadingPhoto = false.obs;
  // The full record behind the card above (GET /driver/vehicle): what the
  // Edit form is prefilled from. Null when the account has no car.
  final currentVehicle = Rxn<DriverVehicle>();
  // Every car on the account (GET /driver/vehicle/all), primary first.
  final garage = <DriverVehicle>[].obs;

  String get apiRoot => ApiConstants.baseUrl.replaceAll('/auth', '');

  /// What riders see of this car (photo → catalogue render → tinted
  /// front-view silhouette), derived from the fleet record on hand.
  VehicleProfile get displayProfile => VehicleProfile.fromFleet(
    model: vehicleModel.value,
    colour: color.value,
    vehicleType: vehicleType.value,
    plate: licensePlate.value,
    year: manufacturingYear.value,
    photoUrl: photoUrl.value.isEmpty ? null : photoUrl.value,
    apiRoot: apiRoot,
  );

  void _applyVehicleExtras(Map v) {
    final p = v['photo_url']?.toString();
    photoUrl.value = (p == null || p == 'null') ? '' : p;
    final s = v['photo_status']?.toString();
    photoStatus.value = (s == null || s == 'null') ? '' : s;
    final r = v['photo_rejection_reason']?.toString();
    photoRejectionReason.value = (r == null || r == 'null') ? '' : r;
    manufacturingYear.value =
        int.tryParse(v['manufacturing_year']?.toString() ?? '') ?? 0;
  }

  /// POST /driver/vehicle/{id}/photo (multipart) — a photo of the front of
  /// the car. Goes to [vehicleId], else the car this controller last saved
  /// or loaded; the bare /driver/vehicle/photo (primary car only) is used
  /// only when no id is known. Lands as photo_status=pending; an admin
  /// approves it in the console before any rider sees it.
  Future<bool> uploadVehiclePhoto(String filePath, {String? vehicleId}) async {
    isUploadingPhoto.value = true;
    try {
      final id = (vehicleId != null && vehicleId.isNotEmpty)
          ? vehicleId
          : _authController.vehicleId.value;
      final url = id.isNotEmpty
          ? '$apiRoot/driver/vehicle/$id/photo'
          : '$apiRoot/driver/vehicle/photo';
      Future<http.Response> send() async {
        final req = http.MultipartRequest('POST', Uri.parse(url));
        req.headers['Authorization'] = 'Bearer ${_authController.token.value}';
        req.headers['Accept'] = 'application/json';
        // The API accepts only image/jpeg or image/png and checks the
        // declared type against the magic bytes; fromPath alone sends
        // application/octet-stream ("Unsupported file type.").
        final bytes = await File(filePath).readAsBytes();
        req.files.add(
          http.MultipartFile.fromBytes(
            'file',
            bytes,
            filename: filePath.split(Platform.pathSeparator).last,
            contentType: imageTypeOf(bytes) ?? MediaType('image', 'jpeg'),
          ),
        );
        final streamed = await req.send().timeout(const Duration(seconds: 45));
        return http.Response.fromStream(streamed);
      }

      var res = await send();
      if (res.statusCode == 401 && await _authController.refreshToken()) {
        res = await send();
      }
      if (res.statusCode == 200 || res.statusCode == 201) {
        final data = json.decode(res.body);
        final v = (data is Map && data['data'] != null) ? data['data'] : data;
        // Only mirror the result onto the card when it is the car shown.
        final shownId = currentVehicle.value?.id ?? '';
        if (v is Map && (shownId.isEmpty || v['id']?.toString() == shownId)) {
          _applyVehicleExtras(v);
        }
        RidenSnackbar.success(
          title: 'Photo submitted',
          message:
              'Riders will see your car photo once the Riden team approves it.',
        );
        return true;
      }
      RidenSnackbar.error(
        title: 'Upload failed',
        message: vehicleApiMessage(res.body, 'Status ${res.statusCode}'),
      );
      return false;
    } catch (e) {
      RidenSnackbar.error(title: 'Upload failed', message: 'Connection error');
      return false;
    } finally {
      isUploadingPhoto.value = false;
    }
  }

  var vehicleTypes = <String>[].obs;
  var allVehicleTypes = <VehicleTypeModel>[].obs;

  final AuthController _authController = Get.find<AuthController>();
  final SingleFlight<void> _vehicleFetch = SingleFlight<void>();
  final SingleFlight<void> _garageFetch = SingleFlight<void>();

  @override
  void onInit() {
    super.onInit();
    refreshData();
  }

  Future<void> refreshData() async {
    if (_authController.token.value.isEmpty) {
      await _authController.loadUserData();
    }
    fetchMyVehicle();
    fetchGarage();
    fetchVehicleTypes();
  }

  var isLoadingTypes = false.obs;

  Future<void> fetchVehicleTypes() async {
    isLoadingTypes.value = true;
    debugLog(
      '🔄 Fetching Vehicle Types from: ${ApiConstants.rideTypesEndpoint}',
    );

    try {
      // Try with token if available, otherwise try without
      Map<String, String> headers = {'Accept': 'application/json'};

      if (_authController.token.value.isNotEmpty) {
        headers['Authorization'] = 'Bearer ${_authController.token.value}';
      }

      // The device network occasionally resets the connection; retry a couple
      // of times before falling back to the built-in catalog.
      http.Response? response;
      for (int attempt = 0; attempt < 3; attempt++) {
        try {
          response = await http
              .get(Uri.parse(ApiConstants.rideTypesEndpoint), headers: headers)
              .timeout(const Duration(seconds: 12));
          break;
        } catch (e) {
          debugLog('⚠️ Ride-types fetch attempt ${attempt + 1} failed: $e');
          if (attempt == 2) rethrow;
          await Future.delayed(const Duration(milliseconds: 600));
        }
      }
      if (response == null) return;

      debugLog('📡 Vehicle Types Response: ${response.statusCode}');
      debugLog('📄 Body: ${response.body}');

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        // /ride-types/ returns a raw JSON array; older shapes wrap it under a key.
        final dynamic rawList = data is List
            ? data
            : (data['items'] ??
                  data['ride_types'] ??
                  data['vehicleTypes'] ??
                  data['data'] ??
                  data);

        if (rawList is List) {
          List<VehicleTypeModel> parsedModels = [];
          List<String> displayNames = [];

          for (var item in rawList) {
            if (item is Map<String, dynamic>) {
              final model = VehicleTypeModel.fromJson(item);
              if (model.category.isNotEmpty) {
                parsedModels.add(model);
                displayNames.add(model.displayName);
              }
            }
          }

          if (parsedModels.isNotEmpty) {
            allVehicleTypes.value = parsedModels;
            vehicleTypes.value = displayNames.toSet().toList();
            debugLog(
              '✅ Fetched and Parsed ${allVehicleTypes.length} Vehicle Types',
            );
          } else {
            debugLog(
              '⚠️ API returned data, but mapping resulted in an empty list.',
            );
          }
        } else {
          debugLog(
            '⚠️ Unexpected response format. List not found under expected keys.',
          );
        }
      } else if (response.statusCode == 401) {
        debugLog(
          '❌ 401 Unauthorized: The server requires login for this route.',
        );
      } else {
        debugLog('❌ Failed to fetch types. Status: ${response.statusCode}');
      }
    } catch (e) {
      debugLog('❌ Fetch Vehicle Types Error: $e');
    } finally {
      // Previously fell back to hardcoded mock vehicle types here whenever
      // the real fetch came back empty (network failure, 401, timeout, or
      // a genuinely empty catalog) — those mock entries had fake ids that
      // don't exist in the database, so a driver could pick one and submit
      // a vehicle-type id the backend had never heard of. Removed: on
      // failure, allVehicleTypes/vehicleTypes simply stay empty, and the
      // dropdown in add_car_details_sheet.dart already no-ops when empty
      // instead of showing selectable-looking fake data.
      isLoadingTypes.value = false;
    }
  }

  /// Vehicle Display System — the rider-facing silhouette profile.
  /// POST /api/v1/vehicle/profile: registry colour + body style (+ the
  /// make/model/year/plate already collected). The backend resolves the
  /// colour hex + SVG and mirrors it to Firestore so riders see the
  /// tinted silhouette live. Best-effort: never blocks the fleet save.
  Future<bool> saveDisplayProfile({
    required String make,
    required String model,
    required int year,
    required String colorName,
    required String bodyStyle,
    required String licensePlate,
  }) async {
    try {
      final root = ApiConstants.baseUrl.replaceAll('/auth', '');
      Map<String, String> headers() => {
        'Authorization': 'Bearer ${_authController.token.value}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };
      final body = jsonEncode({
        'make': make,
        'model': model,
        'year': year,
        'color_name': colorName,
        'body_style': bodyStyle,
        'license_plate': licensePlate,
      });
      var res = await http
          .post(
            Uri.parse('$root/api/v1/vehicle/profile'),
            headers: headers(),
            body: body,
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 401) {
        final ok = await _authController.refreshToken();
        if (ok) {
          res = await http.post(
            Uri.parse('$root/api/v1/vehicle/profile'),
            headers: headers(),
            body: body,
          );
        }
      }
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (_) {
      return false;
    }
  }

  Future<void> fetchMyVehicle() => _vehicleFetch.run(_fetchMyVehicle);

  Future<void> _fetchMyVehicle() async {
    isLoading.value = true;
    try {
      final url = Uri.parse(ApiConstants.driverVehicleEndpoint);
      Map<String, String> headers() => {
        'Authorization': 'Bearer ${_authController.token.value}',
        'Accept': 'application/json',
      };
      var response = await http
          .get(url, headers: headers())
          .timeout(const Duration(seconds: 12));

      // Access token expired → recover the session (POST /auth/refresh) and retry.
      if (response.statusCode == 401) {
        final ok = await _authController.refreshToken();
        if (ok) {
          response = await http
              .get(url, headers: headers())
              .timeout(const Duration(seconds: 12));
        }
      }

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final vehicleData = data['data'] ?? data;
        if (vehicleData != null) {
          // Backend returns: model, plate_number, color, category, vehicle_type,
          // manufacturing_year, seating_capacity, ...
          vehicleModel.value = (vehicleData['model']?.toString() ?? '').trim();
          licensePlate.value =
              (vehicleData['plate_number'] ??
                      vehicleData['license_plate'] ??
                      '')
                  .toString();
          color.value = vehicleData['color']?.toString() ?? '';
          vehicleType.value = vehicleData['vehicle_type']?.toString() ?? '';
          category.value = vehicleData['category']?.toString() ?? '';
          // Older backends omit the flag — treat that as active.
          isActive.value = vehicleData['is_active'] != false;
          if (vehicleData is Map) {
            _applyVehicleExtras(vehicleData);
            currentVehicle.value = DriverVehicle.fromJson(
              Map<String, dynamic>.from(vehicleData),
            );
          }

          // Save vehicle ID + mark that the driver has a vehicle registered.
          if (vehicleData['id'] != null) {
            final vId = vehicleData['id'].toString();
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('vehicle_id', vId);
            await prefs.setBool('has_vehicle', true);
            _authController.vehicleId.value = vId;
            _authController.hasVehicle.value = true;
          }
        }
      } else if (response.statusCode == 404) {
        // This account has no vehicle (e.g. another driver just signed in):
        // don't keep showing the previous driver's car.
        vehicleModel.value = '';
        licensePlate.value = '';
        color.value = '';
        vehicleType.value = '';
        category.value = '';
        photoUrl.value = '';
        photoStatus.value = '';
        manufacturingYear.value = 0;
        currentVehicle.value = null;
      }
    } catch (e) {
      debugLog('Fetch Vehicle Error: $e');
    } finally {
      isLoading.value = false;
    }
  }

  /// POST /driver/vehicle — registers a NEW car on the account (the first
  /// one becomes active; later ones wait to be made primary). Editing an
  /// existing car is [editVehicle]. The driver gives facts only ([facts]);
  /// Riden assigns the tag. An older server that still requires `category`
  /// (422 naming it) is retried once with the category the tag rules imply.
  Future<bool> createVehicle({
    required String model,
    required String plate,
    required int manufacturingYear,
    required VehicleFacts facts,
    String? color,
    String make = '',
  }) async {
    isLoading.value = true;
    lastCreatedVehicleId.value = '';

    final resolvedMake = make.trim().isNotEmpty
        ? make.trim()
        : makeFromModelText(model);
    final Map<String, dynamic> bodyData = {
      'model': model.trim(),
      if (resolvedMake.isNotEmpty) 'make': resolvedMake,
      'plate_number': normalizePlate(plate),
      'color': (color ?? '').trim(),
      'manufacturing_year': manufacturingYear,
      ...facts.toJson(),
    };

    Future<http.Response> post(Map<String, dynamic> body) => http
        .post(
          Uri.parse(ApiConstants.driverVehicleEndpoint),
          headers: {
            'Authorization': 'Bearer ${_authController.token.value}',
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: json.encode(body),
        )
        .timeout(const Duration(seconds: 15));

    try {
      if (_authController.token.value.isEmpty) {
        await _authController.loadUserData();
      }
      var response = await post(bodyData);

      if (response.statusCode == 401) {
        final refreshed = await _authController.refreshToken();
        if (refreshed) response = await post(bodyData);
      }

      if (serverWantsCategory(response.statusCode, response.body)) {
        // Older server: it still requires a class. Send the one the tag
        // rules imply from the facts — never one the driver picked.
        response = await post({...bodyData, 'category': facts.legacyCategory});
      }

      debugLog('Vehicle Update Status: ${response.statusCode}');
      debugLog('Vehicle Update Response: ${response.body}');

      final ok = response.statusCode == 200 || response.statusCode == 201;
      // A 502/503 page is not JSON; only a success body must parse.
      final dynamic data = ok ? json.decode(response.body) : null;

      if (ok) {
        final vehicleData = (data is Map && data['data'] != null)
            ? data['data']
            : data;
        if (vehicleData is Map) {
          final vId = (vehicleData['id'] ?? vehicleData['_id'])?.toString();
          lastCreatedVehicleId.value = vId ?? '';
          // Only the car in service drives the card and the stored
          // vehicle id. A second car is created inactive / pending review:
          // adopting it would show its name over the primary car's record
          // and point Delete at it.
          final adopt =
              vehicleData['is_active'] == true ||
              vehicleData['is_primary'] == true ||
              currentVehicle.value == null;
          final prefs = await SharedPreferences.getInstance();
          if (adopt) {
            vehicleModel.value = vehicleData['model']?.toString() ?? '';
            licensePlate.value =
                (vehicleData['plate_number'] ?? vehicleData['license_plate'])
                    ?.toString() ??
                '';
            this.color.value = vehicleData['color']?.toString() ?? '';
            vehicleType.value = vehicleData['vehicle_type']?.toString() ?? '';
            category.value = vehicleData['category']?.toString() ?? '';
            isActive.value = vehicleData['is_active'] != false;
            _applyVehicleExtras(vehicleData);
            currentVehicle.value = DriverVehicle.fromJson(
              Map<String, dynamic>.from(vehicleData),
            );

            if (vId != null && vId.isNotEmpty) {
              await prefs.setString('vehicle_id', vId);
              _authController.vehicleId.value = vId;
            }
          }

          // Mark that the driver now has a vehicle saved
          await prefs.setBool('has_vehicle', true);
          _authController.hasVehicle.value = true;
        }
        fetchGarage();

        final notice = vehicleData is Map
            ? savedVehicleNotice(
                DriverVehicle.fromJson(Map<String, dynamic>.from(vehicleData)),
              )
            : (
                title: 'Vehicle saved',
                message: 'Vehicle details saved successfully!',
                warn: false,
              );
        if (notice.warn) {
          RidenSnackbar.warning(title: notice.title, message: notice.message);
        } else {
          RidenSnackbar.success(title: notice.title, message: notice.message);
        }
        return true;
      } else if (response.statusCode == 409) {
        // 409 = "Vehicle plate already exists" — that plate is registered
        // to ANOTHER driver. This used to be reported as a success and the
        // driver marked as having a vehicle.
        RidenSnackbar.error(
          title: vehicleEditErrorTitle(response.statusCode, response.body),
          message: vehicleApiMessage(
            response.body,
            'This licence plate is already registered to another driver.',
          ),
        );
        return false;
      } else {
        // The server's own words, verbatim (e.g. a too-old vehicle).
        RidenSnackbar.error(
          title: vehicleEditErrorTitle(response.statusCode, response.body),
          message: vehicleApiMessage(
            response.body,
            'Failed to save vehicle (${response.statusCode})',
          ),
        );
        return false;
      }
    } catch (e) {
      debugLog('Update Vehicle Exception: $e');
      RidenSnackbar.error(title: 'Error', message: 'Connection error: $e');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// DELETE /driver/vehicle/{id} — removes the car shown on the card (the id
  /// fetchMyVehicle stored), not just whichever car the backend calls primary.
  /// Afterwards the garage is re-fetched: another car may take its place, and
  /// only when the backend has none left is the "has a vehicle" state cleared.
  Future<bool> deleteVehicle() async {
    isLoading.value = true;
    try {
      if (_authController.vehicleId.value.isEmpty) {
        await fetchMyVehicle();
        isLoading.value = true;
      }
      final vId = _authController.vehicleId.value;
      if (vId.isEmpty) {
        RidenSnackbar.error(title: 'Error', message: 'No vehicle to delete');
        return false;
      }
      final response = await authedDelete(
        Uri.parse(ApiConstants.driverVehicleByIdEndpoint(vId)),
      );
      if (response.statusCode == 200 || response.statusCode == 204) {
        vehicleModel.value = '';
        licensePlate.value = '';
        color.value = '';
        vehicleType.value = '';
        category.value = '';
        photoUrl.value = '';
        photoStatus.value = '';
        photoRejectionReason.value = '';
        manufacturingYear.value = 0;
        currentVehicle.value = null;
        // Pull in whichever car the backend now reports (if any).
        await Future.wait([fetchMyVehicle(), fetchGarage()]);
        if (vehicleModel.value.isEmpty) {
          // Nothing left on the account.
          isActive.value = false;
          _authController.vehicleId.value = '';
          _authController.hasVehicle.value = false;
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove('vehicle_id');
          await prefs.setBool('has_vehicle', false);
        }
        RidenSnackbar.success(
          title: 'Success',
          message: 'Vehicle deleted successfully',
        );
        return true;
      } else {
        RidenSnackbar.error(
          title: 'Error',
          message: 'Failed to delete vehicle',
        );
        return false;
      }
    } catch (e) {
      RidenSnackbar.error(title: 'Error', message: 'Connection error');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// GET /driver/vehicle/all — every car on the account, primary first.
  /// Keeps the last good list on a failed fetch.
  Future<void> fetchGarage() => _garageFetch.run(_fetchGarage);

  Future<void> _fetchGarage() async {
    try {
      final res = await authedGet(
        Uri.parse(ApiConstants.myVehiclesAllEndpoint),
      );
      if (res.statusCode == 200) {
        garage.assignAll(DriverVehicle.listFromGarage(json.decode(res.body)));
      } else if (res.statusCode == 404) {
        garage.clear();
      }
    } catch (e) {
      debugPrint('Fetch garage error: $e');
    }
  }

  /// PUT /driver/vehicle/{id} with only the fields the driver changed (see
  /// [vehicleEditChanges]). The backend sends an approved car back to
  /// review when its plate or category changes; the reply's
  /// verification_status says so, and the driver is told.
  Future<bool> editVehicle(
    DriverVehicle original,
    Map<String, dynamic> changes,
  ) async {
    if (changes.isEmpty) {
      RidenSnackbar.success(title: 'No changes', message: 'Nothing to save.');
      return true;
    }
    isLoading.value = true;
    try {
      final res = await authedPut(
        Uri.parse(ApiConstants.driverVehicleByIdEndpoint(original.id)),
        body: json.encode(changes),
      );
      if (res.statusCode == 200 || res.statusCode == 201) {
        DriverVehicle? saved;
        try {
          final data = json.decode(res.body);
          if (data is Map) {
            saved = DriverVehicle.fromJson(Map<String, dynamic>.from(data));
          }
        } catch (_) {}
        await Future.wait([fetchMyVehicle(), fetchGarage()]);
        final backToReview =
            original.isApproved &&
            saved != null &&
            saved.verificationStatus.isNotEmpty &&
            !saved.isApproved;
        if (backToReview) {
          RidenSnackbar.warning(
            title: 'Saved — needs re-approval',
            message:
                'Riden has to approve the new details before you can drive this car.',
          );
        } else if (saved != null) {
          // The tag Riden (re)assigned from the new facts, review state and
          // any age refusal, in the server's words.
          final n = savedVehicleNotice(saved);
          final msg = n.message == 'Vehicle details saved successfully!'
              ? 'Vehicle details updated.'
              : n.message;
          if (n.warn) {
            RidenSnackbar.warning(title: 'Saved', message: msg);
          } else {
            RidenSnackbar.success(title: 'Saved', message: msg);
          }
        } else {
          RidenSnackbar.success(
            title: 'Saved',
            message: 'Vehicle details updated.',
          );
        }
        return true;
      }
      RidenSnackbar.error(
        title: vehicleEditErrorTitle(res.statusCode, res.body),
        message: vehicleApiMessage(
          res.body,
          'Failed to update vehicle (${res.statusCode})',
        ),
      );
      return false;
    } catch (e) {
      RidenSnackbar.error(title: 'Error', message: 'Connection error');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// POST /driver/vehicle/{id}/make-primary — the "Active vehicle" choice:
  /// the car rides are dispatched to (and filtered by its body tag). The
  /// backend makes it the one active car and refuses with 409
  /// VEHICLE_NOT_APPROVED / GO_OFFLINE_FIRST / RIDE_IN_PROGRESS; the
  /// driver is shown the server's message for each.
  Future<bool> makePrimary(String vehicleId) async {
    if (switchingToId.value.isNotEmpty) return false;
    switchingToId.value = vehicleId;
    try {
      final res = await authedPost(
        Uri.parse(ApiConstants.makePrimaryVehicleEndpoint(vehicleId)),
      );
      if (res.statusCode == 200 || res.statusCode == 201) {
        await Future.wait([fetchMyVehicle(), fetchGarage()]);
        RidenSnackbar.success(
          title: 'Active vehicle',
          message: 'This is now your active vehicle.',
        );
        return true;
      }
      // A refusal can mean the list is stale (approval changed, another
      // device switched): re-read it so the choices match the server.
      if (res.statusCode == 409) await fetchGarage();
      final e = makePrimaryError(res.statusCode, res.body);
      RidenSnackbar.error(title: e.title, message: e.message);
      return false;
    } catch (e) {
      RidenSnackbar.error(title: 'Error', message: 'Connection error');
      return false;
    } finally {
      switchingToId.value = '';
    }
  }

  /// The car a make-primary call is switching to, or '' when none is in
  /// flight (the garage shows a spinner on that row and ignores taps).
  final switchingToId = ''.obs;

  /// PATCH /driver/vehicle/{id}/make-preferred — the driver's personal
  /// "Primary Car" pick. Cosmetic only: no approval gate, no effect on ride
  /// dispatch or [makePrimary]/[switchingToId] above.
  Future<bool> makePreferred(String vehicleId) async {
    if (preferredSwitchingId.value.isNotEmpty) return false;
    preferredSwitchingId.value = vehicleId;
    try {
      final res = await authedPatch(
        Uri.parse(ApiConstants.makePreferredVehicleEndpoint(vehicleId)),
      );
      if (res.statusCode == 200 || res.statusCode == 201) {
        await Future.wait([fetchMyVehicle(), fetchGarage()]);
        RidenSnackbar.success(
          title: 'Primary car',
          message: 'This is now your primary car.',
        );
        return true;
      }
      RidenSnackbar.error(
        title: 'Error',
        message: vehicleApiMessage(res.body, 'Failed to set primary car'),
      );
      return false;
    } catch (e) {
      RidenSnackbar.error(title: 'Error', message: 'Connection error');
      return false;
    } finally {
      preferredSwitchingId.value = '';
    }
  }

  /// The car a make-preferred call is switching to, or '' when none is in
  /// flight.
  final preferredSwitchingId = ''.obs;

  /// The tag of the car rides go to, for the menu card: the card's record
  /// (GET /driver/vehicle, the primary car) when it carries a tag, else the
  /// garage's primary row, else today's category text (older server).
  String get activeTagLabel {
    final c = currentVehicle.value;
    if (c != null && (c.bodyTag.isNotEmpty || c.bodyTagDisplay.isNotEmpty)) {
      return c.tagLabel;
    }
    for (final v in garage) {
      if (v.isPrimary && (c == null || v.id == c.id)) return v.tagLabel;
    }
    return c?.tagLabel ?? '';
  }

  /// PATCH /driver/vehicle/{id}/activate — the car on the card if none is
  /// given. Falls back to the legacy bare route (primary car) when no id is
  /// known. Used by the card and the car (CarPlay / Android Auto) surface.
  Future<bool> activateVehicle({String? vehicleId}) {
    final id = vehicleId ?? _authController.vehicleId.value;
    return _vehicleAction(
      () => authedPatch(
        Uri.parse(
          id.isEmpty
              ? ApiConstants.activateVehicleEndpoint
              : ApiConstants.activateVehicleByIdEndpoint(id),
        ),
      ),
      success: 'Vehicle activated successfully',
      failure: 'Failed to activate vehicle',
    );
  }

  /// PATCH /driver/vehicle/{id}/deactivate — same id resolution as
  /// [activateVehicle]. The backend does not pick a replacement car.
  Future<bool> deactivateVehicle({String? vehicleId}) {
    final id = vehicleId ?? _authController.vehicleId.value;
    return _vehicleAction(
      () => authedPatch(
        Uri.parse(
          id.isEmpty
              ? ApiConstants.deactivateVehicleEndpoint
              : ApiConstants.deactivateVehicleByIdEndpoint(id),
        ),
      ),
      success: 'Vehicle deactivated successfully',
      failure: 'Failed to deactivate vehicle',
    );
  }

  Future<bool> _vehicleAction(
    Future<http.Response> Function() call, {
    required String success,
    required String failure,
  }) async {
    isLoading.value = true;
    try {
      final response = await call();
      if (response.statusCode == 200 || response.statusCode == 201) {
        await Future.wait([fetchMyVehicle(), fetchGarage()]);
        RidenSnackbar.success(title: 'Success', message: success);
        return true;
      }
      RidenSnackbar.error(
        title: 'Error',
        message: vehicleApiMessage(response.body, failure),
      );
      return false;
    } catch (e) {
      RidenSnackbar.error(title: 'Error', message: 'Connection error');
      return false;
    } finally {
      isLoading.value = false;
    }
  }
}
