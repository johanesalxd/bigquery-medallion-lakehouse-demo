-- ==============================================================================
-- TIDE Maritime Simulation: Bookings & Containers Schema (PostgreSQL)
-- Simulates Acme Ocean Logistics (ACME) core OLTP booking and container tables.
-- ==============================================================================

CREATE TABLE IF NOT EXISTS tide_bkg_master (
    bkg_no VARCHAR(30) PRIMARY KEY,
    bkg_sts_cd VARCHAR(5) NOT NULL DEFAULT 'W', -- W: Waiting, F: Firm/Confirmed, S: Split, X: Cancelled, A: Approved
    bkg_ofc_cd VARCHAR(10) NOT NULL,
    cust_cnt_cd VARCHAR(2) NOT NULL,
    cust_seq INTEGER NOT NULL,
    shpr_cnt_cd VARCHAR(2),
    shpr_seq INTEGER,
    cnee_cnt_cd VARCHAR(2),
    cnee_seq INTEGER,
    por_cd VARCHAR(10) NOT NULL,
    pol_cd VARCHAR(10) NOT NULL,
    pod_cd VARCHAR(10) NOT NULL,
    del_cd VARCHAR(10) NOT NULL,
    rcv_term_cd VARCHAR(5) DEFAULT 'Y', -- Y: Yard, D: Door, S: CFS
    de_term_cd VARCHAR(5) DEFAULT 'Y',
    vsl_cd VARCHAR(10) NOT NULL,
    skd_voy_no VARCHAR(10) NOT NULL,
    skd_dir_cd VARCHAR(5) NOT NULL,
    bkg_cre_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    bkg_upd_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS tide_ecm_bkg_master (
    bkg_no VARCHAR(30) PRIMARY KEY,
    xter_bkg_rqst_no VARCHAR(50) NOT NULL,
    xter_bkg_rqst_seq INTEGER NOT NULL DEFAULT 1,
    xter_rqst_via_cd VARCHAR(10) DEFAULT 'WEB', -- WEB, EDI, PORTAL
    bkg_upld_sts_cd VARCHAR(5) DEFAULT 'N',     -- N: New, R: Rejected, D: Done
    si_cntr_flg VARCHAR(1) DEFAULT 'N',
    xter_bkg_rqst_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_ecm_bkg FOREIGN KEY (bkg_no) REFERENCES tide_bkg_master(bkg_no) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS tide_bkg_cntr (
    bkg_no VARCHAR(30) NOT NULL,
    cntr_no VARCHAR(20) NOT NULL,
    cntr_tpsz_cd VARCHAR(10) NOT NULL, -- D2, D4, D5, R2, R5, F2, O2 (Dry, Reefer, Flat Rack, Open Top)
    cntr_vol_qty NUMERIC(10, 3) DEFAULT 1.000,
    cntr_wgt NUMERIC(12, 3) NOT NULL,
    wgt_ut_cd VARCHAR(5) DEFAULT 'KGS',
    meas_qty NUMERIC(12, 3) DEFAULT 0.000,
    meas_ut_cd VARCHAR(5) DEFAULT 'CBM',
    rcv_term_cd VARCHAR(5) DEFAULT 'Y',
    de_term_cd VARCHAR(5) DEFAULT 'Y',
    cnmv_sts_cd VARCHAR(5) DEFAULT 'OP', -- OP: Ordered, OC: Gate-in CY, VL: Loaded, VD: Discharged, MT: Empty Returned
    cre_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    upd_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (bkg_no, cntr_no),
    CONSTRAINT fk_cntr_bkg FOREIGN KEY (bkg_no) REFERENCES tide_bkg_master(bkg_no) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_bkg_ofc ON tide_bkg_master(bkg_ofc_cd);
CREATE INDEX IF NOT EXISTS idx_bkg_cust ON tide_bkg_master(cust_cnt_cd, cust_seq);
CREATE INDEX IF NOT EXISTS idx_cntr_no ON tide_bkg_cntr(cntr_no);
