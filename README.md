# LabFund

LabFund is a smart contract deployed on the Stacks blockchain that governs academic research funding allocation and project prioritization through peer-driven on-chain review. Researchers submit proposals, qualified peer reviewers evaluate and score them, a community governance vote determines approval, and milestone-based fund disbursement ensures accountability throughout the project lifecycle.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Project Lifecycle](#project-lifecycle)
- [Architecture](#architecture)
  - [Governance Parameters](#governance-parameters)
  - [Project Statuses](#project-statuses)
  - [Milestone Statuses](#milestone-statuses)
  - [Reviewer Tiers](#reviewer-tiers)
  - [Fee Structure](#fee-structure)
- [Contract Functions](#contract-functions)
  - [Researcher Registration](#researcher-registration)
  - [Reviewer Registration](#reviewer-registration)
  - [Project Submission](#project-submission)
  - [Peer Review](#peer-review)
  - [Governance Voting](#governance-voting)
  - [Treasury and Funding](#treasury-and-funding)
  - [Milestone Management](#milestone-management)
  - [Project Completion](#project-completion)
  - [Reviewer Rewards](#reviewer-rewards)
  - [Admin Functions](#admin-functions)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Installation](#installation)
- [Deployment](#deployment)
- [Testing](#testing)
- [Security Considerations](#security-considerations)

---

## Overview

LabFund replaces opaque, centralized grant committees with a transparent, on-chain process. Any researcher can submit a funding proposal. A registered reviewer committee evaluates proposals using structured scoring rubrics. Community governance votes determine which projects receive funding from a shared treasury. Approved projects receive funds incrementally as they complete and verify discrete milestones, reducing the risk of capital misuse.

---

## Features

- **Researcher and reviewer registries** with on-chain profiles and reputation tracking
- **Structured peer review** with four-dimensional scoring: overall, technical, impact, and feasibility
- **Two-phase approval**: a dedicated review period followed by a governance vote
- **Quorum-based decision making** requiring 51% approval from participating reviewers
- **Milestone-gated fund disbursement**: payments release only after peer approval of delivered work
- **Reviewer tier system**: Junior, Senior, and Expert levels managed by the contract owner
- **Reviewer rewards**: reviewers earn a share of platform fees for their participation
- **Platform fee collection**: 1% of funded amounts retained for operational sustainability
- **Reputation scoring**: researchers accumulate reputation points on successful project completion
- **Admin controls**: owner can deactivate bad actors and adjust reviewer accuracy scores
- **Fully on-chain state**: all project data, votes, reviews, and funding records stored in contract maps

---

## Project Lifecycle

```
submit-project
      |
      v
  STATUS-REVIEW  <-- reviewers call submit-review during review period
      |
      | (review period ends, min reviews met)
      v
  open-voting    <-- anyone calls this to transition the project
      |
      v
 STATUS-PENDING  <-- reviewers call vote-on-project during voting period
      |
      | (voting period ends)
      v
finalize-project-vote
      |
      +--[quorum met]---> STATUS-FUNDED
      |                        |
      |               allocate-funding (owner)
      |                        |
      |                   STATUS-ACTIVE
      |                        |
      |              submit-milestone (researcher)
      |              vote-on-milestone (reviewers)
      |              finalize-milestone (owner)
      |                        |
      |               complete-project (owner)
      |                        |
      |                  STATUS-COMPLETED
      |
      +--[quorum not met]--> STATUS-REJECTED

  cancel-project (researcher) --> STATUS-CANCELLED
  (only from STATUS-REVIEW or STATUS-PENDING)
```

---

## Architecture

### Governance Parameters

| Parameter | Value | Description |
|-----------|-------|-------------|
| `REVIEW-PERIOD-BLOCKS` | 1440 | ~10 days for peer review |
| `VOTING-PERIOD-BLOCKS` | 720 | ~5 days for governance vote |
| `MIN-REVIEWS-REQUIRED` | 3 | Minimum reviews before voting can open |
| `QUORUM-THRESHOLD` | 51% | Percentage of votes-for required for approval |
| `MIN-FUNDING-REQUEST` | 1,000,000 micro-STX | 1 STX minimum proposal size |
| `MAX-FUNDING-REQUEST` | 1,000,000,000,000 micro-STX | 1,000,000 STX maximum proposal size |

### Project Statuses

| Constant | Value | Meaning |
|----------|-------|---------|
| `STATUS-PENDING` | 0 | Awaiting governance vote |
| `STATUS-REVIEW` | 1 | Under peer review |
| `STATUS-FUNDED` | 2 | Vote passed, awaiting fund allocation |
| `STATUS-ACTIVE` | 3 | Funded and executing milestones |
| `STATUS-COMPLETED` | 4 | All milestones finalized |
| `STATUS-REJECTED` | 5 | Vote failed |
| `STATUS-CANCELLED` | 6 | Cancelled by researcher |

### Milestone Statuses

| Constant | Value | Meaning |
|----------|-------|---------|
| `MILESTONE-PENDING` | 0 | Not yet submitted |
| `MILESTONE-SUBMITTED` | 1 | Submitted, awaiting reviewer vote |
| `MILESTONE-APPROVED` | 2 | Approved, payout released |
| `MILESTONE-REJECTED` | 3 | Rejected by reviewer vote |

### Reviewer Tiers

| Constant | Value | Meaning |
|----------|-------|---------|
| `TIER-JUNIOR` | 1 | Default tier for new reviewers |
| `TIER-SENIOR` | 2 | Promoted by contract owner |
| `TIER-EXPERT` | 3 | Highest tier, promoted by contract owner |

### Fee Structure

| Fee | Basis Points | Effective Rate | Recipient |
|-----|-------------|----------------|-----------|
| Platform fee | 100 | 1% | Contract treasury (retained) |
| Reviewer reward pool | 50 | 0.5% | Distributed to reviewers |
| Milestone penalty | 200 | 2% | Applied to missed milestones |

---

## Contract Functions

### Researcher Registration

#### `register-researcher`

Registers the caller as a researcher on the platform. Each principal may only be registered once.

| Parameter | Type | Description |
|-----------|------|-------------|
| `name` | `string-ascii 64` | Full name of the researcher |
| `institution` | `string-ascii 128` | Affiliated academic institution |
| `field` | `string-ascii 64` | Primary research discipline |

Returns `(ok true)` on success. New researchers start with a reputation score of 50.

---

#### `update-researcher-profile`

Updates the name, institution, and field for an existing active researcher. The caller must already be registered.

| Parameter | Type | Description |
|-----------|------|-------------|
| `name` | `string-ascii 64` | Updated full name |
| `institution` | `string-ascii 128` | Updated institution |
| `field` | `string-ascii 64` | Updated research field |

Returns `(ok true)` on success.

---

### Reviewer Registration

#### `register-reviewer`

Registers the caller as a peer reviewer. Reviewers start at `TIER-JUNIOR` with an accuracy score of 50.

| Parameter | Type | Description |
|-----------|------|-------------|
| `name` | `string-ascii 64` | Full name of the reviewer |
| `specialization` | `string-ascii 64` | Area of technical expertise |

Returns `(ok true)` on success. Initializes the reviewer's reward ledger.

---

#### `set-reviewer-tier`

Owner-only. Promotes or adjusts a reviewer's tier based on their track record.

| Parameter | Type | Description |
|-----------|------|-------------|
| `reviewer` | `principal` | Address of the reviewer |
| `tier` | `uint` | New tier value (1 = Junior, 2 = Senior, 3 = Expert) |

Returns `(ok true)` on success.

---

### Project Submission

#### `submit-project`

Submits a new research project for peer review. The caller must be a registered, active researcher. The project immediately enters `STATUS-REVIEW` and the review period begins at the current block height.

| Parameter | Type | Description |
|-----------|------|-------------|
| `title` | `string-ascii 128` | Project title |
| `abstract` | `string-ascii 512` | Project abstract and objectives |
| `field` | `string-ascii 64` | Research discipline |
| `funding-goal` | `uint` | Requested amount in micro-STX (1 STX to 1,000,000 STX) |
| `milestone-count` | `uint` | Number of milestones (1 to 10) |

Returns `(ok uint)` where the uint is the assigned project ID.

---

#### `add-milestone`

Adds a milestone definition to a project. Must be called by the project's researcher while the project is in `STATUS-REVIEW`. Milestone indices must be less than the declared `milestone-count`.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the target project |
| `milestone-index` | `uint` | Zero-based index of this milestone |
| `description` | `string-ascii 256` | Description of the milestone objective |
| `deliverable` | `string-ascii 256` | Concrete deliverable to be submitted |
| `payout-amount` | `uint` | STX amount released on approval (micro-STX) |
| `due-blocks-from-now` | `uint` | Blocks from now until the milestone is due |

Returns `(ok true)` on success.

---

### Peer Review

#### `submit-review`

Allows a registered reviewer to submit a structured review for a project in `STATUS-REVIEW` within the active review window. A reviewer cannot review their own project and can only review each project once.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the project to review |
| `score` | `uint` | Overall score from 0 to 100 |
| `technical-score` | `uint` | Technical rigor score from 0 to 100 |
| `impact-score` | `uint` | Potential impact score from 0 to 100 |
| `feasibility` | `uint` | Feasibility score from 0 to 100 |
| `recommendation` | `bool` | `true` to recommend approval, `false` to recommend rejection |

Returns `(ok uint)` where the uint is the assigned review ID. Increments the project's `review-count` and the reviewer's `reviews-done` counter.

---

#### `open-voting`

Transitions a project from `STATUS-REVIEW` to `STATUS-PENDING`, opening the governance vote. Can be called by anyone after the review period has ended and the minimum number of reviews has been reached.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the project to advance |

Returns `(ok true)` on success. Sets `vote-start` to the current block and `vote-end` to current block plus `VOTING-PERIOD-BLOCKS`.

---

### Governance Voting

#### `vote-on-project`

Allows a registered reviewer to cast a vote on a project in `STATUS-PENDING` during the active voting window. Researchers cannot vote on their own projects. Each reviewer may vote only once per project.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the project to vote on |
| `vote` | `bool` | `true` to vote in favour, `false` to vote against |

Returns `(ok true)` on success. Increments `votes-for` or `votes-against` on the project record.

---

#### `finalize-project-vote`

Closes the governance vote and sets the project's final status. Can be called by anyone after the voting period ends. Evaluates quorum: if at least 51% of cast votes are in favour, the project moves to `STATUS-FUNDED`; otherwise it moves to `STATUS-REJECTED`.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the project to finalize |

Returns `(ok true)` if approved, `(ok false)` if rejected.

---

### Treasury and Funding

#### `fund-treasury`

Transfers STX from the caller into the shared research treasury held by the contract. Any principal may contribute.

| Parameter | Type | Description |
|-----------|------|-------------|
| `amount` | `uint` | Amount in micro-STX to deposit |

Returns `(ok true)` on success. Updates the `treasury-balance` data variable.

---

#### `allocate-funding`

Owner-only. Deducts the project's `funding-goal` from the treasury, retains the 1% platform fee within the contract, and records the net amount as allocated to the researcher. Transitions the project from `STATUS-FUNDED` to `STATUS-ACTIVE`.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the funded project to activate |

Returns `(ok uint)` where the uint is the net amount (after fee) allocated to the researcher. The treasury must hold at least the full funding goal for this call to succeed.

---

### Milestone Management

#### `submit-milestone`

Called by the project researcher to mark a milestone as completed and submit it for peer review. The project must be `STATUS-ACTIVE` and the milestone must be in `MILESTONE-PENDING` state.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the active project |
| `milestone-index` | `uint` | Zero-based index of the milestone to submit |

Returns `(ok true)` on success. Sets milestone status to `MILESTONE-SUBMITTED`.

---

#### `vote-on-milestone`

Allows a registered reviewer to vote on a submitted milestone. The project must be `STATUS-ACTIVE` and the milestone must be `MILESTONE-SUBMITTED`. Each reviewer may vote only once per milestone.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the project |
| `milestone-index` | `uint` | Zero-based index of the milestone |
| `vote` | `bool` | `true` to approve, `false` to reject |

Returns `(ok true)` on success.

---

#### `finalize-milestone`

Owner-only. Evaluates the milestone vote against the quorum threshold. If approved, transfers the milestone's `payout-amount` in STX directly to the researcher and records the release. If rejected, marks the milestone as `MILESTONE-REJECTED`.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the project |
| `milestone-index` | `uint` | Zero-based index of the milestone to finalize |

Returns `(ok true)` if the milestone was approved and paid out, `(ok false)` if rejected.

---

### Project Completion

#### `complete-project`

Owner-only. Marks an active project as fully completed after all milestones have been finalized. Increments the researcher's `reputation-score` by 10 points and increments their `projects-completed` counter.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the active project to close |

Returns `(ok true)` on success.

---

#### `cancel-project`

Allows a researcher to cancel their own project while it is still in `STATUS-REVIEW` or `STATUS-PENDING`. Projects that have already been funded or are active cannot be cancelled.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | ID of the project to cancel |

Returns `(ok true)` on success. Sets project status to `STATUS-CANCELLED`.

---

### Reviewer Rewards

#### `credit-reviewer-reward`

Owner-only. Credits a specified amount to a reviewer's pending reward balance. Rewards are sourced from platform fee proceeds held within the contract.

| Parameter | Type | Description |
|-----------|------|-------------|
| `reviewer` | `principal` | Address of the reviewer to credit |
| `amount` | `uint` | Amount in micro-STX to add to pending balance |

Returns `(ok true)` on success.

---

#### `claim-reviewer-reward`

Called by a reviewer to withdraw their entire accumulated pending reward balance. Transfers STX from the contract to the caller and resets the pending balance to zero.

No parameters.

Returns `(ok uint)` where the uint is the amount of micro-STX transferred. Updates the reviewer's `total-earned` counter.

---

### Admin Functions

#### `deactivate-researcher`

Owner-only. Deactivates a researcher's account, preventing them from submitting new projects or updating their profile.

| Parameter | Type | Description |
|-----------|------|-------------|
| `researcher` | `principal` | Address of the researcher to deactivate |

Returns `(ok true)` on success.

---

#### `deactivate-reviewer`

Owner-only. Deactivates a reviewer's account, preventing further review or voting activity.

| Parameter | Type | Description |
|-----------|------|-------------|
| `reviewer` | `principal` | Address of the reviewer to deactivate |

Returns `(ok true)` on success.

---

#### `update-reviewer-accuracy`

Owner-only. Sets the accuracy score for a reviewer based on the historical quality of their review recommendations relative to funded project outcomes. Valid range is 0 to 100.

| Parameter | Type | Description |
|-----------|------|-------------|
| `reviewer` | `principal` | Address of the reviewer |
| `accuracy` | `uint` | New accuracy score (0 to 100) |

Returns `(ok true)` on success.

---

### Read-Only Functions

All read-only functions return `none` when the requested record does not exist, unless otherwise noted.

| Function | Parameters | Returns |
|----------|-----------|---------|
| `get-project` | `project-id uint` | Full project record or `none` |
| `get-milestone` | `project-id uint`, `milestone-index uint` | Full milestone record or `none` |
| `get-review` | `review-id uint` | Full review record or `none` |
| `get-researcher` | `researcher principal` | Full researcher record or `none` |
| `get-reviewer` | `reviewer principal` | Full reviewer record or `none` |
| `get-reviewer-rewards` | `reviewer principal` | Reward ledger `{ pending, claimed }` or `none` |
| `get-researcher-funding` | `researcher principal`, `project-id uint` | Funding ledger `{ allocated, released }` or `none` |
| `get-reviewer-review-for-project` | `reviewer principal`, `project-id uint` | `{ review-id }` or `none` |
| `has-voted-on-project` | `voter principal`, `project-id uint` | `{ voted, vote }` or `none` |
| `has-voted-on-milestone` | `voter principal`, `project-id uint`, `milestone-index uint` | `{ voted, vote }` or `none` |
| `get-treasury-balance` | None | Current treasury balance in micro-STX |
| `get-total-funded` | None | Cumulative net STX allocated across all projects |
| `get-total-projects` | None | Total number of projects ever submitted |
| `get-next-project-id` | None | Next project ID to be assigned |
| `get-next-review-id` | None | Next review ID to be assigned |
| `is-project-approved` | `project-id uint` | `true` if current votes meet quorum, `false` otherwise |
| `is-review-period-active` | `project-id uint` | `true` if project is in review and window is open |
| `is-voting-period-active` | `project-id uint` | `true` if project is in vote and window is open |
| `calculate-reviewer-reward` | `funding-amount uint` | 0.5% of the given amount in micro-STX |
| `calculate-platform-fee` | `funding-amount uint` | 1% of the given amount in micro-STX |

---

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | `ERR-NOT-AUTHORIZED` | Caller lacks permission for this action |
| u101 | `ERR-ALREADY-REGISTERED` | Principal is already registered |
| u102 | `ERR-NOT-REGISTERED` | Principal is not registered or is inactive |
| u103 | `ERR-PROJECT-NOT-FOUND` | No project exists with the given ID |
| u104 | `ERR-ALREADY-EXISTS` | Record already exists |
| u105 | `ERR-INVALID-AMOUNT` | Amount is zero, below minimum, or above maximum |
| u106 | `ERR-INSUFFICIENT-FUNDS` | Treasury or reward balance is too low |
| u107 | `ERR-VOTING-CLOSED` | Voting or review window has ended |
| u108 | `ERR-VOTING-OPEN` | Operation requires the period to have ended |
| u109 | `ERR-ALREADY-VOTED` | Caller has already submitted a review or vote |
| u110 | `ERR-REVIEW-NOT-FOUND` | No review exists with the given ID |
| u111 | `ERR-MILESTONE-NOT-FOUND` | No milestone exists at the given index |
| u112 | `ERR-INVALID-STATUS` | Project or milestone is not in the required status |
| u113 | `ERR-SELF-REVIEW` | Researcher attempted to review or vote on their own project |
| u114 | `ERR-PROPOSAL-EXPIRED` | Proposal has passed its deadline |
| u115 | `ERR-NOT-FUNDED` | No funding record found for this project and researcher |
| u116 | `ERR-MILESTONE-LOCKED` | Milestone is not in a state that allows this action |
| u117 | `ERR-BAD-PARAM` | A required string was empty or a numeric parameter was out of range |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for Clarinet JS SDK tests)
- [Git](https://git-scm.com/)

### Install Clarinet

On macOS with Homebrew:

```bash
brew install clarinet
```

On Linux or Windows with Cargo:

```bash
cargo install clarinet
```

Verify the installation:

```bash
clarinet --version
```

### Clone and Initialize the Project

```bash
git clone https://github.com/your-org/labfund.git
cd labfund
```

If you are starting from scratch rather than cloning, initialize a new Clarinet project and add the contract:

```bash
clarinet new labfund
cd labfund
clarinet contract new lab-fund
```

Place the contract source in `contracts/lab-fund.clar`.

---

## Deployment

### Local Development with Clarinet Console

Start an interactive console with a simulated Stacks chain:

```bash
clarinet console
```

Inside the console you can call any public function directly. Example sequence:

```clarity
;; Register a researcher
(contract-call? .lab-fund register-researcher "Alice Nguyen" "State University" "Biochemistry")

;; Register a reviewer
(contract-call? .lab-fund register-reviewer "Bob Chen" "Molecular Biology")

;; Submit a project requesting 10 STX with 3 milestones
(contract-call? .lab-fund submit-project
  "CRISPR Gene Therapy Trial"
  "Investigating off-target effects of CRISPR-Cas9 in mammalian cell lines."
  "Biochemistry"
  u10000000
  u3)

;; Add milestone 0
(contract-call? .lab-fund add-milestone u1 u0
  "Literature review and protocol design"
  "Published protocol document"
  u3000000
  u500)

;; Fund the treasury
(contract-call? .lab-fund fund-treasury u20000000)
```

### Run Checks

Validate contract syntax and run static analysis:

```bash
clarinet check
```

### Testnet Deployment

1. Configure your testnet deployer account in `settings/Testnet.toml`:

```toml
[accounts.deployer]
mnemonic = "your twenty four word mnemonic phrase goes here"
```

2. Deploy to the Stacks testnet:

```bash
clarinet deployments apply --testnet
```

3. Confirm deployment using the Hiro Explorer at `https://explorer.hiro.so` by searching for your deployer address on testnet.

### Mainnet Deployment

1. Configure your mainnet deployer account in `settings/Mainnet.toml` with a funded STX address.

2. Review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

The contract owner will be set to the `tx-sender` at deployment time. Retain secure control of this key as it governs reviewer tier promotion, funding allocation, milestone finalization, and reward crediting.

---

## Testing

Run the full test suite with Clarinet:

```bash
clarinet test
```

To run a specific test file:

```bash
clarinet test tests/lab-fund_test.ts
```

### Suggested Test Coverage

- Researcher and reviewer registration, duplicate prevention, and deactivation
- Project submission boundary conditions (min/max funding goal, milestone count limits)
- Full review lifecycle: submit reviews, meet minimum review count, open voting
- Quorum calculation at boundary thresholds (exactly 51%, exactly 50%)
- Self-review and double-vote prevention
- Treasury deposit, funding allocation with fee retention, and insufficient fund rejection
- Milestone submission, voting, and payout transfer
- Milestone rejection path and status transitions
- Reviewer reward crediting and claim withdrawal
- Cancel project from review and pending states; verify rejection from active state
- Complete project and reputation score increment

---

## Security Considerations

- **Owner key custody**: The `CONTRACT-OWNER` principal is set at deploy time to `tx-sender` and cannot be changed. If this key is compromised, all owner-gated functions are at risk. Use a hardware wallet or multisig arrangement for mainnet deployments.
- **Quorum manipulation**: Quorum is based on total cast votes. A small set of colluding reviewers who vote early before others participate could influence outcomes. Encouraging broad reviewer participation and large reviewer committees mitigates this risk.
- **Treasury custody**: All STX in the treasury is held by the contract. Validate the contract thoroughly before directing significant funds into it.
- **Milestone payout totals**: The contract does not enforce that the sum of milestone payout amounts equals the net allocated funding. Researchers and the platform operator should verify this during proposal review.
- **Reviewer self-review prevention**: Enforced at the `submit-review` and `vote-on-project` call level by comparing `tx-sender` with the stored `researcher` principal on the project.
- **No upgradeability**: The contract has no upgrade mechanism. Changes to logic require redeployment of a new contract and migration of state or user re-registration.