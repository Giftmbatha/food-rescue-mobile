package com.foodrescue.Backend.config;

import com.foodrescue.Backend.service.push.DisabledPushSender;
import com.foodrescue.Backend.service.push.FirebasePushSender;
import com.foodrescue.Backend.service.push.PushSender;
import com.google.auth.oauth2.GoogleCredentials;
import com.google.firebase.FirebaseApp;
import com.google.firebase.FirebaseOptions;
import com.google.firebase.messaging.FirebaseMessaging;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;

/**
 * Wires the FCM sender when a Firebase service-account key is configured.
 *
 * app.push.firebase.credentials-path (env GOOGLE_APPLICATION_CREDENTIALS)
 * points at the service-account JSON. When it is blank, missing, or invalid
 * the app still starts and in-app notifications keep working; push is simply
 * disabled with a clear log line.
 */
@Configuration
@Slf4j
public class PushConfig {

    @Bean
    public PushSender pushSender(
            @Value("${app.push.firebase.credentials-path:}") String credentialsPath) {

        if (credentialsPath == null || credentialsPath.isBlank()) {
            log.warn("Push notifications disabled: app.push.firebase.credentials-path "
                    + "(GOOGLE_APPLICATION_CREDENTIALS) is not set.");
            return new DisabledPushSender();
        }

        Path path = Path.of(credentialsPath.trim());
        if (!Files.isReadable(path)) {
            log.error("Push notifications disabled: Firebase credentials file is not readable at {}",
                    path);
            return new DisabledPushSender();
        }

        try (InputStream credentialsStream = Files.newInputStream(path)) {
            GoogleCredentials credentials = GoogleCredentials.fromStream(credentialsStream);
            FirebaseOptions.Builder optionsBuilder = FirebaseOptions.builder()
                    .setCredentials(credentials);
            if (credentials instanceof com.google.auth.oauth2.ServiceAccountCredentials serviceAccount) {
                optionsBuilder.setProjectId(serviceAccount.getProjectId());
            }
            FirebaseOptions options = optionsBuilder.build();

            FirebaseApp app = FirebaseApp.getApps().isEmpty()
                    ? FirebaseApp.initializeApp(options)
                    : FirebaseApp.getInstance();

            log.info("Push notifications enabled: FCM via Firebase project {}",
                    app.getOptions().getProjectId());
            return new FirebasePushSender(FirebaseMessaging.getInstance(app));
        } catch (IOException | RuntimeException e) {
            log.error("Push notifications disabled: failed to initialise Firebase Admin SDK", e);
            return new DisabledPushSender();
        }
    }
}
