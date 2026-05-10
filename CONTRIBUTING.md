# Contributing

Issues and PRs welcome. This repo is opinionated PulseChain-specific
domain knowledge — additions should reflect actual production
experience or directly cite a verifiable source.

## Ground rules

- **One change per PR.** Easier to review, easier to revert.
- **Tests must pass.** `forge test` green; coverage ≥85%.
- **Format with `forge fmt`.** CI rejects unformatted code.
- **NatSpec on every external/public function.** No exceptions.
- **No new dependencies without discussion.** `forge-std` is the
  only one. The contracts in `src/` should compile in isolation.

## Scope

This repo covers PulseChain-specific Solidity work. Adjacent topics
that don't fit:

- **General Solidity hardening patterns** belong in the
  [Pre-Audit Hardening Pack](https://github.com/IntrepidShape/pre-audit-hardening-pack)
  — open the PR there.
- **Specific protocol implementations** (lending markets, AMMs, etc.)
  belong in their own repos. This repo's contracts are reference
  implementations of porting patterns, not full products.

## Adding a new doc

If you've shipped on PulseChain and learned something the existing
docs don't cover, open an issue first to discuss scope. New docs
should:

- Cite specific addresses, contract names, or block numbers where
  relevant.
- Distinguish operational reality from speculation. "We've seen X" is
  fine; "X might happen" needs a citation.
- Not promote any specific protocol — the repo is provider-neutral
  on oracles, bridges, indexers, etc.

## Adding a new contract

New contracts in `src/` should:

- Solve a porting problem the existing contracts don't (e.g. a Pyth
  pull-based oracle adapter, a cross-chain message inspector, a
  bridge-aware vault).
- Ship with unit tests + a manipulation-resistance / failure-mode
  assertion.
- Have NatSpec explaining when to use it, when NOT to use it, and
  what alternative exists.
- Avoid external dependencies beyond `forge-std`.

## Bug reports

Open an issue with:

- Foundry version (`forge --version`)
- Solc version (`solc --version`)
- The PulseChain RPC you're using (if relevant)
- Reproduction steps
- Expected vs actual

## License

Contributions are licensed under MIT, matching the repository.
