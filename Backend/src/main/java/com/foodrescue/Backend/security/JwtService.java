package com.foodrescue.Backend.security;

import io.jsonwebtoken.*;
import io.jsonwebtoken.io.Decoders;
import io.jsonwebtoken.security.Keys;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import javax.crypto.SecretKey;
import java.util.Date;
import java.util.UUID;

/**
 * Service for JWT token operations.
 *
 * Handles generation, validation, and parsing of access and refresh tokens.
 *
 * Token structure:
 * - Header: algorithm (HS256) and type (JWT)
 * - Payload: subject (email), role, token type, issuedAt, expiration
 * - Signature: HMAC-SHA256 of header + payload
 */
@Service
@Slf4j
public class JwtService {

    /** Value of the "type" claim on tokens that authenticate API requests. */
    public static final String TOKEN_TYPE_ACCESS = "access";

    /** Value of the "type" claim on tokens that may only be exchanged at /auth/refresh. */
    public static final String TOKEN_TYPE_REFRESH = "refresh";

    private static final String TOKEN_TYPE_CLAIM = "type";

    /**
     * Matches User.tokenVersion. Tokens minted before this claim existed carry
     * no value and are treated as version 0, so deploying this change does not
     * sign anyone out.
     */
    private static final String TOKEN_VERSION_CLAIM = "tv";

    private final SecretKey secretKey;
    private final long accessTokenExpiration;
    private final long refreshTokenExpiration;

    /**
     * Constructor with configuration injection.
     *
     * Value reads from application.yml or environment variables.
     */
    public JwtService(
            @Value("${application.jwt.secret}") String secret,
            @Value("${application.jwt.access-token-expiration-ms}") long accessTokenExpiration,
            @Value("${application.jwt.refresh-token-expiration-ms}") long refreshTokenExpiration) {

        // Decode Base64 secret or use raw bytes if not Base64
        byte[] keyBytes = Decoders.BASE64.decode(secret);
        this.secretKey = Keys.hmacShaKeyFor(keyBytes);
        this.accessTokenExpiration = accessTokenExpiration;
        this.refreshTokenExpiration = refreshTokenExpiration;
    }

    /**
     * Generate access token for authenticated user.
     *
     * Short-lived (15 min) — used for API requests.
     */
    public String generateAccessToken(String email, String role, int tokenVersion) {
        return buildToken(email, role, TOKEN_TYPE_ACCESS, tokenVersion, accessTokenExpiration);
    }

    /**
     * Generate refresh token for session renewal.
     *
     * Long-lived (7 days) — used to get new access tokens.
     * Can only be exchanged at /auth/refresh, never used as an access credential.
     */
    public String generateRefreshToken(String email, int tokenVersion) {
        return buildToken(email, null, TOKEN_TYPE_REFRESH, tokenVersion, refreshTokenExpiration);
    }

    /**
     * Core token builder.
     */
    private String buildToken(String email, String role, String tokenType,
                              int tokenVersion, long expirationMs) {
        Date now = new Date();
        Date expiry = new Date(now.getTime() + expirationMs);

        JwtBuilder builder = Jwts.builder()
                .subject(email)
                .issuedAt(now)
                .expiration(expiry)
                .claim(TOKEN_TYPE_CLAIM, tokenType)
                .claim(TOKEN_VERSION_CLAIM, tokenVersion)
                .signWith(secretKey, Jwts.SIG.HS256);

        if (role != null) {
            builder.claim("role", role);
        }

        return builder.compact();
    }

    /**
     * Extract user email from token.
     *
     * @throws JwtException if token is invalid or expired
     */
    public String extractEmail(String token) {
        return parseClaims(token).getSubject();
    }

    /**
     * Extract role from token.
     */
    public String extractRole(String token) {
        return parseClaims(token).get("role", String.class);
    }

    /**
     * Extract the user's token version. Missing claim (legacy token) = 0.
     *
     * @throws JwtException if token is invalid or expired
     */
    public int extractTokenVersion(String token) {
        Integer version = parseClaims(token).get(TOKEN_VERSION_CLAIM, Integer.class);
        return version == null ? 0 : version;
    }

    /**
     * Validate token: signature correct, not expired, and of the expected type.
     *
     * The type check is essential: access and refresh tokens are signed with the
     * same key, so without it a 7-day refresh token would be accepted as an
     * access token for API requests.
     */
    public boolean isTokenValid(String token, String expectedType) {
        try {
            Claims claims = parseClaims(token);
            return expectedType.equals(claims.get(TOKEN_TYPE_CLAIM, String.class));
        } catch (ExpiredJwtException e) {
            log.warn("Token expired: {}", e.getMessage());
            return false;
        } catch (JwtException | IllegalArgumentException e) {
            log.warn("Invalid token: {}", e.getMessage());
            return false;
        }
    }

    /**
     * Check if token is expired.
     */
    public boolean isTokenExpired(String token) {
        try {
            parseClaims(token);
            return false;
        } catch (ExpiredJwtException e) {
            return true;
        }
    }

    /**
     * Parse and validate token claims.
     */
    private Claims parseClaims(String token) {
        return Jwts.parser()
                .verifyWith(secretKey)
                .build()
                .parseSignedClaims(token)
                .getPayload();
    }
}
