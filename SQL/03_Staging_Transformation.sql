-- ============================================================
-- FILE NAME : 03_Staging_Transformation.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Combine and transform country-specific raw data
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
-- 2. CREATE STAGING TABLE
-- ============================================================

CREATE OR REPLACE TABLE INCUBYTE_DB.STAGING.MEMBER_STAGING (
    MEMBER_ID           VARCHAR(50),
    MEMBER_NAME         VARCHAR(255),
    DOB                 DATE,
    AGE                 NUMBER,
    TIER_CODE           VARCHAR(20),
    ENROLLMENT_DATE     DATE,
    MEMBER_TYPE         VARCHAR(20),
    FLIGHT_DATE         DATE,
    SOURCE_COUNTRY      VARCHAR(5),
    STALE_MEMBER        BOOLEAN,
    INGESTION_TIMESTAMP TIMESTAMP_NTZ
);


-- ============================================================
-- 3. COMBINE AND TRANSFORM RAW COUNTRY DATA
-- ============================================================

INSERT INTO INCUBYTE_DB.STAGING.MEMBER_STAGING (
    MEMBER_ID,
    MEMBER_NAME,
    DOB,
    AGE,
    TIER_CODE,
    ENROLLMENT_DATE,
    MEMBER_TYPE,
    FLIGHT_DATE,
    SOURCE_COUNTRY,
    STALE_MEMBER,
    INGESTION_TIMESTAMP
)

WITH ALL_MEMBERS AS (

    -- --------------------------------------------------------
    -- INDIA: Dates in MM/DD/YYYY format
    -- --------------------------------------------------------

    SELECT
        ID AS MEMBER_ID,
        NAME AS MEMBER_NAME,
        TRY_TO_DATE(DOB, 'MM/DD/YYYY') AS DOB,
        TIER_CODE,
        TRY_TO_DATE(ENROLLMENT_DATE, 'MM/DD/YYYY') AS ENROLLMENT_DATE,
        MEMBER_TYPE,
        TRY_TO_DATE(FLIGHT_DATE, 'MM/DD/YYYY') AS FLIGHT_DATE,
        SOURCE_COUNTRY,
        INGESTION_TIMESTAMP
    FROM INCUBYTE_DB.RAW.INDIA_RAW

    UNION ALL

    -- --------------------------------------------------------
    -- USA: Dates in MMDDYYYY format
    -- --------------------------------------------------------

    SELECT
        ID AS MEMBER_ID,
        NAME AS MEMBER_NAME,
        NULL::DATE AS DOB,
        TIER_CODE,
        TRY_TO_DATE(LPAD(ENROLLMENT_DATE, 8, '0'), 'MMDDYYYY'),
        NULL AS MEMBER_TYPE,
        TRY_TO_DATE(LPAD(FLIGHT_DATE, 8, '0'), 'MMDDYYYY'),
        SOURCE_COUNTRY,
        INGESTION_TIMESTAMP
    FROM INCUBYTE_DB.RAW.USA_RAW

    UNION ALL

    -- --------------------------------------------------------
    -- AUSTRALIA: Dates in YYYY-MM-DD format
    -- --------------------------------------------------------

    SELECT
        ID AS MEMBER_ID,
        NAME AS MEMBER_NAME,
        TRY_TO_DATE(DOB, 'YYYY-MM-DD'),
        TIER_CODE,
        TRY_TO_DATE(ENROLLMENT_DATE, 'YYYY-MM-DD'),
        NULL AS MEMBER_TYPE,
        TRY_TO_DATE(FLIGHT_DATE, 'YYYY-MM-DD'),
        SOURCE_COUNTRY,
        INGESTION_TIMESTAMP
    FROM INCUBYTE_DB.RAW.AUSTRALIA_RAW
),

-- ------------------------------------------------------------
-- CALCULATE AGE AND STALE-MEMBER STATUS
-- ------------------------------------------------------------

TRANSFORMED_MEMBERS AS (

    SELECT
        MEMBER_ID,
        MEMBER_NAME,
        DOB,

        CASE
            WHEN DOB IS NULL THEN NULL
            ELSE
                DATEDIFF(YEAR, DOB, CURRENT_DATE())
                - IFF(
                    TO_CHAR(CURRENT_DATE(), 'MMDD')
                    < TO_CHAR(DOB, 'MMDD'),
                    1,
                    0
                )
        END AS AGE,

        TIER_CODE,
        ENROLLMENT_DATE,
        MEMBER_TYPE,
        FLIGHT_DATE,
        SOURCE_COUNTRY,

        CASE
            WHEN FLIGHT_DATE IS NULL THEN NULL
            ELSE DATEDIFF(DAY, FLIGHT_DATE, CURRENT_DATE()) > 90
        END AS STALE_MEMBER,

        INGESTION_TIMESTAMP

    FROM ALL_MEMBERS
)

SELECT
    MEMBER_ID,
    MEMBER_NAME,
    DOB,
    AGE,
    TIER_CODE,
    ENROLLMENT_DATE,
    MEMBER_TYPE,
    FLIGHT_DATE,
    SOURCE_COUNTRY,
    STALE_MEMBER,
    INGESTION_TIMESTAMP
FROM TRANSFORMED_MEMBERS;


-- ============================================================
-- 4. VERIFY TRANSFORMATION RESULTS
-- ============================================================

SELECT
    MEMBER_ID,
    MEMBER_NAME,
    TO_CHAR(DOB, 'DDMMYYYY') AS DOB,
    AGE,
    TIER_CODE,
    TO_CHAR(ENROLLMENT_DATE, 'DDMMYYYY') AS ENROLLMENT_DATE,
    TO_CHAR(FLIGHT_DATE, 'DDMMYYYY') AS FLIGHT_DATE,
    SOURCE_COUNTRY,
    STALE_MEMBER
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
ORDER BY SOURCE_COUNTRY, MEMBER_ID;


-- ============================================================
-- 5. DATA-QUALITY CHECKS
-- ============================================================

SELECT
    SOURCE_COUNTRY,
    COUNT(*) AS TOTAL_RECORDS,
    COUNT_IF(DOB IS NULL) AS MISSING_DOB,
    COUNT_IF(ENROLLMENT_DATE IS NULL)
        AS INVALID_OR_MISSING_ENROLLMENT_DATE,
    COUNT_IF(FLIGHT_DATE IS NULL)
        AS INVALID_OR_MISSING_FLIGHT_DATE
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
GROUP BY SOURCE_COUNTRY
ORDER BY SOURCE_COUNTRY;


-- ============================================================
-- 6. VERIFY COUNTRY-WISE MEMBER COUNTS
-- ============================================================

SELECT
    SOURCE_COUNTRY,
    COUNT(*) AS TOTAL_MEMBERS
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING
GROUP BY SOURCE_COUNTRY
ORDER BY SOURCE_COUNTRY;


-- ============================================================
-- 7. VERIFY TOTAL STAGING RECORDS
-- ============================================================

SELECT
    COUNT(*) AS TOTAL_STAGING_RECORDS
FROM INCUBYTE_DB.STAGING.MEMBER_STAGING;


-- ============================================================
-- END OF SCRIPT
-- ============================================================