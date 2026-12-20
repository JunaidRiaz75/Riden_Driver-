class SupportTicketModel {
  final String id;
  final String complaintType;
  final String title;
  final String description;
  final String status;
  final String createdAt;

  /// Human ticket number ("CMP-...") from the API, empty when absent.
  final String complaintNumber;

  /// Support's latest reply on the complaint (`admin_response`).
  final String? adminResponse;

  SupportTicketModel({
    required this.id,
    required this.complaintType,
    required this.title,
    required this.description,
    required this.status,
    required this.createdAt,
    this.complaintNumber = '',
    this.adminResponse,
  });

  factory SupportTicketModel.fromJson(Map<String, dynamic> json) {
    return SupportTicketModel(
      id: json['id']?.toString() ?? '0',
      complaintType: json['complaint_type']?.toString() ??
          json['type']?.toString() ??
          'General',
      // Support both 'title' (new API) and 'subject' (legacy)
      title: json['title']?.toString() ??
          json['subject']?.toString() ??
          '',
      description: json['description']?.toString() ?? '',
      status: json['status']?.toString() ?? 'open',
      createdAt: json['created_at']?.toString() ?? '',
      complaintNumber: json['complaint_number']?.toString() ?? '',
      adminResponse: json['admin_response']?.toString(),
    );
  }

  /// Backwards compat alias
  String get subject => title;

  /// Returns true if the ticket was created today
  bool get isToday {
    if (createdAt.isEmpty) return false;
    try {
      final date = DateTime.parse(createdAt);
      final now = DateTime.now();
      return date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
    } catch (_) {
      return false;
    }
  }

  /// Returns a human-readable date string (e.g. "Jun 09, 2026")
  String get formattedDate {
    if (createdAt.isEmpty) return '';
    try {
      final date = DateTime.parse(createdAt);
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      return '${months[date.month - 1]} ${date.day.toString().padLeft(2, '0')}, ${date.year}';
    } catch (_) {
      return createdAt;
    }
  }
}
