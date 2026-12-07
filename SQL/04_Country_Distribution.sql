-- ============================================================
-- FILE NAME : 04_Country_Distribution.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Distribute staging records into country tables
-- DATABASE  : INCUBYTE_DB
-- SCHEMA    : CURATED
-- PLATFORM  : Snowflake
-- ============================================================


-- ============================================================
-- 1. SET SESSION CONTEXT
-- ============================================================

USE WAREHOUSE INCUBYTE_WH;
USE DATABASE INCUBYTE_DB;
USE SCHEMA CURATED;


-- ============================================================
-- 2. CREATE INDIA CURATED TABLE
-- ============================================================

CREATE OR REPLACE TABLE INCUBYTE_DB.CURATED.MEMBERS_INDIA AS
SELECT *
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
WHERE SOURCE_COUNTRY = 'IND';


-- ============================================================
-- 3. CREATE USA CURATED TABLE
-- ============================================================

CREATE OR REPLACE TABLE INCUBYTE_DB.CURATED.MEMBERS_USA AS
SELECT *
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
WHERE SOURCE_COUNTRY = 'USA';


-- ============================================================
-- 4. CREATE AUSTRALIA CURATED TABLE
-- ============================================================

CREATE OR REPLACE TABLE INCUBYTE_DB.CURATED.MEMBERS_AUSTRALIA AS
SELECT *
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
WHERE SOURCE_COUNTRY = 'AUS';


-- ============================================================
-- 5. VERIFY COUNTRY-WISE RECORD COUNTS
-- ============================================================

SELECT
    'INDIA' AS COUNTRY,
    COUNT(*) AS TOTAL_RECORDS
FROM INCUBYTE_DB.CURATED.MEMBERS_INDIA

UNION ALL

SELECT
    'USA' AS COUNTRY,
    COUNT(*) AS TOTAL_RECORDS
FROM INCUBYTE_DB.CURATED.MEMBERS_USA

UNION ALL

SELECT
    'AUSTRALIA' AS COUNTRY,
    COUNT(*) AS TOTAL_RECORDS
FROM INCUBYTE_DB.CURATED.MEMBERS_AUSTRALIA

ORDER BY COUNTRY;


-- ============================================================
-- 6. VERIFY TOTAL CURATED RECORDS
-- ============================================================

SELECT
    (
        SELECT COUNT(*)
        FROM INCUBYTE_DB.CURATED.MEMBERS_INDIA
    )
    +
    (
        SELECT COUNT(*)
        FROM INCUBYTE_DB.CURATED.MEMBERS_USA
    )
    +
    (
        SELECT COUNT(*)
        FROM INCUBYTE_DB.CURATED.MEMBERS_AUSTRALIA
    ) AS TOTAL_CURATED_RECORDS;


-- ============================================================
-- END OF SCRIPT
-- ============================================================