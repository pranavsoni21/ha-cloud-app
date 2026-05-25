-- HA Cloud Application — Database Schema
-- Run this once on the RDS instance after provisioning.

CREATE DATABASE IF NOT EXISTS haapp CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE haapp;

-- Users table
CREATE TABLE IF NOT EXISTS users (
    user_id     BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    username    VARCHAR(64)  NOT NULL UNIQUE,
    email       VARCHAR(255) NOT NULL UNIQUE,
    created_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    INDEX idx_email (email)
) ENGINE=InnoDB;

-- Sessions table — tracks which server instance handled each session
CREATE TABLE IF NOT EXISTS sessions (
    session_id   CHAR(36)        NOT NULL PRIMARY KEY,  -- UUID
    user_id      BIGINT UNSIGNED NOT NULL,
    server_id    VARCHAR(32)     NOT NULL,               -- EC2 instance-id
    started_at   DATETIME        NOT NULL DEFAULT CURRENT_TIMESTAMP,
    last_activity DATETIME       NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE,
    INDEX idx_server (server_id),
    INDEX idx_user   (user_id)
) ENGINE=InnoDB;

-- Server logs — records HA events (failover, health transitions, scale events)
CREATE TABLE IF NOT EXISTS server_logs (
    log_id           BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    server_id        VARCHAR(32)  NOT NULL,
    availability_zone VARCHAR(20) NOT NULL,
    event_type       VARCHAR(64)  NOT NULL,  -- e.g. startup, shutdown, failover, health_fail
    event_time       DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    details          TEXT,
    INDEX idx_server_time (server_id, event_time),
    INDEX idx_event_type  (event_type)
) ENGINE=InnoDB;

-- Request stats — for load-distribution analysis
CREATE TABLE IF NOT EXISTS request_stats (
    stat_id      BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    server_id    VARCHAR(32)  NOT NULL,
    az           VARCHAR(20)  NOT NULL,
    endpoint     VARCHAR(255) NOT NULL,
    status_code  SMALLINT     NOT NULL,
    latency_ms   DECIMAL(10,2),
    recorded_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    INDEX idx_server_recorded (server_id, recorded_at)
) ENGINE=InnoDB;
