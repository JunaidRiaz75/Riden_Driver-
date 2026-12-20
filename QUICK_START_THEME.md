# Quick Start: Theme System

## 🚀 Fast Setup

### 1. **Run the App**
```bash
flutter pub get
flutter run
```

### 2. **Navigate to Settings**
- Tap menu button → Settings
- Scroll to "Appearance" section

### 3. **Try It Out**

#### Option A: Manual Theme (Fastest)
```
✓ Toggle "Dark Theme" or "Light Theme"
✓ Watch app switch immediately
✓ Changes apply in real-time
```

#### Option B: Automatic Time-Based (Full Feature)
```
✓ Turn ON "Auto Theme by Time"
✓ Set Evening time: 6 PM (18:00)
✓ Set Morning time: 6 AM (06:00)
✓ Wait for your custom time OR
✓ Change system time to test
```

## 📱 What to See

### Light Theme (Evening)
- ☀️ White/cream background
- 🔤 Dark text (easier on eyes at night)
- 📦 Clean, minimal look
- ✨ Soft shadows

### Dark Theme (Morning)
- 🌙 Dark navy background
- 🔤 White/light text
- 🎨 Accent cyan/blue colors
- ✨ Professional appearance

## 🧪 Testing Checklist

- [ ] Manual Dark Theme works
- [ ] Manual Light Theme works
- [ ] Toggle switches immediately
- [ ] Auto Theme ON/OFF toggle works
- [ ] Time picker opens (tap evening/morning times)
- [ ] Selected theme shows checkmark icon
- [ ] Theme persists while scrolling through app
- [ ] All screens respect theme

## ⚙️ Configuration

### Default Times
- **Evening (Light Theme)**: 6:00 PM - 6:00 AM
- **Morning (Dark Theme)**: 6:00 AM - 6:00 PM

### Change Defaults (In Code)
Edit `lib/theme/theme_controller.dart`:
```dart
final Rx<TimeOfDay> eveningStartTime = 
  const TimeOfDay(hour: 18, minute: 0).obs;

final Rx<TimeOfDay> morningStartTime = 
  const TimeOfDay(hour: 6, minute: 0).obs;
```

## 🎨 Theme Colors Reference

| Element | Light Theme | Dark Theme |
|---------|-----------|-----------|
| Background | #FAF9F8 | #18192B |
| Text Primary | #1A1A1A | #FFFFFF |
| Text Secondary | #555555 | #BDBDBD |
| Primary Red | #FF161F | #FF161F |
| Accent | N/A | #12C5ED |

## 📝 Code Example: Use in Your Screens

```dart
import 'package:riden_driver_app/theme/theme_controller.dart';
import 'package:get/get.dart';

class MyScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return GetBuilder<ThemeController>(
      builder: (themeController) {
        return Container(
          color: themeController.isDark 
            ? Colors.black 
            : Colors.white,
          child: Text(
            'Current theme: ${themeController.isDark ? "Dark" : "Light"}',
            style: TextStyle(
              color: themeController.isDark 
                ? Colors.white 
                : Colors.black,
            ),
          ),
        );
      },
    );
  }
}
```

## 🔍 Verify Installation

### Check 1: Settings Page
```
✓ Open app → Menu → Settings
✓ Look for "Appearance" section
✓ See "Auto Theme by Time" toggle
```

### Check 2: Theme Switching
```
✓ Toggle "Dark Theme" → goes dark
✓ Toggle "Light Theme" → goes light
```

### Check 3: Time Configuration
```
✓ Enable "Auto Theme by Time"
✓ Tap on time fields
✓ Time picker dialog appears
```

## 🐛 Troubleshooting

### Issue: "Appearance" section not visible
**Solution**: 
- Rebuild app: `flutter clean && flutter pub get && flutter run`
- Restart hot reload

### Issue: Theme not changing
**Solution**:
- Check GetX integration
- Verify ThemeController in initial_binding.dart
- Try full app restart

### Issue: Time picker won't open
**Solution**:
- Ensure Material library imported
- Check system date/time correct
- Restart app

## 📚 Full Documentation

See `THEME_GUIDE.md` for complete feature documentation

See `THEME_IMPLEMENTATION_SUMMARY.md` for technical details

## ✅ Common Tasks

### Enable Auto Theme for Users
```dart
final themeController = Get.find<ThemeController>();
themeController.enableTimeBasedTheme();
```

### Force Dark Theme
```dart
themeController.setDark();
```

### Force Light Theme
```dart
themeController.setLight();
```

### Listen to Theme Changes
```dart
Obx(() {
  print('Current theme: ${themeController.isDark}');
});
```

### Custom Time-Based Theme
```dart
themeController.enableTimeBasedTheme(
  eveningStart: const TimeOfDay(hour: 20, minute: 0),  // 8 PM
  morningStart: const TimeOfDay(hour: 7, minute: 0),   // 7 AM
);
```

## 🎯 Next Steps

1. **Test thoroughly** - Try all theme combinations
2. **Get user feedback** - See if times work for them
3. **Customize if needed** - Adjust colors/times as desired
4. **Consider persistence** - Save preferences to device
5. **Add animations** - Smooth theme transitions (optional)

## 💡 Tips

- Use light theme for evening driving (less distracting)
- Use dark theme for daytime (better visibility in sun)
- Customize times based on user location/season
- Test in both themes before publishing

---

**Enjoy your new theme system! 🎉**

Need help? Check the full documentation files or the code comments.
