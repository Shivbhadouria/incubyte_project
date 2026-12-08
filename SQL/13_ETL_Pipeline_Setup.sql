
-- ============================================================
-- FILE NAME : 13_ETL_Pipeline_Setup.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Inspect pipeline objects, procedures, tasks,
--             table structures and Snowflake warehouse setup
-- DATABASE  : INCUBYTE_DB
-- PLATFORM  : Snowflake
-- ============================================================


-- ============================================================
-- 1. SET SESSION CONTEXT
-- ============================================================

USE ROLE ACCOUNTADMIN;
USE WAREHOUSE INCUBYTE_WH;
USE DATABASE INCUBYTE_DB;
USE SCHEMA CURATED;


-- ============================================================
-- 2. VERIFY ACTIVE SNOWFLAKE SESSION
-- ============================================================

SELECT
    CURRENT_ROLE() AS ACTIVE_ROLE,
    CURRENT_WAREHOUSE() AS ACTIVE_WAREHOUSE,
    CURRENT_DATABASE() AS ACTIVE_DATABASE,
    CURRENT_SCHEMA() AS ACTIVE_SCHEMA;


-- ============================================================
-- 3. STORED PROCEDURE VALIDATION
-- ============================================================

-- 3.1 Check procedures in RAW schema

SHOW PROCEDURES IN SCHEMA INCUBYTE_DB.RAW;


-- 3.2 Check procedures in STAGING schema

SHOW PROCEDURES IN SCHEMA INCUBYTE_DB.STAGING;


-- 3.3 Check procedures in CURATED schema

SHOW PROCEDURES IN SCHEMA INCUBYTE_DB.CURATED;


-- 3.4 Verify country refresh procedure

SHOW PROCEDURES LIKE 'SP_REFRESH_COUNTRY_TABLES'
IN SCHEMA INCUBYTE_DB.CURATED;


-- ============================================================
-- 4. SNOWFLAKE TASK VALIDATION
-- ============================================================

-- Check whether any scheduled tasks exist in CURATED

SHOW TASKS IN SCHEMA INCUBYTE_DB.CURATED;


-- ============================================================
-- 5. MEMBER AND REDEMPTION STAGING VALIDATION
-- ============================================================

-- 5.1 Check member staging record count

SELECT
    COUNT(*) AS MEMBER_STAGING_COUNT
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;


-- 5.2 Check redemption staging record count

SELECT
    COUNT(*) AS REDEMPTION_STAGING_COUNT
FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING;


-- ============================================================
-- 6. RAW AND STAGING TABLE STRUCTURE VALIDATION
-- ============================================================

-- 6.1 Member raw table

DESCRIBE TABLE INCUBYTE_DB.RAW.MEMBER_FEED_RAW;


-- 6.2 Member staging table

DESCRIBE TABLE INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING;


-- 6.3 Member quarantine table

DESCRIBE TABLE INCUBYTE_DB.RAW.MEMBER_FEED_QUARANTINE;


-- 6.4 Redemption raw table

DESCRIBE TABLE INCUBYTE_DB.RAW.REDEMPTIONS_RAW;


-- 6.5 Redemption staging table

DESCRIBE TABLE INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING;


-- 6.6 Redemption quarantine table

DESCRIBE TABLE INCUBYTE_DB.RAW.REDEMPTIONS_QUARANTINE;


-- ============================================================
-- 7. RESOURCE MONITOR VALIDATION
-- ============================================================

-- Display account-level resource monitors

SHOW RESOURCE MONITORS;


-- ============================================================
-- END OF PIPELINE SETUP VALIDATION
-- ============================================================
