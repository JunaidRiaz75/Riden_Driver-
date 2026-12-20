import 'package:flutter/material.dart';
import 'package:riden_driver_app/utils/tablet_layout.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/vehicle_data.dart';
import 'package:riden_driver_app/controllers/vehicle_controller.dart';
import 'package:riden_driver_app/features/onboarding/colour_picker_field.dart';
import 'package:riden_driver_app/models/vehicle_profile.dart';
import 'package:riden_driver_app/models/vehicle_facts.dart';
import 'package:riden_driver_app/theme/app_colors.dart';
import 'package:riden_driver_app/theme/app_typography.dart';
import 'package:riden_driver_app/utils/responsive_utils.dart';
import 'package:riden_driver_app/utils/riden_snackbar.dart';
import 'package:riden_driver_app/widgets/car_photo_picker.dart';
import 'package:riden_driver_app/widgets/conic_border_painter.dart';
import 'package:riden_driver_app/widgets/custom_text_field.dart';
import 'package:riden_driver_app/widgets/riden_submit_button.dart';
import 'package:riden_driver_app/widgets/vehicle_display_card.dart';
import 'package:riden_driver_app/widgets/vehicle_facts_fields.dart';
import 'package:riden_driver_app/widgets/riden_drag_handle.dart';
import 'package:riden_driver_app/Menu/Document/close_sheet.dart';

class AddCarDetailsSheet extends StatefulWidget {
  final VoidCallback onSave;

  const AddCarDetailsSheet({super.key, required this.onSave});

  @override
  State<AddCarDetailsSheet> createState() => _AddCarDetailsSheetState();
}

class _AddCarDetailsSheetState extends State<AddCarDetailsSheet> {
  final _customModelController = TextEditingController();
  final _customColorController = TextEditingController();
  final _plateController = TextEditingController();
  final vehicleController = Get.put(VehicleController());

  String? _selectedMake;
  String? _selectedModel;
  String? _selectedYear;
  String? _selectedColor;
  // Vehicle facts — Riden assigns the tag from these; no class is picked.
  String? _bodyType;
  String? _seats;
  String? _powertrain;
  bool _wheelchair = false;
  String? _displayColour;
  String _bodyStyle = 'sedan';
  bool _displayColourTouched = false;
  bool _bodyStyleTouched = false;
  String? _photoPath;
  static const _bodyStyles = {
    'sedan': 'Sedan',
    'suv': 'SUV',
    'hatchback': 'Hatchback',
    'truck': 'Truck',
    'van': 'Van',
    'coupe': 'Coupe',
  };

  @override
  void initState() {
    super.initState();
    _customColorController.addListener(() {
      if (!_displayColourTouched && _selectedColor == VehicleData.other) {
        setState(
          () => _displayColour = resolveVehicleColourName(
            _customColorController.text,
          ),
        );
      }
    });
    _plateController.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      vehicleController.refreshData();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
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
              lightMode: Theme.of(context).brightness != Brightness.dark,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RidenDragHandle(
                  key: const Key('add-car-drag-handle'),
                  onDismiss: () => closeSheetRoute(context),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: 24.w,
                      vertical: 20.h,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Add Car Details',
                          style: AppTypography.h1(
                            Theme.of(context).brightness == Brightness.dark
                                ? Colors.white
                                : Colors.black,
                          ),
                        ),
                        SizedBox(height: 24.h),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Vehicle Details',
                            style: AppTypography.h3(
                              Theme.of(context).brightness == Brightness.dark
                                  ? Colors.white
                                  : Colors.black,
                            ),
                          ),
                        ),
                        SizedBox(height: 20.h),

                        _buildFieldLabel('Vehicle Make*'),
                        CustomDropdownField(
                          hintText: 'Select Your Vehicle Make',
                          value: _selectedMake,
                          items: VehicleData.makes
                              .map(
                                (make) => DropdownMenuItem(
                                  value: make,
                                  child: Text(make),
                                ),
                              )
                              .toList(),
                          onChanged: (value) => setState(() {
                            _selectedMake = value;
                            _selectedModel = null; // reset dependent model
                          }),
                        ),
                        SizedBox(height: 20.h),

                        _buildFieldLabel('Vehicle Model*'),
                        CustomDropdownField(
                          hintText: _selectedMake == null
                              ? 'Select Make First'
                              : 'Select Your Model',
                          value: _selectedModel,
                          items: VehicleData.modelsFor(_selectedMake)
                              .map(
                                (model) => DropdownMenuItem(
                                  value: model,
                                  child: Text(model),
                                ),
                              )
                              .toList(),
                          onChanged: _selectedMake == null
                              ? null
                              : (value) =>
                                    setState(() => _selectedModel = value),
                        ),
                        if (_selectedModel == VehicleData.other) ...[
                          SizedBox(height: 12.h),
                          CustomTextField(
                            controller: _customModelController,
                            hintText: 'Enter Your Model Name',
                          ),
                        ],
                        SizedBox(height: 20.h),

                        _buildFieldLabel('Manufacturing Year*'),
                        CustomDropdownField(
                          hintText: 'Select Year',
                          value: _selectedYear,
                          items: VehicleData.years
                              .map(
                                (year) => DropdownMenuItem(
                                  value: year,
                                  child: Text(year),
                                ),
                              )
                              .toList(),
                          onChanged: (value) =>
                              setState(() => _selectedYear = value),
                        ),
                        SizedBox(height: 20.h),

                        _buildFieldLabel('Vehicle Plate No*'),
                        CustomTextField(
                          controller: _plateController,
                          hintText: 'Enter Your Plate No(Zwrt-924)',
                        ),
                        SizedBox(height: 20.h),

                        _buildFieldLabel('Vehicle Color*'),
                        CustomDropdownField(
                          hintText: 'Select Your Color',
                          value: _selectedColor,
                          items: VehicleData.colors
                              .map(
                                (color) => DropdownMenuItem(
                                  value: color,
                                  child: Text(color),
                                ),
                              )
                              .toList(),
                          onChanged: (value) => setState(() {
                            _selectedColor = value;
                            // The rider-facing colour follows this pick until
                            // the driver overrides it below.
                            if (!_displayColourTouched &&
                                value != null &&
                                value != VehicleData.other) {
                              _displayColour = resolveVehicleColourName(value);
                            }
                          }),
                        ),
                        if (_selectedColor == VehicleData.other) ...[
                          SizedBox(height: 12.h),
                          CustomTextField(
                            controller: _customColorController,
                            hintText: 'Enter Your Color(Metallic Gold)',
                          ),
                        ],
                        SizedBox(height: 20.h),

                        VehicleFactsFields(
                          fieldLabel: _buildFieldLabel,
                          bodyType: _bodyType,
                          seats: _seats,
                          wheelchairAccessible: _wheelchair,
                          powertrain: _powertrain,
                          onBodyType: (v) => setState(() {
                            _bodyType = v;
                            // Silhouette body style follows the body type
                            // until the driver overrides it below.
                            if (!_bodyStyleTouched && v != null) {
                              _bodyStyle = bodyStyleForVehicleType(
                                legacyVehicleTypeFor(v),
                              );
                            }
                          }),
                          onSeats: (v) => setState(() => _seats = v),
                          onWheelchair: (v) => setState(() => _wheelchair = v),
                          onPowertrain: (v) => setState(() => _powertrain = v),
                        ),
                        if (_powertrain == 'electric') ...[
                          SizedBox(height: 8.h),
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: ElectricVehicleChip(),
                          ),
                        ],
                        SizedBox(height: 8.h),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Riden assigns your vehicle tag from these details.',
                            style: AppTypography.bodySmall(
                              Theme.of(context).brightness == Brightness.dark
                                  ? Colors.white54
                                  : Colors.black54,
                            ),
                          ),
                        ),

                        SizedBox(height: 20.h),
                        _buildFieldLabel('How riders will see your car*'),
                        ColourPickerField(
                          value: _displayColour,
                          onChanged: (v) => setState(() {
                            _displayColour = v;
                            _displayColourTouched = true;
                          }),
                        ),
                        SizedBox(height: 12.h),
                        DropdownButtonFormField<String>(
                          initialValue: _bodyStyle,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Body Style',
                            border: OutlineInputBorder(),
                          ),
                          items: _bodyStyles.entries
                              .map(
                                (e) => DropdownMenuItem(
                                  value: e.key,
                                  child: Text(e.value),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() {
                            _bodyStyle = v ?? 'sedan';
                            _bodyStyleTouched = true;
                          }),
                        ),
                        SizedBox(height: 12.h),
                        VehicleDisplayCard(
                          svgHeight: 110,
                          localPhotoPath: _photoPath,
                          vehicle: VehicleProfile(
                            driverId: '',
                            cityId: '',
                            make: _selectedMake ?? '',
                            model: _selectedModel == VehicleData.other
                                ? _customModelController.text.trim()
                                : (_selectedModel ?? ''),
                            year: int.tryParse(_selectedYear ?? '') ?? 0,
                            colorName: _displayColour ?? 'grey',
                            colorHex:
                                '#${(kRidenColours[_displayColour ?? 'grey']?.color.toARGB32() ?? 0xFF707070).toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
                            bodyStyle: _bodyStyle,
                            licensePlate: _plateController.text.trim().isEmpty
                                ? '—'
                                : _plateController.text.trim().toUpperCase(),
                            svgAssetPath:
                                'assets/vehicles/${_bodyStyle}_base.svg',
                          ),
                        ),
                        SizedBox(height: 12.h),
                        CarPhotoPicker(
                          photoPath: _photoPath,
                          onPicked: (p) => setState(() => _photoPath = p),
                        ),
                        SizedBox(height: 40.h),
                        Obx(
                          () => RidenSubmitButton(
                            text: 'Save',
                            isLoading: vehicleController.isLoading.value ||
                                vehicleController.isUploadingPhoto.value,
                            onTap: () async {
                              final String model =
                                  _selectedModel == VehicleData.other
                                  ? _customModelController.text.trim()
                                  : (_selectedModel ?? '');
                              final String color =
                                  _selectedColor == VehicleData.other
                                  ? _customColorController.text.trim()
                                  : (_selectedColor ?? '');

                              if (_selectedMake == null ||
                                  model.isEmpty ||
                                  _selectedYear == null ||
                                  color.isEmpty ||
                                  normalizePlate(_plateController.text).isEmpty ||
                                  _bodyType == null ||
                                  _seats == null ||
                                  _powertrain == null) {
                                RidenSnackbar.error(
                                  title: 'Error',
                                  message: 'Please fill all required fields',
                                );
                                return;
                              }
                              if (_photoPath == null) {
                                RidenSnackbar.error(
                                  title: 'Car photo needed',
                                  message: carPhotoRequiredMessage,
                                );
                                return;
                              }

                              bool success = await vehicleController
                                  .createVehicle(
                                    model: '$_selectedMake $model',
                                    plate: normalizePlate(_plateController.text),
                                    color: color,
                                    make: _selectedMake!,
                                    manufacturingYear: int.parse(
                                      _selectedYear!,
                                    ),
                                    facts: VehicleFacts(
                                      bodyType: _bodyType!,
                                      seats: int.parse(_seats!),
                                      wheelchairAccessible: _wheelchair,
                                      powertrain: _powertrain!,
                                    ),
                                  );

                              if (success) {
                                // Rider-facing silhouette profile (best-effort).
                                if (_displayColour != null) {
                                  vehicleController.saveDisplayProfile(
                                    make: _selectedMake ?? '',
                                    model: model,
                                    year: int.tryParse(_selectedYear!) ?? 0,
                                    colorName: _displayColour!,
                                    bodyStyle: _bodyStyle,
                                    licensePlate:
                                        normalizePlate(_plateController.text),
                                  );
                                }
                                // The real car photo (reviewed before riders
                                // see it) rides on the vehicle just saved.
                                if (_photoPath != null) {
                                  await vehicleController.uploadVehiclePhoto(
                                    _photoPath!,
                                    vehicleId: vehicleController
                                        .lastCreatedVehicleId.value,
                                  );
                                }
                                widget.onSave();
                              }
                            },
                          ),
                        ),
                        SizedBox(height: 20.h),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        )),
      ),
    );
  }

  Widget _buildFieldLabel(String label) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8.0.h, left: 4.w),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          label,
          style: AppTypography.label(
            Theme.of(context).brightness == Brightness.dark
                ? Colors.white.withValues(alpha: 0.9)
                : Colors.black,
          ),
        ),
      ),
    );
  }
}
