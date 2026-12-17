package com.foodrescue.Backend.service;

import com.foodrescue.Backend.entity.DevicePlatform;
import com.foodrescue.Backend.entity.DeviceToken;
import com.foodrescue.Backend.repository.DeviceTokenRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class DeviceTokenServiceTest {

    @Mock
    private DeviceTokenRepository deviceTokenRepository;

    private DeviceTokenService service;

    @BeforeEach
    void setUp() {
        service = new DeviceTokenService(deviceTokenRepository);
    }

    @Test
    void registerNewTokenStoresTrimmedTokenForUser() {
        UUID userId = UUID.randomUUID();
        when(deviceTokenRepository.findByToken("fcm-token-1")).thenReturn(Optional.empty());
        when(deviceTokenRepository.save(any(DeviceToken.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));

        service.register(userId, "  fcm-token-1  ", DevicePlatform.ANDROID);

        ArgumentCaptor<DeviceToken> captor = ArgumentCaptor.forClass(DeviceToken.class);
        verify(deviceTokenRepository).save(captor.capture());
        DeviceToken saved = captor.getValue();

        assertThat(saved.getUserId()).isEqualTo(userId);
        assertThat(saved.getToken()).isEqualTo("fcm-token-1");
        assertThat(saved.getPlatform()).isEqualTo(DevicePlatform.ANDROID);
        assertThat(saved.getIsActive()).isTrue();
    }

    @Test
    void registerExistingTokenReassignsAndReactivatesIt() {
        UUID newUser = UUID.randomUUID();
        DeviceToken existing = DeviceToken.builder()
                .id(UUID.randomUUID())
                .userId(UUID.randomUUID())
                .token("shared-token")
                .platform(DevicePlatform.ANDROID)
                .isActive(false)
                .build();
        when(deviceTokenRepository.findByToken("shared-token")).thenReturn(Optional.of(existing));
        when(deviceTokenRepository.save(existing)).thenReturn(existing);

        service.register(newUser, "shared-token", DevicePlatform.ANDROID);

        assertThat(existing.getUserId()).isEqualTo(newUser);
        assertThat(existing.getIsActive()).isTrue();
        assertThat(existing.getPlatform()).isEqualTo(DevicePlatform.ANDROID);
        verify(deviceTokenRepository).save(existing);
    }

    @Test
    void registerRejectsBlankToken() {
        assertThatThrownBy(() -> service.register(
                UUID.randomUUID(), "   ", DevicePlatform.ANDROID))
                .isInstanceOf(IllegalArgumentException.class);

        verify(deviceTokenRepository, never()).save(any());
    }

    @Test
    void unregisterDeletesOwnToken() {
        UUID userId = UUID.randomUUID();
        DeviceToken own = DeviceToken.builder()
                .id(UUID.randomUUID())
                .userId(userId)
                .token("own-token")
                .platform(DevicePlatform.ANDROID)
                .isActive(true)
                .build();
        when(deviceTokenRepository.findByToken("own-token")).thenReturn(Optional.of(own));

        service.unregister(userId, " own-token ");

        verify(deviceTokenRepository).delete(own);
    }

    @Test
    void unregisterIgnoresTokenBelongingToAnotherUser() {
        UUID caller = UUID.randomUUID();
        DeviceToken someoneElse = DeviceToken.builder()
                .id(UUID.randomUUID())
                .userId(UUID.randomUUID())
                .token("other-token")
                .platform(DevicePlatform.ANDROID)
                .isActive(true)
                .build();
        when(deviceTokenRepository.findByToken("other-token")).thenReturn(Optional.of(someoneElse));

        service.unregister(caller, "other-token");

        verify(deviceTokenRepository, never()).delete(any());
    }

    @Test
    void unregisterIgnoresUnknownToken() {
        when(deviceTokenRepository.findByToken("unknown")).thenReturn(Optional.empty());

        service.unregister(UUID.randomUUID(), "unknown");

        verify(deviceTokenRepository, never()).delete(any());
    }
}
