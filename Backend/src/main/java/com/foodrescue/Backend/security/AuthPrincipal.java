package com.foodrescue.Backend.security;

import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.userdetails.UserDetails;

import java.util.Collection;
import java.util.UUID;

/**
 * Spring Security principal backed by our User entity.
 *
 * Carries the user's token version so request authentication can reject
 * tokens issued before a password reset. getUsername() stays the email
 * because CurrentUserService resolves the entity by email.
 */
public class AuthPrincipal implements UserDetails {

    private final UUID userId;
    private final String email;
    private final String password;
    private final boolean enabled;
    private final int tokenVersion;
    private final Collection<? extends GrantedAuthority> authorities;

    public AuthPrincipal(UUID userId,
                         String email,
                         String password,
                         boolean enabled,
                         int tokenVersion,
                         Collection<? extends GrantedAuthority> authorities) {
        this.userId = userId;
        this.email = email;
        this.password = password;
        this.enabled = enabled;
        this.tokenVersion = tokenVersion;
        this.authorities = authorities;
    }

    public UUID getUserId() {
        return userId;
    }

    public int getTokenVersion() {
        return tokenVersion;
    }

    public boolean hasTokenVersion(int presentedVersion) {
        return this.tokenVersion == presentedVersion;
    }

    @Override
    public Collection<? extends GrantedAuthority> getAuthorities() {
        return authorities;
    }

    @Override
    public String getPassword() {
        return password;
    }

    @Override
    public String getUsername() {
        return email;
    }

    @Override
    public boolean isAccountNonExpired() {
        return true;
    }

    @Override
    public boolean isAccountNonLocked() {
        return true;
    }

    @Override
    public boolean isCredentialsNonExpired() {
        return true;
    }

    @Override
    public boolean isEnabled() {
        return enabled;
    }
}
