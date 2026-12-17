package com.foodrescue.Backend.security;

import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import javax.crypto.SecretKey;
import java.util.Base64;
import java.util.Date;

import static org.assertj.core.api.Assertions.assertThat;

class JwtServiceTest {

    private static final String SECRET = Base64.getEncoder().encodeToString(
            "test-secret-key-at-least-32-bytes-long!!".getBytes()
    );
    private static final long ACCESS_MS = 900_000L;
    private static final long REFRESH_MS = 604_800_000L;

    private JwtService jwtService;

    @BeforeEach
    void setUp() {
        jwtService = new JwtService(SECRET, ACCESS_MS, REFRESH_MS);
    }

    @Test
    void accessTokenIsAcceptedOnlyAsAnAccessToken() {
        String token = jwtService.generateAccessToken("donor@example.com", "DONOR", 0);

        assertThat(jwtService.isTokenValid(token, JwtService.TOKEN_TYPE_ACCESS)).isTrue();
        assertThat(jwtService.isTokenValid(token, JwtService.TOKEN_TYPE_REFRESH)).isFalse();
    }

    @Test
    void refreshTokenIsAcceptedOnlyAsARefreshToken() {
        String token = jwtService.generateRefreshToken("donor@example.com", 0);

        assertThat(jwtService.isTokenValid(token, JwtService.TOKEN_TYPE_REFRESH)).isTrue();
        assertThat(jwtService.isTokenValid(token, JwtService.TOKEN_TYPE_ACCESS)).isFalse();
    }

    @Test
    void legacyTokenWithoutATypeClaimIsRejected() {
        SecretKey key = Keys.hmacShaKeyFor(Base64.getDecoder().decode(SECRET));
        String legacy = Jwts.builder()
                .subject("donor@example.com")
                .issuedAt(new Date())
                .expiration(new Date(System.currentTimeMillis() + 60_000))
                .claim("role", "DONOR")
                .signWith(key, Jwts.SIG.HS256)
                .compact();

        assertThat(jwtService.isTokenValid(legacy, JwtService.TOKEN_TYPE_ACCESS)).isFalse();
        assertThat(jwtService.isTokenValid(legacy, JwtService.TOKEN_TYPE_REFRESH)).isFalse();
    }

    @Test
    void expiredAccessTokenIsRejected() throws InterruptedException {
        JwtService shortLived = new JwtService(SECRET, 1L, REFRESH_MS);
        String token = shortLived.generateAccessToken("donor@example.com", "DONOR", 0);

        Thread.sleep(1_100);

        assertThat(shortLived.isTokenValid(token, JwtService.TOKEN_TYPE_ACCESS)).isFalse();
    }

    @Test
    void tokenSignedWithAnotherSecretIsRejected() {
        String otherSecret = Base64.getEncoder().encodeToString(
                "another-secret-key-at-least-32-bytes!!".getBytes()
        );
        JwtService other = new JwtService(otherSecret, ACCESS_MS, REFRESH_MS);
        String token = other.generateAccessToken("donor@example.com", "DONOR", 0);

        assertThat(jwtService.isTokenValid(token, JwtService.TOKEN_TYPE_ACCESS)).isFalse();
    }

    @Test
    void tokenCarriesItsTokenVersion() {
        String access = jwtService.generateAccessToken("donor@example.com", "DONOR", 3);
        String refresh = jwtService.generateRefreshToken("donor@example.com", 3);

        assertThat(jwtService.extractTokenVersion(access)).isEqualTo(3);
        assertThat(jwtService.extractTokenVersion(refresh)).isEqualTo(3);
    }

    @Test
    void tokenWithoutVersionClaimIsTreatedAsVersionZero() {
        SecretKey key = Keys.hmacShaKeyFor(Base64.getDecoder().decode(SECRET));
        String preVersioning = Jwts.builder()
                .subject("donor@example.com")
                .issuedAt(new Date())
                .expiration(new Date(System.currentTimeMillis() + 60_000))
                .claim("type", JwtService.TOKEN_TYPE_ACCESS)
                .claim("role", "DONOR")
                .signWith(key, Jwts.SIG.HS256)
                .compact();

        assertThat(jwtService.isTokenValid(preVersioning, JwtService.TOKEN_TYPE_ACCESS)).isTrue();
        assertThat(jwtService.extractTokenVersion(preVersioning)).isZero();
    }
}
