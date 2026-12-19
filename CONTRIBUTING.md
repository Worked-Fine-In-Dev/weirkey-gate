# Contributing to weirkey-gate

Thanks for helping. Bug reports, docs and fixes are all welcome.

## Before you start

- For anything larger than a small fix, open an issue first so we can agree on the approach.
- Security problems go through [SECURITY.md](SECURITY.md), not public issues.
- Changes to Weirkey itself, including the `weirkey` CLI this action runs, go to the
  [Weirkey repository](https://github.com/Worked-Fine-In-Dev/weirkey).

## Contributor License Agreement

The first time you open a pull request, the CLA Assistant bot asks you to sign the
[Contributor License Agreement](https://github.com/Worked-Fine-In-Dev/weirkey/blob/main/CLA.md).
It's the same agreement as for Weirkey, and it covers every project of Worked Fine In Dev LLC,
so if you've signed it there you're covered here. You keep the copyright to your work; the CLA
lets Worked Fine In Dev LLC distribute it under the project's license.

If your employer owns what you write, the company must also sign the
[Corporate Contributor License Agreement](https://github.com/Worked-Fine-In-Dev/weirkey/blob/main/CCLA.md)
and list you in it before your pull request can be merged. To arrange that, open an issue asking
for a corporate CLA, and we will reply with an email address for the signed copy.

## Licensing of contributions

Everything in this repository is Apache-2.0.

## Pull requests

- Keep each pull request focused on one change.
- `requirements.txt` pins every dependency by hash. To change a version, edit
  `requirements.in` and regenerate it with the command at the top of `requirements.txt`, so
  the pins stay exact.
