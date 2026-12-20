/// Static pick lists for the driver vehicle registration form.
class VehicleData {
  VehicleData._();

  /// Make → common models sold in North America.
  static const Map<String, List<String>> makesAndModels = {
    'Acura': ['ILX', 'Integra', 'MDX', 'RDX', 'TLX'],
    'Audi': ['A3', 'A4', 'A5', 'A6', 'Q3', 'Q5', 'Q7', 'e-tron'],
    'BMW': ['2 Series', '3 Series', '5 Series', 'X1', 'X3', 'X5', 'i4'],
    'Buick': ['Enclave', 'Encore', 'Envision'],
    'Cadillac': ['CT4', 'CT5', 'Escalade', 'XT4', 'XT5'],
    'Chevrolet': [
      'Blazer', 'Bolt EV', 'Camaro', 'Cruze', 'Equinox', 'Impala',
      'Malibu', 'Silverado', 'Suburban', 'Tahoe', 'Trailblazer', 'Traverse', 'Trax',
    ],
    'Chrysler': ['300', 'Pacifica'],
    'Dodge': ['Challenger', 'Charger', 'Durango', 'Grand Caravan', 'Journey'],
    'Ford': [
      'Bronco', 'EcoSport', 'Edge', 'Escape', 'Explorer', 'F-150',
      'Fiesta', 'Focus', 'Fusion', 'Mustang', 'Mustang Mach-E', 'Ranger', 'Taurus',
    ],
    'Genesis': ['G70', 'G80', 'GV70', 'GV80'],
    'GMC': ['Acadia', 'Canyon', 'Sierra', 'Terrain', 'Yukon'],
    'Honda': [
      'Accord', 'Civic', 'CR-V', 'Fit', 'HR-V', 'Odyssey', 'Passport', 'Pilot', 'Ridgeline',
    ],
    'Hyundai': [
      'Accent', 'Elantra', 'Ioniq 5', 'Kona', 'Palisade', 'Santa Fe', 'Sonata', 'Tucson', 'Venue',
    ],
    'Infiniti': ['Q50', 'QX50', 'QX60', 'QX80'],
    'Jeep': [
      'Cherokee', 'Compass', 'Gladiator', 'Grand Cherokee', 'Renegade', 'Wrangler',
    ],
    'Kia': [
      'EV6', 'Forte', 'K5', 'Niro', 'Optima', 'Rio', 'Sedona', 'Seltos',
      'Sorento', 'Soul', 'Sportage', 'Stinger', 'Telluride',
    ],
    'Land Rover': ['Defender', 'Discovery', 'Range Rover', 'Range Rover Sport'],
    'Lexus': ['ES', 'IS', 'NX', 'RX', 'UX'],
    'Lincoln': ['Aviator', 'Corsair', 'Nautilus', 'Navigator'],
    'Mazda': ['CX-3', 'CX-30', 'CX-5', 'CX-9', 'Mazda3', 'Mazda6', 'MX-5'],
    'Mercedes-Benz': [
      'A-Class', 'C-Class', 'CLA', 'E-Class', 'GLA', 'GLB', 'GLC', 'GLE', 'S-Class',
    ],
    'Mini': ['Clubman', 'Cooper', 'Countryman'],
    'Mitsubishi': ['Eclipse Cross', 'Mirage', 'Outlander', 'RVR'],
    'Nissan': [
      'Altima', 'Ariya', 'Frontier', 'Kicks', 'Leaf', 'Maxima', 'Murano',
      'Pathfinder', 'Qashqai', 'Rogue', 'Sentra', 'Titan', 'Versa',
    ],
    'Polestar': ['Polestar 2', 'Polestar 3'],
    'Porsche': ['Cayenne', 'Macan', 'Panamera', 'Taycan'],
    'Ram': ['1500', '2500', 'ProMaster'],
    'Rivian': ['R1S', 'R1T'],
    'Subaru': [
      'Ascent', 'Crosstrek', 'Forester', 'Impreza', 'Legacy', 'Outback', 'WRX',
    ],
    'Tesla': ['Model 3', 'Model S', 'Model X', 'Model Y'],
    'Toyota': [
      '4Runner', 'Avalon', 'Camry', 'C-HR', 'Corolla', 'Corolla Cross',
      'Highlander', 'Prius', 'RAV4', 'Sienna', 'Tacoma', 'Tundra', 'Venza', 'Yaris',
    ],
    'Volkswagen': [
      'Atlas', 'Golf', 'ID.4', 'Jetta', 'Passat', 'Taos', 'Tiguan',
    ],
    'Volvo': ['S60', 'S90', 'XC40', 'XC60', 'XC90'],
  };

  static List<String> get makes => makesAndModels.keys.toList();

  /// Entry appended to model/color lists for anything not listed.
  static const String other = 'Other';

  static List<String> modelsFor(String? make) {
    final models = makesAndModels[make] ?? const [];
    return [...models, other];
  }

  /// The API accepts 1990 onward; each market's maximum age is enforced
  /// server-side and its message is shown to the driver.
  static List<String> get years {
    final current = DateTime.now().year;
    return [for (var y = current + 1; y >= 1990; y--) y.toString()];
  }

  static const List<String> colors = [
    'Black', 'White', 'Silver', 'Grey', 'Blue', 'Red', 'Green', 'Brown',
    'Beige', 'Gold', 'Orange', 'Yellow', 'Purple', 'Maroon', other,
  ];
}
