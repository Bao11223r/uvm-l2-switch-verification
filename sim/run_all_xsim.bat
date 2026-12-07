@echo off
REM Runs every test once (seed 1) with xsim. For seeds/bug runs use scripts\regress.py
cd /d "%~dp0"
for %%T in (ns_ral_reset_test ns_ral_bitbash_test ns_sanity_test ns_rand_test ns_err_test ns_qos_strict_test ns_qos_wrr_test ns_backpressure_test ns_aging_test ns_mac_overflow_test) do call run_xsim.bat %%T 1
