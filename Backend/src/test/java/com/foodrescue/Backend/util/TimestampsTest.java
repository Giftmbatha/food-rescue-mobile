package com.foodrescue.Backend.util;

import org.junit.jupiter.api.Test;

import java.time.LocalDateTime;

import static org.assertj.core.api.Assertions.assertThat;

class TimestampsTest {

    @Test
    void truncatesToMicroseconds() {
        LocalDateTime value = LocalDateTime.of(2026, 12, 17, 10, 15, 30, 123_456_789);

        assertThat(Timestamps.toMicros(value))
                .isEqualTo(LocalDateTime.of(2026, 12, 17, 10, 15, 30, 123_456_000));
        assertThat(Timestamps.toMicros(null)).isNull();
    }

    @Test
    void sameInstantAllowsOneMicrosecondRoundingDifference() {
        LocalDateTime base = LocalDateTime.of(2026, 12, 17, 10, 15, 30, 123_456_000);

        assertThat(Timestamps.sameInstant(base, base)).isTrue();
        assertThat(Timestamps.sameInstant(base, base.plusNanos(1_000))).isTrue();
        assertThat(Timestamps.sameInstant(base, base.plusNanos(1_001))).isFalse();
        assertThat(Timestamps.sameInstant(base, base.minusNanos(1_000))).isTrue();
        assertThat(Timestamps.sameInstant(base, base.minusNanos(1_001))).isFalse();
    }

    @Test
    void sameInstantIsFalseWhenEitherSideIsMissing() {
        LocalDateTime now = LocalDateTime.now();

        assertThat(Timestamps.sameInstant(null, now)).isFalse();
        assertThat(Timestamps.sameInstant(now, null)).isFalse();
        assertThat(Timestamps.sameInstant(null, null)).isFalse();
    }
}
