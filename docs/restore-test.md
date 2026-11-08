   # Restore test (Part N)

   | Item | Value |
   |---|---|
   | Date | 2026-11-08 |
   | Snapshot ID | bcfb88d1 |
   | Snapshot (backup) date | 2026-11-08 10:09 |
   | START | 2026-11-08 10:20:17 (recorded as 02:20:17 UTC) |
   | TOOLS-READY | 2026-11-08 10:20:52 |
   | END | 2026-11-08 10:33:28 |
   | Total restore time | 13 minutes |

   ## Checks passed
   - [ ] status.php shows "installed":true,"maintenance":false
   - [ ] 7 accounts listed
   - [ ] 3 folders listed
   - [ ] Sample file downloaded

   ## Problems and fixes
   - START was written before the time zone was set (UTC), so it shows 02:20 instead of 10:20.
   - Database login "Access denied for user 'nextcloud'": TODO write the fix that worked.
