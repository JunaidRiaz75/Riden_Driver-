# Riden Driver App - Theme System Guide

## Overview

The Riden Driver App now features an advanced theme system with:
- **Light Theme (Evening Mode)**: Clean, white interface optimized for evening/night use
- **Dark Theme (Morning Mode)**: Rich, dark interface optimized for daytime use
- **Automatic Time-Based Switching**: Automatically switches themes based on time of day
- **Manual Theme Control**: Users can manually select their preferred theme

## Features

### 1. **Automatic Time-Based Theme Switching**

The app can automatically switch between light and dark themes based on the time of day:

- **Evening (Default: 6 PM - 6 AM)**: Light/White Theme activated
  - Clean white backgrounds
  - Dark text for optimal readability
  - Reduced eye strain in low-light conditions

- **Morning (Default: 6 AM - 6 PM)**: Dark Theme activated
  - Dark backgrounds with accent colors
  - Premium look and feel
  - Optimized for bright daylight

### 2. **User Control in Settings**

Users can access theme preferences in the **Settings** screen:

**Appearance Section:**
1. **Auto Theme by Time** - Toggle to enable/disable automatic time-based switching
2. **Evening (White Theme)** - Set custom time for white theme activation (if auto mode enabled)
3. **Morning (Dark Theme)** - Set custom time for dark theme activation (if auto mode enabled)
4. **Manual Theme Selection**:
   - Dark Theme - Force dark theme
   - Light Theme - Force light theme

## Theme Colors

### Light Theme (Evening)
```
Background: #FAF9F8 (Soft white)
Cards: #FFFFFF (Pure white)
Text Primary: #1A1A1A (Deep dark)
Text Secondary: #555555 (Medium gray)
Border: #E8E8E8 (Light gray)
Primary Red: #FF161F
```

### Dark Theme (Morning)
```
Background: #18192B (Deep navy)
Cards: #0D0D0D (Dark gray)
Text Primary: #FFFFFF (White)
Text Secondary: #BDBDBD (Light gray)
Text Hint: #757575 (Medium gray)
Primary Red: #FF161F
Accent Cyan: #12C5ED
```

## Implementation Details

### Files Modified/Created

1. **lib/theme/theme_controller.dart** (Enhanced)
   - Added `useTimeBasedTheme` - Toggle for automatic switching
   - Added `eveningStartTime` - Configurable evening start time
   - Added `morningStartTime` - Configurable morning start time
   - Added `enableTimeBasedTheme()` - Activate automatic switching
   - Added `disableTimeBasedTheme()` - Disable automatic switching
   - Periodic timer checks every minute for time-based updates

2. **lib/theme/app_theme.dart** (Enhanced)
   - Improved light theme with soft gradients
   - Enhanced dark theme with better text styling
   - Consistent typography across themes
   - Better color contrasts for accessibility

3. **lib/theme/app_colors.dart** (Enhanced)
   - New light theme color palette
   - Improved color definitions with proper opacity
   - Enhanced contrast ratios for WCAG compliance

4. **lib/main.dart** (Updated)
   - Integrated GetBuilder for real-time theme updates
   - Dynamic theme mode switching via ThemeController

5. **lib/widgets/theme_preferences.dart** (New)
   - Complete UI component for theme settings
   - Time picker integration
   - Toggle switches for automatic mode
   - Visual feedback for selected theme

6. **lib/Menu/Settings/settings_sheet.dart** (Updated)
   - Integrated ThemePreferences widget
   - Organized settings into sections (Appearance, Account)
   - Improved settings layout

## How to Use

### For Users

1. **Enable Automatic Theme Switching**:
   - Go to Settings → Appearance
   - Toggle "Auto Theme by Time" ON
   - (Optional) Customize evening and morning times

2. **Set Custom Times**:
   - Tap "Evening (White Theme)" to set when white theme starts
   - Tap "Morning (Dark Theme)" to set when dark theme starts
   - Times are checked every minute

3. **Manual Theme Selection**:
   - Turn off "Auto Theme by Time"
   - Select "Dark Theme" or "Light Theme"

### For Developers

#### Getting the Theme Controller

```dart
import 'package:riden_driver_app/theme/theme_controller.dart';
import 'package:get/get.dart';

final themeController = Get.find<ThemeController>();
```

#### Check Current Theme

```dart
bool isDark = themeController.isDark;
ThemeMode mode = themeController.themeMode.value;
```

#### Change Theme Programmatically

```dart
// Set dark theme
themeController.setDark();

// Set light theme
themeController.setLight();

// Toggle between themes
themeController.toggleTheme();

// Enable automatic switching (6 PM to 6 AM = white, 6 AM to 6 PM = dark)
themeController.enableTimeBasedTheme();

// Enable with custom times
themeController.enableTimeBasedTheme(
  eveningStart: const TimeOfDay(hour: 19, minute: 0), // 7 PM
  morningStart: const TimeOfDay(hour: 7, minute: 0),  // 7 AM
);

// Disable automatic switching
themeController.disableTimeBasedTheme();
```

#### Listen to Theme Changes

```dart
Obx(() {
  Text('Current theme: ${themeController.themeMode.value}');
});
```

#### Use Theme Colors

```dart
import 'package:riden_driver_app/theme/app_colors.dart';

// Light theme colors
Container(
  color: AppColors.lightBackground,
  child: Text(
    'Light theme text',
    style: TextStyle(color: AppColors.textDark),
  ),
);

// Dark theme colors
Container(
  color: RidenColors.backgroundBase,
  child: Text(
    'Dark theme text',
    style: TextStyle(color: RidenColors.textPrimary),
  ),
);
```

## Theme Switching Logic

The automatic theme switching works as follows:

```
Current Time: 18:00 (6 PM)
Evening Start: 18:00
Morning Start: 06:00

If (currentTime >= 18:00 OR currentTime < 06:00):
  → Use Light Theme (White)
Else:
  → Use Dark Theme (Dark)
```

The check runs every minute to ensure accuracy.

## Performance Notes

- Lightweight implementation with minimal overhead
- Timer runs every minute (not continuously)
- Theme updates trigger via GetX reactive system
- No animations during theme switch (can be added if needed)

## Future Enhancements

Consider these potential improvements:

1. **Animated Theme Transitions**: Smooth fade/slide during theme switches
2. **System Integration**: Follow system theme preferences
3. **Theme Customization**: Allow users to create custom color themes
4. **Sunrise/Sunset Integration**: Use device location to auto-switch at sunrise/sunset
5. **Theme Persistence**: Save user preferences to local storage
6. **Additional Themes**: Add more theme options (high contrast, etc.)

## Troubleshooting

### Theme Not Changing
- Check if "Auto Theme by Time" is enabled
- Verify the current time is within the threshold
- Restart the app to sync timer

### Theme Not Persisting
- Currently, themes are not saved to local storage
- Theme resets to dark on app restart (default)
- Future versions can add persistence

### Time Picker Not Working
- Ensure you're on the latest version
- Check that your device time is correct
- Try manually selecting a theme first

## Support

For issues or feature requests related to the theme system, please check:
- [Figma Design File](https://www.figma.com/design/9PtNmp8l5YxTJiYtTFGErX/Riden-Driver-App)
- Theme controller documentation in code
- Settings screen in-app help
