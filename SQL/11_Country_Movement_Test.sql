-- ============================================================
-- FILE NAME : 11_Country_Movement_Test.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Test latest-record-wins country movement logic
-- DATABASE  : INCUBYTE_DB
-- SCHEMAS   : STAGING, CURATED
-- PLATFORM  : Snowflake
-- ============================================================


-- ============================================================
-- 1. SET SESSION CONTEXT
-- ============================================================

USE WAREHOUSE INCUBYTE_WH;
USE DATABASE INCUBYTE_DB;
USE SCHEMA STAGING;


-- ============================================================
-- 2. CLEAN UP PREVIOUS TEST RECORD
-- ============================================================

DELETE FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
WHERE FILE_NAME = 'country_movement_test.txt'
  AND LINE_NUMBER = 999
  AND UPPER(TRIM(MEMBER_NAME)) = 'RAVI';


-- ============================================================
-- 3. SIMULATE MEMBER MOVEMENT: INDIA TO USA
-- ============================================================

-- Insert a newer record for Ravi with USA as the country.
-- The future ingestion timestamp ensures this test record
-- takes priority over the original India record.

INSERT INTO INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING (
    MEMBER_NAME,
    MEMBER_ID,
    ENROLLMENT_DATE,
    LAST_FLIGHT_DATE,
    TIER_CODE,
    AGENT_NAME,
    STATE,
    COUNTRY,
    POST_CODE,
    DOB,
    IS_ACTIVE,
    AGE,
    STALE_MEMBER,
    FILE_NAME,
    LINE_NUMBER,
    INGESTION_TIMESTAMP
)

SELECT
    MEMBER_NAME,
    MEMBER_ID,
    ENROLLMENT_DATE,
    LAST_FLIGHT_DATE,
    TIER_CODE,
    AGENT_NAME,
    STATE,
    'USA' AS COUNTRY,
    POST_CODE,
    DOB,
    IS_ACTIVE,
    AGE,
    STALE_MEMBER,
    'country_movement_test.txt' AS FILE_NAME,
    999 AS LINE_NUMBER,
    DATEADD(SECOND, 10, CURRENT_TIMESTAMP())::TIMESTAMP_NTZ
        AS INGESTION_TIMESTAMP

FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING

WHERE UPPER(TRIM(MEMBER_NAME)) = 'RAVI'
  AND COUNTRY = 'IND'

QUALIFY ROW_NUMBER() OVER (
    ORDER BY
        INGESTION_TIMESTAMP DESC NULLS LAST,
        FILE_NAME DESC NULLS LAST,
        LINE_NUMBER DESC NULLS LAST
) = 1;


-- ============================================================
-- 4. REFRESH COUNTRY TARGET TABLES
-- ============================================================

CALL INCUBYTE_DB.CURATED.SP_REFRESH_COUNTRY_TABLES();


-- ============================================================
-- 5. VERIFY RAVI MOVED TO USA
-- ============================================================

SELECT
    'INDIA' AS TARGET_TABLE,
    MEMBER_NAME,
    MEMBER_ID,
    COUNTRY
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_INDIA
WHERE UPPER(TRIM(MEMBER_NAME)) = 'RAVI'

UNION ALL

SELECT
    'USA' AS TARGET_TABLE,
    MEMBER_NAME,
    MEMBER_ID,
    COUNTRY
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_USA
WHERE UPPER(TRIM(MEMBER_NAME)) = 'RAVI';


-- Expected result:
-- Ravi should appear only in HD_MEMBERS_USA.


-- ============================================================
-- 6. REMOVE TEMPORARY MOVEMENT TEST RECORD
-- ============================================================

DELETE FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
WHERE FILE_NAME = 'country_movement_test.txt'
  AND LINE_NUMBER = 999
  AND UPPER(TRIM(MEMBER_NAME)) = 'RAVI';


-- ============================================================
-- 7. REFRESH COUNTRY TABLES AFTER CLEANUP
-- ============================================================

CALL INCUBYTE_DB.CURATED.SP_REFRESH_COUNTRY_TABLES();


-- ============================================================
-- 8. VERIFY RAVI RETURNED TO INDIA
-- ============================================================

SELECT
    'INDIA' AS TARGET_TABLE,
    MEMBER_NAME,
    MEMBER_ID,
    COUNTRY
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_INDIA
WHERE UPPER(TRIM(MEMBER_NAME)) = 'RAVI'

UNION ALL

SELECT
    'USA' AS TARGET_TABLE,
    MEMBER_NAME,
    MEMBER_ID,
    COUNTRY
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_USA
WHERE UPPER(TRIM(MEMBER_NAME)) = 'RAVI';


-- Expected result:
-- Ravi should appear only in HD_MEMBERS_INDIA.


-- ============================================================
-- 9. VERIFY FINAL COUNTRY-WISE RECORD COUNTS
-- ============================================================

SELECT
    'INDIA' AS COUNTRY,
    COUNT(*) AS TOTAL_RECORDS
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_INDIA

UNION ALL

SELECT
    'USA',
    COUNT(*)
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_USA

UNION ALL

SELECT
    'PHIL',
    COUNT(*)
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_PHIL

UNION ALL

SELECT
    'CAN',
    COUNT(*)
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_CAN

UNION ALL

SELECT
    'AU',
    COUNT(*)
FROM INCUBYTE_DB.CURATED.HD_MEMBERS_AU

ORDER BY COUNTRY;


-- ============================================================
-- 10. VERIFY NO MEMBER EXISTS IN MULTIPLE COUNTRY TABLES
-- ============================================================

SELECT
    MEMBER_NAME,
    COUNT(*) AS COUNTRY_RECORD_COUNT
FROM (
    SELECT MEMBER_NAME
    FROM INCUBYTE_DB.CURATED.HD_MEMBERS_INDIA

    UNION ALL

    SELECT MEMBER_NAME
    FROM INCUBYTE_DB.CURATED.HD_MEMBERS_USA

    UNION ALL

    SELECT MEMBER_NAME
    FROM INCUBYTE_DB.CURATED.HD_MEMBERS_PHIL

    UNION ALL

    SELECT MEMBER_NAME
    FROM INCUBYTE_DB.CURATED.HD_MEMBERS_CAN

    UNION ALL

    SELECT MEMBER_NAME
    FROM INCUBYTE_DB.CURATED.HD_MEMBERS_AU
)
GROUP BY UPPER(TRIM(MEMBER_NAME)), MEMBER_NAME
HAVING COUNT(*) > 1;


-- ============================================================
-- 11. VERIFY TEST RECORD CLEANUP
-- ============================================================

SELECT COUNT(*) AS REMAINING_TEST_RECORDS
FROM INCUBYTE_DB.STAGING.MEMBER_FEED_STAGING
WHERE FILE_NAME = 'country_movement_test.txt';


-- Expected result: 0


-- ============================================================
-- END OF SCRIPT
-- ============================================================