import 'package:flutter/material.dart';

/// Riden city registry — add a new entry here when launching in a new city.
/// city_id format: {city}_{province/state}_{country_code}
/// Backend city_registry.py must stay in sync with this list.
const Map<String, CityEntry> kRidenCities = {
  'winnipeg_mb_ca':   CityEntry('Winnipeg, MB',         '🇨🇦'),
  'vancouver_bc_ca':  CityEntry('Vancouver, BC',        '🇨🇦'),
  'toronto_on_ca':    CityEntry('Toronto, ON',          '🇨🇦'),
  'calgary_ab_ca':    CityEntry('Calgary, AB',          '🇨🇦'),
  'brisbane_qld_au':  CityEntry('Brisbane, QLD',        '🇦🇺'),
  'sydney_nsw_au':    CityEntry('Sydney, NSW',          '🇦🇺'),
  'melbourne_vic_au': CityEntry('Melbourne, VIC',       '🇦🇺'),
  'phoenix_az_us':    CityEntry('Phoenix, AZ',          '🇺🇸'),
  'pakistan_pk':      CityEntry('Pakistan Nationwide',  '🇵🇰'),
};

class CityEntry {
  final String label;
  final String flag;
  const CityEntry(this.label, this.flag);
}

class CityPickerField extends StatelessWidget {
  final String?              value;
  final ValueChanged<String> onChanged;

  const CityPickerField({
    super.key,
    required this.onChanged,
    this.value,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue:      value,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'City',
        hintText:  'Select your city',
        border:    OutlineInputBorder(),
      ),
      items: kRidenCities.entries.map((e) {
        return DropdownMenuItem(
          value: e.key,
          child: Row(
            children: [
              Text(e.value.flag, style: const TextStyle(fontSize: 18)),
              const SizedBox(width: 10),
              Text(e.value.label),
            ],
          ),
        );
      }).toList(),
      onChanged: (v) { if (v != null) onChanged(v); },
      validator: (v) => v == null ? 'Please select your city' : null,
    );
  }
}
