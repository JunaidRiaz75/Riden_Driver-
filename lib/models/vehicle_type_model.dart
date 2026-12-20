class VehicleTypeModel {
  final dynamic id;
  final String mainCategory;
  final String category;
  final String capacity;
  final String carDetails;
  final String imagePath;
  final String? description;

  VehicleTypeModel({
    required this.id,
    required this.mainCategory,
    required this.category,
    required this.capacity,
    required this.carDetails,
    required this.imagePath,
    this.description,
  });

  factory VehicleTypeModel.fromJson(Map<String, dynamic> json) {
    // Backend /ride-types/ uses `name` + an int `capacity`; older mock/`/vehicle
    // /types` uses `category` + a string capacity. Accept both shapes.
    final cap = json['capacity'] ?? json['seating_capacity'];
    final capacityStr = cap is num
        ? '${cap.toInt()} Passengers'
        : (cap?.toString() ?? '4 Passengers');
    return VehicleTypeModel(
      id: json['id'],
      mainCategory: json['group_label']?.toString() ?? json['main_category']?.toString() ?? json['vehicle_category']?.toString() ?? 'Standard',
      category: json['category']?.toString() ?? json['name']?.toString() ?? '',
      capacity: capacityStr,
      carDetails:
          json['car_details']?.toString() ?? json['description']?.toString() ?? '',
      imagePath: json['icon_url']?.toString() ?? json['image_path']?.toString() ?? json['image']?.toString() ?? '',
      description: json['description']?.toString() ?? json['subtitle']?.toString(),
    );
  }

  String get displayName => category;

  @override
  String toString() => displayName;
}
