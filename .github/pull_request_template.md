## What and why

<!-- One logical change. What does it fix or add, and how did you notice? -->

## Checked

- [ ] `swift test` passes
- [ ] `swiftformat --lint .` and `swiftlint lint --strict` are clean
- [ ] New or changed rules: `python3 scripts/embed-rules.py` run, words, a headline and a kind in all six languages, rows that must **and must not** match
- [ ] Changed prices: the old rate kept in `history` with its day, `asOf` moved, `python3 scripts/embed-prices.py` run
- [ ] No real transcripts, paths, names or secrets in code, tests or screenshots
