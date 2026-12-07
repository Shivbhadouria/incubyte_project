-- ============================================================
-- FILE NAME : 08_Latest_Record_Wins.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Identify members appearing in multiple countries
--             and determine the latest available member record.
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
-- 2. IDENTIFY MEMBERS PRESENT IN MULTIPLE COUNTRIES
-- ============================================================

SELECT
    UPPER(TRIM(MEMBER_NAME)) AS MEMBER_NAME_KEY,
    COUNT(*) AS TOTAL_RECORDS,
    COUNT(DISTINCT SOURCE_COUNTRY) AS COUNTRY_COUNT,

    LISTAGG(DISTINCT SOURCE_COUNTRY, ', ')
        WITHIN GROUP (ORDER BY SOURCE_COUNTRY) AS COUNTRIES

FROM INCUBYTE_DB.STAGING.MEMBER_STAGING

WHERE MEMBER_NAME IS NOT NULL
  AND TRIM(MEMBER_NAME) <> ''

GROUP BY UPPER(TRIM(MEMBER_NAME))

HAVING COUNT(DISTINCT SOURCE_COUNTRY) > 1

ORDER BY MEMBER_NAME_KEY;


-- ============================================================
-- 3. IDENTIFY LATEST RECORD FOR EACH MEMBER
-- ============================================================

SELECT
    MEMBER_ID,
    MEMBER_NAME,
    SOURCE_COUNTRY,
    DOB,
    TIER_CODE,
    ENROLLMENT_DATE,
    FLIGHT_DATE,
    INGESTION_TIMESTAMP

FROM INCUBYTE_DB.STAGING.MEMBER_STAGING

WHERE MEMBER_NAME IS NOT NULL
  AND TRIM(MEMBER_NAME) <> ''

QUALIFY ROW_NUMBER() OVER (
    PARTITION BY UPPER(TRIM(MEMBER_NAME))
    ORDER BY
        INGESTION_TIMESTAMP DESC NULLS LAST,
        MEMBER_ID DESC
) = 1

ORDER BY MEMBER_NAME;


-- ============================================================
-- 4. VERIFY LATEST RECORD COUNT
-- ============================================================

SELECT
    COUNT(*) AS TOTAL_LATEST_MEMBER_RECORDS
FROM (
    SELECT
        UPPER(TRIM(MEMBER_NAME)) AS MEMBER_NAME_KEY

    FROM INCUBYTE_DB.STAGING.MEMBER_STAGING

    WHERE MEMBER_NAME IS NOT NULL
      AND TRIM(MEMBER_NAME) <> ''

    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY UPPER(TRIM(MEMBER_NAME))
        ORDER BY
            INGESTION_TIMESTAMP DESC NULLS LAST,
            MEMBER_ID DESC
    ) = 1
);


-- ============================================================
-- END OF SCRIPT
-- ============================================================