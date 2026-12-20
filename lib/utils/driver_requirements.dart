/// Sign-up requirement lines that differ by country. The country comes
/// from [CountryService.detect] (GPS, then device locale).
class DriverRequirements {
  DriverRequirements._();

  /// The licence line on the requirements sheet. "Class 4" is Canadian
  /// licensing; Australia issues full (open) licences by state, and other
  /// countries get a plain full-licence line.
  static String licence(String? iso) {
    switch (iso?.toUpperCase()) {
      case 'CA':
        return 'Licence : At least a Class 4 Licence';
      case 'AU':
        return 'Licence : Full (Open) Australian Licence';
      default:
        return "Licence : Full Driver's Licence";
    }
  }
}
