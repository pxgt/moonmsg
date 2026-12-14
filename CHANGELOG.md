# MoonMSG 0.2.1

Build the independent consumer in a separate output directory from the README example. This avoids an intermittent MSVC LNK1104 when relinking a just-run executable on Windows. Public library and CLI behavior are unchanged.

# MoonMSG 0.2.0

- Read nested IPM.Note attachments, including both standard 24-byte headers and a 32-byte writer variant. Each child has its own text, HTML, RTF, recipients and files. File and mail indices are local to the containing message.
- Keep file-only CLI output compatible. The new optional embedded array contains child reports. Extract each child into its own directory and roll back newly created files if writing fails.
- The public Message structure gains embedded, and Attachment gains index. Code that constructs these records needs the new fields. parse and existing read access remain available.
- Support ISO-8859-1 in addition to the previous 16 code pages. Verify v4 directory sizes, allocation table markers and multi-page DIFAT. Reject shared directory entries, missing storage and excess nesting.
- Test three-level synthetic forwards, international bodies and same-name attachments using independent expected bytes. Compare pinned Apache POI samples outside the package. See README.md for usage and limits.
