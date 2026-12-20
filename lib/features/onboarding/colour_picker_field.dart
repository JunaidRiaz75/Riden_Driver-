import 'package:flutter/material.dart';

/// MPI-aligned colour labels (Manitoba) — same values work globally.
/// Add new colours here if a market requires them; backend enum must match.
const Map<String, ColourEntry> kRidenColours = {
  'white':     ColourEntry('White',     Color(0xFFF0F0F0)),
  'silver':    ColourEntry('Silver',    Color(0xFFB8B8B8)),
  'grey':      ColourEntry('Grey',      Color(0xFF707070)),
  'black':     ColourEntry('Black',     Color(0xFF1C1C1E)),
  'red':       ColourEntry('Red',       Color(0xFFC0392B)),
  'blue':      ColourEntry('Blue',      Color(0xFF1A3A8A)),
  'dark_blue': ColourEntry('Dark Blue', Color(0xFF0D1F4E)),
  'green':     ColourEntry('Green',     Color(0xFF27AE60)),
  'yellow':    ColourEntry('Yellow',    Color(0xFFF1C40F)),
  'orange':    ColourEntry('Orange',    Color(0xFFE67E22)),
  'brown':     ColourEntry('Brown',     Color(0xFF6B4423)),
  'gold':      ColourEntry('Gold',      Color(0xFFB8860B)),
  'tan':       ColourEntry('Tan',       Color(0xFFC19A6B)),
  'burgundy':  ColourEntry('Burgundy',  Color(0xFF7B0B2B)),
  'purple':    ColourEntry('Purple',    Color(0xFF6C3483)),
  'beige':     ColourEntry('Beige',     Color(0xFFC8B89A)),
};

class ColourEntry {
  final String label;
  final Color  color;
  const ColourEntry(this.label, this.color);
}

class ColourPickerField extends StatelessWidget {
  final String?              value;
  final ValueChanged<String> onChanged;

  const ColourPickerField({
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
        labelText: 'Vehicle Colour',
        hintText:  'Match to your registration document',
        border:    OutlineInputBorder(),
      ),
      items: kRidenColours.entries.map((e) {
        return DropdownMenuItem(
          value: e.key,
          child: Row(
            children: [
              Container(
                width: 18, height: 18,
                decoration: BoxDecoration(
                  color:  e.value.color,
                  shape:  BoxShape.circle,
                  border: Border.all(color: Colors.black12),
                ),
              ),
              const SizedBox(width: 10),
              Text(e.value.label),
            ],
          ),
        );
      }).toList(),
      onChanged: (v) { if (v != null) onChanged(v); },
      validator: (v) => v == null ? 'Please select a colour' : null,
    );
  }
}
