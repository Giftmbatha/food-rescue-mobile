package com.foodrescue.Backend.service;

import com.foodrescue.Backend.entity.DevicePlatform;
import com.foodrescue.Backend.entity.DeviceToken;
import com.foodrescue.Backend.repository.DeviceTokenRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.UUID;

/**
 * Registers and removes FCM device tokens for the signed-in user.
 */
@Service
@RequiredArgsConstructor
@Slf4j
public class DeviceTokenService {

    private final DeviceTokenRepository deviceTokenRepository;

    /**
     * Register (or refresh) a device token for a user.
     *
     * A token already known from a previous sign-in on the same device is
     * reassigned to the current user and reactivated. That prevents a shared
     * device from delivering the previous user's notifications.
     */
    @Transactional
    public void register(UUID userId, String rawToken, DevicePlatform platform) {
        String token = rawToken == null ? "" : rawToken.trim();
        if (token.isEmpty()) {
            throw new IllegalArgumentException("Device token is required");
        }
        if (platform == null) {
            throw new IllegalArgumentException("Platform is required");
        }

        DeviceToken existing = deviceTokenRepository.findByToken(token).orElse(null);

        if (existing != null) {
            existing.setUserId(userId);
            existing.setPlatform(platform);
            existing.setIsActive(true);
            deviceTokenRepository.save(existing);
            log.info("Device token refreshed for user {}", userId);
            return;
        }

        DeviceToken deviceToken = DeviceToken.builder()
                .userId(userId)
                .token(token)
                .platform(platform)
                .isActive(true)
                .build();
        deviceTokenRepository.save(deviceToken);
        log.info("Device token registered for user {}", userId);
    }

    /**
     * Remove a token on logout. Unknown tokens and tokens owned by someone
     * else are ignored so the endpoint cannot be used to probe or remove
     * another user's device.
     */
    @Transactional
    public void unregister(UUID userId, String rawToken) {
        String token = rawToken == null ? "" : rawToken.trim();
        if (token.isEmpty()) {
            return;
        }

        deviceTokenRepository.findByToken(token).ifPresent(existing -> {
            if (userId.equals(existing.getUserId())) {
                deviceTokenRepository.delete(existing);
                log.info("Device token removed for user {}", userId);
            }
        });
    }
}
