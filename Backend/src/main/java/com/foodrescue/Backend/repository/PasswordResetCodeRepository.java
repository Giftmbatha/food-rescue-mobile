package com.foodrescue.Backend.repository;

import com.foodrescue.Backend.entity.PasswordResetCode;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.UUID;

@Repository
public interface PasswordResetCodeRepository extends JpaRepository<PasswordResetCode, UUID> {

    List<PasswordResetCode> findByUserIdAndConsumedAtIsNull(UUID userId);

    /**
     * Still-unused codes for a user, newest first and locked for the current
     * transaction so two concurrent confirmations cannot both succeed with
     * the same code.
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT c FROM PasswordResetCode c "
            + "WHERE c.userId = :userId AND c.consumedAt IS NULL "
            + "ORDER BY c.createdAt DESC")
    List<PasswordResetCode> findActiveForUpdate(@Param("userId") UUID userId);
}
