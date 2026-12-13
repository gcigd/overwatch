# Local legal drafts

English is the canonical language for this increment. The drafts at
`/en/legal/terms` and `/en/legal/privacy` use the English document copy and the
reading layout from [OverwatchJS at 5f1e7c6](https://github.com/gcigd/overwatchjs/tree/5f1e7c67ee2f486157468bb2b496b94d98320a5c).
The versioned JSON in `config/legal_drafts/en` preserves the source text.

`LegalDocument.current_versions` returns the server's current version for each
document key. The reader uses the same map. Future registration can use it to
identify the versions it shows. When a legal text changes, preserve the previous
snapshot and assign a new version to the affected document.

## Values needed for publication

| Field | Documents | Local review value | Publication value |
| --- | --- | --- | --- |
| Responsible operator | Both | Lumetral Example Operator (synthetic) | Legal name of the responsible person or entity |
| Effective date | Both | January 1, 2000 (synthetic review date) | Effective date of the definitive publication |
| Processing regions | Privacy Notice | Example Region (synthetic) | Actual regions for the application, database, images, backups, and mail |
| Domain and contact | Both | `lumetral.example` and `contact@lumetral.example` | Confirm the public domain and working contact mailbox |

The Rails policy allows reading the synthetic drafts in development and test.
Production returns 404 for their URLs. The real values and publication approval
are tracked in [FEAT-012](https://app.notion.com/p/434f8d0c1c1481bdb2d0ffaa43569713).
