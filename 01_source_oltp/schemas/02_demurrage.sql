-- ==============================================================================
-- TIDE Maritime Simulation: Detention & Demurrage (DMT) Schema (PostgreSQL)
-- Simulates Acme's Detention & Demurrage tariff packages, charge calculations,
-- and manual waiver/exception approval records.
-- ==============================================================================

CREATE TABLE IF NOT EXISTS tide_dmt_pck (
    dmdt_trf_cd VARCHAR(10) NOT NULL,        -- DMIF, DMOF, DTIC, DTOC (Demurrage/Detention Inbound/Outbound)
    dmdt_de_term_cd VARCHAR(5) NOT NULL,     -- Y: CY, D: Door
    dmdt_cntr_tp_cd VARCHAR(5) NOT NULL,     -- D: Dry, R: Reefer, S: Special
    dmdt_cgo_tp_cd VARCHAR(5) NOT NULL,      -- G: General, D: Dangerous, A: Awkward
    free_dys INTEGER NOT NULL DEFAULT 7,
    rt_calc_tp_cd VARCHAR(5) DEFAULT 'T',    -- T: Tier, S: Single
    cre_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    upd_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (dmdt_trf_cd, dmdt_de_term_cd, dmdt_cntr_tp_cd, dmdt_cgo_tp_cd)
);

CREATE TABLE IF NOT EXISTS tide_dmt_chg (
    svr_id VARCHAR(5) NOT NULL DEFAULT 'KOR',
    cntr_no VARCHAR(20) NOT NULL,
    cntr_cyc_no INTEGER NOT NULL DEFAULT 1,
    dmdt_trf_cd VARCHAR(10) NOT NULL,        -- DMIF, DMOF, DTIC, DTOC
    dmdt_chg_loc_div_cd VARCHAR(5) NOT NULL, -- POL, POD, POR, DEL
    chg_seq INTEGER NOT NULL DEFAULT 1,
    bkg_no VARCHAR(30) NOT NULL,
    bl_no VARCHAR(30) NOT NULL,
    fm_mvmt_yd_cd VARCHAR(10) NOT NULL,
    fm_mvmt_dt TIMESTAMP WITH TIME ZONE NOT NULL,
    to_mvmt_yd_cd VARCHAR(10),
    to_mvmt_dt TIMESTAMP WITH TIME ZONE,
    ft_dys INTEGER NOT NULL DEFAULT 7,
    ft_cmnc_dt TIMESTAMP WITH TIME ZONE NOT NULL,
    ft_end_dt TIMESTAMP WITH TIME ZONE NOT NULL,
    ovr_dys INTEGER NOT NULL DEFAULT 0,
    curr_cd VARCHAR(5) NOT NULL DEFAULT 'USD',
    bzc_trf_amt NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    aft_expt_dc_amt NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    bil_amt NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    dmdt_chg_sts_cd VARCHAR(5) NOT NULL DEFAULT 'C', -- C: Calculated, F: Confirmed, I: Invoiced, U: Uninvoiced, N: No Charge, E: Error
    cre_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    upd_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (svr_id, cntr_no, cntr_cyc_no, dmdt_trf_cd, dmdt_chg_loc_div_cd, chg_seq)
);

CREATE TABLE IF NOT EXISTS tide_dmt_mnu (
    svr_id VARCHAR(5) NOT NULL DEFAULT 'KOR',
    cntr_no VARCHAR(20) NOT NULL,
    cntr_cyc_no INTEGER NOT NULL DEFAULT 1,
    dmdt_trf_cd VARCHAR(10) NOT NULL,
    chg_seq INTEGER NOT NULL DEFAULT 1,
    rqst_seq INTEGER NOT NULL DEFAULT 1,
    dmdt_expt_rqst_sts_cd VARCHAR(5) NOT NULL DEFAULT 'A', -- R: Requested, A: Approved, J: Rejected
    sc_no VARCHAR(20),
    rfa_no VARCHAR(20),
    prop_no VARCHAR(20),
    cust_cnt_cd VARCHAR(2) NOT NULL,
    cust_seq INTEGER NOT NULL,
    prog_usr_id VARCHAR(30) NOT NULL DEFAULT 'SYSTEM',
    prog_dt TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    dc_amt NUMERIC(14, 2) NOT NULL DEFAULT 0.00,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (svr_id, cntr_no, cntr_cyc_no, dmdt_trf_cd, chg_seq, rqst_seq)
);

CREATE INDEX IF NOT EXISTS idx_dmt_chg_bkg ON tide_dmt_chg(bkg_no);
CREATE INDEX IF NOT EXISTS idx_dmt_chg_cntr ON tide_dmt_chg(cntr_no);
CREATE INDEX IF NOT EXISTS idx_dmt_chg_sts ON tide_dmt_chg(dmdt_chg_sts_cd);
CREATE INDEX IF NOT EXISTS idx_dmt_mnu_cntr ON tide_dmt_mnu(cntr_no);
