# RunTracker — Scaleway Mac runner

This branch is a deployment-preparation branch based on source commit `d84dd47acfe316e3c41ca7badb9d978bc9550038`.
It adds a manually triggered workflow for a Scaleway Apple Silicon self-hosted GitHub runner.

## Intended Scaleway configuration

- Product: Apple Silicon Mac mini, availability zone PARIS 1.
- Setup type: **Pre-installed runner** (Scaleway Dev OS).
- GitHub repository: `https://github.com/zj8jc4kbm9-lgtm/RunTracker`.
- Runner name: `runtracker-scaleway-mac`.
- Required default labels: `self-hosted`, `macOS`, `ARM64`.
- Commitment: **No commitment**; the Apple software license requires a minimum 24-hour lease.

Scaleway Dev OS includes Xcode and developer tooling. It needs approximately 270 GB for its base image and is not compatible with Mac minis with less than 512 GB storage. Therefore, the low-cost 256 GB M4-S configuration cannot use Pre-installed runner mode.

The current price list shows:
- Mac mini M2 Pro, 16 GB RAM, 512 GB SSD: €0.21/hour (€139/month).
- Mac mini M4-M, 32 GB RAM, 1.02 TB SSD: €0.29/hour (€199/month).

For an initial iOS build test, M2 Pro 16 GB / 512 GB is sufficient and is the cheaper configuration. Price is before tax and must be confirmed in the Scaleway order summary.

## GitHub runner registration token

In GitHub:
1. Repository Settings → Actions → Runners.
2. New self-hosted runner.
3. Generate/copy the registration token from the instructions.
4. Enter it directly into the Scaleway creation wizard.

The registration token is single-use and expires after one hour. **Do not paste it into ChatGPT, commit it, or put it in a workflow file.**

## Workflow

`.github/workflows/ios-build-scaleway.yml` is manual-only. It targets the standard Apple Silicon labels and produces an unsigned IPA artifact. It does not change the existing public GitHub-hosted Intel workflow.

After the runner appears as Idle in GitHub Settings → Actions → Runners:
1. Open Actions → iOS build (Scaleway Mac).
2. Select branch `runtracker-scaleway-runner`.
3. Run workflow.

## Important

- This runner is attached to the RunTracker repository and can execute repository workflows. Keep repository access restricted to trusted maintainers.
- Do not enable FileVault on a hosted Mac unless a recovery/unlock procedure is confirmed; Scaleway warns that FileVault can block remote SSH/VNC access after reboot.
- Use only truthful account and billing information. Scaleway lists Russia among countries whose residents cannot create an account. Do not use a different country or address to bypass that restriction.
