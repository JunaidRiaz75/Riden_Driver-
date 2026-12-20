# 📦 MongoDB Setup and Connection Guide

## 🎯 Step-by-Step MongoDB Installation and Connection

### **Step 1: Download MongoDB**

1. Go to: https://www.mongodb.com/try/download/community
2. Select:
   - **Version:** Latest (or LTS)
   - **Platform:** Windows
   - Click **Download**
3. Save the installer file

---

### **Step 2: Install MongoDB**

1. **Double-click** the downloaded `.msi` file
2. Click **"Next"** through the setup wizard
3. **Accept the license agreement**
4. Choose installation type: **"Complete"** (recommended)
5. Click **"Next"**
6. **Service Configuration:**
   - ✅ Check: **"Install MongoDB as a Service"**
   - ✅ Check: **"Run service as Local System User"**
   - Click **"Next"**
7. **MongoDB Compass:** (optional) ✅ Install it (useful for viewing data)
8. Click **"Install"**
9. Wait for installation to complete
10. Click **"Finish"**

---

### **Step 3: Verify MongoDB is Installed**

Open **PowerShell** and run:
```bash
mongod --version
```

You should see:
```
db version v6.0.0
```

✅ **MongoDB is installed!**

---

### **Step 4: Start MongoDB**

MongoDB should automatically start as a Windows Service. To verify:

#### **Option A: Check if Service is Running (Recommended)**

Open **PowerShell** and run:
```bash
Get-Service MongoDB | Select-Object Status
```

Should show:
```
Status
------
Running
```

✅ **MongoDB is running!**

---

#### **Option B: Start MongoDB Manually**

If the service isn't running, start it manually:

```bash
# Start MongoDB
mongod

# Or specify data path:
mongod --dbpath "C:\data\db"
```

You should see:
```
[initandlisten] waiting for connections on port 27017
```

✅ **MongoDB is listening!**

---

### **Step 5: Connect to MongoDB (Verify Connection)**

Open a **NEW PowerShell window** and run:

```bash
mongosh
```

You should see:
```
Current Mongosh Log ID: ...
Connecting to:          mongodb://127.0.0.1:27017/
Using MongoDB:          6.0.0
Using Mongosh:          2.0.0
...
test>
```

✅ **Connected to MongoDB!**

Type `exit` to quit.

---

### **Step 6: Create Database and User (Optional but Recommended)**

In the `mongosh` prompt, run:

```bash
# Switch to admin database
use admin

# Create a user (optional)
db.createUser({
  user: "driver_user",
  pwd: "password123",
  roles: ["readWriteAnyDatabase"]
})

# Switch to your app database
use riden

# Create a collection (optional)
db.users.insertOne({
  name: "test",
  email: "test@example.com"
})

# Verify
db.users.find()
```

---

### **Step 7: Verify Python Backend Can Connect**

Run the Python backend:

```bash
cd "E:\New folder\RidenApi"
venv\Scripts\activate
uvicorn app.main:app --reload --port 8000
```

If no errors about MongoDB connection, it's working! ✅

Look for this in the logs:
```
[initandlisten] connection accepted
```

---

## 🧪 **Test MongoDB Connection**

### **Test 1: Using mongosh**

```bash
mongosh
```

Then run:
```bash
show databases
```

You should see:
```
admin
config
local
riden    # Your app database
```

### **Test 2: Using Python**

Create a test file: `test_mongo.py`

```python
from pymongo import MongoClient

try:
    client = MongoClient("mongodb://localhost:27017")
    client.admin.command('ping')
    print("✅ MongoDB Connection Successful!")
    
    # Check databases
    print("Databases:", client.list_database_names())
    
    # Check users in riden database
    db = client["riden"]
    users = db.users.find()
    print("Users:", list(users))
    
except Exception as e:
    print(f"❌ MongoDB Connection Failed: {e}")
```

Run it:
```bash
python test_mongo.py
```

---

## 📋 **MongoDB Connection Checklist**

- [ ] MongoDB downloaded and installed
- [ ] `mongod --version` works
- [ ] Windows Service "MongoDB" is running (Services.msc)
- [ ] `mongosh` connects successfully
- [ ] Can see databases with `show databases`
- [ ] Python backend doesn't show MongoDB errors
- [ ] Can insert test data and retrieve it

---

## 🚀 **Quick Connection Commands**

### **Start MongoDB Service**
```bash
# Check status
Get-Service MongoDB

# If not running, start it
Start-Service MongoDB

# Or via Services
# Open: Services.msc → Find "MongoDB Server" → Start
```

### **Connect to MongoDB**
```bash
# Open MongoDB shell
mongosh

# Connect to specific database
mongosh --dbname riden

# Connect with credentials (if set up)
mongosh "mongodb://driver_user:password123@localhost:27017/riden"
```

### **View Data**
```bash
# In mongosh
use riden
db.users.find()
db.users.find().pretty()
db.users.count()
```

---

## 🆘 **Troubleshooting MongoDB**

### **Error: "mongod: command not found"**
- MongoDB not installed or PATH not updated
- **Solution:** Reinstall MongoDB and add to PATH

### **Error: "Address already in use"**
- Port 27017 is taken by another application
- **Solution:** 
```bash
mongod --port 27018  # Use different port
```

### **Error: "Data directory not found"**
- MongoDB data folder doesn't exist
- **Solution:**
```bash
mkdir C:\data\db
mongod --dbpath "C:\data\db"
```

### **Error: "Connection refused"**
- MongoDB service isn't running
- **Solution:**
```bash
Start-Service MongoDB
# Or check in Services.msc
```

### **Error: "Service not found"**
- MongoDB wasn't installed as a service
- **Solution:** Reinstall MongoDB and check "Install as Service" option

---

## 📍 **MongoDB Default Paths (Windows)**

| Item | Path |
|------|------|
| Installation | `C:\Program Files\MongoDB\Server\6.0` |
| Data | `C:\data\db` |
| Log | `C:\data\db\mongod.log` |
| Config | `C:\Program Files\MongoDB\Server\6.0\mongod.cfg` |

---

## 🎯 **MongoDB and Python Backend Together**

Once MongoDB is running, start your Python backend:

```bash
cd "E:\New folder\RidenApi"
venv\Scripts\activate
uvicorn app.main:app --reload --port 8000
```

The backend will:
1. Connect to MongoDB on port 27017
2. Create `riden` database automatically
3. Create `users` collection when first user signs up
4. Be ready to accept requests on port 8000

---

## 📊 **Verify Complete Setup**

### **Terminal 1: MongoDB**
```bash
mongod
# Shows: "waiting for connections on port 27017"
```

### **Terminal 2: Python Backend**
```bash
uvicorn app.main:app --reload --port 8000
# Shows: "running on http://127.0.0.1:8000"
```

### **Terminal 3: Test**
```bash
curl http://localhost:8000/
# Returns: {"message":"Riden Backend Running"}
```

✅ **All connected and ready!**

---

## 🎓 **MongoDB Basics**

### **Common Commands**

```bash
# Connect
mongosh

# Show databases
show databases

# Use a database
use riden

# Show collections
show collections

# Find all documents
db.users.find()

# Find specific user
db.users.findOne({email: "test@example.com"})

# Insert document
db.users.insertOne({
  first_name: "John",
  last_name: "Doe",
  email: "john@example.com",
  password_hash: "hashed_password",
  role: "driver"
})

# Update document
db.users.updateOne(
  {email: "john@example.com"},
  {$set: {first_name: "Johnny"}}
)

# Delete document
db.users.deleteOne({email: "john@example.com"})

# Count documents
db.users.countDocuments()

# Drop collection
db.users.drop()

# Drop database
db.dropDatabase()
```

---

## ✨ **Next Steps After MongoDB Setup**

1. ✅ Start MongoDB service
2. ✅ Verify with `mongosh`
3. ✅ Start Python backend
4. ✅ Run Flutter app
5. ✅ Try signing up

**Then your data will be saved in MongoDB!** 🎉

---

## 📞 **Need Help?**

If MongoDB won't start:
1. Check Services.msc (press Win+R, type `services.msc`)
2. Find "MongoDB Server"
3. Check if it's running
4. If not, double-click and click "Start"

If that doesn't work:
1. Uninstall MongoDB
2. Restart computer
3. Reinstall MongoDB
4. Make sure to check "Install as Service"

---

**Once MongoDB is running, let me know and we'll connect everything together!** ✅
