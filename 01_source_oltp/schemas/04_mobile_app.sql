-- =============================================================================
-- Schema: 04_mobile_app.sql
-- Domain: Mobile App Telemetry & Usage
-- Target: PostgreSQL OLTP / Cloud SQL
-- =============================================================================

CREATE TABLE IF NOT EXISTS master_countries (
    country_code VARCHAR(10) PRIMARY KEY,
    country_name VARCHAR(100) NOT NULL,
    rhq_code VARCHAR(20) NOT NULL CHECK (rhq_code IN ('EMEA_EU', 'APAC_SE', 'APAC_EA', 'AMER_NA', 'EMEA_ME', 'AMER_SA'))
);

CREATE TABLE IF NOT EXISTS master_features (
    feature_id VARCHAR(50) PRIMARY KEY,
    module_name VARCHAR(50) NOT NULL,
    description TEXT
);

CREATE TABLE IF NOT EXISTS user_profiles (
    uuid VARCHAR(64) PRIMARY KEY,
    ecm_user_id VARCHAR(64),
    customer_code VARCHAR(50),
    company_country VARCHAR(10),
    display_name VARCHAR(100),
    email VARCHAR(100),
    deletion_requested_at TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS mob_user_actions (
    id SERIAL PRIMARY KEY,
    evnt_dt DATE NOT NULL,
    user_id VARCHAR(64),
    device_id VARCHAR(64) NOT NULL,
    country_code VARCHAR(10) NOT NULL REFERENCES master_countries(country_code),
    module_name VARCHAR(50) NOT NULL,
    action_type VARCHAR(50),
    entity VARCHAR(100),
    skd_iqry_sub_type VARCHAR(50),
    extra JSONB,
    created_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_mob_user_actions_dt ON mob_user_actions(evnt_dt);
CREATE INDEX IF NOT EXISTS idx_mob_user_actions_dvc ON mob_user_actions(device_id);
CREATE INDEX IF NOT EXISTS idx_mob_user_actions_mod ON mob_user_actions(module_name);
CREATE INDEX IF NOT EXISTS idx_mob_user_actions_ent ON mob_user_actions(entity);

CREATE TABLE IF NOT EXISTS mob_app_downloads (
    id SERIAL PRIMARY KEY,
    download_date DATE NOT NULL,
    country_code VARCHAR(10) NOT NULL REFERENCES master_countries(country_code),
    platform VARCHAR(20) NOT NULL CHECK (platform IN ('android', 'ios', 'apk_china')),
    download_count INT NOT NULL DEFAULT 1,
    created_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_mob_app_downloads_dt ON mob_app_downloads(download_date);

CREATE TABLE IF NOT EXISTS dmc_period (
    bse_dt VARCHAR(10) PRIMARY KEY,
    bse_yr INT NOT NULL,
    bse_yrmon INT NOT NULL,
    bse_yrwk INT NOT NULL,
    bse_yrqtr VARCHAR(20) NOT NULL,
    yrmon_desc VARCHAR(20),
    yrqtr_desc VARCHAR(20),
    yrwk_desc VARCHAR(20),
    iso_yrwk INT NOT NULL,
    iso_yrwk_desc VARCHAR(20),
    upd_dt TIMESTAMP
);
