package com.foodrescue.Backend.config;

import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableAsync;
import org.springframework.scheduling.annotation.EnableScheduling;

/**
 * Enables asynchronous event listeners (push notifications) and the scheduled
 * listing-expiry sweep.
 */
@Configuration
@EnableAsync
@EnableScheduling
public class AsyncConfig {
}
