-- ============================================================
-- FILE NAME : 02_Create_Raw_Tables.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Create country-specific raw member tables
-- DATABASE  : INCUBYTE_DB
-- SCHEMA    : RAW
-- PLATFORM  : Snowflake
-- ============================================================


-- ============================================================
-- 1. SET SESSION CONTEXT
-- ============================================================

USE WAREHOUSE INCUBYTE_WH;
USE DATABASE INCUBYTE_DB;
USE SCHEMA RAW;


-- ============================================================
-- 2. CREATE INDIA RAW TABLE
-- ============================================================

CREATE OR REPLACE TABLE INCUBYTE_DB.RAW.INDIA_RAW (
    ID                  VARCHAR(50),
    NAME                VARCHAR(255),
    DOB                 VARCHAR(50),
    TIER_CODE           VARCHAR(20),
    ENROLLMENT_DATE     VARCHAR(50),
    MEMBER_TYPE         VARCHAR(20),
    FLIGHT_DATE         VARCHAR(50),
    SOURCE_COUNTRY      VARCHAR(5) DEFAULT 'IND',
    INGESTION_TIMESTAMP TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);


-- ============================================================
-- 3. CREATE USA RAW TABLE
-- ============================================================

CREATE OR REPLACE TABLE INCUBYTE_DB.RAW.USA_RAW (
    ID                  VARCHAR(50),
    NAME                VARCHAR(255),
    TIER_CODE           VARCHAR(20),
    ENROLLMENT_DATE     VARCHAR(50),
    FLIGHT_DATE         VARCHAR(50),
    SOURCE_COUNTRY      VARCHAR(5) DEFAULT 'USA',
    INGESTION_TIMESTAMP TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);


-- ============================================================
-- 4. CREATE AUSTRALIA RAW TABLE
-- ============================================================

CREATE OR REPLACE TABLE INCUBYTE_DB.RAW.AUSTRALIA_RAW (
    ID                  VARCHAR(50),
    NAME                VARCHAR(255),
    TIER_CODE           VARCHAR(20),
    DOB                 VARCHAR(50),
    ENROLLMENT_DATE     VARCHAR(50),
    FLIGHT_DATE         VARCHAR(50),
    SOURCE_COUNTRY      VARCHAR(5) DEFAULT 'AUS',
    INGESTION_TIMESTAMP TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);


-- ============================================================
-- 5. VERIFY CREATED TABLES
-- ============================================================

SHOW TABLES IN SCHEMA INCUBYTE_DB.RAW;


-- ============================================================
-- END OF SCRIPT
-- ============================================================