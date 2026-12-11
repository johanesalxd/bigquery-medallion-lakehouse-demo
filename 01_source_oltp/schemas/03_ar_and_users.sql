-- ==============================================================================
-- TIDE Maritime Simulation: Accounts Receivable & Users Schema (PostgreSQL)
-- Simulates Acme's Accounts Receivable billing history and customer directory.
-- ==============================================================================

CREATE TABLE IF NOT EXISTS tide_user_lm (
    cust_cnt_cd VARCHAR(2) NOT NULL,
    cust_seq INTEGER NOT NULL,
    cust_lgl_eng_nm VARCHAR(100) NOT NULL,
    cust_loc_cd VARCHAR(10) NOT NULL,
    cust_rgst_no VARCHAR(30),
    delt_flg VARCHAR(1) NOT NULL DEFAULT 'N',
    cre_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    upd_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (cust_cnt_cd, cust_seq)
);

CREATE TABLE IF NOT EXISTS tide_ar_his (
    inv_no VARCHAR(30) NOT NULL,
    inv_seq INTEGER NOT NULL DEFAULT 1,
    bkg_no VARCHAR(30) NOT NULL,
    bl_no VARCHAR(30) NOT NULL,
    cust_cnt_cd VARCHAR(2) NOT NULL,
    cust_seq INTEGER NOT NULL,
    ofc_cd VARCHAR(10) NOT NULL,
    inv_curr_cd VARCHAR(5) NOT NULL DEFAULT 'USD',
    inv_ttl_amt NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    cr_amt NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    bal_amt NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    inv_due_dt TIMESTAMP WITH TIME ZONE NOT NULL,
    inv_iss_dt TIMESTAMP WITH TIME ZONE NOT NULL,
    ar_if_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    ar_if_no VARCHAR(30),
    ots_sts_cd VARCHAR(5) NOT NULL DEFAULT 'O', -- O: Outstanding, C: Closed/Paid, D: Disputed, W: Written Off
    cre_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    upd_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (inv_no, inv_seq),
    CONSTRAINT fk_ar_cust FOREIGN KEY (cust_cnt_cd, cust_seq) REFERENCES tide_user_lm(cust_cnt_cd, cust_seq)
);

CREATE INDEX IF NOT EXISTS idx_ar_his_bkg ON tide_ar_his(bkg_no);
CREATE INDEX IF NOT EXISTS idx_ar_his_cust ON tide_ar_his(cust_cnt_cd, cust_seq);
CREATE INDEX IF NOT EXISTS idx_ar_his_due ON tide_ar_his(inv_due_dt);
CREATE INDEX IF NOT EXISTS idx_ar_his_sts ON tide_ar_his(ots_sts_cd);
