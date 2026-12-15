package com.foodrescue.Backend.security;

import com.foodrescue.Backend.exception.TooManyRequestsException;
import org.junit.jupiter.api.Test;

import java.util.concurrent.atomic.AtomicLong;

import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class AuthRateLimiterTest {

    @Test
    void blocksAfterMaxAttemptsWithinWindow() {
        AtomicLong now = new AtomicLong(1_000_000L);
        AuthRateLimiter limiter = new AuthRateLimiter(3, 60_000L, now::get);

        limiter.checkAllowed("login:1.2.3.4:a@b.com");
        limiter.checkAllowed("login:1.2.3.4:a@b.com");
        limiter.checkAllowed("login:1.2.3.4:a@b.com");

        assertThatThrownBy(() -> limiter.checkAllowed("login:1.2.3.4:a@b.com"))
                .isInstanceOf(TooManyRequestsException.class);
    }

    @Test
    void allowsAgainAfterWindowPasses() {
        AtomicLong now = new AtomicLong(1_000_000L);
        AuthRateLimiter limiter = new AuthRateLimiter(1, 60_000L, now::get);

        limiter.checkAllowed("login:1.2.3.4:a@b.com");
        assertThatThrownBy(() -> limiter.checkAllowed("login:1.2.3.4:a@b.com"))
                .isInstanceOf(TooManyRequestsException.class);

        now.addAndGet(60_001L);

        assertThatCode(() -> limiter.checkAllowed("login:1.2.3.4:a@b.com"))
                .doesNotThrowAnyException();
    }

    @Test
    void tracksKeysIndependently() {
        AtomicLong now = new AtomicLong(1_000_000L);
        AuthRateLimiter limiter = new AuthRateLimiter(1, 60_000L, now::get);

        limiter.checkAllowed("login:1.2.3.4:a@b.com");

        assertThatCode(() -> limiter.checkAllowed("login:1.2.3.4:other@b.com"))
                .doesNotThrowAnyException();
        assertThatCode(() -> limiter.checkAllowed("login:5.6.7.8:a@b.com"))
                .doesNotThrowAnyException();
    }
}
