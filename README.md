# IvoryGov

Decentralized governance for university senates, faculty councils, and student body decisions.

IvoryGov is a Clarity smart contract deployed on the Stacks blockchain that enables transparent, on-chain governance for academic institutions. It supports multiple councils (senate, faculty, student body), membership management, proposal creation, voting, and quorum-based resolution.

---

## Table of Contents

- [Features](#features)
- [Architecture](#architecture)
- [Error Codes](#error-codes)
- [Contract Functions](#contract-functions)
  - [Council Management](#council-management)
  - [Proposal and Voting](#proposal-and-voting)
  - [Read-Only Functions](#read-only-functions)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [License](#license)

---

## Features

- **Multi-council support** -- Create and manage independent governance bodies (e.g., university senate, faculty council, student body) within a single contract.
- **Role-based membership** -- Council admins control membership. Each member is assigned a role (admin, member, or custom roles).
- **Proposal lifecycle** -- Members create time-bound proposals that go through active, passed, or rejected states.
- **On-chain voting** -- Council members cast votes (for, against, or abstain) with one vote per member per proposal.
- **Quorum enforcement** -- Each council defines a quorum percentage. Proposals must meet quorum to pass.
- **Admin transfer** -- Council admin privileges can be transferred to another member.
- **Permissionless finalization** -- Anyone can finalize a proposal once its voting window has closed.

---

## Architecture

### Data Maps

| Map | Key | Description |
|-----|-----|-------------|
| `councils` | `uint` (council ID) | Council metadata: name, description, admin, member count, quorum percent, creation block |
| `council-name-taken` | `string-ascii 64` (name) | Enforces unique council names; maps name to council ID |
| `members` | `{ council-id: uint, member: principal }` | Membership records with role and join block |
| `proposals` | `uint` (proposal ID) | Proposal metadata: title, description, vote tallies, status, voting window |
| `votes` | `{ proposal-id: uint, voter: principal }` | Individual vote records |

### Proposal Status Values

| Constant | Value | Meaning |
|----------|-------|---------|
| `STATUS_ACTIVE` | `u1` | Voting is in progress |
| `STATUS_PASSED` | `u2` | Proposal met quorum and received more for-votes than against-votes |
| `STATUS_REJECTED` | `u3` | Proposal failed quorum or received more against-votes than for-votes |

### Vote Values

| Value | Meaning |
|-------|---------|
| `u1` | For |
| `u2` | Against |
| `u3` | Abstain |

---

## Error Codes

| Constant | Code | Description |
|----------|------|-------------|
| `ERR_UNAUTHORIZED` | `u100` | Caller is not authorized to perform this action |
| `ERR_ALREADY_MEMBER` | `u101` | Principal is already a member of the council |
| `ERR_NOT_MEMBER` | `u102` | Principal is not a member of the council |
| `ERR_COUNCIL_EXISTS` | `u103` | A council with the given name already exists |
| `ERR_COUNCIL_NOT_FOUND` | `u104` | No council found with the given ID |
| `ERR_PROPOSAL_NOT_FOUND` | `u105` | No proposal found with the given ID |
| `ERR_ALREADY_VOTED` | `u106` | Caller has already voted on this proposal |
| `ERR_VOTING_CLOSED` | `u107` | Voting period has ended or proposal is no longer active |
| `ERR_VOTING_STILL_OPEN` | `u108` | Voting period has not yet ended; cannot finalize |
| `ERR_INVALID_INPUT` | `u109` | One or more input parameters are invalid |
| `ERR_ALREADY_FINALIZED` | `u110` | Proposal has already been finalized |

---

## Contract Functions

### Council Management

#### `create-council`

Creates a new governance council. The caller becomes both the admin and first member.

| Parameter | Type | Description |
|-----------|------|-------------|
| `name` | `string-ascii 64` | Unique name for the council |
| `description` | `string-ascii 256` | Brief description of the council's purpose |
| `quorum-percent` | `uint` | Quorum threshold as a percentage (1--100) |

**Returns:** `(ok uint)` -- the new council's ID.

**Validation:**
- Name must be non-empty.
- Quorum percent must be between 1 and 100 inclusive.
- Council name must not already be taken.

---

#### `add-member`

Adds a new member to a council. Restricted to the council admin.

| Parameter | Type | Description |
|-----------|------|-------------|
| `council-id` | `uint` | ID of the target council |
| `new-member` | `principal` | Address of the member to add |
| `role` | `string-ascii 32` | Role label for the new member (e.g., "faculty", "student", "member") |

**Returns:** `(ok true)` on success.

**Validation:**
- Caller must be the council admin.
- Target must not already be a member.

---

#### `remove-member`

Removes a member from a council. Restricted to the council admin. The admin cannot remove themselves.

| Parameter | Type | Description |
|-----------|------|-------------|
| `council-id` | `uint` | ID of the target council |
| `target` | `principal` | Address of the member to remove |

**Returns:** `(ok true)` on success.

**Validation:**
- Caller must be the council admin.
- Target must be an existing member.
- Target must not be the caller (admin cannot self-remove).

---

#### `transfer-admin`

Transfers the admin role of a council to another existing member. The previous admin is demoted to "member" role.

| Parameter | Type | Description |
|-----------|------|-------------|
| `council-id` | `uint` | ID of the target council |
| `new-admin` | `principal` | Address of the member to promote to admin |

**Returns:** `(ok true)` on success.

**Validation:**
- Caller must be the current council admin.
- New admin must be an existing member of the council.

---

### Proposal and Voting

#### `create-proposal`

Creates a new proposal within a council. Only council members can create proposals.

| Parameter | Type | Description |
|-----------|------|-------------|
| `council-id` | `uint` | ID of the council to submit the proposal to |
| `title` | `string-ascii 128` | Title of the proposal |
| `description` | `string-ascii 512` | Detailed description of the proposal |
| `voting-duration` | `uint` | Number of Stacks blocks the voting window remains open |

**Returns:** `(ok uint)` -- the new proposal's ID.

**Validation:**
- Caller must be a member of the council.
- Title must be non-empty.
- Voting duration must be at least 1 block.

---

#### `cast-vote`

Casts a vote on an active proposal. Each member may vote once per proposal.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | ID of the proposal to vote on |
| `vote-value` | `uint` | Vote choice: `u1` (for), `u2` (against), `u3` (abstain) |

**Returns:** `(ok true)` on success.

**Validation:**
- Caller must be a member of the proposal's council.
- Proposal must have `STATUS_ACTIVE` status.
- Current block height must be within the voting window.
- Caller must not have already voted.
- Vote value must be 1, 2, or 3.

---

#### `finalize-proposal`

Finalizes a proposal after its voting window has closed. Determines whether the proposal passed or was rejected based on quorum and vote tallies. Anyone can call this function.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | ID of the proposal to finalize |

**Returns:** `(ok true)` if the proposal passed, `(ok false)` if it was rejected.

**Finalization logic:**
1. Total votes (for + against + abstain) must meet the council's quorum threshold relative to the member count.
2. If quorum is met, the proposal passes when for-votes exceed against-votes.
3. If quorum is not met, the proposal is rejected regardless of vote distribution.

**Validation:**
- Proposal must still have `STATUS_ACTIVE` status.
- Current block height must be past the proposal's end block.

---

### Read-Only Functions

#### `get-council`

Returns the details of a council or `none` if not found.

| Parameter | Type | Description |
|-----------|------|-------------|
| `council-id` | `uint` | ID of the council |

**Returns:** Optional tuple `{ name, description, admin, member-count, quorum-percent, created-at }`.

---

#### `get-member`

Returns the membership record for a given principal within a council.

| Parameter | Type | Description |
|-----------|------|-------------|
| `council-id` | `uint` | ID of the council |
| `who` | `principal` | Address to look up |

**Returns:** Optional tuple `{ role, joined-at }`.

---

#### `check-membership`

Returns a boolean indicating whether a principal is a member of a council.

| Parameter | Type | Description |
|-----------|------|-------------|
| `council-id` | `uint` | ID of the council |
| `who` | `principal` | Address to check |

**Returns:** `bool`.

---

#### `get-proposal`

Returns the details of a proposal or `none` if not found.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | ID of the proposal |

**Returns:** Optional tuple `{ council-id, title, description, proposer, status, votes-for, votes-against, votes-abstain, start-block, end-block }`.

---

#### `get-vote`

Returns the vote record for a specific voter on a specific proposal.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | ID of the proposal |
| `voter` | `principal` | Address of the voter |

**Returns:** Optional tuple `{ vote }`.

---

#### `get-council-count`

Returns the total number of councils created.

**Parameters:** None.

**Returns:** `uint`.

---

#### `get-proposal-count`

Returns the total number of proposals created.

**Parameters:** None.

**Returns:** `uint`.

---

#### `is-voting-open`

Returns whether a proposal's voting window is currently open.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | ID of the proposal |

**Returns:** `bool`.

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0 or later)
- [Stacks CLI](https://docs.stacks.co/references/stacks-cli) (for mainnet/testnet deployment)
- Node.js v18+ (optional, for integration testing)

### Setup

1. **Install Clarinet**

   ```bash
   brew install clarinet
   ```

   Or follow the [official installation guide](https://github.com/hirosystems/clarinet#installation) for other platforms.

2. **Create a new Clarinet project** (if starting fresh)

   ```bash
   clarinet new ivorygov
   cd ivorygov
   ```

3. **Add the contract**

   Place the contract source file at:

   ```
   contracts/ivorygov.clar
   ```

4. **Register the contract in the project**

   Ensure `Clarinet.toml` contains:

   ```toml
   [contracts.ivorygov]
   path = "contracts/ivorygov.clar"
   ```

5. **Validate the contract**

   ```bash
   clarinet check
   ```

---

## Testing

### Using the Clarinet Console

Launch an interactive REPL with the contract loaded:

```bash
clarinet console
```

Example session:

```clarity
;; Create a council with 50% quorum
(contract-call? .ivorygov create-council "University Senate" "Main governing body" u50)
;; => (ok u1)

;; Add a member
(contract-call? .ivorygov add-member u1 'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5 "faculty")
;; => (ok true)

;; Check membership
(contract-call? .ivorygov check-membership u1 'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5)
;; => true

;; Create a proposal with a 100-block voting window
(contract-call? .ivorygov create-proposal u1 "Budget Allocation 2026" "Allocate funds for research grants" u100)
;; => (ok u1)

;; Cast a vote (for)
(contract-call? .ivorygov cast-vote u1 u1)
;; => (ok true)

;; Check if voting is still open
(contract-call? .ivorygov is-voting-open u1)
;; => true
```

### Unit Tests

Write unit tests in the `tests/` directory using Clarinet's testing framework:

```bash
clarinet test
```

---

## Deployment

### Testnet

1. **Configure your deployment plan**

   Generate or edit the deployment plan:

   ```bash
   clarinet deployments generate --testnet
   ```

   Review the generated file at `deployments/default.testnet-plan.yaml`.

2. **Deploy**

   ```bash
   clarinet deployments apply --testnet
   ```

   You will need a funded testnet account. Obtain testnet STX from the [Stacks faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

### Mainnet

1. **Generate the mainnet deployment plan**

   ```bash
   clarinet deployments generate --mainnet
   ```

2. **Review the deployment plan** at `deployments/default.mainnet-plan.yaml` and verify the deployer address, contract name, and cost estimates.

3. **Deploy**

   ```bash
   clarinet deployments apply --mainnet
   ```

   Ensure the deployer wallet has sufficient STX to cover transaction fees.

### Post-Deployment Verification

After deployment, verify the contract on the [Stacks Explorer](https://explorer.hiro.so/):

1. Search for your contract address.
2. Confirm the contract source matches your local version.
3. Use the Explorer's sandbox to call read-only functions and validate initial state:
   - `get-council-count` should return `u0`.
   - `get-proposal-count` should return `u0`.

---

## Usage Examples

### Governance Workflow

1. **Create a council** -- A department head calls `create-council` to establish a "Faculty Council" with a 60% quorum requirement.
2. **Add members** -- The council admin calls `add-member` for each faculty member, assigning roles like "professor" or "adjunct".
3. **Submit a proposal** -- Any council member calls `create-proposal` to propose a curriculum change with a 1000-block voting window (approximately 7 days).
4. **Vote** -- Members call `cast-vote` with their choice (for, against, or abstain) before the voting window closes.
5. **Finalize** -- After the voting window closes, anyone calls `finalize-proposal`. If quorum is met and for-votes exceed against-votes, the proposal status becomes `STATUS_PASSED`.

---

## License

This project is unlicensed. Contact the project maintainers for terms of use.