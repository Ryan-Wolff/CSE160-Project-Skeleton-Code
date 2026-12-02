# Project 4 demonstration scripts

The companion submission documents are `readme.txt`, `design.txt`, and
`discussion.txt` in this directory.

Run these scripts from the repository root in the course Docker image, after
`make micaz sim`:

```sh
python validation/project4/test_scenario_a.py
python validation/project4/test_scenario_b.py
python validation/project4/test_scenario_c.py
```

Each script runs the full routed TOSSIM scenario, checks the required outcomes,
and exits nonzero if an evidence check fails. It saves the complete simulator
output as `logs/scenario-X.full.log` and a compact, checked excerpt as
`logs/scenario-X.log`. The compact logs are the checked-in presentation
artifacts; the larger full logs remain in the working copy for deeper review.

Scenario A uses one listener for ports 10 and 11, pauses port 11 until its
receive window closes while port 10 completes, resumes it, verifies a short
second message after its sibling has closed, then reuses listener capacity with
port 12. Scenario B connects one client to nodes 3 and 4 on the same server
port. Scenario C connects nodes 1 and 4 using local port 10 to one listener,
pauses node 4 until its receive window closes while node 1 completes, then
resumes node 4.

All scripts include routed ping checks, partial 31-byte writes, 7/19-byte
client reads, exact client echo validation, server byte totals, would-block and
EOF evidence, and API checks for invalid descriptors, occupied binds, empty
accepts, and descriptor exhaustion. The runner also checks that both streams
start making progress before the first echo completes.
