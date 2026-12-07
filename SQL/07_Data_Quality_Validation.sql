-- ============================================================
-- FILE NAME : 07_Data_Quality_Validation.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Validate member and redemption data quality
-- DATABASE  : INCUBYTE_DB
-- SCHEMA    : STAGING
-- PLATFORM  : Snowflake
-- ============================================================


-- ============================================================
-- 1. SET SESSION CONTEXT
-- ============================================================

USE WAREHOUSE INCUBYTE_WH;
USE DATABASE INCUBYTE_DB;
USE SCHEMA STAGING;


-- ============================================================
-- 2. MEMBER DATA QUALITY VALIDATIONS
-- ============================================================


-- ------------------------------------------------------------
-- 2.1 Check mandatory member fields
-- ------------------------------------------------------------

SELECT *
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
WHERE MEMBER_ID IS NULL
   OR MEMBER_NAME IS NULL;


-- ------------------------------------------------------------
-- 2.2 Check duplicate member IDs within each country
-- ------------------------------------------------------------

SELECT
    SOURCE_COUNTRY,
    MEMBER_ID,
    COUNT(*) AS RECORD_COUNT
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
GROUP BY
    SOURCE_COUNTRY,
    MEMBER_ID
HAVING COUNT(*) > 1;


-- ------------------------------------------------------------
-- 2.3 Check missing or invalid dates
-- ------------------------------------------------------------

SELECT *
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
WHERE DOB IS NULL
   OR ENROLLMENT_DATE IS NULL
   OR FLIGHT_DATE IS NULL;


-- ------------------------------------------------------------
-- 2.4 Check invalid tier codes
-- ------------------------------------------------------------

SELECT *
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
WHERE TIER_CODE IS NULL
   OR UPPER(TRIM(TIER_CODE)) NOT IN ('PLT', 'GLD', 'SLV');


-- ------------------------------------------------------------
-- 2.5 Country-wise member validation summary
-- ------------------------------------------------------------

SELECT
    SOURCE_COUNTRY,
    COUNT(*) AS TOTAL_MEMBERS,
    COUNT_IF(MEMBER_ID IS NULL) AS MISSING_MEMBER_ID,
    COUNT_IF(MEMBER_NAME IS NULL) AS MISSING_MEMBER_NAME,
    COUNT_IF(DOB IS NULL) AS MISSING_DOB,
    COUNT_IF(ENROLLMENT_DATE IS NULL) AS MISSING_ENROLLMENT_DATE,
    COUNT_IF(FLIGHT_DATE IS NULL) AS MISSING_FLIGHT_DATE,
    COUNT_IF(TIER_CODE IS NULL) AS MISSING_TIER_CODE
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
GROUP BY SOURCE_COUNTRY
ORDER BY SOURCE_COUNTRY;


-- ============================================================
-- 3. REDEMPTION DATA QUALITY VALIDATIONS
-- ============================================================


-- ------------------------------------------------------------
-- 3.1 Check duplicate redemption transaction IDs
-- ------------------------------------------------------------

SELECT
    REDEMPTION_ID,
    COUNT(*) AS RECORD_COUNT
FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING
GROUP BY REDEMPTION_ID
HAVING COUNT(*) > 1;


-- ------------------------------------------------------------
-- 3.2 Check unmatched member IDs
-- ------------------------------------------------------------

SELECT
    R.*
FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING AS R

LEFT JOIN INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING AS M
    ON TRIM(R.MEMBER_ID) = TRIM(M.MEMBER_ID)

WHERE M.MEMBER_ID IS NULL;


-- ------------------------------------------------------------
-- 3.3 Check invalid redemption records
-- ------------------------------------------------------------

SELECT
    REDEMPTION_ID,
    MEMBER_ID,
    MILES_REDEEMED,
    STATUS,
    CASE
        WHEN REDEMPTION_ID IS NULL
             OR TRIM(REDEMPTION_ID) = ''
            THEN 'MISSING_TRANSACTION_ID'

        WHEN MEMBER_ID IS NULL
             OR TRIM(MEMBER_ID) = ''
            THEN 'MISSING_MEMBER_ID'

        WHEN MILES_REDEEMED IS NULL
             OR MILES_REDEEMED < 0
            THEN 'INVALID_MILES'

        WHEN STATUS IS NULL
             OR UPPER(TRIM(STATUS)) NOT IN ('COMPLETED', 'PENDING')
            THEN 'INVALID_STATUS'

        ELSE 'VALID'
    END AS VALIDATION_STATUS
FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING;


-- ============================================================
-- 4. FINAL VALIDATION SUMMARY
-- ============================================================


-- ------------------------------------------------------------
-- 4.1 Member staging record count
-- ------------------------------------------------------------

SELECT
    COUNT(*) AS TOTAL_MEMBER_RECORDS
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING;


-- ------------------------------------------------------------
-- 4.2 Redemption staging record count
-- ------------------------------------------------------------

SELECT
    COUNT(*) AS TOTAL_REDEMPTION_RECORDS
FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING;


-- ------------------------------------------------------------
-- 4.3 Total unmatched redemption records
-- ------------------------------------------------------------

SELECT
    COUNT(*) AS UNMATCHED_REDEMPTION_RECORDS
FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING AS R

LEFT JOIN INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING AS M
    ON TRIM(R.MEMBER_ID) = TRIM(M.MEMBER_ID)

WHERE M.MEMBER_ID IS NULL;


-- ============================================================
-- END OF SCRIPT
-- ============================================================