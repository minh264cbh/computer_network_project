# VPN Lab Results Summary (WireGuard vs. IPsec)

> Tự động tổng hợp bởi `vpnlab/scripts/70_report.py`.

## 0. Môi trường thực nghiệm
```text
=== VPN Lab Host Environment ===
Date        : 2026-12-21T09:25:35+00:00
Kernel      : 7.0.0-30-generic
vCPUs       : 4
CPU Model   : AMD Ryzen 7 7840H w/ Radeon 780M Graphics
AES-NI      : YES
WireGuard   : wireguard-tools v1.0.20250521 - https://git.zx2c4.com/wireguard-tools/
strongSwan  : strongSwan swanctl 6.0.4
iperf3      : iperf 3.20 (cJSON 1.7.15)
```

## 1. EXP-1 — Encapsulation Overhead & Leak Check
| Scenario | Inner IP (B) | Outer IP (B) | Overhead (B) | Theory (B) | Efficiency (%) | ICMP Leaks |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `baseline` | 84 | 84 | +0 | +0 | 100.00% | 18 |
| `baseline` | 528 | 528 | +0 | +0 | 100.00% | 18 |
| `baseline` | 1024 | 1024 | +0 | +0 | 100.00% | 18 |
| `wg` | 84 | 156 | +72 | +72 | 53.85% | 0 |
| `wg` | 528 | 588 | +60 | +60 | 89.80% | 0 |
| `wg` | 1024 | 1084 | +60 | +60 | 94.46% | 0 |
| `ipsec` | 84 | 140 | +56 | +56 | 60.00% | 0 |
| `ipsec` | 528 | 584 | +56 | +56 | 90.41% | 0 |
| `ipsec` | 1024 | 1080 | +56 | +56 | 94.81% | 0 |

## 2. EXP-2 — Routing Architecture & Config Complexity
| VPN | Config File | Effective Lines | Total Lines | Runtime Daemons | Kernel Objects |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `wg` | `wg0.conf` | 8 | 9 | 0 | wg0 interface (POINTOPOINT NOARP) + main route |
| `ipsec` | `swanctl.conf` | 33 | 34 | 1 (charon) | XFRM SPD policies + 2 XFRM SAD states + route table 220 |

## 3. EXP-3 — Dynamic NAT / PAT Traversal
| Case | VPN | Transport | Dst Port | Ping | Inner (B) | Outer (B) | Overhead (B) | Conntrack |
| :--- | :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `3A_wg_nat` | `wg` | `udp` | 51820 | **yes** | 1024 | 1084 | +60 | 1 |
| `3B_ipsec_natt` | `ipsec-esp` | `udp-espinudp` | 4500 | **yes** | 1024 | 1088 | +64 | 2 |
| `3C_ipsec_ah` | `ipsec-ah` | `ah-proto-51` | 0 | **no** | 84 | 0 | +0 | 2 |

## 4. EXP-4 — Path MTU Discovery (DF-bit Sweep)
| Scenario | Ping Payload (B) | Inner IP (B) | DF Pass | ICMP Frag-Needed MTU |
| :--- | :---: | :---: | :---: | :---: |
| `baseline` | 1472 | 1500 | **yes** | — |
| `baseline` | 1420 | 1448 | **yes** | — |
| `baseline` | 1392 | 1420 | **yes** | — |
| `baseline` | 1372 | 1400 | **yes** | — |
| `wg` | 1472 | 1500 | **no** | 1420 |
| `wg` | 1420 | 1448 | **no** | 1420 |
| `wg` | 1392 | 1420 | **yes** | — |
| `wg` | 1372 | 1400 | **yes** | — |
| `ipsec` | 1472 | 1500 | **no** | 1446 |
| `ipsec` | 1420 | 1448 | **no** | 1446 |
| `ipsec` | 1392 | 1420 | **yes** | — |
| `ipsec` | 1372 | 1400 | **yes** | — |

## 5A. EXP-5A — Raw CPU-Bound Throughput & Processing Delay
| Label | Streams | Runs | Avg Throughput (Mbps) | Stdev | Retrans | CPU (%) | RTT Avg ± mdev (ms) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `baseline` | P=1 | 3 | **11354.22** | ±96.47 | 258.7 | 99.8% | 0.136 ± 0.037 |
| `ipsec` | P=1 | 3 | **509.37** | ±12.78 | 98.7 | 98.0% | 0.379 ± 0.217 |
| `ipsec-chacha20` | P=1 | 3 | **409.80** | ±15.43 | 289.0 | 92.2% | 0.348 ± 0.136 |
| `wg` | P=1 | 3 | **773.42** | ±12.46 | 4.0 | 20.3% | 1.353 ± 0.252 |
| `baseline` | P=4 | 3 | **31833.07** | ±9255.95 | 1786.0 | 295.1% | 0.113 ± 0.021 |
| `ipsec` | P=4 | 3 | **1259.23** | ±15.88 | 27368.0 | 18.6% | 0.331 ± 0.123 |
| `ipsec-chacha20` | P=4 | 3 | **1056.28** | ±25.90 | 21316.7 | 17.1% | 0.309 ± 0.042 |
| `wg` | P=4 | 3 | **796.88** | ±25.78 | 22.7 | 16.6% | 1.398 ± 0.292 |

## 5B. EXP-5B — Control-Plane Handshake Latency (1-RTT vs. 2-RTT)
| VPN | Base RTT (ms) | Runs | Handshake Avg (ms) | Stdev | Msgs Before Data | Theory RTTs |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `ipsec` | 41.28 | 3 | **94.74** | ±0.72 | 4 | 2-RTT |
| `wg` | 41.28 | 3 | **42.46** | ±0.49 | 2 | 1-RTT |

## 5C. EXP-5C — WAN Goodput vs. Link Bandwidth (100 Mbps, 40 ms RTT)
| Loss (%) | Label | Runs | Avg Goodput (Mbps) | Stdev | Efficiency (%) | Avg Retrans |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: |
| 0.0% | `baseline` | 3 | **93.06** | ±0.14 | 93.06% | 2.3 |
| 0.0% | `ipsec` | 3 | **88.60** | ±1.11 | 88.60% | 77.3 |
| 0.0% | `wg` | 3 | **88.28** | ±1.02 | 88.28% | 121.0 |
| 0.5% | `baseline` | 3 | **8.73** | ±3.38 | 8.73% | 34.7 |
| 0.5% | `ipsec` | 3 | **5.71** | ±1.38 | 5.71% | 28.0 |
| 0.5% | `wg` | 3 | **6.75** | ±1.73 | 6.75% | 36.7 |

## 6. EXP-7 — Security Mechanics (Stealth, Rekey/PFS, Anti-Spoof) & DNS Leak
| Test | VPN | Expected | Observed | Result |
| :--- | :--- | :--- | :--- | :---: |
| `7A_stealth_scan` | `wg` | `0_replies` | `0_replies` | **yes** |
| `7C_antispoof_acl` | `wg` | `blocked` | `blocked_yes` | **yes** |
| `7D_dns_split_leak` | `wg-split` | `gt_0_leaks` | `3_leaks` | **yes** |
| `7D_dns_tunnelled` | `wg-tunnel` | `0_leaks` | `0_leaks` | **yes** |
| `7A_stealth_scan` | `ipsec` | `gt_0_replies` | `2_replies` | **yes** |
| `7B_live_rekey_pfs` | `ipsec` | `spi_rotated_ping_ok` | `ping_yes` | **yes** |
| `7C_antispoof_acl` | `ipsec` | `blocked` | `blocked_yes` | **yes** |
