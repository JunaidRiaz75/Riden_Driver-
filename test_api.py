#!/usr/bin/env python3
"""
Simple script to test if the Python FastAPI backend is working correctly.
Run this to verify your API setup before running the Flutter app.
"""

import requests
import json
import sys
from datetime import datetime

# ANSI color codes for terminal output
GREEN = '\033[92m'
RED = '\033[91m'
YELLOW = '\033[93m'
BLUE = '\033[94m'
RESET = '\033[0m'
BOLD = '\033[1m'

def print_header(text):
    print(f"\n{BOLD}{BLUE}{'='*60}{RESET}")
    print(f"{BOLD}{BLUE}{text}{RESET}")
    print(f"{BOLD}{BLUE}{'='*60}{RESET}\n")

def print_success(text):
    print(f"{GREEN}✅ {text}{RESET}")

def print_error(text):
    print(f"{RED}❌ {text}{RESET}")

def print_warning(text):
    print(f"{YELLOW}⚠️  {text}{RESET}")

def print_info(text):
    print(f"{BLUE}ℹ️  {text}{RESET}")

def test_api():
    """Test if the Python FastAPI backend is working"""

    print_header("🧪 Riden Backend API Test")

    API_URL = "https://driver-passenger-api-900179683499.northamerica-northeast1.run.app/"
    AUTH_URL = f"{API_URL}/auth"

    print_info(f"Testing API at: {API_URL}")
    print_info(f"Auth endpoint: {AUTH_URL}")

    # Test 1: Check if API is running
    print_header("Test 1: Check if API is running")
    try:
        response = requests.get(f"{API_URL}/", timeout=5)
        if response.status_code == 200:
            data = response.json()
            print_success(f"API is running! Response: {data}")
        else:
            print_error(f"API returned status code: {response.status_code}")
            return False
    except requests.exceptions.ConnectionError:
        print_error(f"Cannot connect to {API_URL}")
        print_warning("Make sure the staging backend is reachable:")
        print_warning("  Check the Cloud Run service status and network connection.")
        return False
    except Exception as e:
        print_error(f"Error: {str(e)}")
        return False

    # Test 2: Test signup endpoint
    print_header("Test 2: Test Sign-Up Endpoint")

    test_email = f"test_{datetime.now().strftime('%Y%m%d_%H%M%S')}@example.com"
    test_data = {
        "first_name": "Test",
        "last_name": "User",
        "email": test_email,
        "phone": "+11234567890",
        "password": "test123456"
    }

    print_info(f"Testing signup with email: {test_email}")
    print_info(f"Request body: {json.dumps(test_data, indent=2)}")

    try:
        response = requests.post(
            f"{AUTH_URL}/signup",
            json=test_data,
            timeout=5,
            headers={"Content-Type": "application/json"}
        )

        print_info(f"Response status: {response.status_code}")

        if response.status_code in [200, 201]:
            data = response.json()
            print_success("Sign-up successful!")

            # Check if response has required fields
            if "access_token" in data:
                print_success(f"✓ access_token received (length: {len(data['access_token'])})")
            else:
                print_warning("access_token not in response")

            if "refresh_token" in data:
                print_success(f"✓ refresh_token received (length: {len(data['refresh_token'])})")
            else:
                print_warning("refresh_token not in response")

            if "token_type" in data:
                print_success(f"✓ token_type: {data['token_type']}")
            else:
                print_warning("token_type not in response")

            return True

        else:
            print_error(f"Sign-up failed with status {response.status_code}")
            print_error(f"Response: {response.text}")

            # Try to parse error message
            try:
                error_data = response.json()
                if "detail" in error_data:
                    print_error(f"Error detail: {error_data['detail']}")
                if "message" in error_data:
                    print_error(f"Error message: {error_data['message']}")
            except:
                pass

            return False

    except requests.exceptions.Timeout:
        print_error(f"Request timed out. API might be slow or not responding.")
        return False
    except requests.exceptions.ConnectionError:
        print_error(f"Cannot connect to {AUTH_URL}/signup")
        print_warning("Make sure the API is running and port 8000 is correct")
        return False
    except Exception as e:
        print_error(f"Error during signup test: {str(e)}")
        return False

    # Test 3: Test login endpoint
    print_header("Test 3: Test Sign-In Endpoint")

    login_data = {
        "email": test_email,
        "password": "test123456"
    }

    print_info(f"Testing login with email: {test_email}")

    try:
        response = requests.post(
            f"{AUTH_URL}/login",
            json=login_data,
            timeout=5,
            headers={"Content-Type": "application/json"}
        )

        print_info(f"Response status: {response.status_code}")

        if response.status_code == 200:
            data = response.json()
            print_success("Sign-in successful!")

            if "access_token" in data and "refresh_token" in data:
                print_success("✓ Both tokens received")
                return True
            else:
                print_warning("Tokens not in response")
                return False

        else:
            print_error(f"Sign-in failed with status {response.status_code}")
            print_error(f"Response: {response.text}")
            return False

    except requests.exceptions.ConnectionError:
        print_error(f"Cannot connect to {AUTH_URL}/login")
        return False
    except Exception as e:
        print_error(f"Error during login test: {str(e)}")
        return False

def check_mongodb():
    """Check if MongoDB is running"""
    print_header("MongoDB Check")

    try:
        import pymongo
        print_info("Attempting to connect to MongoDB...")

        client = pymongo.MongoClient("mongodb://localhost:27017", serverSelectionTimeoutMS=5000)
        client.admin.command('ping')

        print_success("MongoDB is running and accessible!")

        # Check if database exists
        db = client["riden"]
        print_info(f"Database 'riden' collections: {db.list_collection_names()}")

        # Count users
        users_count = db.users.count_documents({})
        print_info(f"Number of users in database: {users_count}")

        return True

    except ImportError:
        print_warning("pymongo not installed (this is okay, just means we can't test MongoDB)")
        return None
    except Exception as e:
        print_error(f"MongoDB not accessible: {str(e)}")
        print_warning("Make sure MongoDB is running: mongod")
        return False

def main():
    """Run all tests"""
    print(f"\n{BOLD}Riden Backend API Test Suite{RESET}")
    print(f"Testing at: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}\n")

    # Check MongoDB
    mongodb_ok = check_mongodb()

    # Test API
    api_ok = test_api()

    # Summary
    print_header("📋 Test Summary")

    print("Status:")
    print(f"  MongoDB:    {'✅ Working' if mongodb_ok else '❌ Not working' if mongodb_ok is False else '⚠️  Skipped'}")
    print(f"  API Server: {'✅ Working' if api_ok else '❌ Not working'}")

    if api_ok:
        print_success("\n✅ All tests passed! Your API is ready to use.")
        print_info("You can now run the Flutter app with: flutter run")
    else:
        print_error("\n❌ Some tests failed. Check the errors above.")
        print_warning("Follow the troubleshooting guide in TROUBLESHOOT_CONNECTION_ERROR.md")

    return 0 if api_ok else 1

if __name__ == "__main__":
    sys.exit(main())
