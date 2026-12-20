import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riden_driver_app/services/driver_activation_push.dart';
import 'package:riden_driver_app/services/fcm_service.dart';

void main() {
  group('background document rejection notification', () {
    test('only handles data-only document rejections', () {
      expect(
        FCMService.shouldShowDocumentRejectionNotification(
          RemoteMessage(data: {'type': 'driver_document_rejected'}),
        ),
        isTrue,
      );
      expect(
        FCMService.shouldShowDocumentRejectionNotification(
          RemoteMessage(
            data: {'type': 'driver_document_rejected'},
            notification: RemoteNotification(title: 'Rejected', body: 'Retry'),
          ),
        ),
        isFalse,
        reason: 'FCM already displays a notification payload in the background',
      );
      expect(
        FCMService.shouldShowDocumentRejectionNotification(
          RemoteMessage(data: {'type': 'driver_activated'}),
        ),
        isFalse,
      );
    });

    test('uses rejection copy and supplied payload text', () async {
      final originalSender = FCMService.showDocumentRejectionNotification;
      addTearDown(() {
        FCMService.showDocumentRejectionNotification = originalSender;
      });

      String? shownTitle;
      String? shownBody;
      FCMService.showDocumentRejectionNotification = (title, body) async {
        shownTitle = title;
        shownBody = body;
      };
      await FCMService.handleBackgroundMessage(
        RemoteMessage(
          data: {
            'type': DriverActivationPush.documentRejected,
            'document_type': 'driver_license',
          },
        ),
      );
      expect(shownTitle, 'Document needs a new upload');
      expect(
        shownBody,
        'Your driver license needs a new upload. You can do it from Documents.',
      );
    });

    test(
      'does not send approval or notification-payload messages to local display',
      () async {
        final originalSender = FCMService.showDocumentRejectionNotification;
        addTearDown(() {
          FCMService.showDocumentRejectionNotification = originalSender;
        });

        var shown = false;
        FCMService.showDocumentRejectionNotification = (_, _) async {
          shown = true;
        };
        await FCMService.handleBackgroundMessage(
          RemoteMessage(data: {'type': 'driver_activated'}),
        );
        await FCMService.handleBackgroundMessage(
          RemoteMessage(
            data: {'type': DriverActivationPush.documentRejected},
            notification: RemoteNotification(title: 'Rejected', body: 'Retry'),
          ),
        );
        expect(shown, isFalse);
      },
    );
  });
}
