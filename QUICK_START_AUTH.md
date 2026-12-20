# Quick Start - Authentication Setup

## ⚡ 5-Minute Setup

### Step 1: Start the Python Backend
```bash
cd "E:\New folder\RidenApi"

# Activate virtual environment
venv\Scripts\activate

# Start the API server
uvicorn app.main:app --reload --port 8000
```

**Expected output:**
```
Uvicorn running on http://127.0.0.1:8000
```

### Step 2: Verify Backend is Running
Open in browser: `http://localhost:8000/`

Should see:
```json
{"message": "Riden Backend Running"}
```

### Step 3: Run Flutter App
```bash
# In Flutter project directory
flutter run
```

### Step 4: Test Sign-Up
1. Click "Sign Up" button
2. Fill in form:
   - First Name: `John`
   - Last Name: `Doe`
   - Gender: `Male`
   - Phone: `+11234567890`
   - Email: `john@example.com`
   - Password: `test123456`
3. Click "Sign Up" button
4. Should navigate to Verification Screen

### Step 5: Test Sign-In
1. Click "Sign In" button
2. Fill in:
   - Email: `john@example.com`
   - Password: `test123456`
3. Click "Sign In" button
4. Should navigate to Home Screen

---

## 📱 What's Stored in SharedPreferences

After login/signup, these values are saved locally:

```
✅ auth_token          - JWT access token (use in API calls)
✅ refresh_token       - For token renewal
✅ user_id             - User identifier
✅ user_name           - Full name
✅ user_email          - Email
✅ user_phone          - Phone number
✅ user_gender         - Gender
✅ is_logged_in        - Login status
✅ is_approved         - Verification status
✅ has_vehicle         - Vehicle ownership
```

---

## 🔧 Configuration

### Change API URL
File: `lib/Config/constants.dart`

```dart
// Local Development (default)
static const String baseUrl = 'http://localhost:8000/auth';

// Or Remote Production
static const String baseUrl = 'https://your-domain.com/auth';
```

### Change JWT Secret (Backend)
File: `E:\New folder\RidenApi\.env`

```env
JWT_SECRET_KEY=your-super-secret-key-here
```

---

## 🐛 Common Issues

### "Connection error. Please check if API is running."
- ✅ Is Python backend running? Check terminal
- ✅ Is it on `localhost:8000`?
- ✅ Is MongoDB running?

### "Email already exists"
- ✅ Use a different email address
- ✅ Or delete user from MongoDB and try again

### "Invalid credentials"
- ✅ Check email and password spelling
- ✅ Make sure user was created successfully

---

## 📊 API Response Format

### Successful Sign-Up (201)
```json
{
  "access_token": "eyJhbGciOiJIUzI1NiIs...",
  "refresh_token": "eyJhbGciOiJIUzI1NiIs...",
  "token_type": "bearer"
}
```

### Successful Login (200)
```json
{
  "access_token": "eyJhbGciOiJIUzI1NiIs...",
  "refresh_token": "eyJhbGciOiJIUzI1NiIs...",
  "token_type": "bearer"
}
```

### Error Response (400/401)
```json
{
  "detail": "Email already exists"
}
```

---

## 🚀 Next: Using Auth Token

All future API calls should include the auth token:

```dart
headers: {
  'Authorization': 'Bearer ${authController.token.value}',
  'Content-Type': 'application/json',
}
```

Example:
```dart
final response = await http.get(
  Uri.parse('http://localhost:8000/driver/profile'),
  headers: {
    'Authorization': 'Bearer ${authController.token.value}',
    'Accept': 'application/json',
  },
);
```

---

## ✅ Checklist

- [ ] Python backend running on `localhost:8000`
- [ ] MongoDB running locally
- [ ] Redis running locally (optional)
- [ ] Flutter app pointing to correct API URL
- [ ] Sign-up test successful
- [ ] Sign-in test successful
- [ ] SharedPreferences has auth_token
- [ ] User can logout and clear data

---

## 📚 Full Documentation

See `AUTHENTICATION_SETUP.md` for detailed documentation on:
- Backend setup
- API endpoints
- Security best practices
- Testing with Postman
- Troubleshooting guide
