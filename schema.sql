-- =====================================================================
-- FINANCE DB  
-- =====================================================================

CREATE DATABASE IF NOT EXISTS finance_db
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

USE finance_db;

SET NAMES utf8mb4;
SET FOREIGN_KEY_CHECKS = 0;

DROP EVENT IF EXISTS ev_prune_market_data_3y;
DROP PROCEDURE IF EXISTS sp_prune_old_market_data;

DROP TABLE IF EXISTS analyst_recommendations;
DROP TABLE IF EXISTS stock_splits;
DROP TABLE IF EXISTS dividends;
DROP TABLE IF EXISTS etf_constituents;
DROP TABLE IF EXISTS valuation_ratios;
DROP TABLE IF EXISTS financial_reports;
DROP TABLE IF EXISTS financial_cash_flow;
DROP TABLE IF EXISTS financial_balance_sheet;
DROP TABLE IF EXISTS financial_income_statement;
DROP TABLE IF EXISTS daily_quotes;
DROP TABLE IF EXISTS historical_prices;
DROP TABLE IF EXISTS assets;

SET FOREIGN_KEY_CHECKS = 1;

-- =====================================================================
-- AKTYWA
-- =====================================================================

CREATE TABLE assets (
    asset_id         BIGINT UNSIGNED    NOT NULL AUTO_INCREMENT,
    symbol           VARCHAR(32)        NOT NULL,         
    name             VARCHAR(250)       NOT NULL,
    asset_type       ENUM('STOCK','ETF','COMMODITY','FOREX','CRYPTO','INDEX') NOT NULL,
    exchange         VARCHAR(50)        NOT NULL,
    currency         VARCHAR(10)        NOT NULL,          
    shares_outstanding BIGINT UNSIGNED  NULL,              
    sector           VARCHAR(100)       NULL,
    industry         VARCHAR(150)       NULL,
    market_cap       BIGINT UNSIGNED    NULL,
    is_active        BOOLEAN            NOT NULL DEFAULT TRUE,
    error_count      SMALLINT UNSIGNED  NOT NULL DEFAULT 0,
    last_updated_at  DATETIME           NULL,              
    created_at       TIMESTAMP          NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at       TIMESTAMP          NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (asset_id),
    UNIQUE KEY uq_assets_symbol (symbol),
    KEY idx_assets_queue (is_active, last_updated_at, asset_id),
    KEY idx_assets_type_active (asset_type, is_active),
    KEY idx_assets_created_at (created_at),
    KEY idx_assets_last_updated_at (last_updated_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- =====================================================================
-- NOTOWANIA DZIENNE
-- =====================================================================

CREATE TABLE daily_quotes (
    asset_id     BIGINT UNSIGNED NOT NULL,
    quote_date   DATE            NOT NULL,
    open_price   DECIMAL(24,8)   NULL,
    high_price   DECIMAL(24,8)   NULL,
    low_price    DECIMAL(24,8)   NULL,
    close_price  DECIMAL(24,8)   NULL,
    adj_close    DECIMAL(24,8)   NULL,
    volume       BIGINT UNSIGNED NULL,
    created_at   TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (asset_id, quote_date),
    KEY idx_dq_date (quote_date),
    KEY idx_dq_created_at (created_at),
    CONSTRAINT fk_dq_asset
        FOREIGN KEY (asset_id) REFERENCES assets (asset_id)
        ON DELETE CASCADE
        ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- =====================================================================
-- RAPORTY FINANSOWE
-- =====================================================================

CREATE TABLE financial_reports (
    report_id       BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    asset_id        BIGINT UNSIGNED NOT NULL,
    period_end      DATE            NOT NULL,
    report_year     SMALLINT UNSIGNED NOT NULL,
    period_type     ENUM('YEAR','Q1','Q2','Q3','Q4') NOT NULL,
    statement_type  ENUM('INCOME','BALANCE','CASH_FLOW') NOT NULL,
    line_item       VARCHAR(255)    NOT NULL,
    value           DECIMAL(25,2)   NULL,
    created_at      TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (report_id),
    UNIQUE KEY uq_financial_reports (asset_id, period_end, period_type, statement_type, line_item),
    KEY idx_reports_year_period (asset_id, report_year, period_type),
    KEY idx_reports_period_end (period_end),
    KEY idx_reports_created_at (created_at),
    CONSTRAINT fk_reports_asset
        FOREIGN KEY (asset_id) REFERENCES assets (asset_id)
        ON DELETE CASCADE
        ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- =====================================================================
-- WSKAŹNIKI WYCENY
-- =====================================================================

CREATE TABLE valuation_ratios (
    ratio_id             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    asset_id             BIGINT UNSIGNED NOT NULL,
    snapshot_date        DATE            NOT NULL,
    current_price        DECIMAL(24,8)   NULL,
    fifty_two_week_low   DECIMAL(24,8)   NULL,
    fifty_two_week_high  DECIMAL(24,8)   NULL,
    target_mean_price    DECIMAL(24,8)   NULL,
    analyst_count        INT UNSIGNED    NULL,
    trailing_pe          DECIMAL(20,4)   NULL,   
    forward_pe           DECIMAL(20,4)   NULL,
    price_to_sales       DECIMAL(20,4)   NULL,   
    price_to_book        DECIMAL(20,4)   NULL,
    ev_to_ebitda         DECIMAL(20,4)   NULL,   
    enterprise_to_revenue DECIMAL(20,4)  NULL,
    peg_ratio            DECIMAL(20,4)   NULL,
    return_on_equity     DECIMAL(20,4)   NULL,
    return_on_assets     DECIMAL(20,4)   NULL,
    profit_margin        DECIMAL(20,4)   NULL,
    gross_margin         DECIMAL(20,4)   NULL,
    operating_margin     DECIMAL(20,4)   NULL,
    quick_ratio          DECIMAL(20,4)   NULL,
    current_ratio        DECIMAL(20,4)   NULL,
    dividend_yield       DECIMAL(20,4)   NULL,
    payout_ratio         DECIMAL(20,4)   NULL,
    revenue_growth       DECIMAL(20,4)   NULL,
    earnings_growth      DECIMAL(20,4)   NULL,
    total_debt           BIGINT          NULL,
    total_cash           BIGINT          NULL,
    free_cashflow        BIGINT          NULL,
    operating_cashflow   BIGINT          NULL,
    debt_to_equity       DECIMAL(20,4)   NULL,
    beta                 DECIMAL(20,4)   NULL,
    target_low_price     DECIMAL(20,4)   NULL,
    target_high_price    DECIMAL(20,4)   NULL,
    target_median_price  DECIMAL(20,4)   NULL,
    pct_held_institutions DECIMAL(10,4)  NULL,
    pct_held_insiders    DECIMAL(10,4)   NULL,
    created_at           TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at           TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (ratio_id),
    UNIQUE KEY uq_ratios_asset_date (asset_id, snapshot_date),
    KEY idx_ratios_snapshot_date (snapshot_date),
    KEY idx_ratios_created_at (created_at),
    CONSTRAINT fk_ratios_asset
        FOREIGN KEY (asset_id) REFERENCES assets (asset_id)
        ON DELETE CASCADE
        ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- =====================================================================
-- ETF:
-- =====================================================================

CREATE TABLE etf_constituents (
    etf_id             BIGINT UNSIGNED NOT NULL,
    stock_id           BIGINT UNSIGNED NOT NULL,
    weight_percentage  DECIMAL(8,4)    NULL,
    source             ENUM('ISSUER','YAHOO_TOP') NOT NULL,
    updated_at         TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (etf_id, stock_id),
    KEY idx_constituents_stock (stock_id),
    CONSTRAINT fk_constituents_etf
        FOREIGN KEY (etf_id) REFERENCES assets (asset_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_constituents_stock
        FOREIGN KEY (stock_id) REFERENCES assets (asset_id)
        ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- =====================================================================
-- DYWIDENDY
-- =====================================================================

CREATE TABLE dividends (
    asset_id    BIGINT UNSIGNED NOT NULL,
    ex_date     DATE            NOT NULL,
    amount      DECIMAL(24,8)   NOT NULL,
    created_at  TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at  TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (asset_id, ex_date),
    KEY idx_dividends_ex_date (ex_date),
    CONSTRAINT fk_dividends_asset
        FOREIGN KEY (asset_id) REFERENCES assets (asset_id)
        ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE stock_splits (
    asset_id    BIGINT UNSIGNED NOT NULL,
    split_date  DATE            NOT NULL,
    ratio       DECIMAL(20,8)   NOT NULL,
    created_at  TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at  TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (asset_id, split_date),
    KEY idx_splits_split_date (split_date),
    CONSTRAINT fk_splits_asset
        FOREIGN KEY (asset_id) REFERENCES assets (asset_id)
        ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE analyst_recommendations (
    asset_id      BIGINT UNSIGNED NOT NULL,
    snapshot_date DATE            NOT NULL,
    strong_buy    INT UNSIGNED    NULL,
    buy           INT UNSIGNED    NULL,
    hold          INT UNSIGNED    NULL,
    sell          INT UNSIGNED    NULL,
    strong_sell   INT UNSIGNED    NULL,
    created_at    TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (asset_id, snapshot_date),
    KEY idx_recommendations_snapshot (snapshot_date),
    CONSTRAINT fk_recommendations_asset
        FOREIGN KEY (asset_id) REFERENCES assets (asset_id)
        ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- =====================================================================
-- RETENCJA 3 LATA
-- =====================================================================

DELIMITER $$

CREATE PROCEDURE sp_prune_old_market_data()
BEGIN
    DECLARE v_cutoff DATE;
    SET v_cutoff = DATE_SUB(CURDATE(), INTERVAL 3 YEAR);

    DELETE FROM daily_quotes
     WHERE quote_date < v_cutoff;

    DELETE FROM financial_reports
     WHERE period_end < v_cutoff;

    DELETE FROM valuation_ratios
     WHERE snapshot_date < v_cutoff;

    DELETE FROM dividends
     WHERE ex_date < v_cutoff;

    DELETE FROM stock_splits
     WHERE split_date < v_cutoff;

    DELETE FROM analyst_recommendations
     WHERE snapshot_date < v_cutoff;
END$$

CREATE EVENT ev_prune_market_data_3y
    ON SCHEDULE EVERY 1 DAY
    STARTS (CURRENT_TIMESTAMP + INTERVAL 1 HOUR)
    ON COMPLETION PRESERVE
    ENABLE
    COMMENT 'Usuwa notowania i raporty starsze niż 3 lata'
    DO
        CALL sp_prune_old_market_data()$$

DELIMITER ;
