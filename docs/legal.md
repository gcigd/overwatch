# Legal documents

The [Terms of Use](../app/views/legal_documents/terms.html.erb) and
[Privacy Notice](../app/views/legal_documents/privacy.html.erb) are English ERB
pages at `/en/legal/terms` and `/en/legal/privacy`. The copy adapts the English
OverwatchJS [drafts at `f9a530d`](https://github.com/gcigd/overwatchjs/tree/f9a530d08029f960139be63b1c0ef48dd850cc93/src/server/legal/drafts)
to the initial Rails release. The historical Rails draft is kept in
`config/legal_drafts/en`.

Both pages display `LegalAcceptance::CURRENT_VERSION`. Registration checks the
submitted pair against `LegalAcceptance::CURRENT_VERSIONS` before recording
consent. When changing published text, update the version in `LegalAcceptance`
and preserve the previous copy in Git history.

Before deploying the release, replace the operator and effective-date markers
in both pages and the processing-region marker in the Privacy Notice. Confirm
the public domain and working contact mailbox, then approve the completed pair.
The pages render the text checked into the release, including any remaining
markers. [Rails legal increment](https://app.notion.com/p/434f8d0c1c1481bdb2d0ffaa43569713)
