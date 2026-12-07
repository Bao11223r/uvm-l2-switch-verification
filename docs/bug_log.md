# Bug log

Record every real bug the testbench finds in the RTL. This file is what interviewers
read to understand how you debug.

| # | Date | Found by (test, seed, checker) | Symptom | Root cause | Fix (commit) | Test that now covers it |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | | | | | | |

## Injected bugs (sanity check of the testbench)

| Define | Bug | Expected to be caught by |
| --- | --- | --- |
| `BUG_CRC_KEEP` | CRC ignores `tkeep` on the last beat | scoreboard (valid frames dropped), DROP_CRC counter |
| `BUG_PVID` | untagged frames use VID 0 | scoreboard, DROP_VLAN counter |
| `BUG_FLOOD_SRC` | flood includes the source port | scoreboard (unexpected frame), `a_no_reflect` |
| `BUG_DROP_THRESH` | off-by-one in the egress space check | `a_no_overflow` |
| `BUG_STRICT_LOW` | strict priority serves the lowest class | `a_strict_highest`, formal |
| `BUG_W1C_ALL` | W1C clears every status bit | overflow test register check |
| `BUG_LEARN_BAD` | learns SAs from bad frames | err test: unicast sent to the wrong port |
| `BUG_AGE_REFRESH` | refreshed entries still age out | aging test |
