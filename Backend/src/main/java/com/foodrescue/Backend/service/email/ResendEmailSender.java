package com.foodrescue.Backend.service.email;

import lombok.extern.slf4j.Slf4j;
import org.springframework.http.MediaType;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.web.client.RestClient;

import java.time.Duration;
import java.util.List;
import java.util.Map;

/**
 * Sends transactional email through the Resend HTTP API.
 *
 * Uses the existing spring-web RestClient, so no extra SDK dependency is
 * needed. Exceptions propagate to the caller; PasswordResetService decides
 * how to handle a delivery failure.
 */
@Slf4j
public class ResendEmailSender implements EmailSender {

    private static final String SUBJECT = "Your Food Rescue password reset code";
    private static final Duration CONNECT_TIMEOUT = Duration.ofSeconds(5);
    private static final Duration READ_TIMEOUT = Duration.ofSeconds(10);

    private final RestClient client;
    private final String fromAddress;

    public ResendEmailSender(String apiKey, String fromAddress, String baseUrl) {
        this.fromAddress = fromAddress;
        SimpleClientHttpRequestFactory requestFactory = new SimpleClientHttpRequestFactory();
        requestFactory.setConnectTimeout(CONNECT_TIMEOUT);
        requestFactory.setReadTimeout(READ_TIMEOUT);
        this.client = RestClient.builder()
                .baseUrl(baseUrl)
                .requestFactory(requestFactory)
                .defaultHeader("Authorization", "Bearer " + apiKey)
                .build();
    }

    @Override
    public void sendPasswordResetCode(String toEmail, String recipientName, String code, int expiresInMinutes) {
        Map<String, Object> payload = Map.of(
                "from", fromAddress,
                "to", List.of(toEmail),
                "subject", SUBJECT,
                "html", buildHtml(recipientName, code, expiresInMinutes),
                "text", buildText(recipientName, code, expiresInMinutes)
        );

        client.post()
                .uri("/emails")
                .contentType(MediaType.APPLICATION_JSON)
                .body(payload)
                .retrieve()
                .toBodilessEntity();

        log.info("Password reset email accepted by Resend for {}", toEmail);
    }

    private String buildText(String name, String code, int expiresInMinutes) {
        return "Hi " + name + ",\n\n"
                + "Your Food Rescue password reset code is " + code + ".\n"
                + "It expires in " + expiresInMinutes + " minutes.\n\n"
                + "If you did not request this, you can ignore this email.";
    }

    private String buildHtml(String name, String code, int expiresInMinutes) {
        String safeName = escapeHtml(name);
        String safeCode = escapeHtml(code);

        return """
                <!DOCTYPE html>
                <html>
                  <body style="margin:0;padding:24px;background:#F5F7F5;font-family:Arial,Helvetica,sans-serif;color:#1B1B1B;">
                    <div style="max-width:480px;margin:0 auto;background:#FFFFFF;border-radius:16px;padding:32px;">
                      <h2 style="margin:0 0 16px;color:#2E7D32;">Reset your Food Rescue password</h2>
                      <p style="margin:0 0 12px;font-size:15px;line-height:1.5;">Hi %s,</p>
                      <p style="margin:0 0 20px;font-size:15px;line-height:1.5;">
                        Use this code to reset your password. It expires in %d minutes.
                      </p>
                      <div style="margin:0 0 20px;padding:16px 0;text-align:center;background:#F1F8E9;border-radius:12px;
                                  font-size:32px;font-weight:700;letter-spacing:10px;color:#1B5E20;">%s</div>
                      <p style="margin:0;font-size:13px;line-height:1.5;color:#6B6B6B;">
                        If you did not request a password reset, you can safely ignore this email.
                      </p>
                    </div>
                  </body>
                </html>
                """.formatted(safeName, expiresInMinutes, safeCode);
    }

    private static String escapeHtml(String value) {
        if (value == null) {
            return "";
        }
        return value
                .replace("&", "&amp;")
                .replace("<", "&lt;")
                .replace(">", "&gt;")
                .replace("\"", "&quot;")
                .replace("'", "&#39;");
    }
}
