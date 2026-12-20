import 'dart:convert';
import 'package:http/http.dart' as http;

void main() async {
  const String url = 'https://api.itimium.com.pk/api/driver/tracking/update';
  
  // Note: This test will likely fail without a valid Bearer token, 
  // but it verifies the payload structure against the endpoint.
  final Map<String, dynamic> body = {
    'driver_id': '19',
    'vehicle_id': '1',
    'curr_lat': 32.9067171,
    'curr_lon': 72.7576743,
  };

  print('🚀 Testing Location Update Endpoint...');
  print('URL: $url');
  print('Payload: ${jsonEncode(body)}');

  try {
    final response = await http.post(
      Uri.parse(url),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        // 'Authorization': 'Bearer YOUR_TOKEN_HERE', 
      },
      body: jsonEncode(body),
    );

    print('Status Code: ${response.statusCode}');
    print('Response: ${response.body}');
  } catch (e) {
    print('❌ Error: $e');
  }
}
