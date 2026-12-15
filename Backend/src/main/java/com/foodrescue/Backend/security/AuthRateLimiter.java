package com.foodrescue.Backend.security;

import com.foodrescue.Backend.exception.TooManyRequestsException;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.util.ArrayDeque;
import java.util.Deque;
import java.util.Iterator;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.LongSupplier;

/**
 * Small in-memory sliding-window rate limiter for auth endpoints.
 *
 * One instance per application node. That is sufficient while the backend runs
 * as a single container on the Oracle VM; if the backend is ever scaled out,
 * move the counters to Redis.
 */
@Component
public class AuthRateLimiter {

    private static final int MAX_TRACKED_KEYS = 5_000;

    private final int maxAttempts;
    private final long windowMillis;
    private final LongSupplier clock;
    private final ConcurrentHashMap<String, Deque<Long>> attempts = new ConcurrentHashMap<>();

    @Autowired
    public AuthRateLimiter(
            @Value("${app.auth.rate-limit.max-attempts:10}") int maxAttempts,
            @Value("${app.auth.rate-limit.window-ms:900000}") long windowMillis) {
        this(maxAttempts, windowMillis, System::currentTimeMillis);
    }

    AuthRateLimiter(int maxAttempts, long windowMillis, LongSupplier clock) {
        this.maxAttempts = maxAttempts;
        this.windowMillis = windowMillis;
        this.clock = clock;
    }

    /**
     * Record an attempt for {@code key} and throw when the key has already used
     * its allowance within the current window.
     */
    public void checkAllowed(String key) {
        long now = clock.getAsLong();
        Deque<Long> timestamps = attempts.computeIfAbsent(key, k -> new ArrayDeque<>());

        synchronized (timestamps) {
            evictExpired(timestamps, now);

            if (timestamps.size() >= maxAttempts) {
                throw new TooManyRequestsException(
                        "Too many attempts. Please wait a while and try again.");
            }

            timestamps.addLast(now);
        }

        if (attempts.size() > MAX_TRACKED_KEYS) {
            pruneStaleKeys(now);
        }
    }

    private void evictExpired(Deque<Long> timestamps, long now) {
        long cutoff = now - windowMillis;
        while (!timestamps.isEmpty() && timestamps.peekFirst() <= cutoff) {
            timestamps.removeFirst();
        }
    }

    private void pruneStaleKeys(long now) {
        long cutoff = now - windowMillis;
        Iterator<Map.Entry<String, Deque<Long>>> it = attempts.entrySet().iterator();
        while (it.hasNext()) {
            Deque<Long> timestamps = it.next().getValue();
            synchronized (timestamps) {
                if (timestamps.isEmpty() || timestamps.peekLast() <= cutoff) {
                    it.remove();
                }
            }
        }
    }
}
