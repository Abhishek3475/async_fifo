# =============================================================================
# run_all.tcl  –  Vivado / XSim regression for async_fifo
#
# Usage (Vivado Tcl console, with project open):
#   source sim/run_all.tcl
#
# Usage (batch / non-project mode):
#   vivado -mode batch -source sim/run_all.tcl
#
# Each testbench is compiled, elaborated, and simulated in turn.
# The script searches the simulation log for the RESULT line printed by
# every testbench and reports PASS or FAIL.  Overall exit code is non-zero
# if any test fails.
# =============================================================================

set rtl_dir   [file join [file dirname [info script]] "../rtl"]
set tb_dir    [file join [file dirname [info script]] "../tb"]
set work_dir  [file join [file dirname [info script]] "xsim_work"]

file mkdir $work_dir

# ---------------------------------------------------------------------------
# List of {top_module  extra_rtl_files}
# ---------------------------------------------------------------------------
set tests {
    {tb_fifo_mem     {fifo_mem.v}}
    {tb_sync_r2w     {sync_r2w.v}}
    {tb_sync_w2r     {sync_w2r.v}}
    {tb_wptr_full    {wptr_full.v}}
    {tb_rptr_empty   {rptr_empty.v}}
    {tb_async_fifo   {async_fifo.v fifo_mem.v sync_r2w.v sync_w2r.v
                      wptr_full.v rptr_empty.v reset_sync.v}}
}

set pass_count 0
set fail_count 0
set results    {}

# ---------------------------------------------------------------------------
proc run_test {top rtl_files rtl_dir tb_dir work_dir} {
    set log_file [file join $work_dir "${top}.log"]

    # Collect source files
    set srcs {}
    foreach f $rtl_files {
        lappend srcs [file join $rtl_dir $f]
    }
    lappend srcs [file join $tb_dir "${top}.v"]

    # --- xvlog: analyse all sources ---
    set xvlog_cmd [list xvlog --work work \
                        --log [file join $work_dir "${top}_xvlog.log"] \
                        {*}$srcs]
    if {[catch {exec {*}$xvlog_cmd} msg]} {
        puts "  xvlog ERROR: $msg"
        return "COMPILE_ERROR"
    }

    # --- xelab: elaborate ---
    set xelab_cmd [list xelab --snapshot ${top}_snap \
                        --log [file join $work_dir "${top}_xelab.log"] \
                        work.${top}]
    if {[catch {exec {*}$xelab_cmd} msg]} {
        puts "  xelab ERROR: $msg"
        return "ELAB_ERROR"
    }

    # --- xsim: simulate ---
    set xsim_cmd [list xsim ${top}_snap \
                       --runall \
                       --log $log_file]
    catch {exec {*}$xsim_cmd} sim_output

    # --- Parse result ---
    if {[file exists $log_file]} {
        set fh [open $log_file r]
        set content [read $fh]
        close $fh
        if {[regexp {RESULT: ALL TESTS PASSED} $content]} {
            return "PASS"
        } elseif {[regexp {RESULT:.*FAILED} $content]} {
            regexp {RESULT:(.+)} $content -> detail
            return "FAIL:[string trim $detail]"
        }
    }
    return "NO_RESULT"
}

# ---------------------------------------------------------------------------
puts ""
puts "============================================================"
puts "  async_fifo  –  XSim Regression"
puts "============================================================"

foreach test $tests {
    set top       [lindex $test 0]
    set rtl_files [lindex $test 1]

    puts -nonewline "  Running $top ... "
    flush stdout

    set result [run_test $top $rtl_files $rtl_dir $tb_dir $work_dir]

    if {$result eq "PASS"} {
        puts "PASS"
        incr pass_count
        lappend results [list $top PASS]
    } else {
        puts "FAIL  ($result)"
        incr fail_count
        lappend results [list $top FAIL]
    }
}

puts "------------------------------------------------------------"
puts "  Results: $pass_count passed,  $fail_count failed"
puts "============================================================"
puts ""

if {$fail_count > 0} {
    puts "REGRESSION FAILED"
    exit 1
} else {
    puts "REGRESSION PASSED"
}
