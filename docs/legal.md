# Legal documents

English is the canonical language for this increment. The drafts at
`/en/legal/terms` and `/en/legal/privacy` use the English document copy and the
reading layout from [OverwatchJS at 5f1e7c6](https://github.com/gcigd/overwatchjs/tree/5f1e7c67ee2f486157468bb2b496b94d98320a5c).
The versioned JSON in `config/legal_drafts/en` preserves the source text.

`LegalDocument.current_versions` returns the server's current version for each
document key. The reader, footer, and new-account form use the same selected
pair. The server checks both submitted versions again before recording consent.
When published legal text changes, preserve the previous snapshot and assign a
new version to the affected document.

## Values needed for publication

| Field | Documents | Local review value | Publication value |
| --- | --- | --- | --- |
| Responsible operator | Both | Lumetral Example Operator (synthetic) | Legal name of the responsible person or entity |
| Effective date | Both | January 1, 2000 (synthetic review date) | Effective date of the definitive publication |
| Processing regions | Privacy Notice | Example Region (synthetic) | Confirm the actual regions for each service described, including Mailgun |
| Domain and contact | Both | `lumetral.example` and `contact@lumetral.example` | Confirm the public domain and working contact mailbox |

The production candidate is `config/legal_published/en/lumetral-v1.json`.
It adapts the English copy from the OverwatchJS checkout at
[`f9a530d`](https://github.com/gcigd/overwatchjs/tree/f9a530d08029f960139be63b1c0ef48dd850cc93/src/server/legal/drafts)
to the initial Rails release, which covers public reading, email access and
registration, channel creation and membership, and text posts.
Fill the operator marker in both texts, the processing-region marker in Privacy
Notice, and both `effectiveDate` fields as `YYYY-MM-DD`. Confirm `domain` and
`contact` against the actual service and approved text. Keep the original local
review copy in `config/legal_drafts/en`.

Once the filled snapshots are approved and effective, select the files by
version with `LUMETRAL_TERMS_VERSION` and `LUMETRAL_PRIVACY_VERSION`. Use
`lumetral-v1` for both when publishing this pair. Production exposes the complete
selected pair when validation succeeds. A placeholder, invalid date, incomplete
pair, or missing snapshot keeps both production legal URLs closed.
[Rails legal increment](https://app.notion.com/p/434f8d0c1c1481bdb2d0ffaa43569713)
