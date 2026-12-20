# 🔧 Troubleshoot: Connection Error on Sign Up

## 🚨 Common Issue
When trying to sign up, you see: **"Connection error. Please check if API is running."**

This means the Flutter app **cannot connect to the Python backend**.

---

## ✅ Solution: Follow These Steps in Order

### Step 1️⃣: Start MongoDB
```bash
# Open PowerShell or Terminal and run:
mongod
```

**You should see:**
```
[initandlisten] waiting for connections on port 27017
```

⏱️ **Wait 5 seconds for MongoDB to start** before continuing.

---

### Step 2️⃣: Start Python Backend API
**Open a NEW terminal/PowerShell window** and run:

```bash
cd "E:\New folder\RidenApi"
venv\Scripts\activate
uvicorn app.main:app --reload --port 8000
```

**You should see:**
```
INFO:     Uvicorn running on http://127.0.0.1:8000 (Press CTRL+C to quit)
```

✅ **Keep this terminal window open!**

---

### Step 3️⃣: Verify API is Working
**Open ANOTHER terminal** and test:

```bash
# Test if API is running
curl http://localhost:8000/
```

**Expected response:**
```json
{"message": "Riden Backend Running"}
```

If you see this ✅, the API is working!

---

### Step 4️⃣: Check Flutter Configuration
Open: `lib/Config/constants.dart`

Verify it has:
```dart
static const String baseUrl = 'http://localhost:8000/auth';
```

If different, update it.

---

### Step 5️⃣: Run Flutter App
**In a NEW terminal/PowerShell**, run:

```bash
cd "D:\Projects\Riden_Driver"
flutter clean
flutter pub get
flutter run
```

---

## 🧪 Test Sign-Up Flow

1. **Wait for app to load**
2. **Make sure you see the Sign-In screen**
3. **Tap "Sign Up"** button
4. **Fill in the form:**
   ```
   First Name: John
   Last Name: Doe
   Gender: Male
   Phone: +11234567890
   Email: john@example.com
   Password: test123456
   Confirm Password: test123456
   ```
5. **Tap "Sign Up"** button
6. **Check the result:**
   - ✅ If successful → Should go to Verification Screen
   - ❌ If error → Check the error message

---

## 🔍 Debugging: Check Python API Logs

If you still get "Connection error", check the **Python terminal** for errors.

Look for messages like:
```
ERROR: ...
Traceback: ...
Connection refused
```

**Common errors:**

### Error: "Address already in use"
```
OSError: [Errno 48] Address already in use
```

**Solution:** Another app is using port 8000
```bash
# Kill the process
netstat -ano | findstr :8000
taskkill /PID <PID> /F
```

### Error: "Module not found"
```
ModuleNotFoundError: No module named 'fastapi'
```

**Solution:** Install dependencies
```bash
cd "E:\New folder\RidenApi"
venv\Scripts\activate
pip install -r requirements.txt
```

### Error: "MongoDB connection failed"
```
ConnectionFailure: ...
```

**Solution:** MongoDB isn't running
- Start MongoDB first (see Step 1)
- Verify connection string in `.env`

---

## 🧪 Test API Directly with cURL

Test the signup endpoint directly:

```bash
curl -X POST "http://localhost:8000/auth/signup" ^
  -H "Content-Type: application/json" ^
  -d "{\"first_name\":\"John\",\"last_name\":\"Doe\",\"email\":\"test@example.com\",\"phone\":\"+1234567890\",\"password\":\"test123456\"}"
```

**Expected response (201):**
```json
{
  "access_token": "eyJhbGciOiJIUzI1NiIs...",
  "refresh_token": "eyJhbGciOiJIUzI1NiIs...",
  "token_type": "bearer"
}
```

---

## 🎯 Complete Startup Checklist

Follow this exact order and wait after each step:

```
1. ✓ Start MongoDB
   $ mongod
   Wait 5 seconds...

2. ✓ Start Python Backend (NEW terminal)
   $ cd "E:\New folder\RidenApi"
   $ venv\Scripts\activate
   $ uvicorn app.main:app --reload --port 8000
   Wait for "running on http://127.0.0.1:8000"

3. ✓ Test API is working (NEW terminal)
   $ curl http://localhost:8000/
   Expected: {"message": "Riden Backend Running"}

4. ✓ Check Flutter config
   $ cat lib/Config/constants.dart | grep baseUrl
   Should show: http://localhost:8000/auth

5. ✓ Run Flutter App (NEW terminal)
   $ flutter run

6. ✓ Try signing up in the app
```

---

## 📋 Verification Checklist

Before trying sign-up again, verify:

- [ ] MongoDB running (mongod terminal shows "waiting for connections")
- [ ] Python backend running (uvicorn terminal shows "running on http://127.0.0.1:8000")
- [ ] Can access API via curl (returns {"message": "Riden Backend Running"})
- [ ] Flutter constants.dart has correct baseUrl
- [ ] Flutter app loaded successfully
- [ ] You're on the Sign-In screen
- [ ] Flutter console shows no errors (red text)

---

## 🆘 If Still Getting Error

Try these advanced debugging steps:

### Check if Port 8000 is Available
```bash
netstat -ano | findstr :8000
```

If you see something:
```
TCP    127.0.0.1:8000    LISTENING    12345
```

It's already in use. Change the port in the uvicorn command:
```bash
uvicorn app.main:app --reload --port 8001
```

And update Flutter constants:
```dart
static const String baseUrl = 'http://localhost:8001/auth';
```

### Check if Port 27017 (MongoDB) is Available
```bash
netstat -ano | findstr :27017
```

If nothing shows, MongoDB isn't running.

### View Flutter Detailed Logs
```bash
flutter run -v
```

This shows detailed logs. Look for:
- Connection errors
- Socket exceptions
- DNS failures
- Timeout errors

---

## 🌐 Network Issues

If you're on a **different machine** trying to connect to the API:

**Current setup (localhost only):**
```dart
// Only works on same machine
static const String baseUrl = 'http://localhost:8000/auth';
```

**For different machines:**
```dart
// Replace with your machine's IP
static const String baseUrl = 'http://192.168.1.100:8000/auth';
```

Find your IP:
```bash
ipconfig
# Look for "IPv4 Address: 192.168.x.x"
```

---

## 📞 Still Not Working?

Provide me with:

1. **Screenshot of Python terminal** - Show all errors
2. **Screenshot of Flutter console** - Show all errors
3. **Output of curl test:**
   ```bash
   curl http://localhost:8000/
   ```
4. **Which step fails:**
   - MongoDB won't start?
   - Python backend won't start?
   - API curl test fails?
   - Flutter app fails?

---

## ✨ Once It Works

You should see:
1. ✅ Python terminal: `running on http://127.0.0.1:8000`
2. ✅ Flutter app: Sign-In screen
3. ✅ Sign-Up button works and creates user
4. ✅ User data appears in MongoDB

---

## 🎊 Success Indicators

Once everything is working:

**Sign-Up Success:**
- Fill form
- Click "Sign Up"
- See "✅ Success: Registration successful!"
- Navigate to Verification Screen

**Data Created:**
```bash
# Check MongoDB
mongosh
> use riden
> db.users.find()
```

Should show your new user!

---

## 📝 Summary

The "Connection error" happens because:

1. ❌ MongoDB not running
2. ❌ Python API not running
3. ❌ Python API crashed
4. ❌ Wrong port/URL
5. ❌ Port 8000 already in use
6. ❌ Python dependencies not installed

**Solution:** Follow the steps above in order. Start MongoDB first, then Python, then test with curl before running Flutter app.
