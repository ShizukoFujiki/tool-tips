# Tool tips

Standalone PowerShell utilities.

## Verified file transfers

Use Windows PowerShell 5.1 or PowerShell 7 on Windows. Paths are parameters, with no personal paths or credentials embedded.

Preview without writing files or logs:

~~~powershell
.\Move-VerifiedFiles.ps1 -Source 'E:\MyFiles' -Destination 'F:\MyFiles' -WhatIf
~~~

Copy and verify, keeping originals:

~~~powershell
.\Move-VerifiedFiles.ps1 -Source 'E:\MyFiles' -Destination 'F:\MyFiles'
~~~

Copy missing files, verify matching files, and delete verified originals:

~~~powershell
.\Move-VerifiedFiles.ps1 -Source 'E:\MyFiles' -Destination 'F:\MyFiles' -DeleteSource
~~~

The last command also works when files have already been copied. Existing destination files are never overwritten. A different destination hash causes a failure and preserves the original. Each source is deleted only after its destination's length and SHA-256 hash match. Deletion is permanent, not a move to the Recycle Bin.

### Behavior and limits

- Recursively handles files, including hidden files, with literal paths.
- Rejects overlapping folders and symbolic links, junctions, and other reparse points (including some cloud placeholders).
- Keeps empty source folders; does not recreate empty destination folders.
- Copies primary file contents, not NTFS permissions, alternate data streams, timestamps, or other filesystem metadata. This is a file-content transfer, not a full disk backup.
- Close applications using these folders and do not modify either tree during the operation. Streams block writes during copying/verification, but source deletion requires releasing its read handle; this is not an atomic move and is not designed for concurrently modified or hostile directories.
- On an interrupted copy, a partial destination may remain. The next run reports a conflict; inspect and remove or relocate that partial copy before retrying. The original remains intact.
- Per-file failures are logged and other files continue. The script throws at the end if any failed. A run can therefore delete some verified originals while retaining failed ones.
- Logs contain filenames and local paths. They are written to ignored transfer-logs/*.jsonl beside the script. Do not publish them.
- Hash verification cannot guarantee future drive reliability. Keep a separate backup of irreplaceable files.
- This script deletes originals; it does not securely erase storage or eject a drive.

## Other utilities

See each social-media backup or video-count script's header for usage.

### Progress and completion

The console reports current work, file counts, elapsed time, and an approximate finish time based on completed files. Startup and folder scanning show activity. Large copies and hashing show byte counts, updated approximately once a second while disk reads are returning. A blocked disk read can still pause updates. Estimates vary with file sizes.

Logs now distinguish CopiedVerified (new copy) from ExistingVerified (matching copy, not recopied). Each run ends with RunCompleted, RunCompletedWithErrors, or RunCompletedWithSkips and a timed summary. A missing final record means completion is unconfirmed. Older logs cannot gain completion markers retroactively. CSV rows each have their own log.

Watch the log path printed by the script in a second window:

~~~powershell
Get-Content -LiteralPath "PATH-TO-LOG.jsonl" -Wait -Tail 10
~~~

## Sequential folder queue

Keep Invoke-FolderTransferQueue.ps1 beside Move-VerifiedFiles.ps1. All paths are parameters; no personal directories are embedded. Each immediate source subfolder becomes one job, including its nested contents. Loose files directly in the source root are reported and excluded.

Preview:

~~~powershell
.\Invoke-FolderTransferQueue.ps1 -SourceRoot 'D:\Media' -DestinationRoot 'E:\Backup' -WhatIf
~~~

Export a queue for review (prints its path under ignored transfer-queues/):

~~~powershell
.\Invoke-FolderTransferQueue.ps1 -SourceRoot 'D:\Media' -DestinationRoot 'E:\Backup' -ExportOnly
~~~

Edit the CSV, then process it using the printed path:

~~~powershell
.\Invoke-FolderTransferQueue.ps1 -QueuePath '.\transfer-queues\queue-EXAMPLE.csv'
~~~

Add -DeleteSource to permanently delete verified originals, or -WhatIf to preview.
Omit -ExportOnly to discover and transfer folders directly in one invocation.
Copy-only is the default. Jobs run sequentially and stop at the first failure.
Each job has its own transfer log; inspect summaries for skipped files. There is
no saved checkpoint, and reruns reverify existing copies. Queue paths must be
absolute; duplicate and overlapping jobs are rejected. Do not run overlapping
transfers elsewhere. Older header examples showing an inline CSV loop are
optional alternatives; this wrapper provides the reusable queue workflow.
