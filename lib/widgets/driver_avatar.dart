import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:riden_driver_app/Config/constants.dart';
import 'package:riden_driver_app/controllers/auth_controller.dart';

class DriverAvatar extends StatelessWidget {
  final double radius;
  final double borderWidth;
  final Color borderColor;
  final String? imageUrl;
  final String? name;
  final bool isDriver;

  const DriverAvatar({
    super.key,
    this.radius = 40,
    this.borderWidth = 2,
    this.borderColor = const Color(0xFF00FFFF), // Cyan-ish default
    this.imageUrl,
    this.name,
    this.isDriver = true,
  });

  @override
  Widget build(BuildContext context) {
    if (isDriver) {
      return Obx(() {
        final authController = Get.find<AuthController>();
        String displayImageUrl = imageUrl ?? authController.userAvatar.value;
        String displayName = name ?? authController.userFullName.value;
        String? localPath = authController.localProfileImagePath.value;

        return _buildAvatar(displayImageUrl, displayName, localPath);
      });
    } else {
      return _buildAvatar(imageUrl ?? '', name ?? '', null);
    }
  }

  Widget _buildAvatar(
    String displayImageUrl,
    String displayName,
    String? localPath,
  ) {
    ImageProvider? imageProvider;

    if (localPath != null &&
        localPath.isNotEmpty &&
        File(localPath).existsSync()) {
      imageProvider = FileImage(File(localPath));
    } else if (displayImageUrl.isNotEmpty &&
        displayImageUrl.startsWith('http')) {
      imageProvider = NetworkImage(displayImageUrl);
    } else if (displayImageUrl.startsWith('/')) {
      // Relative /uploads path — photos live in the platform's own
      // store and are served by the API (the GCS signup bucket was
      // never publicly readable, so absolute GCS URLs 403'd).
      imageProvider = NetworkImage(
        ApiConstants.baseUrl.replaceAll('/auth', '') + displayImageUrl,
      );
    } else if (displayImageUrl.isNotEmpty && !displayImageUrl.contains(':')) {
      // A bare relative path with no scheme — anything with a ':' (data:,
      // blob:, content:, file:, ...) is not a server-relative path and must
      // not be glued onto the API base URL: that turned a data: URI into a
      // multi-megabyte "URL" the backend rejected with 413, on every rebuild.
      final path = displayImageUrl.startsWith('/')
          ? displayImageUrl
          : '/$displayImageUrl';
      imageProvider = NetworkImage(
        ApiConstants.baseUrl.replaceAll('/auth', '') + path,
      );
    }

    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor: Colors.white.withValues(alpha: 0.1),
        backgroundImage: imageProvider,
        child: imageProvider == null
            ? Text(
                displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U',
                style: TextStyle(
                  fontSize: radius * 0.8,
                  fontWeight: FontWeight.bold,
                  color: Colors.white70,
                ),
              )
            : null,
      ),
    );
  }
}
