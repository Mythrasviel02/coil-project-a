# Access test: who can see and change which folder

**Project:** Campus-to-Campus File Service (COIL Project A), Group 3
**Tested on:** [November 22, 2026] through the VPN at https://10.8.0.1.
**Tested by:** [Mayo E. Nugas -DORSU and Adam Jelonek -MUS]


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

## Results

| Account | Folder | Sees folder | Opens a file | Uploads | Deletes | Proof |
|---|---|---|---|---|---|---|
| ph-member1 | Mati | yes | yes | yes | yes | [Pass](/) |
| ph-member1 | Szczecin | no | - | - | - | [Pass](/) |
| ph-member1 | Both campuses | yes | yes | yes | yes | [Pass](/) |
| pl-member1 | Mati | no | - | - | - | [Pass](/) |
| pl-member1 | Szczecin | yes | yes | yes | yes | [Pass](/) |
| pl-member1 | Both campuses | yes | yes | yes | yes | [Pass](/) |
| fac-dorsu | Mati, Szczecin, Both campuses | yes | yes | no | no | [Pass](/) |
| fac-mus | Mati, Szczecin, Both campuses | yes | yes | no | no | [Pass](/) |

The cells show the expected result. Change a cell only if the real result is different, and then write what happened.

## Cross-campus test (the live demo)

| Step | Expected | Result |
|---|---|---|
| A Polish member uploads a sample file to "Both campuses" | The upload succeeds | [Pass](/) |
| A Mati member opens the same file through the VPN | The file opens | [Pass](/) |
| Both faculty members open the same file | It opens; they cannot upload or delete | [Pass](/) |
