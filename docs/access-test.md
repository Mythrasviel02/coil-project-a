# Access test: who can see and change which folder

**Project:** Campus-to-Campus File Service (COIL Project A), Group 3
**Tested on:** [to be completed: date] through the VPN at https://10.8.0.1, with made-up sample files only
**Tested by:** [to be completed: names of the testers, one from each campus]

## Purpose

To show that every group folder gives each account exactly the access in the design (`docs/setup-guide.md`, Part J), and that nobody can reach what is not meant for them.

## Accounts used

| Account | Group | Who |
|---|---|---|
| ph-member1 | mati | Filipino member |
| pl-member1 | szczecin | Polish member |
| fac-dorsu | faculty | Faculty member, DOrSU |
| fac-mus | faculty | Faculty member, Maritime University of Szczecin |

(ph-member2 and pl-member2 have the same groups as ph-member1 and pl-member1.)

## Design (what each group may do)

| Folder | Mati group | Szczecin group | Faculty |
|---|---|---|---|
| Mati | read, write, share, delete | no access | read only |
| Szczecin | no access | read, write, share, delete | read only |
| Both campuses | read, write, share, delete | read, write, share, delete | read only |

The dashboard card "Group folders" shows the same table as configured in Nextcloud.

## Procedure

1. Connect WireGuard and sign in at https://10.8.0.1 with the account to be tested.
2. For each folder, check whether the folder is visible, then try: open or download a file, upload a new sample file, delete a file you uploaded, and create a share link.
3. Write what happened in the Result column (Pass = same as Expected) and take a screenshot of each folder view and of each refusal.
4. Remove the sample files you uploaded.

## Results

| Account | Folder | Sees folder | Opens a file | Uploads | Deletes | Result |
|---|---|---|---|---|---|---|
| ph-member1 | Mati | yes | yes | yes | yes | [Pass/Fail] |
| ph-member1 | Szczecin | no | - | - | - | [Pass/Fail] |
| ph-member1 | Both campuses | yes | yes | yes | yes | [Pass/Fail] |
| pl-member1 | Mati | no | - | - | - | [Pass/Fail] |
| pl-member1 | Szczecin | yes | yes | yes | yes | [Pass/Fail] |
| pl-member1 | Both campuses | yes | yes | yes | yes | [Pass/Fail] |
| fac-dorsu | Mati | yes | yes | no | no | [Pass/Fail] |
| fac-dorsu | Szczecin | yes | yes | no | no | [Pass/Fail] |
| fac-dorsu | Both campuses | yes | yes | no | no | [Pass/Fail] |
| fac-mus | Mati, Szczecin, Both campuses | yes | yes | no | no | [Pass/Fail] |

The cells show the expected result. Change a cell only if the real result is different, and then write what happened.

## Cross-campus test (the live demo)

| Step | Expected | Result |
|---|---|---|
| A Polish member uploads a sample file to "Both campuses" | The upload succeeds | [Pass/Fail] |
| A Mati member opens the same file through the VPN | The file opens | [Pass/Fail] |
| Both faculty members open the same file | It opens; they cannot upload or delete | [Pass/Fail] |

## Other checks

| Check | Expected | Result |
|---|---|---|
| Create a public share link as ph-member1 | Not possible: link sharing is switched off | [Pass/Fail] |
| Open https://10.8.0.1 with the VPN off | The page does not load | [Pass/Fail] |

## Evidence

Screenshots (no passwords or one-time codes in them): [to be completed: list the file names, for example `docs/access-test/ph-member1-mati.png`].
