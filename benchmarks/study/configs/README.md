# Study street-config documents

Versioned `street-config 1` trees for the street study cases. Each reference or
diagnostic street case points at one of these files through
the case file. Solve controls for a live run go through host `solve` or `gate-bench`.

| File | Cases |
| --- | --- |
| `turn_srp_river_betting.txt` | `turn_srp_river_betting`, `turn_srp_river_betting_to_target` |
| `flop_srp_one_size.txt` | `flop_srp_one_size` |
| `flop_srp_two_sizes.txt` | `flop_srp_two_sizes` (D12: flop openings `0.333333` and `0.75`; later streets use the shared `0.5` bet) |
| `smoke_timeout_flop.txt` | `smoke_timeout` |
| `smoke_resource_flop.txt` | `smoke_resource` |
