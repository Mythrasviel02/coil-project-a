# Region report: delay to AWS Sydney (Part E)

**Project:** Campus-to-Campus File Service (COIL Project A), Group 3
**Region:** ap-southeast-2 (Asia Pacific, Sydney)
**Period:** 28 October to 20 November 2026

## Method

Round-trip time was measured with ICMP ping to the AWS test address of ap-southeast-2 (not to our own instance, whose security group allows only UDP 51820). Each run was 100 pings. Mati used `ping -n 100` on Windows (morning and evening) and Szczecin used `ping -c 100` on Linux (morning and afternoon), on two different days. All runs are in [`delay-tests/region-measurements.csv`](/delay-tests/region-measurements.csv); the summary is [`docs/region-summary.md`](/docs/region-summary.md) and the final medians are in [`delay-tests/region-delay.csv`](/delay-tests/region-delay.csv).

## Results

| Region | Median from Szczecin (ms) | Median from Mati (ms) | Packet loss (worst run) | Larger of the two medians (ms) |
|---|---|---|---|---|
| ap-southeast-2, Sydney | 402 | 302 | 0 % | 402 |

Fastest to slowest run: Szczecin 398 to 406 ms (2%), Mati 300 to 304 ms (1%). The runs agree closely, so the medians are stable.

## Through the VPN (task 12)

| From | First test (ms) | Through the VPN to 10.8.0.1 (ms) | Difference (ms) |
|---|---|---|---|
| Szczecin, Poland | 402 | 388.5 | -13.5 |
| Mati, Philippines | 302 | 308 | +6 |

Three VPN runs per country on two days ([`docs/vpn-delay-summary.md`)](/docs/vpn-delay-summary.md). The VPN adds no noticeable delay: the differences are smaller than the variation between times of day (Szczecin 377.5 ms in the morning to 431 ms in the evening, 14%; Mati 302 to 315 ms, 4%).

## Statement

The Region is fixed to ap-southeast-2 (Sydney) because our AWS Free plan account cannot change Region. The median delay is 402 ms from Szczecin and 302 ms from Mati, which means that opening a folder or uploading a file takes a little longer for the Polish campus, but it is acceptable for sharing documents.
