-- ============================================================
-- FILE NAME : 05_Redemption_Processing.sql
-- PROJECT   : Incubyte Data Engineer Technical Assessment
-- PURPOSE   : Load JSON redemption data and flatten transactions
-- DATABASE  : INCUBYTE_DB
-- SCHEMAS   : RAW, STAGING
-- PLATFORM  : Snowflake
-- ============================================================


-- ============================================================
-- 1. SET SESSION CONTEXT
-- ============================================================

USE WAREHOUSE INCUBYTE_WH;
USE DATABASE INCUBYTE_DB;


-- ============================================================
-- 2. CREATE RAW REDEMPTIONS TABLE
-- ============================================================

USE SCHEMA RAW;

CREATE OR REPLACE TABLE INCUBYTE_DB.RAW.REDEMPTIONS_RAW (
    RAW_DATA VARIANT,
    INGESTION_TIMESTAMP TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);


-- ============================================================
-- 3. INSERT SAMPLE JSON DOCUMENT
-- ============================================================

INSERT INTO INCUBYTE_DB.RAW.REDEMPTIONS_RAW (
    RAW_DATA
)
SELECT PARSE_JSON('{
    "member_id": "223457",
    "feed_date": "20240115",
    "redemptions": [
        {
            "redemption_id": "RX10091",
            "txn_date": "20240110",
            "partner": "AeroLink",
            "miles_redeemed": 12000,
            "status": "COMPLETED"
        },
        {
            "redemption_id": "RX10092",
            "txn_date": "20240113",
            "partner": "SkyPoints",
            "miles_redeemed": 5000,
            "status": "PENDING"
        }
    ]
}');


-- ============================================================
-- 4. VERIFY RAW JSON DATA
-- ============================================================

SELECT
    RAW_DATA,
    INGESTION_TIMESTAMP
FROM INCUBYTE_DB.RAW.REDEMPTIONS_RAW;


-- ============================================================
-- 5. CREATE STAGING REDEMPTIONS TABLE
-- ============================================================

USE SCHEMA STAGING;

CREATE OR REPLACE TABLE INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING (
    MEMBER_ID           VARCHAR(50),
    FEED_DATE           DATE,
    REDEMPTION_ID       VARCHAR(50),
    TXN_DATE            DATE,
    PARTNER             VARCHAR(100),
    MILES_REDEEMED      NUMBER,
    STATUS              VARCHAR(30),
    INGESTION_TIMESTAMP TIMESTAMP_NTZ
);


-- ============================================================
-- 6. FLATTEN JSON REDEMPTION ARRAY
-- ============================================================

INSERT INTO INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING (
    MEMBER_ID,
    FEED_DATE,
    REDEMPTION_ID,
    TXN_DATE,
    PARTNER,
    MILES_REDEEMED,
    STATUS,
    INGESTION_TIMESTAMP
)

SELECT
    RAW_DATA:member_id::VARCHAR AS MEMBER_ID,

    TRY_TO_DATE(
        RAW_DATA:feed_date::VARCHAR,
        'YYYYMMDD'
    ) AS FEED_DATE,

    R.VALUE:redemption_id::VARCHAR AS REDEMPTION_ID,

    TRY_TO_DATE(
        R.VALUE:txn_date::VARCHAR,
        'YYYYMMDD'
    ) AS TXN_DATE,

    R.VALUE:partner::VARCHAR AS PARTNER,

    R.VALUE:miles_redeemed::NUMBER AS MILES_REDEEMED,

    R.VALUE:status::VARCHAR AS STATUS,

    RAW.INGESTION_TIMESTAMP

FROM INCUBYTE_DB.RAW.REDEMPTIONS_RAW AS RAW,
LATERAL FLATTEN(
    INPUT => RAW.RAW_DATA:redemptions
) AS R;


-- ============================================================
-- 7. VERIFY FLATTENED REDEMPTION RECORDS
-- ============================================================

SELECT
    MEMBER_ID,
    TO_CHAR(FEED_DATE, 'DDMMYYYY') AS FEED_DATE,
    REDEMPTION_ID,
    TO_CHAR(TXN_DATE, 'DDMMYYYY') AS TXN_DATE,
    PARTNER,
    MILES_REDEEMED,
    STATUS,
    INGESTION_TIMESTAMP
FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING
ORDER BY MEMBER_ID, TXN_DATE;


-- ============================================================
-- 8. VERIFY RAW DOCUMENT AND STAGING TRANSACTION COUNTS
-- ============================================================

SELECT
    (SELECT COUNT(*)
     FROM INCUBYTE_DB.RAW.REDEMPTIONS_RAW)
        AS RAW_JSON_DOCUMENTS,

    (SELECT COUNT(*)
     FROM INCUBYTE_DB.STAGING.REDEMPTIONS_STAGING)
        AS STAGING_REDEMPTION_RECORDS;


-- ============================================================
-- END OF SCRIPT
-- ============================================================