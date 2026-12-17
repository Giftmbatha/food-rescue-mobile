package com.foodrescue.Backend.service;

import com.foodrescue.Backend.entity.DevicePlatform;
import com.foodrescue.Backend.entity.DeviceToken;
import com.foodrescue.Backend.entity.NotificationType;
import com.foodrescue.Backend.event.NotificationEvent;
import com.foodrescue.Backend.event.NotificationEventType;
import com.foodrescue.Backend.repository.DeviceTokenRepository;
import com.foodrescue.Backend.service.push.PushSendResult;
import com.foodrescue.Backend.service.push.PushSender;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class PushNotificationServiceTest {

    @Mock
    private DeviceTokenRepository deviceTokenRepository;

    @Mock
    private PushSender pushSender;

    private PushNotificationService service;

    @BeforeEach
    void setUp() {
        service = new PushNotificationService(deviceTokenRepository, pushSender);
    }

    @Test
    void disabledSenderSkipsWithoutTouchingDevices() {
        when(pushSender.isEnabled()).thenReturn(false);

        boolean delivered = service.sendPushNotification(event(UUID.randomUUID()));

        assertThat(delivered).isFalse();
        verifyNoInteractions(deviceTokenRepository);
    }

    @Test
    void returnsFalseWhenRecipientHasNoActiveDevices() {
        UUID userId = UUID.randomUUID();
        when(pushSender.isEnabled()).thenReturn(true);
        when(deviceTokenRepository.findByUserIdAndIsActiveTrue(userId)).thenReturn(List.of());

        boolean delivered = service.sendPushNotification(event(userId));

        assertThat(delivered).isFalse();
        verify(pushSender, never()).send(any(), any());
    }

    @Test
    void sendsToAllActiveTokensAndReportsSuccess() {
        UUID userId = UUID.randomUUID();
        when(pushSender.isEnabled()).thenReturn(true);
        when(deviceTokenRepository.findByUserIdAndIsActiveTrue(userId))
                .thenReturn(List.of(device(userId, "tok-a"), device(userId, "tok-b")));
        when(pushSender.send(eq(List.of("tok-a", "tok-b")), any(NotificationEvent.class)))
                .thenReturn(new PushSendResult(2, 0, List.of()));

        boolean delivered = service.sendPushNotification(event(userId));

        assertThat(delivered).isTrue();
        verify(deviceTokenRepository, never()).save(any());
    }

    @Test
    void deactivatesTokensReportedInvalidByFcm() {
        UUID userId = UUID.randomUUID();
        DeviceToken bad = device(userId, "bad-token");
        when(pushSender.isEnabled()).thenReturn(true);
        when(deviceTokenRepository.findByUserIdAndIsActiveTrue(userId))
                .thenReturn(List.of(bad, device(userId, "good-token")));
        when(pushSender.send(any(), any(NotificationEvent.class)))
                .thenReturn(new PushSendResult(1, 1, List.of("bad-token")));
        when(deviceTokenRepository.findByToken("bad-token")).thenReturn(Optional.of(bad));

        service.sendPushNotification(event(userId));

        assertThat(bad.getIsActive()).isFalse();
        verify(deviceTokenRepository).save(bad);
    }

    @Test
    void partialFailureReturnsFalse() {
        UUID userId = UUID.randomUUID();
        when(pushSender.isEnabled()).thenReturn(true);
        when(deviceTokenRepository.findByUserIdAndIsActiveTrue(userId))
                .thenReturn(List.of(device(userId, "tok-a"), device(userId, "tok-b")));
        when(pushSender.send(any(), any(NotificationEvent.class)))
                .thenReturn(new PushSendResult(1, 1, List.of()));

        assertThat(service.sendPushNotification(event(userId))).isFalse();
    }

    private static NotificationEvent event(UUID recipient) {
        return NotificationEvent.builder()
                .eventType(NotificationEventType.CLAIM_SUBMITTED)
                .recipientUserId(recipient)
                .title("New claim on your listing")
                .body("NGO wants to pick up: Bread")
                .notificationType(NotificationType.CLAIM_RECEIVED)
                .dataPayload(Map.of("claimId", UUID.randomUUID().toString()))
                .build();
    }

    private static DeviceToken device(UUID userId, String token) {
        return DeviceToken.builder()
                .id(UUID.randomUUID())
                .userId(userId)
                .token(token)
                .platform(DevicePlatform.ANDROID)
                .isActive(true)
                .build();
    }
}
