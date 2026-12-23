package com.foodrescue.Backend.util;

import java.time.Duration;
import java.time.LocalDateTime;
import java.time.temporal.ChronoUnit;

/**
 * Timestamp helpers shared by sync and concurrency code.
 *
 * PostgreSQL stores {@code TIMESTAMP} values with microsecond precision while
 * {@link LocalDateTime#now()} carries nanoseconds. Values returned to clients
 * are canonicalised to microseconds so a client can send the exact value back
 * as {@code expectedUpdatedAt} without losing precision.
 */
public final class Timestamps {

    /**
     * PostgreSQL rounds fractional seconds to microseconds when storing them.
     * A value generated in memory and one read back from the database can
     * therefore differ by at most one microsecond for the same write.
     */
    private static final Duration ROUNDING_TOLERANCE = Duration.ofNanos(1_000);

    private Timestamps() {
    }

    public static LocalDateTime toMicros(LocalDateTime value) {
        return value == null ? null : value.truncatedTo(ChronoUnit.MICROS);
    }

    /**
     * Compare an expected version supplied by a client with the current one,
     * allowing only the microsecond rounding difference described above.
     */
    public static boolean sameInstant(LocalDateTime expected, LocalDateTime actual) {
        if (expected == null || actual == null) {
            return false;
        }
        Duration difference = Duration.between(expected, actual).abs();
        return difference.compareTo(ROUNDING_TOLERANCE) <= 0;
    }
}
