class DriverModel {
  final int? id;
  final String? firstName;
  final String? lastName;
  final String? email;
  final String? phone;
  final String? gender;
  final String? cardNumber;
  final String? cardHolderName;
  final String? cvv;
  final String? expiryDate;
  final String? avatar;
  final String? status;
  final bool isOnline;
  final String? fcmToken;
  final String? createdAt;
  final String? updatedAt;

  DriverModel({
    this.id,
    this.firstName,
    this.lastName,
    this.email,
    this.phone,
    this.gender,
    this.cardNumber,
    this.cardHolderName,
    this.cvv,
    this.expiryDate,
    this.avatar,
    this.status,
    this.isOnline = false,
    this.fcmToken,
    this.createdAt,
    this.updatedAt,
  });

  factory DriverModel.fromJson(Map<String, dynamic> json) {
    return DriverModel(
      id: json['id'] is int ? json['id'] : int.tryParse(json['id']?.toString() ?? ''),
      firstName: json['first_name'],
      lastName: json['last_name'],
      email: json['email'],
      phone: json['phone'],
      gender: json['gender'],
      cardNumber: json['card_number'],
      cardHolderName: json['card_holder_name'],
      cvv: json['cvv'],
      expiryDate: json['expiry_date'],
      avatar: json['avatar'],
      status: json['status'],
      isOnline: json['is_online'] == 1 || json['is_online'] == true,
      fcmToken: json['fcm_token'],
      createdAt: json['created_at'],
      updatedAt: json['updated_at'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'first_name': firstName,
      'last_name': lastName,
      'email': email,
      'phone': phone,
      'gender': gender,
      'card_number': cardNumber,
      'card_holder_name': cardHolderName,
      'cvv': cvv,
      'expiry_date': expiryDate,
      'avatar': avatar,
      'status': status,
      'is_online': isOnline ? 1 : 0,
      'fcm_token': fcmToken,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  String get fullName => '$firstName $lastName'.trim().isNotEmpty ? '$firstName $lastName'.trim() : 'Driver';
}
