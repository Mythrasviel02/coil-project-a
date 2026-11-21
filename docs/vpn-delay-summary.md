# Delay through the VPN compared with the first tests (ap-southeast-2)
Data are from [`delay-test/region-delay.csv`](/delay-tests/region-delay.csv) and [`delay-test/vpn-delay.csv`](/delay-tests/vpn-delay.csv)

| Country | First test median to the Sydney test address (ms) | VPN median to 10.8.0.1 (ms) | Difference (ms) | VPN runs | Days |
| --- | --- | --- | --- | --- | --- |
| Philippines | 302.0 | 308.0 | +6.0 | 3 | 2 |
| Poland | 402.0 | 388.5 | -13.5 | 3 | 2 |

## VPN median by time of day (local time of the person testing)

| Country | Morning | Afternoon | Evening | Fastest to slowest |
| --- | --- | --- | --- | --- |
| Philippines | 308.0 | 315.0 | 302.0 | 4% |
| Poland | 377.5 | 388.5 | 431.0 | 14% |
