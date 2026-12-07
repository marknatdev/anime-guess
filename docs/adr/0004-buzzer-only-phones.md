# 4. Contestant phones are buzzers only

Date: 2026-12-06. Status: accepted.

## Context

Show mode had two modes: buzz to answer, or everyone answers at once by tapping an option on the phone. The host reads the question and options aloud in the program.

## Decision

A contestant's phone shows one buzz button for every question. Phones never show options or take typed answers. The "everyone answers at once" mode is removed. The first contestant in the buzz queue answers out loud, and the host marks the answer right or wrong.

## Consequences

- Phones never receive options or answers, so nothing can leak to them.
- Scoring is always the host's call, including for multiple-choice questions.
- The old "everyone answers" mode and its tests are deleted in M2. Bringing it back would need a new answer flow on the phones.
