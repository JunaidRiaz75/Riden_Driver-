# Riden Driver App - Authentication Setup Guide

## Overview
The Riden Driver App now uses a **Python FastAPI backend** for authentication with JWT tokens and MongoDB database. User credentials are securely stored in **SharedPreferences** after successful login.

---

## Architecture

### Frontend (Flutter)
- **Sign-up Screen**: `lib/auth/sign_up_screen.dart`
- **Sign-in Screen**: `lib/auth/sign_in_screen.dart`
- **Auth Controller**: `lib/controllers/auth_controller.dart`
- **API Constants**: `lib/Config/constants.dart`

### Backend (Python FastAPI)
- **Location**: `E:\New folder\RidenApi`
- **Framework**: FastAPI + Uvicorn
- **Database**: MongoDB (Beanie ORM)
- **Authentication**: JWT (access_token + refresh_token)

---

## Backend Setup (Python)

### 1. Install Dependencies
```bash
cd "E:\New folder\RidenApi"
python -m venv venv
venv\Scripts\activate  # On Windows
pip install -r requirements.txt
```

### 2. MongoDB Setup
- Install MongoDB Community Edition or use MongoDB Atlas
- Update `.env` file with your MongoDB URL
- Default local URL: `mongodb://localhost:27017`

### 3. Redis Setup (Optional)
- Install Redis or use cloud Redis
- Update `REDIS_URL` in `.env`
- Default local URL: `redis://localhost:6379`

### 4. Configure Environment (.env)
```env
APP_NAME=Riden Backend
MONGODB_URL=mongodb://localhost:27017
DATABASE_NAME=riden
JWT_SECRET_KEY=super-secret-key
JWT_ALGORITHM=HS256
ACCESS_TOKEN_EXPIRE_MINUTES=60
REFRESH_TOKEN_EXPIRE_DAYS=30
REDIS_URL=redis://localhost:6379
```

### 5. Run the Backend
```bash
uvicorn app.main:app --reload --port 8000
```

The API will be available at: `http://localhost:8000`

---

## Firebase Android sign-in setup

The Android app must be registered in Firebase as `com.riden.driver` (Firebase
app ID `1:900179683499:android:517fa8353e4e381d686fee`). The `firebase.json`
FlutterFire configuration must point to this app, not the separate
`com.example.riden_driver_app` registration.

In Firebase Console, open **Project settings > Your apps > Android app** and
add the SHA-1 and SHA-256 fingerprints for every certificate used to sign the
app. The local debug signing fingerprints are:

- SHA-1: `12:84:FE:BE:1C:AB:0E:79:B4:33:20:4F:70:0A:95:D4:09:36:3F:D3`
- SHA-256: `6E:5E:40:95:C4:DD:61:75:98:10:22:E1:56:77:B9:32:5A:B8:A6:BD:FE:66:29:68:1E:9C:F6:E4:B8:45:C1:E1`

- For local debug builds, get the fingerprints with
  `cd android` followed by `.\gradlew signingReport` on Windows.
- For Google Play installs, add the **App signing** certificate fingerprints
  from Play Console (the upload certificate alone is not sufficient).

Enable the **Google** and **Phone** providers in **Authentication > Sign-in
method**. SHA-1 is needed for Google OAuth and reCAPTCHA fallback; SHA-256 is
needed for Android Play Integrity phone verification. After updating the
fingerprints, download the updated `google-services.json` for `com.riden.driver`
and replace `android/app/google-services.json`. Allow Firebase configuration
changes to propagate, then rebuild and reinstall the app. A phone-auth message
that Play Integrity and reCAPTCHA both failed indicates Firebase could not
verify the installed app; check that its package name and signing certificate
are registered, especially when testing a Play-installed release.

---

## Backend API Endpoints

### Authentication Endpoints

#### Register (Signup)
```
POST /auth/signup
Content-Type: application/json

Request:
{
  "first_name": "John",
  "last_name": "Doe",
  "email": "john@example.com",
  "phone": "+1234567890",
  "password": "securepassword"
}

Response (201):
{
  "access_token": "eyJhbGciOiJIUzI1NiIs...",
  "refresh_token": "eyJhbGciOiJIUzI1NiIs...",
  "token_type": "bearer"
}

Error Response (400):
{
  "detail": "Email already exists"
}
```

#### Login
```
POST /auth/login
Content-Type: application/json

Request:
{
  "email": "john@example.com",
  "password": "securepassword"
}

Response (200):
{
  "access_token": "eyJhbGciOiJIUzI1NiIs...",
  "refresh_token": "eyJhbGciOiJIUzI1NiIs...",
  "token_type": "bearer"
}

Error Response (401):
{
  "detail": "Invalid credentials"
}
```

#### Logout
```
POST /auth/logout
Content-Type: application/json

Request:
{
  "refresh_token": "eyJhbGciOiJIUzI1NiIs..."
}

Response (200):
{
  "message": "Logged out successfully"
}
```

---

## Frontend Integration

### 1. Update API URL
In `lib/Config/constants.dart`:

**For Local Development:**
```dart
static const String baseUrl = 'http://localhost:8000/auth';
```

**For Remote Server:**
```dart
static const String baseUrl = 'https://your-api-domain.com/auth';
```

### 2. Sign-Up Flow
1. User enters: First Name, Last Name, Email, Phone, Password, Gender
2. `AuthController.register()` sends request to `/auth/signup`
3. On success:
   - Access token & refresh token saved to SharedPreferences
   - User data stored (name, email, phone, etc.)
   - Navigate to VerificationScreen
4. On error: Display error message to user

### 3. Sign-In Flow
1. User enters: Email & Password
2. `AuthController.login()` sends request to `/auth/login`
3. On success:
   - Access token & refresh token saved to SharedPreferences
   - Navigate to HomeScreen
4. On error: Display error message to user

### 4. SharedPreferences Storage
The following data is automatically saved after successful authentication:

```
auth_token          - JWT access token (for API requests)
refresh_token       - JWT refresh token (for token renewal)
user_id             - User's unique identifier
first_name          - First name
last_name           - Last name
user_name           - Full name
user_email          - Email address
user_phone          - Phone number
user_gender         - Gender
user_avatar         - Avatar URL
is_logged_in        - Boolean login status
is_approved         - Boolean approval status
has_vehicle         - Boolean vehicle status
local_profile_image - Path to profile image if uploaded
```

### 5. Using Auth Token in API Requests
All authenticated API requests should include the Bearer token:

```dart
// Example in other API calls
headers: {
  'Authorization': 'Bearer ${authController.token.value}',
  'Content-Type': 'application/json',
  'Accept': 'application/json',
}
```

---

## AuthController Methods

### register()
Registers a new driver account.

```dart
bool success = await authController.register(
  firstName: 'John',
  lastName: 'Doe',
  email: 'john@example.com',
  password: 'securepassword',
  passwordConfirmation: 'securepassword',
  phone: '+1234567890',
  gender: 'Male',
  profileImage: null, // Optional
);
```

### login()
Logs in an existing driver.

```dart
bool success = await authController.login(
  email: 'john@example.com',
  password: 'securepassword',
);
```

### logout()
Logs out the current user and clears all stored data.

```dart
await authController.logout();
```

### saveUserData()
Saves user data to SharedPreferences (called automatically after successful auth).

```dart
await authController.saveUserData(
  id: 'user123',
  firstName: 'John',
  lastName: 'Doe',
  name: 'John Doe',
  email: 'john@example.com',
  phone: '+1234567890',
  gender: 'Male',
  avatar: '',
  authToken: 'access_token_here',
  refreshToken: 'refresh_token_here',
  isApprvd: false,
  hasVeh: false,
);
```

### loadUserData()
Loads user data from SharedPreferences on app startup (called automatically in onInit).

```dart
// Called automatically in AuthController.onInit()
await authController.loadUserData();
```

---

## User Model (Python Backend)

The User model in MongoDB stores:
- `first_name` (string)
- `last_name` (string)
- `email` (unique email)
- `phone` (phone number)
- `password_hash` (hashed password)
- `role` (DRIVER, PASSENGER, or ADMIN)
- `is_active` (boolean)
- `is_verified` (boolean)
- `created_at` (datetime)
- `updated_at` (datetime)

---

## Testing Authentication

### Using cURL
```bash
# Register
curl -X POST "http://localhost:8000/auth/signup" \
  -H "Content-Type: application/json" \
  -d '{
    "first_name": "John",
    "last_name": "Doe",
    "email": "john@example.com",
    "phone": "+1234567890",
    "password": "securepassword"
  }'

# Login
curl -X POST "http://localhost:8000/auth/login" \
  -H "Content-Type: application/json" \
  -d '{
    "email": "john@example.com",
    "password": "securepassword"
  }'
```

### Using Postman
1. Open Postman
2. Create new POST request to `http://localhost:8000/auth/signup`
3. Set headers: `Content-Type: application/json`
4. Add body:
```json
{
  "first_name": "John",
  "last_name": "Doe",
  "email": "john@example.com",
  "phone": "+1234567890",
  "password": "securepassword"
}
```

---

## Troubleshooting

### Error: "Connection error. Please check if API is running."
- Ensure Python backend is running on `http://localhost:8000`
- Check if MongoDB is running
- Verify `.env` configuration
- Check terminal for Python errors

### Error: "Email already exists"
- The email is already registered in the database
- Use a different email for signup

### Error: "Invalid credentials"
- Email or password is incorrect
- Check if user exists in MongoDB

### Error: "CORS issue"
- Add CORS middleware to FastAPI app if needed
- See Backend API documentation

### SharedPreferences not persisting
- Check Android/iOS permissions
- Ensure `shared_preferences` package is properly installed
- Check device storage

---

## Security Best Practices

1. **Use HTTPS in Production**
   - Always use HTTPS/TLS for API calls
   - Update `baseUrl` to use `https://` instead of `http://`

2. **Secure Token Storage**
   - Tokens are stored in encrypted SharedPreferences
   - Consider using platform-specific secure storage (Keychain/Keystore)

3. **Token Expiration**
   - Access tokens expire after 60 minutes (configurable)
   - Use refresh tokens to get new access tokens
   - Implement token refresh mechanism

4. **Password Security**
   - Passwords are hashed using bcrypt on the backend
   - Never store plain passwords

5. **Input Validation**
   - Frontend validates all user inputs before sending
   - Backend also validates all inputs

---

## Next Steps

1. ✅ Set up Python backend
2. ✅ Update Flutter API constants
3. ✅ Test Sign-Up flow
4. ✅ Test Sign-In flow
5. Create Driver Profile endpoint
6. Create Vehicle Management endpoints
7. Implement Token Refresh mechanism
8. Add Email Verification
9. Add Forgot Password feature

---

## Support

For issues or questions:
- Check the logs in the Python terminal
- Use Postman to test API endpoints
- Check Flutter console for error messages
- Verify MongoDB and Redis are running
